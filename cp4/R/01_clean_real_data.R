# =====================================================================
# 01_clean_real_data.R
# Read the three public sources, clean them, and save tidy CSVs:
#   data/clean/sales_clean.csv           one row per usable NYC sale
#   data/clean/rental_buildings.csv      NYC rental buildings (from the same file)
#   data/clean/rents_clean.csv           median rent by neighborhood + bedrooms
#   data/clean/schools_clean.csv         NYC public high schools
# Rows we drop go to the rejected-row log with a reason.
# =====================================================================

# ---------------------------------------------------------------------
# 1. NYC Department of Finance Rolling Sales (one Excel file per borough)
# ---------------------------------------------------------------------
# Every column is read as TEXT (col_types = "text") so ZIP codes, block/lot
# numbers and apartment numbers are not turned into numbers.
# The real files have a few title lines above the header, and the number
# of title lines has changed over the years, so we look for the row that
# starts with "BOROUGH" instead of hard-coding skip = 4.
read_rolling_sales <- function(path) {
  raw <- suppressMessages(read_excel(path, col_names = FALSE, col_types = "text"))
  header_row <- which(toupper(str_squish(raw[[1]])) == "BOROUGH")[1]
  if (is.na(header_row)) stop("No header row found in ", path)
  hdr <- toupper(str_squish(unlist(raw[header_row, ])))
  df <- raw[(header_row + 1):nrow(raw), ]
  names(df) <- tolower(gsub("[^A-Za-z0-9]+", "_", hdr))   # "SALE PRICE" -> sale_price
  df$source_file <- basename(path)
  df
}

sales_files <- list.files(RAW_DIR, pattern = "^rollingsales_.*\\.xlsx$", full.names = TRUE)
if (length(sales_files) == 0) stop("Put the Rolling Sales .xlsx files in ", RAW_DIR)
sales_raw <- bind_rows(lapply(sales_files, read_rolling_sales))
cat("Rolling Sales rows read:", nrow(sales_raw), "from", length(sales_files), "files\n")

boro_names <- c("1" = "Manhattan", "2" = "Bronx", "3" = "Brooklyn",
                "4" = "Queens", "5" = "Staten Island")
# City name used in our zip_code / neighborhood tables (Manhattan mail says "New York")
boro_city <- c(Manhattan = "New York", Bronx = "Bronx", Brooklyn = "Brooklyn",
               Queens = "Queens", "Staten Island" = "Staten Island")

sales <- sales_raw %>%
  transmute(
    source_file,
    borough        = boro_names[clean_text(borough)],
    dof_neighborhood = toupper(clean_text(neighborhood)),
    block          = clean_text(block),
    category       = clean_text(building_class_category),
    category_code  = substr(category, 1, 2),
    building_class = clean_text(building_class_at_time_of_sale),
    address_raw    = toupper(clean_text(address)),
    apartment_raw  = toupper(clean_text(apartment_number)),
    zip_code       = clean_zip(zip_code),
    residential_units = clean_number(residential_units),
    land_sqft      = clean_number(land_square_feet),
    gross_sqft     = clean_number(gross_square_feet),
    year_built     = clean_number(year_built),     # 0 -> NA
    sale_price     = clean_money(sale_price),
    # Newer files say why the deed changed hands ("Arms Length Transfer",
    # "Gift transfer...", "Transfer pursuant to trust agreement"...).
    # Older files don't have this column, so it is NA there.
    transfer_type  = if ("conditionoftransferdescription_1" %in% names(sales_raw))
                       clean_text(conditionoftransferdescription_1) else NA_character_,
    sale_date      = clean_date(sale_date))

# Year built outside 1700-2100 is a typo in the source; treat it as unknown
sales$year_built[!is.na(sales$year_built) & !between(sales$year_built, 1700, 2100)] <- NA

# Condo files often put the unit inside the address: "345 EAST 54TH STREET, 4B"
has_unit_in_addr <- is.na(sales$apartment_raw) & grepl(",", sales$address_raw)
sales$apartment_raw[has_unit_in_addr] <- str_squish(sub("^[^,]*,", "", sales$address_raw[has_unit_in_addr]))
sales$address_raw <- str_squish(sub(",.*$", "", sales$address_raw))

# Step 3: match the city's building class categories to our property types.
# 07/08 are whole rental buildings: not a home sale, but we keep their
# addresses as rental buildings where Dream Homes leases apartments.
sales <- sales %>%
  mutate(property_type = case_when(
           category_code == "01" & building_class %in% c("A4", "A5") ~ "townhouse",
           category_code == "01"                         ~ "single-family",
           category_code %in% c("02", "03")              ~ "multi-family",
           category_code %in% c("09", "10", "17")        ~ "co-op",
           category_code %in% c("04", "12", "13", "15")  ~ "condo",
           category_code %in% c("07", "08")              ~ "RENTAL BUILDING",
           TRUE ~ NA_character_),
         street_address = nice_case(address_raw),
         unit_number    = apartment_raw)

