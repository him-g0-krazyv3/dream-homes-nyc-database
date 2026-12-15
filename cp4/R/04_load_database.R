# =====================================================================
# 04_load_database.R
# Load the checked tables into PostgreSQL in foreign-key order, inside
# ONE transaction. If any statement fails, everything is rolled back,
# so the database is never left half-loaded. Fix the problem and run again.
#
# Before running: create the database and run ../cp3/dream_homes_schema.sql
# once (pgAdmin or psql). This script empties the tables at the start
# (TRUNCATE ... RESTART IDENTITY), so it can be rerun any number of times.
#
# SERIAL ids: each parent INSERT ends with RETURNING <id>, and we keep a
# key -> id map so child rows get the right foreign key values.
# Some columns are filled by our Checkpoint 3 triggers, so we leave them
# out on purpose: listing.office_id, agent_commission.office_id,
# agent_commission.agent_payout, and all of listing_price_history.
# =====================================================================

S <- readRDS(file.path(STAGED_DIR, "checked_tables.rds"))
con <- connect_db()
log_lines <- character(0)
say <- function(...) { msg <- paste0(...); cat(msg, "\n"); log_lines <<- c(log_lines, msg) }

all_tables <- c("client_feedback", "document", "agent_commission", "lease_stage", "sale_stage",
                "lease", "rental_application", "sale_transaction", "offer", "appointment_attendee",
                "appointment", "prep_work", "marketing_campaign", "listing_price_history",
                "listing_lease_term", "rental_listing", "listing", "client_preference",
                "property_risk_zone", "property_school", "property", "building_amenity", "amenity",
                "building", "hoa", "risk_zone", "school", "school_district", "point_of_interest",
                "neighborhood", "client_role", "client", "lead_source", "staff", "agent",
                "office_expense", "employee", "office", "zip_code")
# (deal_stage is lookup data seeded by the schema script, so we keep it)

id_of <- function(tbl, keys) {             # key -> new database id
  key_to_id(keys, S[[tbl]][[pk_col[[tbl]]]], S[[tbl]]$db_id)
}
pk_col <- c(office = "office_key", employee = "emp_key", agent = "emp_key", lead_source = "lead_key",
            client = "client_key", neighborhood = "hood_key", school_district = "district_key",
            school = "school_key", risk_zone = "zone_key", hoa = "hoa_key", amenity = "amenity_key",
            building = "building_key", property = "prop_key", listing = "listing_key",
            appointment = "appt_key", offer = "offer_key", sale_transaction = "sale_key",
            rental_application = "app_key", lease = "lease_key")
load <- function(table, df, id_col = NULL) {
  ids <- insert_rows(con, table, df, id_col)
  say(sprintf("  %-22s %6d rows", table, nrow(df)))
  ids
}

