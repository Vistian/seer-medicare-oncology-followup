#!/usr/bin/env Rscript

suppressPackageStartupMessages({
  library(DBI)
  library(RPostgres)
  library(dplyr)
})

message("Starting dry-run sanity check (read-only)...")

# Connect using environment variables only (no hardcoded defaults)
con <- dbConnect(
  RPostgres::Postgres(),
  dbname   = Sys.getenv("SEER_DB_NAME"),
  host     = Sys.getenv("SEER_DB_HOST", "localhost"),
  port     = as.integer(Sys.getenv("SEER_DB_PORT", "5432")),
  user     = Sys.getenv("SEER_DB_USER"),
  password = Sys.getenv("SEER_DB_PASSWORD")
)

on.exit(try(dbDisconnect(con), silent = TRUE))

safe_query <- function(sql) {
  tryCatch(dbGetQuery(con, sql), error = function(e) {
    message("Query failed: ", conditionMessage(e))
    NULL
  })
}

tbl <- "seer_follow_up.post_treatment_encounters"

# 1) Total rows
res_total <- safe_query(sprintf("SELECT COUNT(*) AS n FROM %s", tbl))
if (!is.null(res_total)) {
  n_total <- res_total$n[1]
  message(sprintf("Total encounters: %s", format(n_total, big.mark=",")))
} else {
  n_total <- NA_real_
}

# 2) Date range
res_dates <- safe_query(sprintf("SELECT MIN(encounter_date) AS min_date, MAX(encounter_date) AS max_date FROM %s", tbl))
if (!is.null(res_dates)) {
  message(sprintf("Encounter date range: %s to %s", res_dates$min_date[1], res_dates$max_date[1]))
}

# 3) Specialty distribution (expects specialty_group_id)
res_spec <- safe_query(sprintf(
  "SELECT specialty_group_id, COUNT(*) AS n FROM %s GROUP BY 1 ORDER BY 1",
  tbl
))
if (!is.null(res_spec)) {
  message("Specialty distribution (specialty_group_id => count):")
  for (i in seq_len(nrow(res_spec))) {
    message(sprintf("  %s => %s", res_spec$specialty_group_id[i], format(res_spec$n[i], big.mark=",")))
  }
} else {
  message("specialty_group_id not found or query failed.")
}

# 3b) Interim follow-up distribution
res_interim <- safe_query(sprintf(
  "SELECT is_interim_followup, COUNT(*) AS n FROM %s GROUP BY 1 ORDER BY 1",
  tbl
))
if (!is.null(res_interim)) {
  message("Interim follow-up distribution (is_interim_followup => count):")
  for (i in seq_len(nrow(res_interim))) {
    message(sprintf("  %s => %s", res_interim$is_interim_followup[i], format(res_interim$n[i], big.mark=",")))
  }
}

# 4) Prostate cancer diagnosis filter proportion
codes <- c('185','C61','V1046','Z8546')
in_list <- paste0("('", paste(codes, collapse = "','"), "')")
icd_cols <- paste0("icd_dgns_cd", 1:12)
or_clauses <- paste(sprintf("(REPLACE(UPPER(%s), '.', '') IN %s)", icd_cols, in_list), collapse = " OR ")
sql_pc <- sprintf("SELECT COUNT(*) AS n_pc FROM %s WHERE %s", tbl, or_clauses)
res_pc <- safe_query(sql_pc)
if (!is.null(res_pc) && !is.na(n_total)) {
  pct <- 100 * (res_pc$n_pc[1] / n_total)
  message(sprintf("Encounters with prostate-cancer dx codes: %s (%.1f%%)", format(res_pc$n_pc[1], big.mark=","), pct))
}

# 5) E&M membership sanity check (should be zero not-in-reference if ETL is correct)
sql_not_em <- sprintf(
  "SELECT COUNT(*) AS n_not_em FROM %s e LEFT JOIN seer_follow_up.em_codes c ON e.cpt_code = c.cpt_code WHERE c.cpt_code IS NULL",
  tbl
)
res_not_em <- safe_query(sql_not_em)
if (!is.null(res_not_em)) {
  message(sprintf("Encounters NOT in E&M reference: %s", format(res_not_em$n_not_em[1], big.mark=",")))
}

# 6) Distinct CPT codes
res_cpt <- safe_query(sprintf("SELECT COUNT(DISTINCT cpt_code) AS n_cpt FROM %s", tbl))
if (!is.null(res_cpt)) {
  message(sprintf("Distinct CPT codes present: %s", format(res_cpt$n_cpt[1], big.mark=",")))
}

message("Dry-run sanity check complete.")
