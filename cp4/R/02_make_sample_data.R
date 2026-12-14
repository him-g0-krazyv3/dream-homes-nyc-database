# =====================================================================
# 02_make_sample_data.R
# Build every table's rows in R, using the cleaned real data where we
# have it and made-up (but realistic) values where no public data exists.
#
# Real data used:
#   - NYC sales          -> zip_code, neighborhood, building, property,
#                           listing, offer, sale_transaction (price + date)
#   - NYC rental bldgs   -> building, property (the units are made up)
#   - StreetEasy rents   -> listing.list_price and lease.monthly_rent for rentals
#   - DOE schools        -> school_district, school
# Made up: offices, employees, agents, staff, clients, preferences, NJ and
# CT homes, appointments, applications, commissions, documents, feedback,
# marketing, prep work, expenses, bedrooms/bathrooms, school ratings.
#
# Each table gets a temporary key column (office_key, client_key, ...).
# Foreign keys point at these keys. The load script swaps them for the
# real SERIAL ids that PostgreSQL gives back.
#
# Output: data/staged/staged_tables.rds (a list of data frames)
# =====================================================================

set.seed(SEED)
S <- list()      # all staged tables

sales     <- read_csv(file.path(CLEAN_DIR, "sales_clean.csv"), col_types = cols(.default = "c")) %>%
  mutate(across(c(sale_price, gross_sqft, land_sqft, year_built, residential_units), as.numeric),
         sale_date = as.Date(sale_date))
rbldg_all <- read_csv(file.path(CLEAN_DIR, "rental_buildings.csv"), col_types = cols(.default = "c")) %>%
  mutate(across(c(residential_units, year_built), as.numeric))
rents     <- read_csv(file.path(CLEAN_DIR, "rents_clean.csv"), col_types = cols(.default = "c")) %>%
  mutate(bedrooms = as.numeric(bedrooms), median_rent = as.numeric(median_rent))
schools   <- read_csv(file.path(CLEAN_DIR, "schools_clean.csv"), col_types = cols(.default = "c")) %>%
  mutate(across(c(lowest_grade, highest_grade), as.numeric))

# ---------- small helpers for random values ----------
rand_date <- function(from, to) {
  from <- as.Date(from); to <- as.Date(to)
  to <- pmax(to, from)
  from + floor(runif(length(from)) * (as.numeric(to - from) + 1))
}
rpick <- function(x, n = 1, ...) x[sample.int(length(x), n, replace = TRUE, ...)]
round_to <- function(x, to) round(x / to) * to
first_names <- c("James", "Maria", "Wei", "Aisha", "Daniel", "Sofia", "Kevin", "Priya", "Michael",
                 "Fatima", "David", "Elena", "Jose", "Grace", "Omar", "Hannah", "Luis", "Mei",
                 "Anthony", "Nadia", "Brian", "Chloe", "Samuel", "Yuki", "Marcus", "Olivia",
                 "Andre", "Leah", "Ravi", "Emily", "Carlos", "Zoe", "Jamal", "Rachel", "Ivan",
                 "Camila", "Ethan", "Ana", "Tyrone", "Julia", "Hyun", "Sara", "Diego", "Nina")
last_names  <- c("Smith", "Garcia", "Chen", "Johnson", "Rodriguez", "Kim", "Williams", "Patel",
                 "Brown", "Nguyen", "Jones", "Martinez", "Cohen", "Lee", "Davis", "Hernandez",
                 "Wilson", "Lopez", "Rossi", "Khan", "Anderson", "Gonzalez", "Murphy", "Park",
                 "Thomas", "Rivera", "Moore", "Singh", "Jackson", "Perez", "O'Brien", "Wang",
                 "Taylor", "Sanchez", "Shapiro", "Ali", "Clark", "Torres", "Lewis", "Ramirez")
# Phones and emails are written in mixed formats on purpose (like a CRM
# export) and cleaned with the same functions we use on the real data.
messy_phone <- function(n, area) {
  num <- sprintf("%03d%04d", sample(201:989, n, TRUE), sample(0:9999, n, TRUE))
  fmt <- sample(1:4, n, TRUE)
  ifelse(fmt == 1, paste0("(", area, ") ", substr(num, 1, 3), "-", substr(num, 4, 7)),
  ifelse(fmt == 2, paste0(area, ".", substr(num, 1, 3), ".", substr(num, 4, 7)),
  ifelse(fmt == 3, paste0("+1 ", area, " ", substr(num, 1, 3), " ", substr(num, 4, 7)),
                   paste0(area, num))))
}
messy_email <- function(first, last, n_id, domain) {
  e <- paste0(tolower(first), ".", tolower(gsub("[^A-Za-z]", "", last)), n_id, "@", domain)
  up <- runif(length(e)) < 0.2
  e[up] <- toupper(e[up])
  sp <- runif(length(e)) < 0.1
  e[sp] <- paste0(" ", e[sp], " ")
  e
}

# =====================================================================
# A. OFFICES & STAFF  (all made up; 3 NYC offices, 1 NJ, 1 CT)
# =====================================================================
S$office <- tibble::tribble(
  ~office_key, ~office_name,               ~street_address,        ~zip_code, ~phone,       ~opened_date,  ~state, ~n_agents, ~n_staff,
  1,           "Dream Homes Midtown",      "250 West 57th Street", "10019",   "2125550100", "2009-03-02",  "NY",   10,        3,
  2,           "Dream Homes Brooklyn",     "180 7th Avenue",       "11215",   "7185550100", "2012-06-15",  "NY",   9,         2,
  3,           "Dream Homes Queens",       "31-10 Broadway",       "11106",   "7185550200", "2015-09-01",  "NY",   8,         2,
  4,           "Dream Homes Jersey City",  "101 Hudson Street",    "07302",   "2015550100", "2018-04-10",  "NJ",   6,         2,
  5,           "Dream Homes Stamford",     "300 Atlantic Street",  "06901",   "2035550100", "2020-01-06",  "CT",   5,         2) %>%
  mutate(opened_date = as.Date(opened_date))
office_area <- c("1" = "212", "2" = "718", "3" = "718", "4" = "201", "5" = "203")
# which office handles which borough / state
office_for <- c(Manhattan = 1, Bronx = 1, Brooklyn = 2, "Staten Island" = 2, Queens = 3, NJ = 4, CT = 5)

emp <- bind_rows(lapply(seq_len(nrow(S$office)), function(i) {
  o <- S$office[i, ]
  n <- o$n_agents + o$n_staff
  tibble(office_key = o$office_key,
         job_category = c(rep("agent", o$n_agents), rep("staff", o$n_staff)),
         first_name = rpick(first_names, n), last_name = rpick(last_names, n),
         phone_raw = messy_phone(n, office_area[[as.character(o$office_key)]]),
         employment_type = ifelse(runif(n) < 0.8, "full-time", "part-time"),
         hire_date = rand_date(rep(max(o$opened_date, as.Date("2012-01-01")), n), as.Date("2025-06-30")))
}))
emp$emp_key <- seq_len(nrow(emp))
emp$email_raw <- messy_email(emp$first_name, emp$last_name, emp$emp_key, "dreamhomesnyc.com")
emp$email <- clean_email(emp$email_raw)
emp$phone <- clean_phone(emp$phone_raw)
# a few people have left the company (the first agent of each office stays: they manage it)
first_agent <- !duplicated(emp$office_key)
gone <- !first_agent & runif(nrow(emp)) < 0.08
emp$termination_date <- as.Date(NA)
emp$termination_date[gone] <- rand_date(emp$hire_date[gone] + 90, as.Date("2026-06-30"))
S$employee <- emp

