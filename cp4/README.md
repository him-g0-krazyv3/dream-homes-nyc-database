# Checkpoint 4: data load scripts (R)

## What you need
- PostgreSQL with a database called `dream_homes`
- R packages: DBI, RPostgreSQL (or RPostgres), readxl, readr, dplyr, tidyr, stringr, lubridate
  `install.packages(c("DBI", "RPostgreSQL", "readxl", "readr", "dplyr", "tidyr", "stringr", "lubridate"))`

## Steps
1. Run `../cp3/dream_homes_schema.sql` on `dream_homes` (pgAdmin Query Tool or psql). This creates the 40 tables.
2. Download the real data into `data/raw/`, using these file names:
   - Rolling Sales, the 5 borough Excel files: `rollingsales_manhattan.xlsx`, `rollingsales_bronx.xlsx`, `rollingsales_brooklyn.xlsx`, `rollingsales_queens.xlsx`, `rollingsales_statenisland.xlsx`
   - StreetEasy Data Dashboard, "Median Asking Rent" for Studio, 1 Bedroom, 2 Bedroom and 3+ Bedroom: `medianAskingRent_Studio.csv`, `medianAskingRent_OneBd.csv`, `medianAskingRent_TwoBd.csv`, `medianAskingRent_ThreePlusBd.csv`
   - NYC Open Data 8b6c-7uty (Export > CSV): `doe_high_school_directory.csv`
3. Check the settings in `R/00_config.R`: database name, user, and password. The password comes from the PGPASSWORD environment variable, or the default in the file.
4. Open R in this folder and run `source("run_all.R")`, or run `Rscript run_all.R` in a terminal.

You can run it again at any time. It empties the tables first and loads everything in one transaction.

## Output
- `output/rejected_rows.csv`: every row we dropped, with the stage, table, reason and row key
- `output/row_counts.csv`: rows in each table after the load
- `output/load_log.txt`: what was loaded
- `output/preview_v_*.csv`: the first look at the three report views

## Before the final load
- `INJECT_TEST_ERRORS` in `00_config.R` adds 5 broken rows on purpose, to show the rule checks working. Set it to FALSE for the real load.
- If a city neighborhood name doesn't match StreetEasy, step 1 prints it. Add the name to `data/lookup/neighborhood_crosswalk.csv`.
- Set `LOAD_DATE` in `00_config.R` to the day you download the data. Sales after that date are treated as errors.
- If `data/raw/` holds **stand-in test files** (made-up rows in the same layout as the real downloads, made by `tools/make_stand_in_raw_files.R`), replace them with the real downloads. Any files in `output/` came from a test run on those stand-in files.
