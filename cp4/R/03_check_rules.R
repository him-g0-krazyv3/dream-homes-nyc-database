# =====================================================================
# 03_check_rules.R
# Check our business rules in R BEFORE loading. Rows that break a rule
# are removed and written to output/rejected_rows.csv with the reason,
# instead of making the database stop on the first error.
#
# The database still has its own CHECKs, UNIQUEs and triggers (from
# Checkpoint 3). These R checks catch the same problems earlier, plus a
# few that are easier to check in R than in SQL.
#
# After the rules, a "cascade" step removes child rows whose parent row
# was rejected (e.g. the stages of a rejected sale), so no foreign key
# can fail during the load.
#
# Output: data/staged/checked_tables.rds
# =====================================================================

S <- readRDS(file.path(STAGED_DIR, "staged_tables.rds"))
stage <- "business rules"
email_ok <- function(e) is.na(e) | grepl("^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$", e)

# ---------- clients ----------
S$client <- S$client %>%
  keep_if(!is.na(.$email) | !is.na(.$phone), stage, "client",
          "client needs an email or a phone number", c("client_key", "first_name", "last_name")) %>%
  keep_if(email_ok(.$email), stage, "client", "email is not a valid address",
          c("client_key", "email"))
dup_email <- !is.na(S$client$email) & duplicated(S$client$email)
log_reject(S$client[dup_email, ], stage, "client", "email already used by another client",
           c("client_key", "email"))
S$client <- S$client[!dup_email, ]

# ---------- employees and agents ----------
S$employee <- S$employee %>%
  keep_if(email_ok(.$email) & !duplicated(.$email), stage, "employee",
          "missing, invalid or duplicate work email", c("emp_key", "email"))
active_agents <- S$employee$emp_key[S$employee$job_category == "agent" & is.na(S$employee$termination_date)]
S$agent <- S$agent %>%
  keep_if(!(.$emp_key %in% active_agents & .$license_expiration <= LOAD_DATE), stage, "agent",
          "active agent with an expired license", c("emp_key", "license_number"))

# ---------- properties ----------
S$property <- S$property %>%
  keep_if(!duplicated(paste(.$street_address, coalesce(.$unit_number, ""), .$zip_code)), stage, "property",
          "same address + unit + zip already loaded", c("prop_key", "street_address", "unit_number", "zip_code")) %>%
  keep_if(.$bedrooms >= 0 & .$bathrooms >= 0 & (.$bathrooms * 2) %% 1 == 0, stage, "property",
          "bedrooms/bathrooms out of range", c("prop_key", "street_address")) %>%
  keep_if(!(.$property_type %in% c("condo", "co-op", "apartment")) | !is.na(.$building_key), stage, "property",
          "condo/co-op/apartment must belong to a building", c("prop_key", "street_address"))

# ---------- listings ----------
owner_roles <- S$client_role %>% filter(role_type %in% c("seller", "landlord"))
emp <- S$employee
agent_ok_on <- function(agent, d) {
  e <- emp[match(agent, emp$emp_key), ]
  !is.na(e$hire_date) & e$hire_date <= d & (is.na(e$termination_date) | e$termination_date > d)
}
S$listing <- S$listing %>%
  keep_if(paste(.$owner_key, ifelse(.$listing_type == "sale", "seller", "landlord")) %in%
            paste(owner_roles$client_key, owner_roles$role_type), stage, "listing",
          "owner is not recorded as a seller/landlord", c("listing_key", "owner_key")) %>%
  keep_if(agent_ok_on(.$agent_key, .$listed_date), stage, "listing",
          "listing agent was not working at Dream Homes on the listing date", c("listing_key", "agent_key")) %>%
  keep_if(.$list_price > 0, stage, "listing", "list price must be positive", c("listing_key"))

# ---------- offers ----------
lst <- S$listing
S$offer <- S$offer %>%
  keep_if(.$buyer_key != lst$owner_key[match(.$listing_key, lst$listing_key)], stage, "offer",
          "buyer is the owner of the listing", c("offer_key", "listing_key", "buyer_key")) %>%
  keep_if(as.Date(.$offer_date) >= lst$listed_date[match(.$listing_key, lst$listing_key)], stage, "offer",
          "offer is dated before the home was listed", c("offer_key", "listing_key")) %>%
  keep_if(lst$listing_type[match(.$listing_key, lst$listing_key)] %in% c("sale", NA), stage, "offer",
          "offers are only for sale listings", c("offer_key", "listing_key"))