S$agent <- emp %>% filter(job_category == "agent") %>%
  left_join(select(S$office, office_key, state), by = "office_key") %>%
  transmute(emp_key,
            license_number = paste0(ifelse(state == "NY", "10401", ifelse(state == "NJ", "NJ", "RES.")),
                                    sprintf("%07d", sample(1e5:9999999, n()))),
            license_state = state,
            license_expiration = rand_date(rep(LOAD_DATE + 60, n()), LOAD_DATE + 730),
            commission_split_pct = rpick(c(50, 55, 60, 65, 70, 75, 80), n()))
staff_titles <- c("Office Manager", "Transaction Coordinator", "Marketing Coordinator",
                  "Administrative Assistant", "Bookkeeper")
S$staff <- emp %>% filter(job_category == "staff") %>%
  group_by(office_key) %>% mutate(job_title = staff_titles[row_number()]) %>% ungroup() %>%
  transmute(emp_key, job_title,
            annual_salary = round_to(case_when(job_title == "Office Manager" ~ runif(n(), 80000, 105000),
                                               job_title == "Bookkeeper" ~ runif(n(), 60000, 75000),
                                               TRUE ~ runif(n(), 48000, 70000)), 500))
# each office is managed by its first agent (set after employees are loaded)
S$office$manager_emp_key <- emp$emp_key[first_agent]

# active agents of an office on a date (used to assign agents to listings)
agents_info <- emp %>% filter(job_category == "agent")
pick_agent <- function(office_key, on_date, not = NA) {
  vapply(seq_along(office_key), function(i) {
    ok <- agents_info$office_key == office_key[i] & agents_info$hire_date <= on_date[i] &
          (is.na(agents_info$termination_date) | agents_info$termination_date > LOAD_DATE) &
          agents_info$emp_key != ifelse(is.na(not[min(i, length(not))]), -1, not[min(i, length(not))])
    if (!any(ok)) ok <- agents_info$office_key == office_key[i] & is.na(agents_info$termination_date)
    as.numeric(rpick(agents_info$emp_key[ok]))
  }, numeric(1))
}

# office expenses: 12 months, Dec 2025 - Nov 2026
months <- seq(as.Date("2025-12-01"), as.Date("2026-11-01"), by = "month")
office_rent <- c(32000, 14500, 11000, 12500, 9000)
util_vendor <- c("Con Edison", "Con Edison", "Con Edison", "PSE&G", "Eversource")
S$office_expense <- bind_rows(lapply(S$office$office_key, function(o) {
  bind_rows(
    tibble(expense_category = "rent", amount = office_rent[o], expense_date = months,
           vendor = "Landlord", description = "Monthly office rent"),
    tibble(expense_category = "utilities", amount = round(runif(12, 700, 2200), 2),
           expense_date = months + 9, vendor = util_vendor[o], description = "Electric and gas"),
    tibble(expense_category = "technology", amount = round(runif(12, 600, 1500), 2),
           expense_date = months + 4, vendor = "MLS and CRM subscriptions", description = NA),
    tibble(expense_category = "supplies", amount = round(runif(12, 120, 600), 2),
           expense_date = months + 14, vendor = "Office supply store", description = NA),
    tibble(expense_category = "insurance", amount = 2600, expense_date = months[c(1, 4, 7, 10)],
           vendor = "E&O insurance", description = "Quarterly premium"),
    tibble(expense_category = "maintenance", amount = round(runif(4, 200, 1800), 2),
           expense_date = sort(sample(months, 4)) + 20, vendor = "Building services", description = NA)) %>%
    mutate(office_key = o)
}))

# =====================================================================
# B. LOCATION DATA
# =====================================================================
state_of <- function(city) ifelse(city %in% c("Jersey City", "Hoboken"), "NJ",
                           ifelse(city %in% c("Stamford", "Greenwich"), "CT", "NY"))
njct_hoods <- tibble::tribble(
  ~neighborhood,            ~city,         ~zip_code,
  "Downtown Jersey City",   "Jersey City", "07302",
  "Journal Square",         "Jersey City", "07306",
  "Hoboken",                "Hoboken",     "07030",
  "Downtown Stamford",      "Stamford",    "06901",
  "Shippan",                "Stamford",    "06902",
  "Old Greenwich",          "Greenwich",   "06870")

# Pick the NYC homes Dream Homes sold (weighted toward boroughs with offices)
boro_weight <- c(Manhattan = 0.35, Brooklyn = 0.30, Queens = 0.22, Bronx = 0.08, "Staten Island" = 0.05)
sales$w <- boro_weight[sales$borough] / as.numeric(table(sales$borough)[sales$borough])
sold_idx  <- sample(nrow(sales), min(N_REAL_SALES, nrow(sales)), prob = sales$w)
real_sold <- sales[sold_idx, ]
rest      <- sales[-sold_idx, ]
real_extra <- rest[sample(nrow(rest), min(N_EXTRA_LISTINGS, nrow(rest)), prob = rest$w), ]
rbldg <- rbldg_all %>% slice_sample(n = min(N_RENTAL_BLDGS, nrow(rbldg_all)))

hood_tbl <- bind_rows(
  bind_rows(real_sold, real_extra) %>% distinct(neighborhood, city, borough),
  rbldg %>% distinct(neighborhood, city, borough),
  njct_hoods %>% transmute(neighborhood, city, borough = state_of(city))) %>%
  distinct(neighborhood, city, .keep_all = TRUE) %>%
  mutate(hood_key = row_number(), state = state_of(city))
score_rng <- list(Manhattan = c(92, 100), Brooklyn = c(82, 98), Queens = c(75, 95), Bronx = c(78, 95),
                  "Staten Island" = c(40, 75), NJ = c(70, 98), CT = c(35, 85))
commute_rng <- list(Manhattan = c(10, 25), Brooklyn = c(25, 45), Queens = c(25, 50), Bronx = c(30, 55),
                    "Staten Island" = c(55, 85), NJ = c(20, 45), CT = c(55, 75))
S$neighborhood <- hood_tbl %>% rowwise() %>%
  mutate(walk_score = round(runif(1, score_rng[[borough]][1], score_rng[[borough]][2])),
         transit_score = round(runif(1, score_rng[[borough]][1] - 5, score_rng[[borough]][2])),
         avg_commute_minutes = round(runif(1, commute_rng[[borough]][1], commute_rng[[borough]][2]))) %>%
  ungroup() %>% mutate(transit_score = pmin(pmax(transit_score, 0), 100))

S$point_of_interest <- S$neighborhood %>%
  select(hood_key, neighborhood) %>%
  crossing(tibble(poi_type = c("park", "grocery", "subway station", "gym", "pharmacy"),
                  suffix = c("Park", "Market", "Station", "Fitness", "Pharmacy"))) %>%
  group_by(hood_key) %>% slice_sample(n = 3) %>% ungroup() %>%
  mutate(poi_type = ifelse(poi_type == "subway station" & hood_key %in%
                             S$neighborhood$hood_key[S$neighborhood$state != "NY"],
                           "train station", poi_type),
         poi_name = paste(neighborhood, suffix), street_address = NA_character_)

# Schools: real NYC high schools + a few made-up NJ/CT districts and schools
S$school_district <- bind_rows(
  schools %>% distinct(district_name) %>% mutate(state = "NY"),
  tibble(district_name = c("Jersey City Public Schools", "Hoboken Public Schools",
                           "Stamford Public Schools", "Greenwich Public Schools"),
         state = c("NJ", "NJ", "CT", "CT"))) %>%
  mutate(district_key = row_number(), district_rating = sample(4:9, n(), TRUE))
