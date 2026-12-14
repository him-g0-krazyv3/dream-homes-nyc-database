# =====================================================================
# make_stand_in_raw_files.R
#
# ONLY FOR TESTING. This makes small fake files that have the SAME LAYOUT
# as the real downloads, so the pipeline can be tested before we download
# the real data:
#   data/raw/rollingsales_<borough>.xlsx   (NYC Dept. of Finance Rolling Sales)
#   data/raw/medianAskingRent_<beds>.csv   (StreetEasy Data Dashboard)
#   data/raw/doe_high_school_directory.csv (NYC Open Data 8b6c-7uty)
#
# The addresses, prices and school names in these files are made up.
# For the real run, delete these files and put the real downloads in
# data/raw/ with the same names. Do not run this script after that.
#
# The stand-in files include the same kinds of problems the real files
# have ($0 and $10 sales, blank addresses, duplicate rows, commercial
# buildings, co-op sales with no apartment number, a "portfolio" sale)
# so we can see that the cleaning step catches them.
# =====================================================================

library(openxlsx)
library(dplyr)
library(stringr)

set.seed(42)
raw_dir <- "data/raw"
dir.create(raw_dir, showWarnings = FALSE, recursive = TRUE)

# ---------- neighborhoods by borough (DOF spelling) ----------
hoods <- list(
  "1" = list(
    "UPPER EAST SIDE (59-79)" = c("10065", "10021", "10075"),
    "UPPER EAST SIDE (79-96)" = c("10028", "10128"),
    "UPPER WEST SIDE (79-96)" = c("10024", "10025"),
    "CHELSEA"                 = c("10011", "10001"),
    "MIDTOWN EAST"            = c("10022", "10017"),
    "HARLEM-CENTRAL"          = c("10026", "10027"),
    "GREENWICH VILLAGE-WEST"  = c("10014"),
    "TRIBECA"                 = c("10013"),
    "FINANCIAL"               = c("10004", "10038"),
    "BATTERY PARK CITY"       = c("10280", "10282")),
  "2" = list(
    "RIVERDALE"                = c("10471", "10463"),
    "PELHAM PARKWAY NORTH"     = c("10467"),
    "MOTT HAVEN"               = c("10454"),
    "KINGSBRIDGE HTS/UNIV HTS" = c("10468"),
    "THROGS NECK"              = c("10465")),
  "3" = list(
    "PARK SLOPE"         = c("11215", "11217"),
    "WILLIAMSBURG-NORTH" = c("11211"),
    "BAY RIDGE"          = c("11209"),
    "BEDFORD STUYVESANT" = c("11216", "11221"),
    "FLATBUSH-EAST"      = c("11203", "11226"),
    "RED HOOK"           = c("11231"),
    "CROWN HEIGHTS"      = c("11225", "11213"),
    "CONEY ISLAND"       = c("11224")),
  "4" = list(
    "ASTORIA"          = c("11102", "11103", "11105"),
    "LONG ISLAND CITY" = c("11101", "11109"),
    "FLUSHING-NORTH"   = c("11354", "11355"),
    "FOREST HILLS"     = c("11375"),
    "JACKSON HEIGHTS"  = c("11372"),
    "ROCKAWAY PARK"    = c("11694"),
    "BAYSIDE"          = c("11361")),
  "5" = list(
    "ST. GEORGE"         = c("10301"),
    "GREAT KILLS"        = c("10308"),
    "TOTTENVILLE"        = c("10307"),
    "WEST NEW BRIGHTON"  = c("10310")))

boro_file <- c("1" = "manhattan", "2" = "bronx", "3" = "brooklyn",
               "4" = "queens", "5" = "statenisland")
boro_rows <- c("1" = 420, "2" = 160, "3" = 420, "4" = 360, "5" = 130)
boro_price <- c("1" = 1600000, "2" = 520000, "3" = 1150000, "4" = 780000, "5" = 690000)

streets <- c("EAST 64TH STREET", "WEST 86TH STREET", "LEXINGTON AVENUE", "BROADWAY",
             "PARK AVENUE", "5TH AVENUE", "7TH AVENUE", "UNION STREET", "PRESIDENT STREET",
             "BEDFORD AVENUE", "OCEAN PARKWAY", "21ST STREET", "31ST AVENUE",
             "STEINWAY STREET", "QUEENS BOULEVARD", "AUSTIN STREET", "BELL BOULEVARD",
             "JOHNSON AVENUE", "SEDGWICK AVENUE", "VICTORY BOULEVARD", "HYLAN BOULEVARD",
             "BAY RIDGE PARKWAY", "EASTERN PARKWAY", "RIVERSIDE DRIVE", "HUDSON STREET")