# ---------- sales ----------
has_comm <- unique(S$agent_commission$sale_key[!is.na(S$agent_commission$sale_key)])
acc_date <- as.Date(S$offer$offer_date[match(S$sale_transaction$offer_key, S$offer$offer_key)])
S$sale_transaction <- S$sale_transaction %>%
  keep_if(.$final_status != "closed" | (!is.na(.$closing_date) & .$sale_key %in% has_comm), stage,
          "sale_transaction", "closed sale needs a closing date and a commission",
          c("sale_key", "listing_key")) %>%
  keep_if(.$sale_price > 0, stage, "sale_transaction", "sale price must be positive", c("sale_key"))
acc_date <- as.Date(S$offer$offer_date[match(S$sale_transaction$offer_key, S$offer$offer_key)])
S$sale_transaction <- S$sale_transaction %>%
  keep_if(is.na(acc_date) | .$contract_date >= acc_date, stage, "sale_transaction",
          "contract signed before the accepted offer", c("sale_key"))

# ---------- appointments: no double-booking ----------
# Go through appointments in time order; a non-cancelled appointment that
# overlaps an earlier one for the same agent or the same home is rejected.
ap <- S$appointment %>% arrange(start_time, appt_key)
keep <- rep(TRUE, nrow(ap))
for (grp in c("agent_key", "listing_key")) {
  for (g in unique(ap[[grp]])) {
    idx <- which(ap[[grp]] == g & keep & ap$status != "cancelled")
    last_end <- as.POSIXct(-Inf, origin = "1970-01-01", tz = "UTC")
    for (i in idx) {
      if (ap$start_time[i] < last_end) keep[i] <- FALSE else last_end <- ap$end_time[i]
    }
  }
}
log_reject(ap[!keep, ], stage, "appointment", "double-booked: overlaps another appointment for the same agent or home",
           c("appt_key", "agent_key", "listing_key", "start_time"))
S$appointment <- ap[keep, ] %>%
  keep_if(.$end_time > .$start_time, stage, "appointment", "ends before it starts", c("appt_key"))

priv <- S$appointment$appt_key[S$appointment$appointment_type == "private showing"]
extra <- S$appointment_attendee$appt_key %in% priv & duplicated(S$appointment_attendee$appt_key)
log_reject(S$appointment_attendee[extra, ], stage, "appointment_attendee",
           "private showing can have only one client", c("appt_key", "client_key"))
S$appointment_attendee <- S$appointment_attendee[!extra, ]

# ---------- rentals ----------
S$rental_application <- S$rental_application %>%
  keep_if(.$status != "approved" | .$annual_income >= 40 * .$rent, stage, "rental_application",
          "approved applicant earns less than 40x the monthly rent", c("app_key", "listing_key")) %>%
  keep_if(is.na(.$credit_score) | between(.$credit_score, 300, 850), stage, "rental_application",
          "credit score out of range", c("app_key"))
approved <- S$rental_application$app_key[S$rental_application$status == "approved"]
S$lease <- S$lease %>%
  keep_if(.$app_key %in% approved, stage, "lease", "lease needs an approved application", c("lease_key", "app_key")) %>%
  keep_if(.$end_date > .$start_date & .$signed_date <= .$start_date, stage, "lease",
          "lease dates out of order", c("lease_key"))

# ---------- commissions, feedback ----------
S$agent_commission <- S$agent_commission %>%
  keep_if(xor(is.na(.$sale_key), is.na(.$lease_key)), stage, "agent_commission",
          "commission must belong to exactly one sale or lease", c("agent_key", "sale_key", "lease_key"))
S$client_feedback <- S$client_feedback %>%
  keep_if(between(.$rating, 1, 5), stage, "client_feedback", "rating must be 1-5", c("client_key"))

# =====================================================================
# Cascade: drop child rows whose parent was rejected
# =====================================================================
pk <- c(office = "office_key", employee = "emp_key", agent = "emp_key", staff = "emp_key",
        office_expense = NA, lead_source = "lead_key", client = "client_key", client_role = NA,
        client_preference = NA, neighborhood = "hood_key", point_of_interest = NA,
        school_district = "district_key", school = "school_key", risk_zone = "zone_key",
        hoa = "hoa_key", amenity = "amenity_key", building = "building_key", building_amenity = NA,
        property = "prop_key", property_school = NA, property_risk_zone = NA,
        listing = "listing_key", rental_listing = "listing_key", listing_lease_term = NA,
        marketing_campaign = NA, prep_work = NA, appointment = "appt_key", appointment_attendee = NA,
        offer = "offer_key", sale_transaction = "sale_key", sale_stage = NA,
        rental_application = "app_key", lease = "lease_key", lease_stage = NA,
        agent_commission = NA, document = NA, client_feedback = NA)