njct_schools <- tibble::tribble(
  ~district_name,               ~school_name,                         ~lowest_grade, ~highest_grade, ~city,
  "Jersey City Public Schools", "Paulus Hook Elementary (sample)",     -1,  5, "Jersey City",
  "Jersey City Public Schools", "Hudson Middle School (sample)",        6,  8, "Jersey City",
  "Jersey City Public Schools", "Jersey City High School (sample)",     9, 12, "Jersey City",
  "Hoboken Public Schools",     "Hoboken Elementary (sample)",          0,  5, "Hoboken",
  "Hoboken Public Schools",     "Hoboken High School (sample)",         6, 12, "Hoboken",
  "Stamford Public Schools",    "Shippan Point Elementary (sample)",    0,  5, "Stamford",
  "Stamford Public Schools",    "Stamford Harbor High School (sample)", 9, 12, "Stamford",
  "Greenwich Public Schools",   "Old Greenwich Elementary (sample)",    0,  5, "Greenwich",
  "Greenwich Public Schools",   "Greenwich Sound High School (sample)", 9, 12, "Greenwich")
S$school <- bind_rows(
  schools %>% transmute(district_name, school_name, school_type, lowest_grade, highest_grade,
                        borough, city = NA_character_),
  njct_schools %>% mutate(school_type = "public", borough = state_of(city))) %>%
  mutate(school_key = row_number(),
         district_key = S$school_district$district_key[match(district_name, S$school_district$district_name)],
         rating = sample(3:10, n(), TRUE))

S$risk_zone <- tibble::tribble(
  ~zone_type,    ~zone_code,  ~risk_level,  ~source,
  "flood",       "VE",        "very high",  "FEMA NFHL",
  "flood",       "AE",        "high",       "FEMA NFHL",
  "flood",       "SHADED X",  "moderate",   "FEMA NFHL",
  "storm surge", "ZONE 1",    "high",       "NYC Hurricane Evacuation Zones",
  "storm surge", "ZONE 3",    "moderate",   "NYC Hurricane Evacuation Zones") %>%
  mutate(zone_key = row_number())
coastal <- c("Battery Park City", "Financial District", "Red Hook", "Coney Island", "Rockaway Park",
             "Long Island City", "Throgs Neck", "Great Kills", "Tottenville", "Hoboken",
             "Downtown Jersey City", "Shippan", "Old Greenwich")

S$hoa <- tibble(hoa_key = 1:3,
                hoa_name = c("Paulus Hook Townhomes HOA", "Hoboken Rowhouse Association",
                             "Shippan Point Association"),
                phone = c("2015550311", "2015550322", "2035550333"),
                email = c("board@paulushookhoa.example", "info@hobokenrow.example",
                          "office@shippanpoint.example"))
S$amenity <- tibble(amenity_key = 1:10,
                    amenity_name = c("Doorman", "Elevator", "Gym", "Laundry room", "Roof deck",
                                     "Bike room", "Parking garage", "Pool", "Storage", "Package room"))

# =====================================================================
# C. HOMES: buildings and properties
# =====================================================================
beds_for <- function(type, sqft) {
  n <- length(type)
  b <- case_when(
    type %in% c("single-family", "townhouse") & !is.na(sqft) ~ pmin(pmax(round(sqft / 550), 2), 6),
    type %in% c("single-family", "townhouse") ~ as.numeric(sample(2:5, n, TRUE)),
    type == "multi-family" & !is.na(sqft) ~ pmin(pmax(round(sqft / 450), 3), 9),
    type == "multi-family" ~ as.numeric(sample(4:8, n, TRUE)),
    TRUE ~ as.numeric(sample(0:3, n, TRUE, prob = c(0.12, 0.40, 0.33, 0.15))))
  b
}
baths_for <- function(beds) pmax(1, round_to(beds * 0.5 + sample(c(0, 0.5, 1), length(beds), TRUE), 0.5))

# --- buildings: real condo/co-op addresses + real rental buildings + made-up NJ/CT ---
unit_bldgs <- bind_rows(real_sold, real_extra) %>%
  filter(property_type %in% c("condo", "co-op")) %>%
  group_by(street_address, zip_code) %>%
  summarise(building_type = first(property_type), year_built = first(year_built),
            category_code = first(category_code), neighborhood = first(neighborhood),
            city = first(city), .groups = "drop")
njct_bldgs <- tibble::tribble(
  ~building_name,          ~street_address,         ~zip_code, ~building_type, ~year_built, ~neighborhood,          ~city,
  "Harborside Lofts",      "88 Morgan Street",      "07302",   "condo",        2008,        "Downtown Jersey City", "Jersey City",
  "Journal Square Tower",  "30 Sip Avenue",         "07306",   "condo",        2019,        "Journal Square",       "Jersey City",
  "Hudson Point",          "1100 Hudson Street",    "07030",   "condo",        2006,        "Hoboken",              "Hoboken",
  "Atlantic Commons",      "150 Atlantic Street",   "06901",   "condo",        2012,        "Downtown Stamford",    "Stamford",
  "Grove Street Rentals",  "210 Grove Street",      "07302",   "rental",       2015,        "Downtown Jersey City", "Jersey City",
  "Summer Street Apts",    "400 Summer Street",     "06901",   "rental",       2002,        "Downtown Stamford",    "Stamford")
S$building <- bind_rows(
  unit_bldgs %>% mutate(building_name = NA_character_,
                        elevator = category_code %in% c("10", "13", "17")),
  rbldg %>% transmute(street_address, zip_code, building_type = "rental", year_built,
                      neighborhood, city, building_name = NA_character_,
                      elevator = category_code == "08", units = residential_units),
  njct_bldgs %>% mutate(elevator = TRUE)) %>%
  distinct(street_address, zip_code, .keep_all = TRUE) %>%
  mutate(building_key = row_number(),
         num_floors = ifelse(elevator, sample(7:35, n(), TRUE), sample(3:6, n(), TRUE)),
         num_units  = ifelse(!is.na(units) & units > 0, units,
                             ifelse(elevator, sample(40:300, n(), TRUE), sample(6:30, n(), TRUE))))
S$building_amenity <- bind_rows(lapply(seq_len(nrow(S$building)), function(i) {
  b <- S$building[i, ]
  a <- c(if (b$elevator) 2, if (b$elevator && runif(1) < 0.6) 1, if (runif(1) < 0.7) 4,
         if (runif(1) < 0.3) 3, if (runif(1) < 0.3) 5, if (runif(1) < 0.4) 6,
         if (runif(1) < 0.15) 7, if (runif(1) < 0.05) 8, if (runif(1) < 0.3) 9, if (runif(1) < 0.5) 10)
  if (length(a) == 0) return(NULL)
  tibble(building_key = b$building_key, amenity_key = unique(a))
}))

# --- properties ---
bkey <- function(addr, zip) S$building$building_key[match(paste(addr, zip), paste(S$building$street_address, S$building$zip_code))]

prop_real <- bind_rows(real_sold %>% mutate(source = "real sale"),
                       real_extra %>% mutate(source = "real home, current listing")) %>%
  transmute(source, street_address, unit_number, zip_code, neighborhood, city, borough,
            property_type, square_feet = gross_sqft, lot_size_sqft = land_sqft, year_built,
            sale_price, sale_date,
            building_key = ifelse(property_type %in% c("condo", "co-op"), bkey(street_address, zip_code), NA))