# building class category -> (share, building class at sale, typical sqft)
cats <- tibble::tribble(
  ~cat,                                        ~share, ~bclass, ~kind,
  "01 ONE FAMILY DWELLINGS",                    0.14,  "A1",    "house",
  "01 ONE FAMILY DWELLINGS",                    0.04,  "A5",    "house",
  "02 TWO FAMILY DWELLINGS",                    0.08,  "B1",    "house",
  "03 THREE FAMILY DWELLINGS",                  0.03,  "C0",    "house",
  "07 RENTALS - WALKUP APARTMENTS",             0.06,  "C1",    "rental",
  "08 RENTALS - ELEVATOR APARTMENTS",           0.03,  "D1",    "rental",
  "09 COOPS - WALKUP APARTMENTS",               0.04,  "C6",    "unit",
  "10 COOPS - ELEVATOR APARTMENTS",             0.16,  "D4",    "unit",
  "12 CONDOS - WALKUP APARTMENTS",              0.03,  "R2",    "unit",
  "13 CONDOS - ELEVATOR APARTMENTS",            0.17,  "R4",    "unit",
  "15 CONDOS - 2-10 UNIT RESIDENTIAL",          0.03,  "R3",    "unit",
  "21 OFFICE BUILDINGS",                        0.03,  "O6",    "commercial",
  "22 STORE BUILDINGS",                         0.03,  "K4",    "commercial",
  "44 CONDO PARKING",                           0.02,  "RG",    "commercial",
  "05 TAX CLASS 1 VACANT LAND",                 0.02,  "V0",    "commercial")

make_rows <- function(boro) {
  n <- boro_rows[[boro]]
  hb <- hoods[[boro]]
  pick <- sample(seq_len(nrow(cats)), n, replace = TRUE, prob = cats$share)
  hood <- sample(names(hb), n, replace = TRUE)
  zip <- vapply(hood, function(h) sample(hb[[h]], 1), "")
  kind <- cats$kind[pick]
  num <- if (boro == "4") paste0(sample(20:45, n, TRUE), "-", sprintf("%02d", sample(1:60, n, TRUE)))
         else as.character(sample(10:1500, n, TRUE))
  # unit sales reuse a smaller set of buildings, so several units share an address
  bldg_addr <- paste(sample(10:600, 25), sample(streets, 25, TRUE))
  addr <- ifelse(kind == "unit", sample(bldg_addr, n, TRUE), paste(num, sample(streets, n, TRUE)))
  apt <- ifelse(kind == "unit",
                paste0(sample(2:30, n, TRUE), sample(LETTERS[1:8], n, TRUE)), "")
  # Condo files often put the unit in the address ("123 MAIN STREET, 4B")
  in_addr <- kind == "unit" & runif(n) < 0.35
  addr[in_addr] <- paste0(addr[in_addr], ", ", apt[in_addr])
  apt[in_addr] <- ""
  # Some co-op sales have no apartment number at all
  coop_blank <- grepl("COOPS", cats$cat[pick]) & runif(n) < 0.15
  apt[coop_blank] <- ""
  res_units <- case_when(cats$bclass[pick] %in% c("A1", "A5") ~ 1,
                         cats$bclass[pick] == "B1" ~ 2, cats$bclass[pick] == "C0" ~ 3,
                         kind == "rental" ~ sample(6:60, n, TRUE),
                         kind == "unit" ~ 1, TRUE ~ 0)
  gross <- case_when(kind == "house" ~ round(runif(n, 1100, 3600)),
                     kind == "rental" ~ round(res_units * runif(n, 700, 950)),
                     kind == "commercial" ~ round(runif(n, 0, 9000)),
                     TRUE ~ 0)     # condo/co-op rows have 0 gross sqft in the real file
  land <- ifelse(kind %in% c("house", "rental"), round(runif(n, 1500, 5000)), 0)
  yb <- ifelse(runif(n) < 0.05, 0, sample(1899:2022, n, TRUE))
  base <- boro_price[[boro]] * case_when(kind == "rental" ~ 6, kind == "house" ~ 1.1,
                                         kind == "commercial" ~ 3, TRUE ~ 0.9)
  price <- round(base * exp(rnorm(n, 0, 0.45)), -3)
  # Non-market transfers: $0, $10, $100 between family members etc.
  nominal <- runif(n) < 0.16
  price[nominal] <- sample(c(0, 0, 0, 10, 100, 1), sum(nominal), TRUE)
  sale_date <- as.Date("2025-12-01") + sample(0:364, n, TRUE)

  df <- tibble(
    `BOROUGH` = boro,
    `NEIGHBORHOOD` = paste0(hood, ifelse(runif(n) < 0.3, "   ", "")),  # padding
    `BUILDING CLASS CATEGORY` = cats$cat[pick],
    `TAX CLASS AT PRESENT` = ifelse(kind == "house", "1", "2"),
    `BLOCK` = sample(100:9000, n, TRUE),
    `LOT` = sample(1:1500, n, TRUE),
    `EASEMENT` = NA_character_,
    `BUILDING CLASS AT PRESENT` = cats$bclass[pick],
    `ADDRESS` = addr,
    `APARTMENT NUMBER` = apt,
    `ZIP CODE` = as.numeric(zip),
    `RESIDENTIAL UNITS` = res_units,
    `COMMERCIAL UNITS` = ifelse(kind == "commercial", sample(1:4, n, TRUE), 0),
    `TOTAL UNITS` = res_units + ifelse(kind == "commercial", 1, 0),
    `LAND SQUARE FEET` = land,
    `GROSS SQUARE FEET` = gross,
    `YEAR BUILT` = yb,
    `TAX CLASS AT TIME OF SALE` = ifelse(kind == "house", 1, 2),
    `BUILDING CLASS AT TIME OF SALE` = cats$bclass[pick],
    `SALE PRICE` = price,
    `SALE DATE` = sale_date)

  # blank addresses and bad zips
  bad <- sample(n, 4); df$ADDRESS[bad] <- ""
  df$`ZIP CODE`[sample(n, 3)] <- 0
  # a portfolio sale: one price recorded on several different buildings
  pf <- sample(which(kind == "house"), 4)
  df$`SALE PRICE`[pf] <- 8750000
  df$`SALE DATE`[pf] <- as.Date("2026-03-17")
  # exact duplicate rows
  bind_rows(df, df[sample(n, 6), ])
}

