# =====================================================================
# run_analytics.R  -  run the 12 analytical procedures from R
# Dream Homes NYC, APAN 5310 final project
# Reads sql/dream_homes_analytics.sql, runs each "-- Qn:" block with a
# read-only login, and saves every result to results/qn.csv.
# Run from the final folder:  Rscript R/run_analytics.R
# =====================================================================
library(DBI)
con <- dbConnect(RPostgreSQL::PostgreSQL(), dbname = "dream_homes",
                 host = "localhost", port = 5432, user = "analyst_demo",
                 password = Sys.getenv("PGPASSWORD", "analyst_demo"))
on.exit(dbDisconnect(con))

sql    <- paste(readLines("sql/dream_homes_analytics.sql"), collapse = "\n")
blocks <- strsplit(sql, "\n(?=-- Q[0-9]+:)", perl = TRUE)[[1]]
blocks <- blocks[grepl("^-- Q[0-9]+:", blocks)]
dir.create("results", showWarnings = FALSE)

for (b in blocks) {
  q   <- sub("^-- (Q[0-9]+):.*", "\\1", strsplit(b, "\n")[[1]][1])
  res <- dbGetQuery(con, b)
  write.csv(res, file.path("results", paste0(tolower(q), ".csv")), row.names = FALSE)
  cat(sprintf("%-4s %3d rows\n", q, nrow(res)))
}