unit_labels <- c("1A", "1B", "2A", "2B", "2C", "3A", "3B", "3D", "4A", "4C", "5F", "6E", "PH")
prop_rent_nyc <- bind_rows(lapply(seq_len(nrow(rbldg)), function(i) {
  b <- rbldg[i, ]
  n <- sample(2:3, 1)
  tibble(source = "real building, sample unit", street_address = b$street_address,
         unit_number = sample(unit_labels, n), zip_code = b$zip_code,
         neighborhood = b$neighborhood, city = b$city, borough = b$borough,
         property_type = "apartment", year_built = b$year_built,
         building_key = bkey(b$street_address, b$zip_code))
}))

njct_street <- list("Jersey City" = c("Washington Street", "York Street", "Grand Street", "Pavonia Avenue"),
                    "Hoboken" = c("Bloomfield Street", "Garden Street", "Park Avenue"),
                    "Stamford" = c("Shippan Avenue", "Ocean Drive West", "Rockledge Drive"),
                    "Greenwich" = c("Sound Beach Avenue", "Lockwood Road", "Shore Road"))
njct_houses <- tibble::tribble(
  ~neighborhood,          ~city,         ~zip_code, ~property_type,   ~n, ~hoa_key,
  "Downtown Jersey City", "Jersey City", "07302",   "townhouse",       4,  1,
  "Hoboken",              "Hoboken",     "07030",   "townhouse",       3,  2,
  "Shippan",              "Stamford",    "06902",   "single-family",   5,  3,
  "Old Greenwich",        "Greenwich",   "06870",   "single-family",   4,  NA,
  "Journal Square",       "Jersey City", "07306",   "multi-family",    2,  NA) %>%
  uncount(n) %>%
  mutate(street_address = paste(sample(10:480, n()), vapply(city, function(c) rpick(njct_street[[c]]), "")),
         unit_number = NA_character_, building_key = NA,
         square_feet = round(ifelse(property_type == "single-family", runif(n(), 1900, 4200),
                                    runif(n(), 1500, 3000))),
         lot_size_sqft = round(ifelse(property_type == "single-family", runif(n(), 6000, 22000),
                                      runif(n(), 1200, 2500))),
         year_built = sample(1890:2015, n(), TRUE))
njct_units <- njct_bldgs %>% rowwise() %>%
  reframe(neighborhood, city, zip_code, street_address, year_built,
          property_type = ifelse(building_type == "rental", "apartment", "condo"),
          unit_number = sample(unit_labels, ifelse(building_type == "rental", 4, 5))) %>%
  mutate(building_key = bkey(street_address, zip_code), hoa_key = NA)
prop_njct <- bind_rows(njct_houses, njct_units) %>%
  mutate(source = "made-up NJ/CT home", borough = state_of(city))

props <- bind_rows(prop_real, prop_rent_nyc, prop_njct) %>%
  mutate(prop_key = row_number(),
         hood_key = S$neighborhood$hood_key[match(paste(neighborhood, city),
                                                  paste(S$neighborhood$neighborhood, S$neighborhood$city))])
props$bedrooms <- beds_for(props$property_type, props$square_feet)
props$bathrooms <- baths_for(props$bedrooms)
need_sqft <- is.na(props$square_feet)          # condo/co-op rows have 0 sqft in the city file
props$square_feet[need_sqft] <- round_to(450 + props$bedrooms[need_sqft] * 330 + rnorm(sum(need_sqft), 0, 60), 10)
props$hoa_monthly_fee <- round(case_when(
  props$property_type == "condo" ~ props$square_feet * runif(nrow(props), 0.8, 1.5),
  props$property_type == "co-op" ~ props$square_feet * runif(nrow(props), 1.2, 2.2),
  !is.na(props$hoa_key) ~ runif(nrow(props), 150, 450),
  TRUE ~ NA_real_))
props$floor_plan_url <- ifelse(runif(nrow(props)) < 0.4,
                               paste0("https://files.dreamhomesnyc.example/floorplans/P", props$prop_key, ".pdf"),
                               NA)
S$property <- props

zip_city <- bind_rows(
  props %>% distinct(zip_code, city),
  S$building %>% distinct(zip_code, city),
  tibble(zip_code = S$office$zip_code,
         city = c("New York", "Brooklyn", "Queens", "Jersey City", "Stamford"))) %>%
  distinct(zip_code, .keep_all = TRUE)
S$zip_code <- zip_city %>% mutate(state = state_of(city))

# property_school: NYC homes get 1-2 nearby high schools in the same borough
# (NYC high schools are by choice, so is_zoned = FALSE); NJ/CT homes get
# the zoned schools of their town's district.
S$property_school <- bind_rows(lapply(seq_len(nrow(props)), function(i) {
  p <- props[i, ]
  if (p$borough %in% c("NJ", "CT")) {
    sch <- S$school %>% filter(city == p$city)
    if (nrow(sch) == 0) return(NULL)
    tibble(prop_key = p$prop_key, school_key = sch$school_key, is_zoned = TRUE,
           distance_miles = round(runif(nrow(sch), 0.2, 2.5), 2))
  } else {
    sch <- S$school %>% filter(borough == p$borough)
    if (nrow(sch) == 0) return(NULL)
    k <- sample(sch$school_key, min(nrow(sch), sample(1:2, 1)))
    tibble(prop_key = p$prop_key, school_key = k, is_zoned = FALSE,
           distance_miles = round(runif(length(k), 0.3, 3.0), 2))
  }
}))

S$property_risk_zone <- bind_rows(
  props %>% filter(neighborhood %in% coastal) %>%
    transmute(prop_key, zone_key = ifelse(runif(n()) < 0.3, 1, 2)),
  props %>% filter(neighborhood %in% coastal, borough %in% names(boro_weight)) %>%
    transmute(prop_key, zone_key = 4),
  props %>% filter(!neighborhood %in% coastal) %>% slice_sample(prop = 0.05) %>%
    transmute(prop_key, zone_key = 3))

# =====================================================================
# D. LISTINGS, DEALS AND EVERYTHING THAT HANGS OFF THEM
# =====================================================================
client_list <- list()     # client rows are added as roles are needed
new_clients <- function(n, role) {
  start <- sum(vapply(client_list, nrow, 0L))
  k <- start + seq_len(n)
  df <- tibble(client_key = k, role = role)
  client_list[[length(client_list) + 1]] <<- df
  k
}
rent_lookup <- function(hood, boro, beds) {
  b <- pmin(beds, 3)
  r <- rents$median_rent[match(paste(hood, b), paste(rents$area_name, rents$bedrooms))]
  fallback <- rents$median_rent[match(paste(boro, b), paste(rents$area_name, rents$bedrooms))]
  njct <- c(2400, 3000, 3900, 4800)[b + 1]
  ifelse(!is.na(r), r, ifelse(!is.na(fallback), fallback, njct))
}

# ---- sale deals: real NYC sales + made-up NJ/CT sales ----
deal_real <- props %>% filter(source == "real sale") %>%
  transmute(prop_key, borough, sale_price, close_date = sale_date, final = "closed")
