# =====================================================================
# 00_config.R  -  settings shared by every script
# Dream Homes NYC, APAN 5310 Checkpoint 4
#
# Run everything from the cp4 folder (the folder that has run_all.R),
# so the relative paths below work. In RStudio: Session > Set Working
# Directory > To Source File Location, after opening run_all.R.
# =====================================================================

suppressPackageStartupMessages({
  library(DBI)
  library(readxl)
  library(readr)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
})
options(scipen = 999, dplyr.summarise.inform = FALSE)

# ---- database connection --------------------------------------------
# Password comes from the PGPASSWORD environment variable if it is set,
# so nobody has to type their password into the script.
DB <- list(
  dbname   = "dream_homes",
  host     = "localhost",
  port     = 5432,
  user     = "postgres",
  password = Sys.getenv("PGPASSWORD", "postgres")
)
# "RPostgreSQL" (the package used in class) or "RPostgres" (newer). Both work
# with the same DBI code; only the line that opens the connection changes.
DB_DRIVER <- "RPostgreSQL"

# ---- folders --------------------------------------------------------
RAW_DIR    <- "data/raw"      # downloads go here, file names as in README
LOOKUP_DIR <- "data/lookup"   # small hand-made lookup tables
CLEAN_DIR  <- "data/clean"    # output of 01
STAGED_DIR <- "data/staged"   # output of 02 and 03
OUT_DIR    <- "output"        # rejected rows, load log, row counts
for (d in c(CLEAN_DIR, STAGED_DIR, OUT_DIR)) dir.create(d, showWarnings = FALSE, recursive = TRUE)

# ---- data choices ---------------------------------------------------
SEED            <- 5310       # same random sample data every run
LOAD_DATE       <- as.Date("2026-12-14")   # "today" for statuses (past vs. future)
N_REAL_SALES    <- 250        # real NYC sales that become Dream Homes deals
N_EXTRA_LISTINGS <- 30        # real NYC homes used as current (unsold) listings
N_RENTAL_BLDGS  <- 40         # real NYC rental buildings we lease units in
MIN_SALE_PRICE  <- 10000      # below this = family transfer, not a market sale
RENT_MONTHS     <- 12         # average the last 12 months of StreetEasy rents

# Put a few broken rows into the sample data on purpose, to show that the
# business-rule checks catch them and write them to output/rejected_rows.csv.
# Set to FALSE for the final load.
INJECT_TEST_ERRORS <- FALSE

# Path to the Checkpoint 3 schema, used by the README instructions
SCHEMA_FILE <- "../cp3/dream_homes_schema.sql"
