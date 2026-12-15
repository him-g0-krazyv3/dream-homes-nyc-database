# =====================================================================
# run_all.R  -  Dream Homes NYC data load (APAN 5310, Checkpoint 4)
# Runs the whole pipeline from raw files to a loaded database.
# Run from the cp4 folder:  Rscript run_all.R   (or Source in RStudio)
# =====================================================================
source("R/00_config.R")
source("R/helpers.R")

cat("\n== 1. Read and clean the public data ==\n")
source("R/01_clean_real_data.R")
cat("\n== 2. Build sample data for the other tables ==\n")
source("R/02_make_sample_data.R")
cat("\n== 3. Check business rules ==\n")
source("R/03_check_rules.R")
cat("\n== 4. Load PostgreSQL (one transaction) ==\n")
source("R/04_load_database.R")