njct_sale_props <- props %>% filter(source == "made-up NJ/CT home", property_type != "apartment")
njct_base <- c(condo = 650000, townhouse = 1150000, "single-family" = 1800000, "multi-family" = 950000)
deal_njct <- njct_sale_props %>% slice_sample(prop = 0.6) %>%
  mutate(final = sample(c(rep("closed", 6), "in escrow", "in escrow"), n(), TRUE),
         sale_price = round_to(njct_base[property_type] * ifelse(city == "Greenwich", 1.8, 1) *
                                 exp(rnorm(n(), 0, 0.2)), 1000),
         close_date = ifelse(final == "closed",
                             as.character(rand_date(rep(as.Date("2025-12-15"), n()), LOAD_DATE - 5)),
                             as.character(rand_date(rep(LOAD_DATE + 15, n()), LOAD_DATE + 50))),
         close_date = as.Date(close_date)) %>%
  transmute(prop_key, borough, sale_price, close_date, final)
deals <- bind_rows(deal_real, deal_njct) %>%
  mutate(office_key = office_for[borough],
         contract_date = close_date - sample(30:75, n(), TRUE),
         offer_date = contract_date - sample(1:7, n(), TRUE),
         listed_date = offer_date - sample(14:120, n(), TRUE),
         final_list = round_to(sale_price * runif(n(), 0.96, 1.06), 1000))
deals$contract_date <- pmin(deals$contract_date, LOAD_DATE - 3)
deals$offer_date    <- pmin(deals$offer_date, deals$contract_date - 1)
deals$listed_date   <- pmin(deals$listed_date, deals$offer_date - 14)

# ---- other sale listings: real NYC homes not sold + unsold NJ/CT homes ----
other_sale <- bind_rows(
  props %>% filter(source == "real home, current listing") %>%
    mutate(final_list = round_to(sale_price * runif(n(), 1.0, 1.15), 1000)),
  njct_sale_props %>% filter(!prop_key %in% deals$prop_key) %>%
    mutate(final_list = round_to(njct_base[property_type] * ifelse(city == "Greenwich", 1.8, 1) *
                                   exp(rnorm(n(), 0, 0.2)), 1000))) %>%
  mutate(office_key = office_for[borough],
         status = sample(c("active", "active", "active", "coming soon", "withdrawn", "expired"), n(), TRUE),
         listed_date = case_when(status == "coming soon" ~ LOAD_DATE - sample(0:5, n(), TRUE),
                                 status == "active" ~ LOAD_DATE - sample(10:150, n(), TRUE),
                                 TRUE ~ LOAD_DATE - sample(200:330, n(), TRUE)))

# ---- rental listings: units in real NYC rental buildings + NJ/CT units ----
rent_l <- props %>% filter(property_type == "apartment") %>%
  mutate(office_key = office_for[borough],
         final_list = round_to(rent_lookup(neighborhood, borough, bedrooms) * exp(rnorm(n(), 0, 0.08)), 25),
         will_rent = runif(n()) < 0.7,
         listed_date = ifelse(will_rent, as.character(rand_date(rep(LOAD_DATE - 340, n()), LOAD_DATE - 45)),
                              as.character(LOAD_DATE - sample(3:40, n(), TRUE))),
         listed_date = as.Date(listed_date))

# owners: sellers for sale listings; one landlord per rental building
deals$owner_key <- new_clients(nrow(deals), "seller")
other_sale$owner_key <- new_clients(nrow(other_sale), "seller")
landlords <- rent_l %>% distinct(building_key) %>% mutate(owner_key = new_clients(n(), "landlord"))
rent_l <- rent_l %>% left_join(landlords, by = "building_key")

listing <- bind_rows(
  deals %>% transmute(prop_key, office_key, owner_key, listing_type = "sale", final_list, listed_date,
                      load_status = "active", kind = "sale deal"),
  other_sale %>% transmute(prop_key, office_key, owner_key, listing_type = "sale", final_list, listed_date,
                           load_status = status, kind = "other sale"),
  rent_l %>% transmute(prop_key, office_key, owner_key, listing_type = "rent", final_list, listed_date,
                       load_status = "active", kind = ifelse(will_rent, "rental deal", "open rental"))) %>%
  mutate(listing_key = row_number())
listing$agent_key <- pick_agent(listing$office_key, listing$listed_date)
listing$expiration_date <- listing$listed_date + ifelse(listing$listing_type == "sale", 180, 90)
# price cuts: about a quarter of sale listings started higher and were cut
cut <- listing$listing_type == "sale" & runif(nrow(listing)) < 0.25 & listing$load_status != "coming soon"
listing$list_price <- listing$final_list
listing$list_price[cut] <- round_to(listing$final_list[cut] * runif(sum(cut), 1.03, 1.08), 1000)
listing$price_cut_to <- ifelse(cut, listing$final_list, NA)
listing$price_cut_date <- as.Date(ifelse(cut, as.character(listing$listed_date + sample(10:13, nrow(listing), TRUE)), NA))
pinfo <- props[match(listing$prop_key, props$prop_key), ]
listing$description <- paste0(ifelse(pinfo$bedrooms == 0, "Studio", paste(pinfo$bedrooms, "bed")), ", ",
                              pinfo$bathrooms, " bath ", pinfo$property_type, " in ", pinfo$neighborhood, ".")
listing$deal_index <- ifelse(listing$kind == "sale deal", match(listing$prop_key, deals$prop_key), NA)
S$listing <- listing

# rental details
rl <- listing %>% filter(listing_type == "rent") %>% left_join(select(rent_l, prop_key, borough), by = "prop_key")
S$rental_listing <- rl %>% transmute(
  listing_key,
  security_deposit = final_list,                      # NY caps deposits at one month
  broker_fee = ifelse(borough %in% c("NJ", "CT"), final_list, 0),  # NYC FARE Act: tenant pays no fee
  available_date = listed_date + sample(0:30, n(), TRUE),
  furnished = runif(n()) < 0.1,
  pet_policy = rpick(c("no pets", "cats only", "cats and dogs", "case by case"), n()),
  smoking_allowed = FALSE,
  parking_option = ifelse(borough == "Manhattan", "none", rpick(c("none", "street", "garage extra"), n())),
  utilities_included = runif(n()) < 0.15)
S$listing_lease_term <- bind_rows(
  tibble(listing_key = rl$listing_key, term_months = 12),
  tibble(listing_key = rl$listing_key[runif(nrow(rl)) < 0.4], term_months = 24))

# marketing and prep work
S$marketing_campaign <- listing %>% filter(runif(n()) < 0.7) %>% rowwise() %>%
  reframe(listing_key, start_date = listed_date,
          channel = if (listing_type == "sale") sample(c("Zillow", "StreetEasy", "Realtor.com", "Instagram",
                                                         "Google Ads", "print"), sample(1:2, 1))
                    else sample(c("StreetEasy", "Zillow", "Instagram", "Facebook"), sample(1:2, 1))) %>%
  mutate(end_date = start_date + sample(14:45, n(), TRUE),
         ad_spend = round(runif(n(), 0, 1800), 2),
         impressions = sample(2000:60000, n(), TRUE),
         leads_generated = sample(0:40, n(), TRUE))
prep_types <- tibble::tribble(~work_type, ~lo, ~hi, ~payer,
                              "photography", 250, 600, "agency", "staging", 2000, 12000, "owner",
                              "cleaning", 200, 800, "owner", "painting", 1500, 6000, "owner",
                              "repair", 500, 8000, "owner", "inspection", 400, 900, "owner")
S$prep_work <- listing %>% filter(listing_type == "sale", runif(n()) < 0.45) %>% rowwise() %>%
  reframe(listing_key, listed_date, work_type = sample(prep_types$work_type, sample(1:3, 1))) %>%
  left_join(prep_types, by = "work_type") %>%
  mutate(cost = round(runif(n(), lo, hi), 2),
         paid_by = ifelse(payer == "agency" | runif(n()) < 0.25, "agency", "owner"),
         vendor_name = paste(str_to_title(work_type), "vendor"),
         start_date = listed_date - sample(5:30, n(), TRUE),
         completed_date = pmin(start_date + sample(1:10, n(), TRUE), listed_date)) %>%
  select(listing_key, work_type, vendor_name, cost, paid_by, start_date, completed_date)