fks <- tibble::tribble(
  ~child,                 ~col,                ~parent,
  "employee",             "office_key",        "office",
  "agent",                "emp_key",           "employee",
  "staff",                "emp_key",           "employee",
  "office_expense",       "office_key",        "office",
  "client",               "primary_agent_key", "agent",
  "client",               "lead_key",          "lead_source",
  "client_role",          "client_key",        "client",
  "client_preference",    "client_key",        "client",
  "client_preference",    "hood_key",          "neighborhood",
  "client_preference",    "district_key",      "school_district",
  "point_of_interest",    "hood_key",          "neighborhood",
  "school",               "district_key",      "school_district",
  "building_amenity",     "building_key",      "building",
  "building_amenity",     "amenity_key",       "amenity",
  "property",             "building_key",      "building",
  "property",             "hood_key",          "neighborhood",
  "property",             "hoa_key",           "hoa",
  "property_school",      "prop_key",          "property",
  "property_school",      "school_key",        "school",
  "property_risk_zone",   "prop_key",          "property",
  "property_risk_zone",   "zone_key",          "risk_zone",
  "listing",              "prop_key",          "property",
  "listing",              "agent_key",         "agent",
  "listing",              "owner_key",         "client",
  "listing",              "office_key",        "office",
  "rental_listing",       "listing_key",       "listing",
  "listing_lease_term",   "listing_key",       "rental_listing",
  "marketing_campaign",   "listing_key",       "listing",
  "prep_work",            "listing_key",       "listing",
  "appointment",          "listing_key",       "listing",
  "appointment",          "agent_key",         "agent",
  "appointment_attendee", "appt_key",          "appointment",
  "appointment_attendee", "client_key",        "client",
  "offer",                "listing_key",       "listing",
  "offer",                "buyer_key",         "client",
  "offer",                "buyer_agent_key",   "agent",
  "offer",                "parent_offer_key",  "offer",
  "sale_transaction",     "offer_key",         "offer",
  "sale_stage",           "sale_key",          "sale_transaction",
  "rental_application",   "listing_key",       "rental_listing",
  "rental_application",   "applicant_key",     "client",
  "lease",                "app_key",           "rental_application",
  "lease_stage",          "lease_key",         "lease",
  "agent_commission",     "agent_key",         "agent",
  "agent_commission",     "sale_key",          "sale_transaction",
  "agent_commission",     "lease_key",         "lease",
  "document",             "uploader_key",      "employee",
  "document",             "prop_key",          "property",
  "document",             "sale_key",          "sale_transaction",
  "document",             "lease_key",         "lease",
  "client_feedback",      "client_key",        "client",
  "client_feedback",      "appt_key",          "appointment",
  "client_feedback",      "sale_key",          "sale_transaction",
  "client_feedback",      "lease_key",         "lease")

repeat {
  changed <- FALSE
  for (i in seq_len(nrow(fks))) {
    f <- fks[i, ]
    child <- S[[f$child]]
    if (!f$col %in% names(child)) next
    parent_keys <- S[[f$parent]][[pk[[f$parent]]]]
    orphan <- !is.na(child[[f$col]]) & !(child[[f$col]] %in% parent_keys)
    if (any(orphan)) {
      key_cols <- if (!is.na(pk[[f$child]])) pk[[f$child]] else f$col
      log_reject(child[orphan, ], "cascade", f$child, paste0("its ", f$parent, " row was rejected"), key_cols)
      S[[f$child]] <- child[!orphan, ]
      changed <- TRUE
    }
  }
  if (!changed) break
}
# feedback on a showing must come from someone who attended it
att <- paste(S$appointment_attendee$appt_key, S$appointment_attendee$client_key)
S$client_feedback <- S$client_feedback %>%
  keep_if(is.na(.$appt_key) | paste(.$appt_key, .$client_key) %in% att, "cascade", "client_feedback",
          "client did not attend that showing", c("client_key", "appt_key"))

saveRDS(S, file.path(STAGED_DIR, "checked_tables.rds"))
rej <- write_rejects()
cat("Rejected rows:", nrow(rej), "(see output/rejected_rows.csv)\n")
print(rej %>% count(stage, table_name, reason) %>% as.data.frame(), right = FALSE)