key <- c("source_file", "address_raw", "apartment_raw", "sale_price", "sale_date")

# Step 4: duplicates (the same row twice in the file)
dups <- duplicated(sales[key])
log_reject(sales[dups, ], "cleaning", "Rolling Sales", "exact duplicate row", key)
sales <- sales[!dups, ]

# Step 5: drop sales that don't make sense
sales <- sales %>%
  keep_if(!is.na(.$property_type), "cleaning", "Rolling Sales",
          "not a home (office, store, parking, vacant land...)", key) %>%
  keep_if(!is.na(.$address_raw), "cleaning", "Rolling Sales", "no address", key) %>%
  keep_if(!is.na(.$zip_code), "cleaning", "Rolling Sales", "missing or invalid ZIP code", key) %>%
  keep_if(!is.na(.$sale_date) & .$sale_date <= LOAD_DATE &
            .$sale_date > LOAD_DATE - 400, "cleaning", "Rolling Sales",
          "sale date missing, in the future, or more than 13 months old", key)

# Rental buildings are only used for their address, so they skip the price rules
rental_bldgs_raw <- sales %>% filter(property_type == "RENTAL BUILDING")
sales <- sales %>% filter(property_type != "RENTAL BUILDING")

sales <- sales %>%
  keep_if(is.na(.$transfer_type) | .$transfer_type == "Arms Length Transfer", "cleaning", "Rolling Sales",
          "not an arm's-length sale (gift, trust, divorce, foreclosure, entity change...)", key) %>%
  keep_if(!is.na(.$sale_price) & .$sale_price >= MIN_SALE_PRICE, "cleaning", "Rolling Sales",
          paste0("sale price under $", format(MIN_SALE_PRICE, big.mark = ","),
                 " (family transfer, not a market sale)"), key)

# Portfolio sales: one total price recorded on several units or lots of
# the same tax block on the same day (e.g. a developer selling 60 condo
# units at once). The price is not the price of any one home. Two homes in
# different parts of the city that sold for the same round price on the
# same day are a coincidence, so we only look within a block.
portfolio <- sales %>% count(borough, block, sale_price, sale_date, name = "n_rows") %>% filter(n_rows > 1)
sales <- sales %>%
  keep_if(!paste(.$borough, .$block, .$sale_price, .$sale_date) %in%
            paste(portfolio$borough, portfolio$block, portfolio$sale_price, portfolio$sale_date),
          "cleaning", "Rolling Sales", "portfolio sale (one price for several units or lots in one block)", key)

# Condo and co-op sales need a unit number, or we can't tell the units apart
sales <- sales %>%
  keep_if(!(.$property_type %in% c("condo", "co-op") & is.na(.$unit_number)),
          "cleaning", "Rolling Sales", "condo/co-op sale with no apartment number", key)

# A home that sold twice in 12 months: keep the latest sale only, because
# our property table has one row per home (address + unit + zip)
sales <- sales %>% arrange(desc(sale_date))
rep_sale <- duplicated(sales[c("street_address", "unit_number", "zip_code")])
log_reject(sales[rep_sale, ], "cleaning", "Rolling Sales",
           "same home sold again in the window (kept the latest sale)", key)
sales <- sales[!rep_sale, ]

# ---------------------------------------------------------------------
# Neighborhood names: DOF uses names like "UPPER EAST SIDE (59-79)",
# StreetEasy uses "Upper East Side". We use the StreetEasy-style name.
# The crosswalk file handles the names that don't match by just cleaning.
# ---------------------------------------------------------------------
crosswalk <- read_csv(file.path(LOOKUP_DIR, "neighborhood_crosswalk.csv"),
                      col_types = cols(.default = "c"))
fix_hood <- function(dof) {
  out <- crosswalk$our_neighborhood[match(dof, crosswalk$dof_neighborhood)]
  default <- str_to_title(str_squish(sub("\\(.*\\)", "", dof)))
  ifelse(is.na(out), default, out)
}
sales$neighborhood <- fix_hood(sales$dof_neighborhood)
rental_bldgs_raw$neighborhood <- fix_hood(rental_bldgs_raw$dof_neighborhood)
sales$city <- boro_city[sales$borough]
rental_bldgs_raw$city <- boro_city[rental_bldgs_raw$borough]

rental_bldgs <- rental_bldgs_raw %>%
  distinct(street_address, zip_code, .keep_all = TRUE) %>%
  select(borough, city, neighborhood, street_address, zip_code, category_code,
         residential_units, year_built)

write_csv(sales, file.path(CLEAN_DIR, "sales_clean.csv"))
write_csv(rental_bldgs, file.path(CLEAN_DIR, "rental_buildings.csv"))
cat("Usable sales:", nrow(sales), " Rental buildings:", nrow(rental_bldgs), "\n")