# ---- offers and sales ----
deals$listing_key <- listing$listing_key[listing$kind == "sale deal"][match(deals$prop_key,
                                         listing$prop_key[listing$kind == "sale deal"])]
deals$agent_key <- listing$agent_key[match(deals$listing_key, listing$listing_key)]
deals$buyer_key <- new_clients(nrow(deals), "buyer")
ours <- runif(nrow(deals)) < 0.4                     # buyer also used a Dream Homes agent
deals$buyer_agent_key <- NA
deals$buyer_agent_key[ours] <- pick_agent(deals$office_key[ours], deals$offer_date[ours], not = deals$agent_key[ours])
deals$financing <- ifelse(deals$sale_price > 1500000 & runif(nrow(deals)) < 0.6, "jumbo",
                    rpick(c("cash", "conventional", "conventional", "conventional", "FHA"), nrow(deals)))
deals$earnest_pct <- ifelse(deals$borough %in% c("NJ", "CT"), 0.02, 0.10)
deals$pattern <- ifelse(runif(nrow(deals)) < 0.4, "counter", "direct")
deals$competing <- runif(nrow(deals)) < 0.2
n_comp <- sum(deals$competing)
comp_buyers <- new_clients(n_comp, "buyer")

ts <- function(d, h1 = 9, h2 = 19) as.POSIXct(paste(d, sprintf("%02d:%02d:00", sample(h1:h2, length(d), TRUE),
                                                       rpick(c(0, 15, 30, 45), length(d)))), tz = "UTC")
offers <- bind_rows(
  # competing offers that the seller turned down
  deals[deals$competing, ] %>% mutate(buyer_key = comp_buyers, buyer_agent_key = NA,
                                      amount = round_to(sale_price * runif(n(), 0.88, 0.96), 1000),
                                      d = offer_date - 2, offered_by = "buyer", step = 1, status = "rejected",
                                      accepted = FALSE),
  # opening offer (the accepted one when there is no counter)
  deals %>% mutate(amount = ifelse(pattern == "counter",
                                   round_to(sale_price * runif(n(), 0.92, 0.97), 1000), sale_price),
                   d = ifelse(pattern == "counter", as.character(offer_date - 1), as.character(offer_date)),
                   d = as.Date(d), offered_by = "buyer", step = 1, status = "submitted",
                   accepted = pattern == "direct"),
  # seller's counteroffer at the final price
  deals[deals$pattern == "counter", ] %>% mutate(amount = sale_price, d = offer_date,
                                                 offered_by = "seller", step = 2, status = "submitted",
                                                 accepted = TRUE)) %>%
  transmute(listing_key, buyer_key, buyer_agent_key, deal_prop = prop_key, step, offered_by,
            offer_amount = amount, earnest_money = round(amount * earnest_pct, -2),
            financing_type = financing, offer_date = ts(d), status, accepted) %>%
  mutate(expiration_date = offer_date + 3 * 86400, offer_key = row_number())
# a counter points to the opening offer of the same buyer on the same listing
open1 <- offers %>% filter(step == 1, status == "submitted") %>% select(listing_key, buyer_key, parent = offer_key)
offers <- offers %>% left_join(open1, by = c("listing_key", "buyer_key")) %>%
  mutate(parent_offer_key = ifelse(step == 2, parent, NA)) %>% select(-parent)
S$offer <- offers

acc <- offers %>% filter(accepted)
deals$offer_key <- acc$offer_key[match(deals$listing_key, acc$listing_key)]
deals$sale_key <- seq_len(nrow(deals))
S$sale_transaction <- deals %>% transmute(
  sale_key, offer_key, listing_key, contract_date,
  scheduled_closing_date = close_date,
  closing_date = as.Date(ifelse(final == "closed", as.character(close_date), NA)),
  sale_price, final_status = final)

stage_rows <- function(key, start, end, n_stages, done_by) {
  bind_rows(lapply(seq_along(key), function(i) {
    st <- start[i] + round((seq_len(n_stages) - 1) / (n_stages - 1) * as.numeric(end[i] - start[i]))
    comp <- c(st[-1], end[i])
    keep <- st <= done_by
    tibble(key = key[i], stage_order = seq_len(n_stages), started_date = st,
           completed_date = as.Date(ifelse(comp <= done_by, as.character(comp), NA)))[keep, ]
  }))
}
S$sale_stage <- with(deals, stage_rows(sale_key, contract_date, close_date, 8, LOAD_DATE)) %>%
  rename(sale_key = key)

closed <- deals %>% filter(final == "closed")
S$agent_commission <- bind_rows(
  closed %>% transmute(agent_key, sale_key, lease_key = NA, agent_role = "listing agent",
                       gross_commission = round(sale_price * runif(n(), 0.025, 0.03), 2),
                       paid_date = close_date + sample(7:20, n(), TRUE)),
  closed %>% filter(!is.na(buyer_agent_key)) %>%
    transmute(agent_key = buyer_agent_key, sale_key, lease_key = NA, agent_role = "buyer agent",
              gross_commission = round(sale_price * runif(n(), 0.02, 0.025), 2),
              paid_date = close_date + sample(7:20, n(), TRUE)))

# ---- rental applications and leases ----
rdeal <- listing %>% filter(listing_type == "rent") %>%
  left_join(select(S$rental_listing, listing_key, available_date), by = "listing_key")
apps <- bind_rows(lapply(seq_len(nrow(rdeal)), function(i) {
  r <- rdeal[i, ]
  if (r$kind == "rental deal") {
    n <- sample(1:3, 1)
    st <- c("approved", rpick(c("denied", "withdrawn"), n - 1))
  } else {
    n <- sample(0:2, 1)
    st <- rpick(c("submitted", "screening"), n)
  }
  if (n == 0) return(NULL)
  ad <- r$listed_date + sample(3:20, n, TRUE)
  ad <- pmin(ad, LOAD_DATE - 1)
  tibble(listing_key = r$listing_key, rent = r$final_list, status = st, application_date = ad,
         decision_date = as.Date(ifelse(st %in% c("approved", "denied", "withdrawn"),
                                        as.character(ad + sample(2:7, n, TRUE)), NA)),
         available_date = r$available_date)
}))
apps$applicant_key <- new_clients(nrow(apps), "renter")
apps <- apps %>% mutate(
  app_key = row_number(),
  annual_income = round_to(ifelse(status == "approved", rent * runif(n(), 42, 80),
                           ifelse(status == "denied", rent * runif(n(), 25, 38), rent * runif(n(), 35, 70))), 500),
  credit_score = ifelse(status == "denied", sample(560:660, n(), TRUE), sample(670:820, n(), TRUE)),
  background_check_passed = ifelse(status %in% c("approved", "denied"), status == "approved", NA))
S$rental_application <- apps

leases <- apps %>% filter(status == "approved") %>%
  mutate(lease_key = row_number(),
         signed_date = decision_date + sample(1:4, n(), TRUE),
         start_date = pmax(available_date, signed_date + sample(1:10, n(), TRUE)),
         term = 12,
         end_date = start_date %m+% months(term) - 1,
         monthly_rent = round_to(rent * runif(n(), 0.97, 1.0), 5),
         security_deposit = monthly_rent,
         status = ifelse(end_date < LOAD_DATE, "ended", "active"))