for (b in names(boro_file)) {
  df <- make_rows(b)
  wb <- createWorkbook()
  addWorksheet(wb, boro_file[[b]])
  title <- c(paste0(str_to_title(boro_file[[b]]), " Rolling Sales File.  All Sales From December 2025 - November 2026."),
             "For Building Class Category Descriptions, see the Glossary of Terms.",
             "Sales File as of 12/05/2026.  Coop Sales Files as of 12/05/2026.",
             "Neighborhood Name and Descriptive Data as of 12/05/2026.")
  for (i in seq_along(title)) writeData(wb, 1, title[i], startRow = i, startCol = 1)
  writeData(wb, 1, df, startRow = 5)      # header row is row 5, like the real file
  saveWorkbook(wb, file.path(raw_dir, paste0("rollingsales_", boro_file[[b]], ".xlsx")),
               overwrite = TRUE)
}

# ---------- StreetEasy median asking rent (wide: one column per month) ----------
se_areas <- tibble::tribble(
  ~areaName,            ~Borough,        ~areaType,       ~base,
  "NYC",                "NYC",           "city",          3700,
  "Manhattan",          "Manhattan",     "borough",       4500,
  "Bronx",              "Bronx",         "borough",       2500,
  "Brooklyn",           "Brooklyn",      "borough",       3500,
  "Queens",             "Queens",        "borough",       3000,
  "Staten Island",      "Staten Island", "borough",       2500,
  "Upper East Side",    "Manhattan",     "neighborhood",  4200,
  "Upper West Side",    "Manhattan",     "neighborhood",  4400,
  "Chelsea",            "Manhattan",     "neighborhood",  5200,
  "Midtown East",       "Manhattan",     "neighborhood",  4300,
  "Central Harlem",     "Manhattan",     "neighborhood",  3100,
  "West Village",       "Manhattan",     "neighborhood",  5600,
  "Tribeca",            "Manhattan",     "neighborhood",  7800,
  "Financial District", "Manhattan",     "neighborhood",  4700,
  "Battery Park City",  "Manhattan",     "neighborhood",  5900,
  "Riverdale",          "Bronx",         "neighborhood",  2600,
  "Pelham Parkway",     "Bronx",         "neighborhood",  2300,
  "Mott Haven",         "Bronx",         "neighborhood",  2900,
  "Kingsbridge",        "Bronx",         "neighborhood",  2400,
  "Park Slope",         "Brooklyn",      "neighborhood",  4300,
  "Williamsburg",       "Brooklyn",      "neighborhood",  4700,
  "Bay Ridge",          "Brooklyn",      "neighborhood",  2800,
  "Bedford-Stuyvesant", "Brooklyn",      "neighborhood",  3300,
  "Flatbush",           "Brooklyn",      "neighborhood",  2700,
  "Red Hook",           "Brooklyn",      "neighborhood",  3600,
  "Crown Heights",      "Brooklyn",      "neighborhood",  3200,
  "Astoria",            "Queens",        "neighborhood",  3100,
  "Long Island City",   "Queens",        "neighborhood",  4400,
  "Flushing",           "Queens",        "neighborhood",  2700,
  "Forest Hills",       "Queens",        "neighborhood",  2900,
  "Jackson Heights",    "Queens",        "neighborhood",  2600,
  "Bayside",            "Queens",        "neighborhood",  2800,
  "St. George",         "Staten Island", "neighborhood",  2300)