t0 <- Sys.time()
dbExecute(con, "BEGIN")
ok <- tryCatch({
  dbExecute(con, paste("TRUNCATE", paste(all_tables, collapse = ", "), "RESTART IDENTITY CASCADE"))

  # ---- 1. lookups and location data (no foreign keys to our other tables) ----
  load("zip_code", S$zip_code %>% select(zip_code, city, state))
  S$lead_source$db_id <- load("lead_source", S$lead_source %>% select(source_name, source_type), "lead_source_id")
  S$amenity$db_id     <- load("amenity", S$amenity %>% select(amenity_name), "amenity_id")
  S$hoa$db_id         <- load("hoa", S$hoa %>% select(hoa_name, phone, email), "hoa_id")
  S$risk_zone$db_id   <- load("risk_zone", S$risk_zone %>% select(zone_type, zone_code, risk_level, source), "zone_id")
  S$school_district$db_id <- load("school_district",
                                  S$school_district %>% select(district_name, state, district_rating), "district_id")
  S$neighborhood$db_id <- load("neighborhood", S$neighborhood %>%
                                 select(neighborhood_name = neighborhood, city, state, walk_score,
                                        transit_score, avg_commute_minutes), "neighborhood_id")

  # ---- 2. offices and people ----
  # office <-> employee is a cycle (office.manager_employee_id, employee.office_id):
  # insert offices with no manager, then employees, then set the managers.
  S$office$db_id <- load("office", S$office %>% select(office_name, street_address, zip_code, phone, opened_date),
                         "office_id")
  S$employee$db_id <- load("employee", S$employee %>% transmute(
    office_id = id_of("office", office_key), first_name, last_name, email, phone,
    job_category, employment_type, hire_date, termination_date), "employee_id")
  S$agent$db_id <- id_of("employee", S$agent$emp_key)
  load("agent", S$agent %>% transmute(employee_id = db_id, license_number, license_state,
                                      license_expiration, commission_split_pct))
  load("staff", S$staff %>% transmute(employee_id = id_of("employee", emp_key), job_title, annual_salary))
  for (i in seq_len(nrow(S$office))) {
    dbExecute(con, sprintf("UPDATE office SET manager_employee_id = %d WHERE office_id = %d",
                           id_of("employee", S$office$manager_emp_key[i]), S$office$db_id[i]))
  }
  load("office_expense", S$office_expense %>% transmute(office_id = id_of("office", office_key),
                                                        expense_category, amount, expense_date, vendor, description))

  # ---- 3. clients ----
  S$client$db_id <- load("client", S$client %>% transmute(
    first_name, last_name, email, phone, lead_source_id = id_of("lead_source", lead_key),
    primary_agent_id = id_of("agent", primary_agent_key), created_at), "client_id")
  load("client_role", S$client_role %>% transmute(client_id = id_of("client", client_key), role_type))

  # ---- 4. schools, points of interest, buildings, homes ----
  load("point_of_interest", S$point_of_interest %>% transmute(
    neighborhood_id = id_of("neighborhood", hood_key), poi_name, poi_type, street_address))
  S$school$db_id <- load("school", S$school %>% transmute(
    district_id = id_of("school_district", district_key), school_name, school_type,
    lowest_grade, highest_grade, rating), "school_id")
  S$building$db_id <- load("building", S$building %>% select(
    building_name, street_address, zip_code, building_type, year_built, num_floors, num_units), "building_id")
  load("building_amenity", S$building_amenity %>% transmute(
    building_id = id_of("building", building_key), amenity_id = id_of("amenity", amenity_key)))
  S$property$db_id <- load("property", S$property %>% transmute(
    street_address, unit_number, zip_code, neighborhood_id = id_of("neighborhood", hood_key),
    building_id = id_of("building", building_key), hoa_id = id_of("hoa", hoa_key), property_type,
    bedrooms, bathrooms, square_feet, lot_size_sqft, year_built, floor_plan_url, hoa_monthly_fee), "property_id")
  load("property_school", S$property_school %>% transmute(
    property_id = id_of("property", prop_key), school_id = id_of("school", school_key), distance_miles, is_zoned))
  load("property_risk_zone", S$property_risk_zone %>% transmute(
    property_id = id_of("property", prop_key), zone_id = id_of("risk_zone", zone_key)))
  load("client_preference", S$client_preference %>% transmute(
    client_id = id_of("client", client_key), listing_type, property_type, min_price, max_price,
    min_bedrooms, min_bathrooms, neighborhood_id = id_of("neighborhood", hood_key),
    school_district_id = id_of("school_district", district_key), created_at))

  # ---- 5. listings (office_id and the first price-history row come from triggers) ----
  S$listing$db_id <- load("listing", S$listing %>% transmute(
    property_id = id_of("property", prop_key), listing_agent_id = id_of("agent", agent_key),
    owner_client_id = id_of("client", owner_key), listing_type, list_price, status = load_status,
    listed_date, expiration_date, description), "listing_id")
  # price cuts: an UPDATE fires the trigger that logs the change in listing_price_history
  cuts <- S$listing %>% filter(!is.na(price_cut_to))
  for (i in seq_len(nrow(cuts))) {
    dbExecute(con, sprintf("UPDATE listing SET list_price = %s WHERE listing_id = %d",
                           format(cuts$price_cut_to[i], scientific = FALSE), cuts$db_id[i]))
  }
  say(sprintf("  %-22s %6d price cuts", "listing (UPDATE)", nrow(cuts)))
  # the trigger stamps history rows with "now"; move them to the real dates
  dbExecute(con, "UPDATE listing_price_history h SET changed_at = l.listed_date
                  FROM listing l WHERE h.listing_id = l.listing_id AND h.old_price IS NULL")
  if (nrow(cuts) > 0) {
    vals <- paste(sprintf("(%d, DATE '%s')", cuts$db_id, format(cuts$price_cut_date)), collapse = ", ")
    dbExecute(con, paste0("UPDATE listing_price_history h SET changed_at = v.d
                           FROM (VALUES ", vals, ") AS v(listing_id, d)
                           WHERE h.listing_id = v.listing_id AND h.old_price IS NOT NULL"))
  }
  load("rental_listing", S$rental_listing %>% transmute(
    listing_id = id_of("listing", listing_key), security_deposit, broker_fee, available_date, furnished,
    pet_policy, smoking_allowed, parking_option, utilities_included))
  load("listing_lease_term", S$listing_lease_term %>% transmute(listing_id = id_of("listing", listing_key), term_months))
  load("marketing_campaign", S$marketing_campaign %>% transmute(
    listing_id = id_of("listing", listing_key), channel, start_date, end_date, ad_spend, impressions, leads_generated))
  load("prep_work", S$prep_work %>% transmute(
    listing_id = id_of("listing", listing_key), work_type, vendor_name, cost, paid_by, start_date, completed_date))

  # ---- 6. showings (the double-booking trigger checks every row again) ----
  S$appointment$db_id <- load("appointment", S$appointment %>% transmute(
    listing_id = id_of("listing", listing_key), agent_id = id_of("agent", agent_key),
    appointment_type, start_time, end_time, status), "appointment_id")
  load("appointment_attendee", S$appointment_attendee %>% transmute(
    appointment_id = id_of("appointment", appt_key), client_id = id_of("client", client_key), signed_in_at))

  # ---- 7. offers -> sales ----
  # opening offers first, then counteroffers, which need their parent's id
  S$offer$db_id <- NA_integer_
  for (s in 1:2) {
    rows <- which(S$offer$step == s)
    S$offer$db_id[rows] <- load(paste0("offer"), S$offer[rows, ] %>% transmute(
      listing_id = id_of("listing", listing_key), buyer_client_id = id_of("client", buyer_key),
      buyer_agent_id = id_of("agent", buyer_agent_key), parent_offer_id = id_of("offer", parent_offer_key),
      offered_by, offer_amount, earnest_money, financing_type, offer_date, expiration_date, status), "offer_id")
  }
  # Every sale starts 'in escrow' (trigger: offer -> accepted, listing -> pending),
  # then closed sales are updated to 'closed' (trigger: listing -> sold).
  S$sale_transaction$db_id <- load("sale_transaction", S$sale_transaction %>% transmute(
    offer_id = id_of("offer", offer_key), contract_date, scheduled_closing_date, closing_date,
    sale_price, status = "in escrow"), "sale_id")
  closed_ids <- S$sale_transaction$db_id[S$sale_transaction$final_status == "closed"]
  if (length(closed_ids) > 0)
    dbExecute(con, paste0("UPDATE sale_transaction SET status = 'closed' WHERE sale_id IN (",
                          paste(closed_ids, collapse = ", "), ")"))
  say(sprintf("  %-22s %6d closed", "sale_transaction (UPDATE)", length(closed_ids)))
  stage_ids <- dbGetQuery(con, "SELECT stage_id, deal_type, stage_order FROM deal_stage")
  sale_stage_id  <- function(o) stage_ids$stage_id[stage_ids$deal_type == "sale"][match(o, stage_ids$stage_order[stage_ids$deal_type == "sale"])]
  lease_stage_id <- function(o) stage_ids$stage_id[stage_ids$deal_type == "lease"][match(o, stage_ids$stage_order[stage_ids$deal_type == "lease"])]
  load("sale_stage", S$sale_stage %>% transmute(
    sale_id = id_of("sale_transaction", sale_key), stage_id = sale_stage_id(stage_order), started_date, completed_date))

  # ---- 8. rental applications -> leases (trigger: listing -> rented) ----
  S$rental_application$db_id <- load("rental_application", S$rental_application %>% transmute(
    listing_id = id_of("listing", listing_key), applicant_client_id = id_of("client", applicant_key),
    application_date, annual_income, credit_score, background_check_passed, status, decision_date),
    "application_id")
  S$lease$db_id <- load("lease", S$lease %>% transmute(
    application_id = id_of("rental_application", app_key), signed_date, start_date, end_date,
    monthly_rent, security_deposit, status), "lease_id")
  load("lease_stage", S$lease_stage %>% transmute(
    lease_id = id_of("lease", lease_key), stage_id = lease_stage_id(stage_order), started_date, completed_date))

  # ---- 9. money, paperwork, feedback ----
  load("agent_commission", S$agent_commission %>% transmute(
    agent_id = id_of("agent", agent_key), sale_id = id_of("sale_transaction", sale_key),
    lease_id = id_of("lease", lease_key), agent_role, gross_commission, paid_date))
  load("document", S$document %>% transmute(
    document_type, file_name, file_url, uploaded_at, uploaded_by_employee_id = id_of("employee", uploader_key),
    property_id = id_of("property", prop_key), sale_id = id_of("sale_transaction", sale_key),
    lease_id = id_of("lease", lease_key)))
  load("client_feedback", S$client_feedback %>% transmute(
    client_id = id_of("client", client_key), appointment_id = id_of("appointment", appt_key),
    sale_id = id_of("sale_transaction", sale_key), lease_id = id_of("lease", lease_key),
    rating, comments, submitted_at))

  dbExecute(con, "COMMIT")
  TRUE
}, error = function(e) {
  dbExecute(con, "ROLLBACK")
  say("LOAD FAILED, nothing was saved (rolled back). Error: ", conditionMessage(e))
  FALSE
})

if (ok) {
  say(sprintf("Load committed in %.1f seconds.", as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  counts <- bind_rows(lapply(c(rev(all_tables), "deal_stage"), function(t)
    tibble(table_name = t, n_rows = as.integer(dbGetQuery(con, paste("SELECT count(*) FROM", t))[[1]]))))
  write_csv(counts, file.path(OUT_DIR, "row_counts.csv"))
  say("Tables with rows: ", sum(counts$n_rows > 0), " of ", nrow(counts),
      "; total rows: ", format(sum(counts$n_rows), big.mark = ","))
  # quick look at the three Checkpoint 3 report views
  for (v in c("v_office_profit_loss", "v_agent_performance", "v_monthly_office_sales")) {
    out <- dbGetQuery(con, paste("SELECT * FROM", v))
    write_csv(out, file.path(OUT_DIR, paste0("preview_", v, ".csv")))
    say("  view ", v, ": ", nrow(out), " rows")
  }
}
writeLines(log_lines, file.path(OUT_DIR, "load_log.txt"))
dbDisconnect(con)
