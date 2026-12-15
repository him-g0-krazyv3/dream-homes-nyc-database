# =====================================================================
# helpers.R  -  small functions used by the other scripts
# =====================================================================

# ---------- cleaning ----------
# Trim spaces; treat "", "-", "N/A" as missing
clean_text <- function(x) {
  x <- str_squish(as.character(x))
  x[x %in% c("", "-", "NA", "N/A", "n/a")] <- NA
  x
}

clean_email <- function(x) tolower(clean_text(x))

# Keep digits only; drop a leading US "1"; anything that is not 10 digits -> NA
clean_phone <- function(x) {
  d <- gsub("[^0-9]", "", as.character(x))
  d <- ifelse(nchar(d) == 11 & substr(d, 1, 1) == "1", substr(d, 2, 11), d)
  ifelse(nchar(d) == 10, d, NA_character_)
}

# "$1,250,000" -> 1250000
clean_money <- function(x) suppressWarnings(as.numeric(gsub("[$, ]", "", as.character(x))))

clean_number <- function(x) {
  v <- suppressWarnings(as.numeric(gsub(",", "", as.character(x))))
  ifelse(!is.na(v) & v == 0, NA, v)     # 0 sqft / 0 year built means "unknown"
}

# ZIP codes: keep 5 digits, put back a lost leading zero (7302 -> 07302)
clean_zip <- function(x) {
  z <- gsub("[^0-9]", "", substr(as.character(x), 1, 5))
  z <- ifelse(nchar(z) %in% 3:4, str_pad(z, 5, pad = "0"), z)
  ifelse(grepl("^[0-9]{5}$", z) & z != "00000", z, NA_character_)
}

# Excel dates arrive as serial numbers ("46023") when read as text;
# CSV dates arrive as "12/05/2026" or "2026-12-05".
clean_date <- function(x) {
  x <- clean_text(x)
  num <- suppressWarnings(as.numeric(x))
  out <- as.Date(num, origin = "1899-12-30")
  txt <- is.na(num) & !is.na(x)
  if (any(txt)) out[txt] <- as.Date(parse_date_time(x[txt], c("mdy", "ymd", "ymd HMS", "mdy HMS"), quiet = TRUE))
  out
}

# Title case that keeps "54th" and "St." readable
nice_case <- function(x) str_to_title(clean_text(x))

# ---------- rejected-row log ----------
.rejects <- new.env()
.rejects$rows <- list()

# Record rows that we drop, with the reason. key_cols are the columns that
# identify the row in the file (e.g. address + unit), so we can find it later.
log_reject <- function(df, stage, table, reason, key_cols) {
  if (is.null(df) || nrow(df) == 0) return(invisible(NULL))
  key <- do.call(paste, c(lapply(df[key_cols], as.character), sep = " | "))
  .rejects$rows[[length(.rejects$rows) + 1]] <- tibble(
    stage = stage, table_name = table, reason = reason, row_key = key)
  invisible(NULL)
}

# Split df into rows that pass `ok` and rows that fail; failing rows are logged.
keep_if <- function(df, ok, stage, table, reason, key_cols) {
  ok[is.na(ok)] <- FALSE
  log_reject(df[!ok, , drop = FALSE], stage, table, reason, key_cols)
  df[ok, , drop = FALSE]
}

write_rejects <- function(path = file.path(OUT_DIR, "rejected_rows.csv")) {
  all <- bind_rows(.rejects$rows)
  if (nrow(all) == 0) all <- tibble(stage = character(), table_name = character(),
                                    reason = character(), row_key = character())
  write_csv(all, path)
  all
}

# ---------- database ----------
connect_db <- function() {
  drv <- if (DB_DRIVER == "RPostgres") RPostgres::Postgres() else RPostgreSQL::PostgreSQL()
  dbConnect(drv, dbname = DB$dbname, host = DB$host, port = DB$port,
            user = DB$user, password = DB$password)
}

# Turn every column into text the way PostgreSQL expects it.
# Quoted text is cast to the column's type by PostgreSQL (e.g. '2026-01-05'
# into a date column), so one function works for every table.
as_sql_text <- function(df) {
  as.data.frame(lapply(df, function(col) {
    if (is.logical(col)) ifelse(col, "true", "false")
    else if (inherits(col, "Date")) format(col, "%Y-%m-%d")
    else if (inherits(col, "POSIXct")) format(col, "%Y-%m-%d %H:%M:%S")
    else if (is.numeric(col)) ifelse(is.na(col), NA_character_,
                                     vapply(col, function(v) format(v, scientific = FALSE,
                                                                    trim = TRUE, digits = 15), ""))
    else as.character(col)
  }), stringsAsFactors = FALSE)
}

# Insert a data frame into a table, 500 rows per INSERT statement.
# If id_col is given, the statement ends in RETURNING id_col, and the new
# SERIAL ids are returned in the same order as the rows of df. (Inside one
# INSERT ... VALUES, rows get their sequence numbers in the order they are
# listed, so sorting the returned ids lines them up with our rows.)
insert_rows <- function(con, table, df, id_col = NULL, chunk = 500) {
  if (nrow(df) == 0) return(integer(0))
  df <- as_sql_text(df)
  ids <- integer(0)
  groups <- split(seq_len(nrow(df)), ceiling(seq_len(nrow(df)) / chunk))
  for (g in groups) {
    sql <- sqlAppendTable(con, table, df[g, , drop = FALSE], row.names = FALSE)
    if (is.null(id_col)) {
      dbExecute(con, sql)
    } else {
      res <- dbGetQuery(con, paste(sql, "RETURNING", id_col))
      # RPostgreSQL turns some SQL errors into warnings, so check the result
      if (is.null(res) || nrow(res) != length(g)) stop("INSERT into ", table, " failed")
      ids <- c(ids, sort(as.integer(res[[1]])))
    }
  }
  ids
}

# Look up the new database id for each temporary key.
# e.g. key_to_id(listing$agent_key, agent$emp_key, agent$employee_id)
key_to_id <- function(keys, parent_keys, parent_ids) {
  out <- parent_ids[match(keys, parent_keys)]
  missing <- !is.na(keys) & is.na(out)
  if (any(missing)) stop("No parent id for key(s): ", paste(head(keys[missing]), collapse = ", "))
  out
}