S$lease <- leases %>% select(lease_key, app_key, listing_key, signed_date, start_date, end_date,
                             monthly_rent, security_deposit, status)
S$lease_stage <- bind_rows(lapply(seq_len(nrow(leases)), function(i) {
  l <- leases[i, ]
  st <- c(l$signed_date, l$signed_date, l$signed_date + 1, l$start_date, l$start_date)
  tibble(lease_key = l$lease_key, stage_order = 1:5, started_date = st,
         completed_date = st)[st <= LOAD_DATE, ]
}))
lease_agent <- listing$agent_key[match(leases$listing_key, listing$listing_key)]
S$agent_commission <- bind_rows(S$agent_commission,
  tibble(agent_key = lease_agent, sale_key = NA, lease_key = leases$lease_key, agent_role = "leasing agent",
         gross_commission = leases$monthly_rent,            # landlord pays one month's rent
         paid_date = leases$signed_date + sample(7:14, nrow(leases), TRUE)))

# ---- appointments (showings, open houses, virtual tours) ----
end_of_window <- function(l) {
  e <- case_when(
    l$kind == "sale deal" ~ deals$offer_date[l$deal_index] - 1,
    l$kind == "rental deal" ~ apps$application_date[match(l$listing_key, apps$listing_key)],
    l$load_status %in% c("withdrawn", "expired") ~ l$listed_date + 60,
    TRUE ~ LOAD_DATE + 10)
  pmax(e, l$listed_date + 1)
}
lw <- listing %>% filter(load_status != "coming soon")
lw$win_end <- end_of_window(lw)
prospects <- new_clients(120, "buyer")       # people who toured but have not bought yet
appts <- bind_rows(lapply(seq_len(nrow(lw)), function(i) {
  l <- lw[i, ]
  n_priv <- sample(2:4, 1)
  d <- rand_date(rep(l$listed_date, n_priv), l$win_end)
  priv <- tibble(appointment_type = ifelse(runif(n_priv) < 0.1, "virtual tour", "private showing"),
                 day = d, hour = sample(9:18, n_priv, TRUE), minute = rpick(c(0, 30), n_priv),
                 len = rpick(c(30, 45), n_priv))
  oh <- NULL
  span <- as.numeric(l$win_end - l$listed_date)
  if (l$listing_type == "sale" && span >= 7 && runif(1) < 0.5) {
    days <- seq(l$listed_date, l$win_end, by = "day")
    sun <- days[weekdays(days) == "Sunday"]
    if (length(sun) > 0) oh <- tibble(appointment_type = "open house", day = rpick(sun), hour = 12,
                                      minute = 0, len = 120)
  }
  bind_rows(priv, oh) %>% mutate(listing_key = l$listing_key, agent_key = l$agent_key)
}))
appts <- appts %>% mutate(
  start_time = as.POSIXct(paste(day, sprintf("%02d:%02d:00", hour, minute)), tz = "UTC"),
  end_time = start_time + len * 60,
  status = ifelse(day >= LOAD_DATE, "scheduled",
                  rpick(c(rep("completed", 17), "cancelled", "cancelled", "no-show"), n()))) %>%
  arrange(start_time) %>% mutate(appt_key = row_number())

# attendees: the eventual buyer or renter is at one private showing of
# the home; other showings go to prospects; open houses get 2-6 visitors
deal_client <- bind_rows(
  deals %>% transmute(listing_key, client_key = buyer_key),
  apps %>% filter(status == "approved") %>% transmute(listing_key, client_key = applicant_key))
priv <- appts %>% filter(appointment_type != "open house")
first_priv <- priv %>% group_by(listing_key) %>% slice_tail(n = 1) %>% ungroup() %>%
  inner_join(deal_client, by = "listing_key")
other_priv <- priv %>% filter(!appt_key %in% first_priv$appt_key) %>% mutate(client_key = rpick(prospects, n()))
oh <- appts %>% filter(appointment_type == "open house") %>% rowwise() %>%
  reframe(appt_key, start_time, status, client_key = sample(prospects, sample(2:6, 1)))
S$appointment_attendee <- bind_rows(first_priv, other_priv, oh) %>%
  left_join(select(appts, appt_key, st = start_time, stt = status), by = "appt_key") %>%
  transmute(appt_key, client_key,
            signed_in_at = as.POSIXct(ifelse(stt == "completed", st + sample(0:20, n(), TRUE) * 60, NA),
                                      origin = "1970-01-01", tz = "UTC"))
S$appointment <- appts %>% select(appt_key, listing_key, agent_key, appointment_type, start_time, end_time, status)

# ---- documents ----
staff_of <- S$staff %>% left_join(select(emp, emp_key, office_key), by = "emp_key") %>%
  filter(job_title == "Transaction Coordinator" | !duplicated(office_key))
uploader <- function(office) staff_of$emp_key[match(office, staff_of$office_key)]
doc_url <- function(type, key) paste0("https://files.dreamhomesnyc.example/docs/", gsub(" ", "-", type), "/", key, ".pdf")
S$document <- bind_rows(
  deals %>% transmute(document_type = "purchase contract", sale_key, d = contract_date, office_key),
  deals %>% filter(final == "closed") %>% transmute(document_type = "title report", sale_key,
                                                    d = close_date - 10, office_key),
  leases %>% left_join(select(listing, listing_key, office_key), by = "listing_key") %>%
    transmute(document_type = "lease agreement", lease_key, d = signed_date, office_key),
  props %>% filter(!is.na(floor_plan_url)) %>%
    left_join(listing %>% distinct(prop_key, .keep_all = TRUE) %>% select(prop_key, office_key, listed_date),
              by = "prop_key") %>%
    filter(!is.na(office_key)) %>%
    transmute(document_type = "floor plan", prop_key, d = listed_date - 3, office_key)) %>%
  mutate(doc_key = row_number(),
         file_name = paste0(gsub(" ", "_", document_type), "_", doc_key, ".pdf"),
         file_url = doc_url(document_type, doc_key),
         uploaded_at = as.POSIXct(paste(d, "10:00:00"), tz = "UTC"),
         uploader_key = uploader(office_key)) %>%
  select(doc_key, document_type, file_name, file_url, uploaded_at, uploader_key,
         any_of(c("prop_key", "sale_key", "lease_key")))

# ---- client feedback ----
comments <- c("Agent was on time and knew the building well.", "Great light, but smaller than the photos.",
              "Very helpful with the paperwork.", "Wish we had more time to look around.",
              "Smooth process from offer to closing.", "Answered all our questions quickly.",
              "Open house was crowded.", NA, NA)
rate <- function(n) sample(1:5, n, TRUE, prob = c(0.03, 0.07, 0.2, 0.35, 0.35))
fb_appt <- S$appointment_attendee %>% filter(!is.na(signed_in_at)) %>% slice_sample(prop = 0.25) %>%
  transmute(client_key, appt_key, submitted_at = signed_in_at + 86400)
fb_sale <- deals %>% filter(final == "closed", runif(n()) < 0.5) %>%
  transmute(client_key = buyer_key, sale_key, submitted_at = as.POSIXct(paste(close_date + 3, "18:00:00"), tz = "UTC"))
fb_lease <- leases %>% filter(runif(n()) < 0.4) %>%
  transmute(client_key = applicant_key, lease_key, submitted_at = as.POSIXct(paste(start_date + 7, "18:00:00"), tz = "UTC"))