# ---------------------------------------------------------------------
# 2. StreetEasy median asking rent, one CSV per bedroom group.
# Layout: areaName, Borough, areaType, then one column per month (2024-01 ...)
# ---------------------------------------------------------------------
bed_files <- c(Studio = 0, OneBd = 1, TwoBd = 2, ThreePlusBd = 3)
rents <- bind_rows(lapply(names(bed_files), function(bf) {
  path <- file.path(RAW_DIR, paste0("medianAskingRent_", bf, ".csv"))
  x <- read_csv(path, col_types = cols(.default = "c"))
  # first column is the area name; Borough / areaType are used if present
  x <- x %>% rename(areaName = 1)
  if (!"Borough" %in% names(x))  x$Borough <- NA_character_
  if (!"areaType" %in% names(x)) x$areaType <- NA_character_
  x %>%
    select(areaName, Borough, areaType, matches("^[0-9]{4}-[0-9]{2}(-[0-9]{2})?$")) %>%
    pivot_longer(-c(areaName, Borough, areaType), names_to = "month", values_to = "rent") %>%
    mutate(month = substr(month, 1, 7), bedrooms = bed_files[[bf]])
}))
last_months <- sort(unique(rents$month), decreasing = TRUE)[1:RENT_MONTHS]
rents_clean <- rents %>%
  mutate(rent = clean_money(rent), areaName = clean_text(areaName)) %>%
  filter(month %in% last_months, !is.na(rent), rent > 0) %>%
  group_by(area_name = areaName, borough = Borough, area_type = areaType, bedrooms) %>%
  summarise(median_rent = round(mean(rent), -1), months_used = n(), .groups = "drop")
write_csv(rents_clean, file.path(CLEAN_DIR, "rents_clean.csv"))

no_rent <- setdiff(unique(c(sales$neighborhood, rental_bldgs$neighborhood)),
                   rents_clean$area_name)
if (length(no_rent) > 0)
  cat("Neighborhoods with no StreetEasy rent (borough median used instead):",
      paste(sort(no_rent), collapse = ", "), "\n")

# ---------------------------------------------------------------------
# 3. NYC DOE High School Directory (NYC Open Data 8b6c-7uty)
# The district is the first two digits of the DBN (school code), e.g.
# "02M475" -> District 2. District 84 is charter schools.
# ---------------------------------------------------------------------
grade_num <- function(g) {
  g <- toupper(str_squish(g))
  case_when(g == "PK" ~ -1, g == "K" ~ 0, TRUE ~ suppressWarnings(as.numeric(g)))
}
# Only dbn and school_name are required. The borough comes from the 3rd
# character of the DBN (M, X, K, Q, R), and if the file has no grade column
# we use 9-12, since this is the high school directory.
doe_raw <- read_csv(file.path(RAW_DIR, "doe_high_school_directory.csv"),
                    col_types = cols(.default = "c"))
names(doe_raw) <- tolower(names(doe_raw))
if (!"finalgrades" %in% names(doe_raw)) doe_raw$finalgrades <- "9-12"
dbn_boro <- c(M = "Manhattan", X = "Bronx", K = "Brooklyn", Q = "Queens", R = "Staten Island")
schools <- doe_raw %>%
  transmute(dbn = toupper(clean_text(dbn)),
            school_name = clean_text(school_name),
            borough = unname(dbn_boro[substr(dbn, 3, 3)]),
            # "9 to 12", "K to 12", "9-12"; text after the span is ignored
            grades = str_extract(gsub("\\s*(TO|-)\\s*", "-", toupper(clean_text(finalgrades))), "^[0-9PK]+-[0-9]+"),
            district_code = substr(dbn, 1, 2))
key_s <- c("dbn", "school_name")
d <- duplicated(schools$dbn)
log_reject(schools[d, ], "cleaning", "DOE schools", "duplicate DBN", key_s)
schools <- schools[!d, ] %>%
  keep_if(!is.na(.$school_name) & grepl("^[0-9]{2}[MXKQR][0-9]{3}$", .$dbn),
          "cleaning", "DOE schools", "missing name or bad DBN", key_s) %>%
  mutate(lowest_grade  = grade_num(sub("-.*", "", grades)),
         highest_grade = pmin(grade_num(sub(".*-", "", grades)), 12),   # P-TECH "9 to 14" -> 12
         school_type   = ifelse(district_code == "84", "charter", "public"),
         district_name = ifelse(district_code == "84",
                                paste("NYC Charter Schools -", borough),
                                paste("NYC Community School District", as.integer(district_code)))) %>%
  keep_if(!is.na(.$lowest_grade) & !is.na(.$highest_grade), "cleaning", "DOE schools",
          "grade span not readable", key_s)
write_csv(schools, file.path(CLEAN_DIR, "schools_clean.csv"))
cat("Schools kept:", nrow(schools), "\n")