# (Throgs Neck, Coney Island, Rockaway Park, Great Kills, Tottenville and
#  West New Brighton are left out on purpose, to test the borough fallback.)

months <- format(seq(as.Date("2024-01-01"), as.Date("2026-11-01"), by = "month"), "%Y-%m")
bed_files <- c(All = 1.0, Studio = 0.75, OneBd = 0.9, TwoBd = 1.25, ThreePlusBd = 1.7)
for (bf in names(bed_files)) {
  m <- sapply(months, function(mm) {
    v <- round(se_areas$base * bed_files[[bf]] * exp(rnorm(nrow(se_areas), 0, 0.03)))
    v[runif(length(v)) < 0.04] <- NA     # gaps like the real file
    v
  })
  out <- cbind(se_areas[, c("areaName", "Borough", "areaType")], as.data.frame(m, check.names = FALSE))
  write.csv(out, file.path(raw_dir, paste0("medianAskingRent_", bf, ".csv")),
            row.names = FALSE, na = "")
}

# ---------- DOE High School Directory (NYC Open Data 8b6c-7uty) ----------
boro_letter <- c("1" = "M", "2" = "X", "3" = "K", "4" = "Q", "5" = "R")
boro_name <- c("1" = "Manhattan", "2" = "Bronx", "3" = "Brooklyn", "4" = "Queens", "5" = "Staten Island")
boro_district <- list("1" = c(1, 2, 3, 5, 6), "2" = c(7, 8, 10, 11), "3" = c(13, 14, 15, 20, 22),
                      "4" = c(24, 25, 26, 28, 30), "5" = c(31))
themes <- c("Science and Technology", "Arts and Media", "Law and Public Service", "Health Professions",
            "International Studies", "Engineering", "Leadership", "Environmental Studies",
            "Business and Finance", "Humanities", "Computer Science", "Urban Design")
sch <- lapply(names(boro_letter), function(b) {
  n <- c("1" = 16, "2" = 9, "3" = 15, "4" = 13, "5" = 5)[[b]]
  d <- sample(boro_district[[b]], n, TRUE)
  d[sample(n, 1)] <- 84                  # one charter school per borough
  hz <- unlist(hoods[[b]])
  tibble(
    dbn = paste0(sprintf("%02d", d), boro_letter[[b]], sprintf("%03d", sample(100:699, n))),
    school_name = paste0(ifelse(d == 84, "Charter High School for ", "High School for "),
                         sample(themes, n, TRUE), ifelse(runif(n) < 0.2, " ", "")),
    boro = boro_letter[[b]],
    borough = toupper(boro_name[[b]]),
    finalgrades = sample(c("9-12", "9-12", "9-12", "6-12", "9-12"), n, TRUE),
    total_students = sample(250:3000, n, TRUE),
    primary_address_line_1 = paste(sample(10:900, n, TRUE), sample(streets, n, TRUE)),
    city = ifelse(b == "1", "New York", boro_name[[b]]),
    zip = sample(hz, n, TRUE),
    state_code = "NY",
    latitude = round(runif(n, 40.55, 40.88), 6),
    longitude = round(runif(n, -74.15, -73.75), 6))
})
sch <- bind_rows(sch)
sch <- bind_rows(sch, sch[1:2, ])        # duplicate rows
write.csv(sch, file.path(raw_dir, "doe_high_school_directory.csv"), row.names = FALSE)

cat("Stand-in raw files written to", raw_dir, "\n")