S$client_feedback <- bind_rows(fb_appt, fb_sale, fb_lease) %>%
  mutate(rating = rate(n()), comments = rpick(comments, n())) %>%
  filter(submitted_at <= as.POSIXct(paste(LOAD_DATE, "00:00:00"), tz = "UTC"))

# =====================================================================
# E. CLIENTS (now that we know how many we need and what they did)
# =====================================================================
roles <- bind_rows(client_list)
n_cl <- max(roles$client_key)
cl <- tibble(client_key = seq_len(n_cl),
             first_name = rpick(first_names, n_cl), last_name = rpick(last_names, n_cl))
cl$email_raw <- messy_email(cl$first_name, cl$last_name, cl$client_key, rpick(c("gmail.com", "yahoo.com", "outlook.com", "icloud.com"), n_cl))
cl$phone_raw <- messy_phone(n_cl, rpick(c("212", "646", "718", "917", "201", "203"), n_cl))
cl$email_raw[runif(n_cl) < 0.12] <- NA          # some clients only gave a phone number
cl$phone_raw[runif(n_cl) < 0.10 & !is.na(cl$email_raw)] <- NA
cl$email <- clean_email(cl$email_raw)
cl$phone <- clean_phone(cl$phone_raw)
lead_src <- tibble::tribble(~lead_key, ~source_name,             ~source_type,
                            1, "Zillow",                   "online",
                            2, "StreetEasy",               "online",
                            3, "Realtor.com",              "online",
                            4, "Past client referral",     "referral",
                            5, "Walk-in",                  "walk-in",
                            6, "Open house sign-in",       "open house",
                            7, "Instagram ad",             "advertising",
                            8, "Yard sign",                "other")
S$lead_source <- lead_src
cl$lead_key <- ifelse(runif(n_cl) < 0.9, sample(lead_src$lead_key, n_cl, TRUE), NA)
# primary agent: the agent the client worked with most recently
agent_link <- bind_rows(
  listing %>% transmute(client_key = owner_key, agent_key, d = listed_date),
  deals %>% filter(!is.na(buyer_agent_key)) %>% transmute(client_key = buyer_key, agent_key = buyer_agent_key, d = offer_date),
  S$appointment_attendee %>% left_join(select(S$appointment, appt_key, agent_key, start_time), by = "appt_key") %>%
    transmute(client_key, agent_key, d = as.Date(start_time))) %>%
  arrange(desc(d)) %>% distinct(client_key, .keep_all = TRUE)
cl$primary_agent_key <- agent_link$agent_key[match(cl$client_key, agent_link$client_key)]
first_seen <- bind_rows(
  agent_link %>% select(client_key, d),
  listing %>% transmute(client_key = owner_key, d = listed_date),
  apps %>% transmute(client_key = applicant_key, d = application_date),
  offers %>% transmute(client_key = buyer_key, d = as.Date(offer_date)),
  S$appointment_attendee %>% left_join(select(S$appointment, appt_key, start_time), by = "appt_key") %>%
    transmute(client_key, d = as.Date(start_time))) %>%
  group_by(client_key) %>% summarise(d = min(d))
cl$created_at <- as.POSIXct(paste(first_seen$d[match(cl$client_key, first_seen$client_key)] -
                                    sample(3:60, n_cl, TRUE), "09:00:00"), tz = "UTC")
cl$created_at[is.na(cl$created_at)] <- as.POSIXct(paste(LOAD_DATE - 30, "09:00:00"), tz = "UTC")
S$client <- cl
S$client_role <- roles %>% distinct(client_key, role_type = role)

# client_preference: prospects and some renters/buyers saved a search
pref_clients <- bind_rows(tibble(client_key = prospects, listing_type = "sale"),
                          apps %>% filter(status != "approved") %>% slice_sample(prop = 0.5) %>%
                            transmute(client_key = applicant_key, listing_type = "rent"))
hood_choice <- S$neighborhood %>% filter(state == "NY")
S$client_preference <- pref_clients %>% mutate(
  property_type = ifelse(runif(n()) < 0.4, NA,
                         ifelse(listing_type == "rent", "apartment", rpick(c("condo", "co-op", "single-family", "townhouse"), n()))),
  max_price = ifelse(listing_type == "sale", round_to(runif(n(), 500000, 3000000), 25000), round_to(runif(n(), 2200, 6500), 100)),
  min_price = ifelse(runif(n()) < 0.5, NA, round(max_price * 0.6, -2)),
  min_bedrooms = sample(0:3, n(), TRUE),
  min_bathrooms = ifelse(runif(n()) < 0.5, NA, 1),
  hood_key = ifelse(runif(n()) < 0.6, rpick(hood_choice$hood_key, n()), NA),
  district_key = ifelse(is.na(hood_key) & runif(n()) < 0.4, rpick(S$school_district$district_key, n()), NA),
  created_at = cl$created_at[match(client_key, cl$client_key)] + 3600)

# =====================================================================
# F. Broken rows on purpose (INJECT_TEST_ERRORS), to test 03_check_rules.R
# =====================================================================
if (INJECT_TEST_ERRORS) {
  k <- max(S$client$client_key)
  bad_clients <- tibble(client_key = k + 1:2, first_name = c("No", "Dup"), last_name = c("Contact", "Email"),
                        email = c(NA, toupper(S$client$email[!is.na(S$client$email)][1])),
                        phone = c(NA, "2125550199"), lead_key = 1, primary_agent_key = NA,
                        created_at = as.POSIXct(paste(LOAD_DATE - 10, "09:00:00"), tz = "UTC"))
  bad_clients$email <- clean_email(bad_clients$email)
  S$client <- bind_rows(S$client, bad_clients)
  S$client_role <- bind_rows(S$client_role, tibble(client_key = k + 1:2, role_type = "buyer"))
  # an offer where the buyer is the owner of the listing
  ol <- S$listing %>% filter(kind == "other sale", load_status == "active") %>% slice(1)
  S$offer <- bind_rows(S$offer, tibble(
    listing_key = ol$listing_key, buyer_key = ol$owner_key, buyer_agent_key = NA, step = 1,
    offered_by = "buyer", offer_amount = round(ol$final_list * 0.9), earnest_money = NA,
    financing_type = "cash", offer_date = as.POSIXct(paste(LOAD_DATE - 2, "12:00:00"), tz = "UTC"),
    status = "submitted", accepted = FALSE, offer_key = max(S$offer$offer_key) + 1,
    parent_offer_key = NA, expiration_date = as.POSIXct(paste(LOAD_DATE + 1, "12:00:00"), tz = "UTC")))
  # a showing that double-books an agent who already has an appointment then
  a1 <- S$appointment %>% filter(status == "completed", appointment_type == "private showing") %>% slice(1)
  other_l <- S$listing %>% filter(agent_key == a1$agent_key, listing_key != a1$listing_key) %>% slice(1)
  if (nrow(other_l) == 0) other_l <- S$listing %>% filter(listing_key != a1$listing_key) %>% slice(1)
  S$appointment <- bind_rows(S$appointment, a1 %>% mutate(
    appt_key = max(S$appointment$appt_key) + 1, listing_key = other_l$listing_key,
    start_time = start_time + 15 * 60, end_time = end_time + 15 * 60))
  # a closed sale with its commission rows missing
  drop_sale <- S$sale_transaction$sale_key[S$sale_transaction$final_status == "closed"][1]
  S$agent_commission <- S$agent_commission %>% filter(is.na(sale_key) | sale_key != drop_sale)
}

saveRDS(S, file.path(STAGED_DIR, "staged_tables.rds"))
cat("Staged", length(S), "tables:\n")
print(vapply(S, nrow, 0L))
