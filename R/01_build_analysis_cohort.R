# ==============================================================================
# 01_build_analysis_cohort.R
#
# Description:
# This script builds the final analysis cohort for the prostate cancer follow-up
# study. It starts by loading the pre-built `post_treatment_encounters` table,
# filters for prostate cancer-specific visits, and then merges this with a
# processed patient cohort to apply detailed inclusion/exclusion criteria.
#
# CHECKLIST (September 2025 context alignment):
# - Load encounters from `seer_follow_up.post_treatment_encounters`.
# - Keep ONLY E&M encounters (assumed pre-filtered by SQL ETL).
# - Filter encounters to prostate cancer-related visits via icd_dgns_cd1–12
#   using normalized codes (uppercase, no decimals): 185, C61, V1046, Z8546.
# - Use `specialty_group_id` for Urology (=1) vs Oncology (=2) comparisons.
# - Compute comorbidity indices using CSV at
#   `/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052824_comorbidities.csv`.
# - Include Year1 vs Remainder windows and summary outputs + nonparametric tests.
# ==============================================================================

# 1. LOAD PACKAGES
# ==============================================================================
# install.packages(c("DBI", "RPostgres", "dplyr", "lubridate", "stringr", "ggplot2", "tidyr", "patchwork", "knitr")) # Uncomment if you need to install packages
library(DBI)
library(RPostgres)
library(dplyr)
library(lubridate)
library(stringr)
library(ggplot2)
library(tidyr)
library(patchwork)
library(knitr)


# 2. DATABASE CONNECTION
# ==============================================================================
# Database connection setup using environment variables for security
con <- dbConnect(RPostgres::Postgres(),
                 dbname = Sys.getenv("SEER_DB_NAME", "mcarlisle"),
                 host = Sys.getenv("SEER_DB_HOST", "localhost"),
                 port = as.integer(Sys.getenv("SEER_DB_PORT", "5432")),
                 user = Sys.getenv("SEER_DB_USER", "mcarlisle"),
                 password = Sys.getenv("SEER_DB_PASSWORD", "K7nshin77"))


# 3. LOAD AND PRE-PROCESS ENCOUNTER DATA
# ==============================================================================
# Load all post-treatment encounters from the database
cat("Loading post_treatment_encounters from the database...\n")
encounters <- dbGetQuery(con, "SELECT * FROM seer_follow_up.post_treatment_encounters")
cat("Initial encounters loaded:", nrow(encounters), "rows.\n")

# Define Prostate Cancer related ICD codes (without decimals)
prostate_cancer_icd_codes <- c(
  "185",    # ICD-9-CM: Malignant neoplasm of prostate
  "C61",    # ICD-10-CM: Malignant neoplasm of prostate
  "V1046",  # ICD-9-CM: Personal history of malignant neoplasm of prostate
  "Z8546"   # ICD-10-CM: Personal history of malignant neoplasm of prostate
)

# Normalize ICD diagnosis fields (uppercase, trim, remove periods), then filter
cat("Filtering encounters for prostate cancer-specific diagnoses...\n")
initial_encounter_rows <- nrow(encounters)
encounters <- encounters %>%
  mutate(across(starts_with("icd_dgns_cd"), ~ {
    x <- as.character(.)
    x <- toupper(trimws(x))
    x[x %in% c("NA", "")] <- NA_character_
    gsub("\\.", "", x)
  })) %>%
  mutate(is_prostate_cancer_visit = rowSums(across(starts_with("icd_dgns_cd"), ~ . %in% prostate_cancer_icd_codes), na.rm = TRUE) > 0) %>%
  filter(is_prostate_cancer_visit)
removed_non_pc <- initial_encounter_rows - nrow(encounters)
cat(initial_encounter_rows - nrow(encounters), "non-prostate cancer related encounters removed.\n")
cat("Remaining encounters after PC filter:", nrow(encounters), "rows.\n")

# Remove interim follow-up encounters (between courses of therapy)
cat("Removing interim follow-up encounters...\n")
before_interim <- nrow(encounters)
encounters <- encounters %>% filter(is_interim_followup == 0)
cat(before_interim - nrow(encounters), "interim encounters removed.\n")
cat("Remaining encounters for analysis:", nrow(encounters), "rows.\n")


# 4. LOAD AND PROCESS PATIENT COHORT DATA
# ==============================================================================
# Load the main treated patient cohort from the database to begin filtering/feature engineering
cat("Loading treated_cancer_cohort for patient-level processing...\n")
patient_cohort <- dbGetQuery(con, "SELECT * FROM seer_follow_up.treated_cancer_cohort")
cat("Data loaded successfully.", nrow(patient_cohort), "rows read.\n")


# This section mirrors the initial steps in endoscopic_complications_analysis.R

# Remove patients from registries with no staging info
cat("Filtering out registries with no staging info...\n")
initial_rows <- nrow(patient_cohort)
patient_cohort <- patient_cohort %>%
  filter(!(seer_registry %in% c(61, 62, 63)))
cat(initial_rows - nrow(patient_cohort), "rows removed.\n")

# Create date columns from month/year parts
cat("Processing date columns...\n")
patient_cohort$first_hmo_enrollment_date <- as.Date(paste(patient_cohort$first_hmo_enrollment_yr, 
                                                          patient_cohort$first_hmo_enrollment_month, 
                                                          "01", sep="-"), "%Y-%m-%d")

patient_cohort$first_medicare_nonenrollment_date <- as.Date(paste(patient_cohort$first_medicare_nonenrollment_yr, 
                                                                  patient_cohort$first_medicare_nonenrollment_month, 
                                                                  "01", sep="-"), "%Y-%m-%d")

patient_cohort$prostate_cancer_diagnosis_date <- as.Date(paste(patient_cohort$year_of_diagnosis, 
                                                               patient_cohort$month_of_diagnosis_recode, 
                                                               "01", sep="-"), "%Y-%m-%d")

# Convert treatment date columns from character to Date type
# (Assuming they are loaded as character strings from the DB)
patient_cohort$treatment_ind_rp_date <- as.Date(patient_cohort$treatment_ind_rp_date)
patient_cohort$treatment_ind_ebrt_date <- as.Date(patient_cohort$treatment_ind_ebrt_date)
patient_cohort$treatment_ind_bt_date <- as.Date(patient_cohort$treatment_ind_bt_date)
cat("Date columns processed.\n")


# --- Apply Staging and Grading Logic from recode_stage_grade.R ---
cat("Applying cancer stage and grade logic from recode_stage_grade.R...\n")
source("R/recode_stage_grade.R")
cat("Staging and grading logic complete.\n")

# Stage and grade recodes to harmonize categories
patient_cohort <- patient_cohort %>%
  mutate(
    tstage_recode = dplyr::case_when(
      tstage %in% c("Unknown") ~ "Unknown",
      tstage == "1" ~ "1",
      tstage == "2x" ~ "2x",
      tstage == "2y" ~ "2y",
      tstage == "2z" ~ "2z",
      tstage %in% c("3", "4") ~ "3 or 4",
      TRUE ~ NA_character_
    ),
    grade_recode = dplyr::case_when(
      grade == 1 ~ "1",
      grade == 2 ~ "2",
      grade %in% c(3, 4) ~ "3 or 4",
      grade %in% c(6, 9) ~ "Unknown",
      TRUE ~ NA_character_
    )
  )


# Re-classifies pathological stages as "Unknown" since this would not be known prior to surgery
patient_cohort$tstage[patient_cohort$tstage == "Pathological stage"] <- "Unknown"
patient_cohort$met[patient_cohort$met == "Pathological stage"] <- "Unknown"
patient_cohort$metastatic[patient_cohort$metastatic == "Pathological stage"] <- "Unknown"


# --- Process Treatment and Date Variables ---
cat("Processing treatment variables...\n")

# Calculate the difference in days from diagnosis date to treatment dates
patient_cohort$days_to_rp <- as.numeric(patient_cohort$treatment_ind_rp_date - patient_cohort$prostate_cancer_diagnosis_date)
patient_cohort$days_to_ebrt <- as.numeric(patient_cohort$treatment_ind_ebrt_date - patient_cohort$prostate_cancer_diagnosis_date)
patient_cohort$days_to_bt <- as.numeric(patient_cohort$treatment_ind_bt_date - patient_cohort$prostate_cancer_diagnosis_date)

# Set treatment indicators to 0 if the days to treatment exceed 365 
# Note: We are intentionally not processing treatment_ind_focal, as it is not part of this project's cohort.
patient_cohort$treatment_ind_rp[patient_cohort$days_to_rp > 365] <- 0
patient_cohort$treatment_ind_ebrt[patient_cohort$days_to_ebrt > 365] <- 0
patient_cohort$treatment_ind_bt[patient_cohort$days_to_bt > 365] <- 0

# Now set dates to NA if the days to treatment exceed 365
patient_cohort$treatment_ind_rp_date[patient_cohort$days_to_rp > 365] <- NA
patient_cohort$treatment_ind_ebrt_date[patient_cohort$days_to_ebrt > 365] <- NA
patient_cohort$treatment_ind_bt_date[patient_cohort$days_to_bt > 365] <- NA

# Define the treatment groups
patient_cohort$treatment_group <- NA

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) &
                           (patient_cohort$treatment_ind_bt == 0) &
                           (patient_cohort$treatment_ind_rp == 0)] <- "EBRT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 0) &
                           (patient_cohort$treatment_ind_bt == 1) &
                           (patient_cohort$treatment_ind_rp == 0)] <- "BT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) &
                           (patient_cohort$treatment_ind_bt == 1) &
                           (patient_cohort$treatment_ind_rp == 0)] <- "BT+EBRT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 0) &
                           (patient_cohort$treatment_ind_bt == 0) &
                           (patient_cohort$treatment_ind_rp == 1)] <- "RP"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) &
                           (patient_cohort$treatment_ind_bt == 0) &
                           (patient_cohort$treatment_ind_rp == 1)] <- "RP+EBRT"

# First treatment is the index date for treated patients - UPDATED to use pmax for latest date
patient_cohort$treatment_date <- NA
patient_cohort$treatment_date <- do.call(pmax, c(patient_cohort[c("treatment_ind_rp_date", 
                                                      "treatment_ind_ebrt_date", 
                                                      "treatment_ind_bt_date")],
                                         na.rm = TRUE))

## For RP+EBRT, use RP as treatment date 
patient_cohort <- patient_cohort %>%
  mutate(treatment_date = if_else(treatment_group == "RP+EBRT",
                                  treatment_ind_rp_date,
                                  treatment_date))

cat("Screening for untreated and atypical treatment groups...\n")

# Exclude any residual untreated rows (all indicators == 0)
all_treatments_zero <- with(patient_cohort, 
                            (treatment_ind_rp == 0) &
                              (treatment_ind_ebrt == 0) &
                              (treatment_ind_bt == 0))
patient_cohort_untreated <- patient_cohort[all_treatments_zero, ]
patient_cohort <- patient_cohort[!all_treatments_zero, ]

# Exclude atypical/uncategorized treatment combinations (treatment_group is NA)
non_categorized <- is.na(patient_cohort$treatment_group)
patient_cohort_atypical_treatment <- patient_cohort[non_categorized, ]
patient_cohort <- patient_cohort[!non_categorized, ]

# Keep only expected groups for clarity
expected_groups <- c("RP", "EBRT", "BT", "BT+EBRT", "RP+EBRT")
patient_cohort <- dplyr::filter(patient_cohort, treatment_group %in% expected_groups)

# Define analysis_group for reporting: RP, Radiation (EBRT/BT/BT+EBRT), RP+EBRT
patient_cohort <- patient_cohort %>%
  mutate(
    analysis_group = dplyr::case_when(
      treatment_group == "RP" ~ "RP",
      treatment_group %in% c("EBRT", "BT", "BT+EBRT") ~ "Radiation",
      treatment_group == "RP+EBRT" ~ "RP+EBRT",
      TRUE ~ NA_character_
    ),
    analysis_group = factor(analysis_group, levels = c("RP", "Radiation", "RP+EBRT"))
  ) %>%
  filter(!is.na(analysis_group))

cat("Treatment screening complete. Remaining:", nrow(patient_cohort), "rows.\n")
cat("Treatment variables processed.\n")
# --- End of Treatment Processing ---


# --- Process Clinical Event and Censor Dates ---
cat("Processing clinical event and censor dates...\n")

# Create date of death from month and year
patient_cohort$seer_date_of_death <- as.Date(paste(patient_cohort$seer_date_of_death_year, 
                                             patient_cohort$seer_date_of_death_month, 
                                             "01", sep="-"), "%Y-%m-%d")

# Convert subsequent pelvic cancer diagnosis variable to Date
patient_cohort$pelvic_cancer_diag_date <- as.Date(patient_cohort$pelvic_cancer_diag_date, "%Y-%m-%d")
patient_cohort$pelvic_cancer_diag_date <- ifelse(patient_cohort$pelvic_cancer_diag_date == "", NA, patient_cohort$pelvic_cancer_diag_date)

# Convert retreatment variable to Date
patient_cohort$retreatment_date <- as.Date(patient_cohort$retreatment_date, "%Y-%m-%d")
patient_cohort$retreatment_type <- ifelse(patient_cohort$retreatment_type == "", NA, patient_cohort$retreatment_type)

# Identify patients whose retreatment occurred before treatment, save them, and remove them from the main cohort
patient_cohort_retreatment_before_treatment <- patient_cohort[!is.na(patient_cohort$retreatment_date) & (patient_cohort$retreatment_date - patient_cohort$treatment_date <= 0), ]
patient_cohort <- patient_cohort[is.na(patient_cohort$retreatment_date) | (patient_cohort$retreatment_date - patient_cohort$treatment_date > 0), ]

# Convert chemotherapy variable to date
patient_cohort$chemo_treatment_date <- as.Date(patient_cohort$chemo_treatment_date)
patient_cohort$chemo_treatment_date <- ifelse(patient_cohort$chemo_treatment_date == "", NA, patient_cohort$chemo_treatment_date)

# ADT treatment outside of 36 months is considered censoring
patient_cohort$adt_treatment_date <- as.Date(patient_cohort$adt_treatment_date)
patient_cohort$adt_treatment_date <- ifelse(is.na(patient_cohort$adt_treatment_date) | 
                                        patient_cohort$adt_treatment_date <= (patient_cohort$treatment_date + months(36)), 
                                      NA, 
                                      patient_cohort$adt_treatment_date)

# Calculate the earliest censor date
patient_cohort$earliest_censored_date <- pmin(patient_cohort$first_hmo_enrollment_date, 
                                        patient_cohort$seer_date_of_death, 
                                        patient_cohort$retreatment_date, 
                                        patient_cohort$first_medicare_nonenrollment_date,
                                        patient_cohort$pelvic_cancer_diag_date, 
                                        patient_cohort$chemo_treatment_date,
                                        patient_cohort$adt_treatment_date,
                                        na.rm = TRUE)

cat("Clinical event and censor dates processed.\n")
# --- End of Clinical Event and Censor Date Processing ---


# --- Process Race and Ethnicity ---
cat("Processing race and ethnicity variables...\n")

# Prefer robust computed race logic if required columns exist; otherwise fall back to simple mapping
race_cols <- c("ihs_link", "rti_race_cd", "race_recode_w_b_ai_api", "origin_recode_nhia_hispanic_nonhisp")
if (all(race_cols %in% names(patient_cohort))) {
  patient_cohort$computed_race_cd <- ifelse(patient_cohort$ihs_link == 1, 6, patient_cohort$rti_race_cd)
  patient_cohort$computed_race_cd <- ifelse(
    patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api == 1,
    1,
    patient_cohort$computed_race_cd
  )
  patient_cohort$computed_race_cd <- ifelse(
    patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api == 2,
    2,
    patient_cohort$computed_race_cd
  )
  patient_cohort$computed_race_cd <- ifelse(
    patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api == 3,
    6,
    patient_cohort$computed_race_cd
  )
  patient_cohort$computed_race_cd <- ifelse(
    patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api == 4,
    4,
    patient_cohort$computed_race_cd
  )
  patient_cohort$computed_race_cd <- ifelse(
    patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api %in% c(7, 9) &
      patient_cohort$origin_recode_nhia_hispanic_nonhisp == 1,
    5,
    patient_cohort$computed_race_cd
  )
  patient_cohort$computed_race_cd[patient_cohort$computed_race_cd == 3] <- 0
  patient_cohort$computed_race_cd <- factor(patient_cohort$computed_race_cd,
                                            levels = c(0, 1, 2, 4, 5, 6),
                                            labels = c("Unknown",
                                                       "Non-Hispanic White",
                                                       "Black",
                                                       "Asian/Pacific Islander",
                                                       "Hispanic",
                                                       "American Indian/Alaska Native"))
  # Save and drop Unknowns
  patient_cohort_unknown_race <- patient_cohort %>% dplyr::filter(computed_race_cd == "Unknown")
  patient_cohort <- droplevels(subset(patient_cohort, computed_race_cd != "Unknown"))
  cat("Race distribution after coding:\n")
  print(table(patient_cohort$computed_race_cd))
  patient_cohort$race_recode <- patient_cohort$computed_race_cd
} else {
  # Fallback simple mapping if robust fields absent
  patient_cohort$race_recode <- NA
  if ("race_ethnicity" %in% names(patient_cohort)) {
    patient_cohort$race_recode[patient_cohort$race_ethnicity %in% c(1, 3, 4, 5)] <- "White"
    patient_cohort$race_recode[patient_cohort$race_ethnicity == 2] <- "Black"
    patient_cohort$race_recode[patient_cohort$race_ethnicity == 6] <- "Asian"
    patient_cohort$race_recode[patient_cohort$race_ethnicity == 7] <- "Hispanic"
    patient_cohort$race_recode[patient_cohort$race_ethnicity %in% c(8, 9, 99)] <- "Other"
  }
}

cat("Race and ethnicity variables processed.\n")
# --- End of Race and Ethnicity Processing ---


# --- Process Age ---
cat("Processing age variables...\n")

# Ensure year_of_birth exists (derive from date_of_birth if needed)
if (!"year_of_birth" %in% names(patient_cohort) && "date_of_birth" %in% names(patient_cohort)) {
  patient_cohort$year_of_birth <- lubridate::year(patient_cohort$date_of_birth)
}

# Coerce year_of_birth to integer to match original expectation
patient_cohort$year_of_birth <- as.integer(patient_cohort$year_of_birth)

# Age at diagnosis and treatment (year-based), plus categories
patient_cohort <- patient_cohort %>%
  mutate(
    year_of_diagnosis = year(prostate_cancer_diagnosis_date),
    age_at_diagnosis = year_of_diagnosis - year_of_birth,
    year_of_treatment = year(treatment_date),
    age_at_treatment = year_of_treatment - year_of_birth,
    age_category = case_when(
      age_at_treatment >= 65 & age_at_treatment <= 69 ~ "65-69",
      age_at_treatment >= 70 & age_at_treatment <= 74 ~ "70-74",
      age_at_treatment >= 75 & age_at_treatment <= 79 ~ "75-79",
      age_at_treatment >= 80 ~ "80+",
      TRUE ~ "Under 65"
    )
  )

cat("Age variables processed.\n")
# --- End of Age Processing ---


# --- Medicare Integrity, ZIP Enrichment, and Comorbidities ---
cat("Applying Medicare coverage and diagnosis integrity filters...\n")

# Exclude HMO or non-enrollment prior to diagnosis
hmo_before_dx <- patient_cohort$first_hmo_enrollment_date < patient_cohort$prostate_cancer_diagnosis_date & !is.na(patient_cohort$first_hmo_enrollment_date)
patient_cohort_hmo_before_diagnosis <- patient_cohort[hmo_before_dx, ]
patient_cohort <- patient_cohort[!hmo_before_dx, ]

nonenroll_before_dx <- patient_cohort$first_medicare_nonenrollment_date < patient_cohort$prostate_cancer_diagnosis_date & !is.na(patient_cohort$first_medicare_nonenrollment_date)
patient_cohort_nonenrollment_before_diagnosis <- patient_cohort[nonenroll_before_dx, ]
patient_cohort <- patient_cohort[!nonenroll_before_dx, ]

# Age >= 66 at diagnosis
patient_cohort_younger_66 <- patient_cohort %>% dplyr::filter(!(age_at_diagnosis >= 66))
patient_cohort <- patient_cohort %>% dplyr::filter(age_at_diagnosis >= 66)

# Exclude non-cancer and in-situ
patient_cohort_noncancers <- patient_cohort %>% dplyr::filter(!(tstage != 0 & tstage != 'In situ'))
patient_cohort <- patient_cohort %>% dplyr::filter(tstage != 0 & tstage != 'In situ')

# Exclude metastatic
patient_cohort_metastatic <- patient_cohort %>% dplyr::filter(met == '1' | metastatic == '1')
patient_cohort <- patient_cohort %>% dplyr::filter(!(met == '1' | metastatic == '1'))

# Coverage and mortality checks prior to treatment
hmo_before_tx <- patient_cohort$first_hmo_enrollment_date <= patient_cohort$treatment_date & !is.na(patient_cohort$first_hmo_enrollment_date)
patient_cohort_hmo_before_treatment <- patient_cohort[hmo_before_tx, ]
patient_cohort <- patient_cohort[!hmo_before_tx, ]

nonenroll_before_tx <- patient_cohort$first_medicare_nonenrollment_date <= patient_cohort$treatment_date & !is.na(patient_cohort$first_medicare_nonenrollment_date)
patient_cohort_nonenrollment_before_treatment <- patient_cohort[nonenroll_before_tx, ]
patient_cohort <- patient_cohort[!nonenroll_before_tx, ]

died_before_tx <- patient_cohort$seer_date_of_death <= patient_cohort$treatment_date & !is.na(patient_cohort$seer_date_of_death)
patient_cohort_died_before_treatment <- patient_cohort[died_before_tx, ]
patient_cohort <- patient_cohort[!died_before_tx, ]
cat("Medicare coverage and diagnosis integrity filters applied.\n")

# ZIP enrichment (patient_zip + seer_zip) — read like the original, but avoid row-multiplication
cat("Loading ZIP-level data...\n")
patient_zip <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052524_patient_zips.csv")
seer_zip <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052524_zip_census.csv")
patient_cohort$zip_cd <- NA
filtered_patient_zip <- patient_zip[patient_zip$zip_code %in% seer_zip$zip5, ]
filtered_patient_zip <- filtered_patient_zip[filtered_patient_zip$patient_id %in% patient_cohort$patient_id, ]
filtered_patient_zip <- dplyr::left_join(filtered_patient_zip, 
                                         patient_cohort %>% dplyr::select(patient_id, year_of_diagnosis),
                                         by = "patient_id")
filtered_patient_zip <- filtered_patient_zip %>%
  dplyr::mutate(year_diff = year_of_diagnosis - bene_enrollmt_ref_yr) %>%
  dplyr::filter(year_diff >= 0) %>%
  dplyr::group_by(patient_id) %>%
  dplyr::filter(year_diff == min(year_diff)) %>%
  dplyr::ungroup()

# Attach single zip per patient
patient_cohort <- dplyr::left_join(patient_cohort, filtered_patient_zip %>% dplyr::select(patient_id, zip_code), by = "patient_id")

# Deduplicate seer_zip to a single row per zip/state to avoid expanding patient rows
if (all(c("zip_code", "state") %in% names(patient_cohort))) {
  if ("state" %in% names(seer_zip)) seer_zip$state <- as.character(seer_zip$state)
  if ("state" %in% names(patient_cohort)) patient_cohort$state <- as.character(patient_cohort$state)
  seer_zip_dedup <- seer_zip %>% dplyr::distinct(zip5, state, .keep_all = TRUE)
  patient_cohort <- dplyr::left_join(patient_cohort, seer_zip_dedup, by = c("zip_code" = "zip5", "state" = "state"))
  patient_cohort_no_zip_matched <- patient_cohort %>% dplyr::filter(is.na(zip_code))
  patient_cohort <- patient_cohort %>% dplyr::filter(!is.na(zip_code))
  if (all(c("zpmed", "zpnon") %in% names(patient_cohort))) {
    patient_cohort$household_income_quartile <- cut(patient_cohort$zpmed,
                                                    breaks = quantile(patient_cohort$zpmed, probs = 0:4/4, na.rm = TRUE),
                                                    include.lowest = TRUE,
                                                    labels = c("Q1", "Q2", "Q3", "Q4"))
    patient_cohort$hs_education_quartile <- cut(patient_cohort$zpnon,
                                                breaks = quantile(patient_cohort$zpnon, probs = 0:4/4, na.rm = TRUE),
                                                include.lowest = TRUE,
                                                labels = c("Q1", "Q2", "Q3", "Q4"))
  }
}

cat("Processing comorbidity variables from claims...\n")
charlson <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052824_comorbidities.csv", 
                     colClasses = c("claim_start_date" = "Date", "claim_end_date" = "Date"))

# Define the comorbidity identification function
identify_comorbidities <- function(df) {
  df %>%
    mutate(
      acute_mi = ifelse((icd == 9 & diagnosis_code %in% c('410')) |
                          (icd == 10 & diagnosis_code %in% c('I21', 'I22')), 1, 0),
      history_mi = ifelse((icd == 9 & diagnosis_code %in% c('412')) |
                            (icd == 10 & diagnosis_code %in% c('I252')), 1, 0),
      chf = ifelse((icd == 9 & diagnosis_code %in% c('39891','40201','40211','40291','40401','40403','40411','40413','40491','40493','428')) |
                     (icd == 9 & grepl('^425[4-9]$', diagnosis_code)) |
                     (icd == 10 & diagnosis_code %in% c('I099','I110','I130','I132','I255','I420','I43','I50','P290')) |
                     (icd == 10 & grepl('^I42[5-9]$', diagnosis_code)), 1, 0),
      pvd = ifelse((icd == 9 & diagnosis_code %in% c('0930','440','441','4471','5571','5579','V434')) |
                     (icd == 9 & grepl('443[1-9]', diagnosis_code)) |
                     (icd == 10 & diagnosis_code %in% c('I70','I71','I731','I738','I739','I771','I790','I792','K551','K558','K559','Z958','Z959')), 1, 0),
      cvd = ifelse((icd == 9 & diagnosis_code %in% c('36234')) |
                     (icd == 9 & grepl('^43[0-8]$', diagnosis_code)) |
                     (icd == 10 & diagnosis_code %in% c('G45','G46','H340','I6')), 1, 0),
      copd = ifelse((icd == 9 & diagnosis_code %in% c('4168','4169','5064','5081','5088', '490', '491', '492', '493', '494', '495', '496', '497', '498', '499', '500', '501', '502', '503', '504', '505')) |
                      (icd == 10 & diagnosis_code %in% c('I278','I279','J684','J701','J703')) |
                      (icd == 10 & grepl('^J[4-7]0$', diagnosis_code)) |
                      (icd == 10 & grepl('^J[6-7]0$', diagnosis_code)), 1, 0),
      dementia = ifelse((icd == 9 & diagnosis_code %in% c('290','2941','3312')) |
                          (icd == 10 & diagnosis_code %in% c('F051','G30','G311')) |
                          (icd == 10 & grepl('^F0[0-3]$', diagnosis_code)), 1, 0),
      paralysis = ifelse((icd == 9 & diagnosis_code %in% c('3341','342','343','3449')) |
                           (icd == 9 & grepl('^344[0-6]$', diagnosis_code)) |
                           (icd == 10 & diagnosis_code %in% c('G041','G114','G801','G802','G81','G82','G839')) |
                           (icd == 10 & grepl('^G83[0-4]$', diagnosis_code)), 1, 0),
      diabetes = ifelse((icd == 9 & diagnosis_code %in% c('2500','2501','2502','2503','2508','2509')) |
                          (icd == 10 & diagnosis_code %in% c('E100','E101','E106','E108','E109','E110','E111','E116','E118','E119','E130','E131','E136','E138','E139')), 1, 0),
      diabetes_comp = ifelse((icd == 9 & diagnosis_code %in% c('2504','2505','2506','2507')) |
                               (icd == 10 & diagnosis_code %in% c('E102','E103','E104','E105','E107','E112','E113','E114','E115','E117','E132','E133','E134','E135','E137')), 1, 0),
      renal_disease = ifelse((icd == 9 & diagnosis_code %in% c('40301','40311','40391','40402','40403','40412','40413','40492','40493','582','585','586','5880','V420','V451','V56')) |
                               (icd == 9 & grepl('^583[0-7]$', diagnosis_code)) |
                               (icd == 10 & diagnosis_code %in% c('I120','I131','N18','N19','N250','Z940','Z992')) |
                               (icd == 10 & grepl('^N03[2-7]$', diagnosis_code)) |
                               (icd == 10 & grepl('^N05[2-7]$', diagnosis_code)) |
                               (icd == 10 & grepl('^Z49[0-2]$', diagnosis_code)), 1, 0),
      mild_liver_disease = ifelse((icd == 9 & diagnosis_code %in% c('07022','07023','07032','07033','07044','07054','0706','0709','570','571','5733','5734','5738','5739','V427')) |
                                    (icd == 10 & diagnosis_code %in% c('B18','K709','K717','K73','K74','K760','K768','K769','Z944')) |
                                    (icd == 10 & grepl('^K70[0-3]$', diagnosis_code)) |
                                    (icd == 10 & grepl('^K71[3-5]$', diagnosis_code)) |
                                    (icd == 10 & grepl('^K76[2-4]$', diagnosis_code)), 1, 0),
      liver_disease = ifelse((icd == 9 & grepl('^456[0-2]$', diagnosis_code)) |
                               (icd == 9 & grepl('^572[2-8]$', diagnosis_code)) |
                               (icd == 10 & diagnosis_code %in% c('I850','I859','I864','I982','K704','K711','K721','K729','K765','K766','K767')), 1, 0),
      ulcers = ifelse((icd == 9 & grepl('^531[0-4]$', diagnosis_code)) |
                        (icd == 10 & grepl('^K2[5-8]$', diagnosis_code)), 1, 0),
      rheum_disease = ifelse((icd == 9 & diagnosis_code %in% c('4465','7148','725')) |
                               (icd == 9 & grepl('^710[0-4]$', diagnosis_code)) |
                               (icd == 9 & grepl('^714[0-2]$', diagnosis_code)) |
                               (icd == 10 & diagnosis_code %in% c('M05','M06','M315','M32','M33','M34','M351','M353','M360')), 1, 0),
      aids = ifelse((icd == 9 & diagnosis_code %in% c('042','043','044')) |
                      (icd == 10 & diagnosis_code %in% c('B20','B21','B22','B24')), 1, 0)
    )
}

# Remove rows in charlson where patient_id does not match any patient_id in patient_cohort
filtered_charlson <- charlson %>%
  filter(patient_id %in% patient_cohort$patient_id)

# Join by patient_id
patient_dates <- patient_cohort %>% dplyr::distinct(patient_id, prostate_cancer_diagnosis_date)
filtered_charlson <- filtered_charlson %>%
  left_join(patient_dates, by = "patient_id")

# Filter out when claim_start_date is not within 1 year before prostate_cancer_diagnosis_date
filtered_charlson <- filtered_charlson %>%
  filter(claim_start_date >= (prostate_cancer_diagnosis_date - 365) & claim_start_date <= prostate_cancer_diagnosis_date)

# Apply the function to identify comorbidities for each claim
filtered_charlson <- identify_comorbidities(filtered_charlson)

# All inpatient claims (medpar) count
medpar_comorbidities <- filtered_charlson %>%
  filter(claim_source == "medpar") %>%
  group_by(patient_id) %>%
  summarise(across(acute_mi:aids, max, .names = "medpar_{col}"))

# For outpatient claims (outpatient, nch) we require 2+ diagnoses >30 days apart
outpatient_nch <- filtered_charlson %>%
  filter(claim_source %in% c("outpatient", "nch")) %>%
  arrange(patient_id, claim_start_date) %>%
  group_by(patient_id) %>%
  mutate(first_claim_date = first(claim_start_date)) %>%
  # filter(claim_start_date > first_claim_date + days(30)) %>%
  summarise(across(acute_mi:aids, max, .names = "outpatient_nch_{col}"))

# Combine inpatient and outpatient claims for full comorbidities per patient_id
combined_comorbidities <- full_join(medpar_comorbidities, outpatient_nch, by = "patient_id") %>%
  mutate(across(starts_with("medpar_"), ~ coalesce(., 0))) %>%
  mutate(across(starts_with("outpatient_nch_"), ~ coalesce(., 0))) %>%
  mutate(across(starts_with("medpar_"), ~ pmax(.x, get(stringr::str_replace(cur_column(), "medpar_", "outpatient_nch_"))))) %>%
  select(patient_id, starts_with("medpar_")) %>%
  rename_with(~ stringr::str_replace(., "^medpar_", ""), starts_with("medpar_"))

# Replace NA values with 0 for comorbidities (NA means no claims were found)
comorbidity_columns <- c("acute_mi", "history_mi", "chf", "pvd", "cvd", "copd", "dementia", 
                         "paralysis", "diabetes", "diabetes_comp", "renal_disease", 
                         "mild_liver_disease", "liver_disease", "ulcers", "rheum_disease", "aids")

# Remove comorbidity columns from patient_cohort if they are present
patient_cohort <- patient_cohort %>%
  select(-any_of(comorbidity_columns))

# Add comorbidities
patient_cohort <- patient_cohort %>%
  left_join(combined_comorbidities, by = "patient_id")

# NAs to 0
patient_cohort[comorbidity_columns] <- lapply(patient_cohort[comorbidity_columns], function(x) replace(x, is.na(x), 0))

# Calculate Charlson Comorbidity Score
patient_cohort$Charlson <- with(patient_cohort, 
                          1*(acute_mi | history_mi) +
                            1*(chf) +
                            1*(pvd) +
                            1*(cvd) +
                            1*(copd) +
                            1*(dementia) +
                            2*(paralysis) +
                            1*(diabetes & !diabetes_comp) +
                            2*(diabetes_comp) +
                            2*(renal_disease) +
                            1*(mild_liver_disease & !liver_disease) +
                            3*(liver_disease) +
                            1*(ulcers) +
                            1*(rheum_disease) +
                            6*(aids)
)

# Calculate NCI Comorbidity Index
patient_cohort$NCI_index <- with(patient_cohort, 
                           0.12624*(acute_mi) +
                             0.07999*(history_mi) +
                             0.64441*(chf) +
                             0.26232*(pvd) +
                             0.27868*(cvd) +
                             0.52487*(copd) +
                             0.72219*(dementia) +
                             0.39882*(paralysis) +
                             0.29408*(diabetes | diabetes_comp) +
                             0.47010*(renal_disease) +
                             0.73803*(mild_liver_disease | liver_disease) +
                             0.07506*(ulcers) +
                             0.21905*(rheum_disease) +
                             0.58362*(aids)
)

# Categorical for Charlsom Comorbidity Index score
patient_cohort$Charlson_category <- cut(patient_cohort$Charlson, 
                                  breaks = c(-Inf, 0, 1, 2, Inf), 
                                  labels = c("0", "1", "2", "3+"), 
                                  right = TRUE)

# --- End of Comorbidities Processing ---


# 5. FINAL COHORT SELECTION
# ==============================================================================
cat("Applying final cohort selection criteria...\n")

analysis_cohort <- patient_cohort %>%
  filter(race_recode != "Other") %>%
  filter(metastatic == '0') %>%
  filter(is.na(earliest_censored_date) | earliest_censored_date > (treatment_date + months(36)))

# Ensure one row per patient to avoid downstream many-to-many joins
analysis_cohort <- analysis_cohort %>% dplyr::arrange(patient_id) %>% dplyr::distinct(patient_id, .keep_all = TRUE)

cat("Final analysis cohort created with", nrow(analysis_cohort), "patients.\n")


# 6. FOLLOW-UP ANALYSIS
# ==============================================================================
cat("\nComputing follow-up metrics using the new specialty_group_id...\n")

# End-of-study date
study_end_date <- as.Date("2019-12-31")

# The `encounters` data frame is already loaded and filtered for prostate cancer visits.
# Create a covariates table from the final patient cohort, calculating each patient's total follow-up time.
covariates <- analysis_cohort %>%
  mutate(
    followup_end = pmin(earliest_censored_date, study_end_date, na.rm = TRUE),
    followup_end = if_else(is.na(followup_end), study_end_date, followup_end),
    followup_days = as.numeric(followup_end - treatment_date),
    followup_days = if_else(followup_days < 0, 0, followup_days)
  ) %>%
  select(patient_id, treatment_group, analysis_group, treatment_date, followup_days, earliest_censored_date)

# Join the filtered encounters with the final cohort of patients.
# This ensures we only analyze encounters for patients who meet all inclusion criteria.
joined <- encounters %>%
  inner_join(covariates, by = "patient_id") %>%
  filter(!is.na(treatment_date) & !is.na(encounter_date)) %>%
  mutate(days_since = as.numeric(encounter_date - treatment_date)) %>%
  filter(days_since >= 0 & days_since <= followup_days)

# Define follow-up windows: Year 1 and the remainder of follow-up.
joined <- joined %>%
  mutate(window = dplyr::case_when(
    days_since <= 365 ~ "Year1",
    days_since > 365 ~ "Remainder",
    TRUE ~ NA_character_
  )) %>%
  filter(!is.na(window))

# Calculate visits per patient within each window, using the new specialty_group_id.
per_patient <- joined %>%
  group_by(patient_id, analysis_group, window) %>%
  summarise(
    urology_visits = sum(as.integer(specialty_group_id == 1), na.rm = TRUE),
    oncology_visits  = sum(as.integer(specialty_group_id == 2),  na.rm = TRUE),
    any_urology = as.integer(urology_visits > 0),
    any_oncology  = as.integer(oncology_visits  > 0),
    .groups = "drop"
  )

# Create the main summary table.
followup_summary <- per_patient %>%
  group_by(analysis_group, window) %>%
  summarise(
    patients = n(),
    median_urology_visits = median(urology_visits, na.rm = TRUE),
    q1_urology_visits = quantile(urology_visits, 0.25, na.rm = TRUE),
    q3_urology_visits = quantile(urology_visits, 0.75, na.rm = TRUE),
    median_oncology_visits = median(oncology_visits, na.rm = TRUE),
    q1_oncology_visits = quantile(oncology_visits, 0.25, na.rm = TRUE),
    q3_oncology_visits = quantile(oncology_visits, 0.75, na.rm = TRUE),
    pct_any_urology = 100 * mean(any_urology),
    pct_any_oncology  = 100 * mean(any_oncology),
    .groups = "drop"
  ) %>%
  arrange(analysis_group, window)

# Format the summary table for printing.
followup_summary_formatted <- followup_summary %>%
  mutate(
    urology_visits_summary = paste0(median_urology_visits, " (", q1_urology_visits, "-", q3_urology_visits, ")"),
    oncology_visits_summary = paste0(median_oncology_visits, " (", q1_oncology_visits, "-", q3_oncology_visits, ")")
  ) %>%
  select(analysis_group, window, patients, urology_visits_summary, oncology_visits_summary, pct_any_urology, pct_any_oncology)

cat("\nFollow-up summary (median visits and IQR; Year1 and remainder until censor/death/study end):\n")
print(knitr::kable(followup_summary_formatted))

# Calculate full follow-up person-year rates.
per_patient_full <- joined %>%
  group_by(patient_id, analysis_group) %>%
  summarise(
    urology_visits = sum(as.integer(specialty_group_id == 1), na.rm = TRUE),
    oncology_visits  = sum(as.integer(specialty_group_id == 2),  na.rm = TRUE),
    followup_days = max(followup_days, na.rm = TRUE),
    pyears = followup_days / 365.25,
    .groups = "drop"
  )

rate_summary <- per_patient_full %>%
  group_by(analysis_group) %>%
  summarise(
    patients = n(),
    py_total = sum(pyears, na.rm = TRUE),
    urology_rate_per_py = sum(urology_visits) / py_total,
    oncology_rate_per_py  = sum(oncology_visits)  / py_total,
    .groups = "drop"
  )

cat("\nFull follow-up rates (visits per person-year) until censor/death/study end:\n")
print(knitr::kable(rate_summary))


# 7. VISUALIZATION & ADVANCED ANALYSIS
# ==============================================================================
cat("\nGenerating visualizations and advanced analysis...\n")

# Reshape data for plotting
plot_data <- followup_summary %>%
  select(analysis_group, window, median_urology_visits, median_oncology_visits) %>%
  tidyr::pivot_longer(cols = c(median_urology_visits, median_oncology_visits),
               names_to = "specialty",
               values_to = "median_visits") %>%
  mutate(specialty = recode(specialty,
                            "median_urology_visits" = "Urology",
                            "median_oncology_visits" = "Oncology"))

# --- 7.1 Bar Charts: Median Visits by Period ---
cat("Creating bar charts for median visits...\n")

# Plot for Year 1
year1_plot <- ggplot(plot_data %>% filter(window == "Year1"),
                     aes(x = analysis_group, y = median_visits, fill = specialty)) + 
  geom_bar(stat = "identity", position = "dodge") + 
  scale_fill_brewer(palette = "Set1") + 
  labs(title = "Year 1: Median Follow-Up Visits per Patient",
       x = "Treatment Group",
       y = "Median Visits",
       fill = "Provider Specialty") + 
  theme_bw() + 
  theme(axis.text.x = element_text(angle = 45, hjust = 1))

# Plot for Remainder
remainder_plot <- ggplot(plot_data %>% filter(window == "Remainder"),
                         aes(x = analysis_group, y = median_visits, fill = specialty)) + 
  geom_bar(stat = "identity", position = "dodge") + 
  scale_fill_brewer(palette = "Set1") + 
  labs(title = "Post-Year 1: Median Follow-Up Visits per Patient",
       x = "Treatment Group",
       y = "Median Visits",
       fill = "Provider Specialty") + 
  theme_bw() + 
  theme(axis.text.x = element_text(angle = 45, hjust = 1))

# Combine and save the bar charts
bar_charts <- year1_plot + remainder_plot + plot_layout(guides = 'collect')
ggsave("output/median_visits_barcharts.png", bar_charts, width = 12, height = 6)
cat("Bar charts saved to output/median_visits_barcharts.png\n")


# --- 7.2 Line Plot: Follow-up Intensity Over Time ---
cat("Creating line plot for follow-up intensity over time...\n")

# Create yearly intervals
visits_over_time <- joined %>%
  mutate(year_since_treatment = floor(days_since / 365.25) + 1) %>%
  group_by(patient_id, analysis_group, year_since_treatment) %>%
  summarise(
    urology_visits = sum(as.integer(specialty_group_id == 1), na.rm = TRUE),
    oncology_visits = sum(as.integer(specialty_group_id == 2), na.rm = TRUE),
    .groups = "drop"
  ) %>%
  group_by(analysis_group, year_since_treatment) %>%
  summarise(
    median_urology_visits = median(urology_visits, na.rm = TRUE),
    median_oncology_visits = median(oncology_visits, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  filter(year_since_treatment <= 10) # Limit to first 10 years for clarity

# Reshape for plotting
line_plot_data <- visits_over_time %>%
  select(analysis_group, year_since_treatment, median_urology_visits, median_oncology_visits) %>%
  tidyr::pivot_longer(cols = c(median_urology_visits, median_oncology_visits),
               names_to = "specialty",
               values_to = "median_visits") %>%
  mutate(specialty = recode(specialty,
                            "median_urology_visits" = "Urology",
                            "median_oncology_visits" = "Oncology"))

# Create the line plot, faceted by treatment group
intensity_plot <- ggplot(line_plot_data, aes(x = year_since_treatment, y = median_visits, color = specialty, group = specialty)) +
  geom_line(linewidth = 1) +
  geom_point(size = 2) +
  scale_color_brewer(palette = "Set1") +
  facet_wrap(~analysis_group, scales = "free_y") +
  labs(title = "Follow-Up Visit Intensity Over Time (Urology vs. Oncology)",
       x = "Years Since Treatment",
       y = "Median Visits Per Patient in Year",
       color = "Provider Specialty") +
  theme_bw() + 
  theme(strip.text = element_text(face = "bold"))

ggsave("output/visit_intensity_over_time.png", intensity_plot, width = 12, height = 8)
cat("Line plot saved to output/visit_intensity_over_time.png\n")


# --- 7.3 Stratified Analysis ---
cat("\nRunning stratified analysis...\n")

# Function to generate a stratified rate summary
generate_stratified_summary <- function(cohort_data, encounters_data, group_var) {
  group_sym <- sym(group_var)

  # Calculate person-years for each patient in the main cohort
  patient_py <- cohort_data %>%
    select(patient_id, analysis_group, !!group_sym) %>%
    left_join(covariates %>% select(patient_id, followup_days), by = "patient_id") %>%
    mutate(pyears = followup_days / 365.25)

  # Calculate visits per patient
  patient_visits <- encounters_data %>%
    inner_join(cohort_data %>% select(patient_id), by = "patient_id") %>%
    group_by(patient_id) %>%
    summarise(
      urology_visits = sum(as.integer(specialty_group_id == 1), na.rm = TRUE),
      oncology_visits = sum(as.integer(specialty_group_id == 2), na.rm = TRUE),
      .groups = "drop"
    )

  # Join PY and visits, then calculate rates
  stratified_summary <- patient_py %>%
    inner_join(patient_visits, by = "patient_id") %>%
    group_by(analysis_group, !!group_sym) %>%
    summarise(
      patients = n(),
      py_total = sum(pyears, na.rm = TRUE),
      urology_rate_per_py = sum(urology_visits) / py_total,
      oncology_rate_per_py = sum(oncology_visits) / py_total,
      .groups = "drop"
    ) %>%
    filter(patients > 10) # Exclude very small groups for stability

  cat(paste("\n--- Follow-up Rates by", group_var, "---\n"))
  print(knitr::kable(stratified_summary, digits = 2))
  
  return(stratified_summary)
}

# Run for different stratification variables
if (exists("analysis_cohort") && exists("joined")) {
    strat_charlson <- generate_stratified_summary(analysis_cohort, joined, "Charlson_category")
    strat_age <- generate_stratified_summary(analysis_cohort, joined, "age_category")
    strat_race <- generate_stratified_summary(analysis_cohort, joined, "race_recode")
} else {
    cat("Skipping stratified analysis because required data frames are not available.\n")
}


# --- 7.4 Statistical Tests ---
cat("\nRunning statistical significance tests (non-parametric)...\n")

# 1. Wilcoxon Signed-Rank Test: Urology vs. Oncology visits within each analysis group (for Year 1)
year1_visits <- per_patient %>% filter(window == "Year1")
wilcox_results <- year1_visits %>%
  group_by(analysis_group) %>%
  summarise(
    p_value = wilcox.test(urology_visits, oncology_visits, paired = TRUE)$p.value,
    .groups = "drop"
  )

cat("\n--- Wilcoxon Signed-Rank Test: Urology vs. Oncology Visits in Year 1 ---\n")
print(knitr::kable(wilcox_results, caption = "P-values from Wilcoxon signed-rank tests comparing median visits."))

# 2. Kruskal-Wallis Test: Compare median urology visits across analysis groups
kruskal_result_urology <- kruskal.test(urology_visits ~ analysis_group, data = year1_visits)
cat("\n--- Kruskal-Wallis Test: Median Urology Visits Across Analysis Groups in Year 1 ---\n")
print(kruskal_result_urology)

# 3. Kruskal-Wallis Test: Compare median oncology visits across analysis groups
kruskal_result_oncology <- kruskal.test(oncology_visits ~ analysis_group, data = year1_visits)
cat("\n--- Kruskal-Wallis Test: Median Oncology Visits Across Analysis Groups in Year 1 ---\n")
print(kruskal_result_oncology)


# --- 7.5 Co-ordinated Care Analysis ---
cat("\nRunning co-ordinated care analysis...\n")

coordinated_care <- per_patient %>%
  filter(window == "Year1") %>%
  group_by(analysis_group) %>%
  summarise(
    total_patients = n(),
    saw_both = sum(any_urology == 1 & any_oncology == 1),
    pct_saw_both = 100 * (saw_both / total_patients),
    .groups = "drop"
  )

cat("\n--- Co-ordinated Care in Year 1 ---\n")
print(knitr::kable(coordinated_care, digits = 1, caption = "Percentage of patients seeing both a Urologist and Oncologist."))



# 8. QUICK SUMMARY PRINTS
# ==============================================================================

# --- 8.1 Follow-up Time Summary ---
follow_up_time_summary <- covariates %>%
  summarise(
    median_followup_years = median(followup_days, na.rm = TRUE) / 365.25,
    q1_followup_years = quantile(followup_days, 0.25, na.rm = TRUE) / 365.25,
    q3_followup_years = quantile(followup_days, 0.75, na.rm = TRUE) / 365.25
  )

cat("\n--- Overall Follow-up Time ---")
cat(paste0("Median follow-up: ", round(follow_up_time_summary$median_followup_years, 1),
           " years (IQR: ", round(follow_up_time_summary$q1_followup_years, 1),
           "-", round(follow_up_time_summary$q3_followup_years, 1), "\n\n"))


cat("===== Cohort Summary =====\n")
cat("Rows in patient_cohort after filters:", nrow(patient_cohort), "\n")
cat("Rows in analysis_cohort:", nrow(analysis_cohort), "\n\n")

cat("Analysis group distribution (analysis_cohort):\n")
print(table(analysis_cohort$analysis_group, useNA = "ifany"))

if ("race_recode" %in% names(analysis_cohort)) {
  cat("\nRace distribution (analysis_cohort):\n")
  print(table(analysis_cohort$race_recode, useNA = "ifany"))
}

if ("Charlson_category" %in% names(analysis_cohort)) {
  cat("\nCharlson category (analysis_cohort):\n")
  print(table(analysis_cohort$Charlson_category, useNA = "ifany"))
}


# 9. DISCONNECT FROM DATABASE
# ==============================================================================
dbDisconnect(con)
cat("Database connection closed.\n")


# 10. EXTENDED WINDOWS: YEAR 1, YEARS 2–5, YEARS 6–10, YEARS 11–15, YEARS 16–20; ANNUAL RATES; EXPORTS
# ==============================================================================
cat("\nComputing extended-window metrics (Year1, Years2-5, Years6-10) and exporting outputs...\n")

# Build fixed windows and person-time on covariates
covariates <- covariates %>%
  mutate(
    study_end = as.Date("2019-12-31"),
    fu_end = pmin(earliest_censored_date, study_end, na.rm = TRUE),
    y1_end = treatment_date + 365,
    y5_end = treatment_date + 365*5,
    y10_end = treatment_date + 365*10,
    y15_end = treatment_date + 365*15,
    y20_end = treatment_date + 365*20,
    days_y1 = pmax(0, as.numeric(pmin(fu_end, y1_end) - treatment_date)),
    days_y25 = pmax(0, as.numeric(pmin(fu_end, y5_end) - pmax(y1_end, treatment_date))),
    days_y610 = pmax(0, as.numeric(pmin(fu_end, y10_end) - pmax(y5_end, treatment_date))),
    days_y1115 = pmax(0, as.numeric(pmin(fu_end, y15_end) - pmax(y10_end, treatment_date))),
    days_y1620 = pmax(0, as.numeric(pmin(fu_end, y20_end) - pmax(y15_end, treatment_date))),
    py_y1 = days_y1/365.25,
    py_y25 = days_y25/365.25,
    py_y610 = days_y610/365.25,
    py_y1115 = days_y1115/365.25,
    py_y1620 = days_y1620/365.25
  )

# Tag encounters by fixed window
joined_w <- encounters %>%
  inner_join(covariates %>% select(patient_id, analysis_group, treatment_date, fu_end), by = "patient_id") %>%
  mutate(days_since = as.numeric(encounter_date - treatment_date),
         window = dplyr::case_when(
           days_since >= 0 & days_since <= 365 ~ "Year1",
           days_since > 365 & days_since <= 365*5 ~ "Years2_5",
           days_since > 365*5 & days_since <= 365*10 ~ "Years6_10",
           days_since > 365*10 & days_since <= 365*15 ~ "Years11_15",
           days_since > 365*15 & days_since <= 365*20 ~ "Years16_20",
           days_since > 365*20 ~ "Years20_plus",
           TRUE ~ NA_character_
         )) %>%
  filter(!is.na(window))

dir.create("output", showWarnings = FALSE)

# 10.1 Year 1 Coverage (% any) and Medians (per patient)
coverage_y1 <- joined_w %>% filter(window == "Year1") %>%
  group_by(patient_id, analysis_group) %>%
  summarise(any_urol = any(specialty_group_id == 1),
            any_onc  = any(specialty_group_id == 2), .groups = "drop") %>%
  group_by(analysis_group) %>%
  summarise(pct_any_urology = 100*mean(any_urol),
            pct_any_oncology = 100*mean(any_onc),
            pct_any_both = 100*mean(any_urol & any_onc), .groups = "drop")

median_y1 <- joined_w %>% filter(window == "Year1") %>%
  group_by(patient_id, analysis_group) %>%
  summarise(urology_visits = sum(specialty_group_id == 1),
            oncology_visits = sum(specialty_group_id == 2), .groups = "drop") %>%
  group_by(analysis_group) %>%
  summarise(median_urology = median(urology_visits),
            iqr_urology = IQR(urology_visits),
            median_oncology = median(oncology_visits),
            iqr_oncology = IQR(oncology_visits), .groups = "drop")

write.csv(coverage_y1, "output/coverage_year1.csv", row.names = FALSE)
write.csv(median_y1, "output/medians_year1.csv", row.names = FALSE)

# Coverage bars
cov_long <- coverage_y1 %>%
  tidyr::pivot_longer(cols = c(pct_any_urology, pct_any_oncology, pct_any_both),
                      names_to = "measure", values_to = "percent") %>%
  mutate(measure = dplyr::recode(measure,
                                 pct_any_urology = "Any Urology",
                                 pct_any_oncology = "Any Oncology",
                                 pct_any_both = "Both"))

cov_plot <- ggplot(cov_long, aes(x = analysis_group, y = percent, fill = measure)) +
  geom_col(position = position_dodge(width = 0.8)) +
  scale_fill_brewer(palette = "Set1") +
  labs(title = "Year 1: Follow-up Coverage by Specialty",
       x = "Treatment Group", y = "Percent of Patients",
       fill = "Coverage",
       caption = "E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
  theme_bw() + theme(axis.text.x = element_text(angle = 45, hjust = 1))
ggsave("output/year1_coverage_bars.png", cov_plot, width = 10, height = 6)

# Year 1 boxplots of visit counts
y1_box_data <- joined_w %>% filter(window == "Year1") %>%
  group_by(patient_id, analysis_group, specialty = if_else(specialty_group_id == 1, "Urology", "Oncology")) %>%
  summarise(visits = n(), .groups = "drop")

y1_box <- ggplot(y1_box_data, aes(x = analysis_group, y = visits, fill = specialty)) +
  geom_boxplot(outlier.shape = NA) +
  coord_cartesian(ylim = c(0, 10)) +
  scale_fill_brewer(palette = "Set1") +
  labs(title = "Year 1: Follow-up Visits per Patient",
       x = "Treatment Group", y = "Visits in Year 1",
       caption = "E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
  theme_bw() + theme(axis.text.x = element_text(angle = 45, hjust = 1))
ggsave("output/year1_visits_boxplots.png", y1_box, width = 10, height = 6)

# 10.2 Window Rates (Years 2–5 and Years 6–10) with 95% CIs, RR, RD
sum_rates <- function(win_label, py_col) {
  joined_w %>% filter(window == win_label) %>%
    group_by(patient_id, analysis_group) %>%
    summarise(U = sum(specialty_group_id == 1),
              O = sum(specialty_group_id == 2), .groups = "drop") %>%
    left_join(covariates %>% select(patient_id, !!sym(py_col)), by = "patient_id") %>%
    group_by(analysis_group) %>%
    summarise(U = sum(U), O = sum(O), PY = sum(.data[[py_col]]), .groups = "drop") %>%
    mutate(u_rate = U / PY,
           o_rate = O / PY,
           u_ci = 1.96 * sqrt(pmax(U, 1)) / PY,
           o_ci = 1.96 * sqrt(pmax(O, 1)) / PY,
           rr = u_rate / o_rate,
           rr_l = exp(log(rr) - 1.96 * sqrt(1 / pmax(U, 1) + 1 / pmax(O, 1))),
           rr_u = exp(log(rr) + 1.96 * sqrt(1 / pmax(U, 1) + 1 / pmax(O, 1))),
           rd = u_rate - o_rate,
           rd_l = rd - 1.96 * sqrt(pmax(U + O, 1)) / PY,
           rd_u = rd + 1.96 * sqrt(pmax(U + O, 1)) / PY)
}

rates_25   <- sum_rates("Years2_5",   "py_y25")
rates_610  <- sum_rates("Years6_10",  "py_y610")
rates_1115 <- sum_rates("Years11_15", "py_y1115")
rates_1620 <- sum_rates("Years16_20", "py_y1620")

write.csv(rates_25,  "output/rates_years2_5.csv",  row.names = FALSE)
write.csv(rates_610, "output/rates_years6_10.csv", row.names = FALSE)
write.csv(rates_1115, "output/rates_years11_15.csv", row.names = FALSE)
write.csv(rates_1620, "output/rates_years16_20.csv", row.names = FALSE)

# Helper to plot rate bars with error bars
plot_rate_bars <- function(df, title, file) {
  long <- df %>%
    select(analysis_group, u_rate, o_rate, u_ci, o_ci) %>%
    tidyr::pivot_longer(cols = c(u_rate, o_rate, u_ci, o_ci)) %>%
    tidyr::separate(name, into = c("spec", "measure"), sep = "_") %>%
    tidyr::pivot_wider(names_from = measure, values_from = value) %>%
    mutate(spec = dplyr::recode(spec, u = "Urology", o = "Oncology"))
  p <- ggplot(long, aes(x = analysis_group, y = rate, fill = spec)) +
    geom_col(position = position_dodge(width = 0.8)) +
    geom_errorbar(aes(ymin = pmax(rate - ci, 0), ymax = rate + ci),
                  position = position_dodge(width = 0.8), width = 0.3) +
    scale_fill_brewer(palette = "Set1") +
    labs(title = title, x = "Treatment Group", y = "Visits per Person-Year",
         fill = "Specialty",
         caption = "Error bars: 95% Poisson CIs. E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
    theme_bw() + theme(axis.text.x = element_text(angle = 45, hjust = 1))
  ggsave(file, p, width = 10, height = 6)
}

plot_rate_bars(rates_25,   "Years 2–5: Follow-up Rates by Specialty",   "output/rates_bars_2_5.png")
plot_rate_bars(rates_610,  "Years 6–10: Follow-up Rates by Specialty",  "output/rates_bars_6_10.png")
plot_rate_bars(rates_1115, "Years 11–15: Follow-up Rates by Specialty", "output/rates_bars_11_15.png")
plot_rate_bars(rates_1620, "Years 16–20: Follow-up Rates by Specialty", "output/rates_bars_16_20.png")

# 10.3 Share of Care per window (percent of total visits by specialty)
share_window <- function(win_label) {
  joined_w %>% filter(window == win_label) %>%
    group_by(analysis_group) %>%
    summarise(U = sum(specialty_group_id == 1),
              O = sum(specialty_group_id == 2), .groups = "drop") %>%
    mutate(total = U + O,
           urology_share = 100 * U / total,
           oncology_share = 100 * O / total)
}

share_25   <- share_window("Years2_5")
share_610  <- share_window("Years6_10")
share_1115 <- share_window("Years11_15")
share_1620 <- share_window("Years16_20")
write.csv(share_25,  "output/share_of_care_years2_5.csv",  row.names = FALSE)
write.csv(share_610, "output/share_of_care_years6_10.csv", row.names = FALSE)
write.csv(share_1115, "output/share_of_care_years11_15.csv", row.names = FALSE)
write.csv(share_1620, "output/share_of_care_years16_20.csv", row.names = FALSE)

# 10.4 Annual rates (Years 1–10)
cat("Computing annual person-year rates by specialty up to 10 years...\n")

# Build patient-year person-time table (1..20 years from treatment)
patient_years <- covariates %>%
  select(patient_id, analysis_group, treatment_date, fu_end) %>%
  tidyr::expand_grid(year_since = 1:20) %>%
  mutate(start = treatment_date + (year_since - 1) * 365.25,
         end = treatment_date + year_since * 365.25,
         lower = pmax(start, treatment_date),
         upper = pmin(end, fu_end),
         py = pmax(0, as.numeric(upper - lower) / 365.25)) %>%
  filter(py > 0)

annual_counts <- joined_w %>%
  mutate(year_since = pmin(20L, floor(days_since / 365.25) + 1L)) %>%
  filter(year_since >= 1 & year_since <= 20) %>%
  group_by(patient_id, analysis_group, year_since) %>%
  summarise(U = sum(specialty_group_id == 1),
            O = sum(specialty_group_id == 2), .groups = "drop")

annual_rates <- patient_years %>%
  left_join(annual_counts, by = c("patient_id", "analysis_group", "year_since")) %>%
  mutate(U = coalesce(U, 0L), O = coalesce(O, 0L)) %>%
  group_by(analysis_group, year_since) %>%
  summarise(u_rate = sum(U) / sum(py),
            o_rate = sum(O) / sum(py),
            u_ci = 1.96 * sqrt(pmax(sum(U), 1)) / sum(py),
            o_ci = 1.96 * sqrt(pmax(sum(O), 1)) / sum(py),
            py_total = sum(py), .groups = "drop")

write.csv(annual_rates, "output/annual_rates_years1_10.csv", row.names = FALSE)

annual_plot_data <- annual_rates %>%
  tidyr::pivot_longer(cols = c(u_rate, o_rate, u_ci, o_ci)) %>%
  tidyr::separate(name, into = c("spec", "measure"), sep = "_") %>%
  tidyr::pivot_wider(names_from = measure, values_from = value) %>%
  mutate(spec = dplyr::recode(spec, u = "Urology", o = "Oncology"))

annual_plot <- ggplot(annual_plot_data, aes(x = year_since, y = rate, color = spec)) +
  geom_line(linewidth = 1) +
  geom_point(size = 1.8) +
  geom_ribbon(aes(ymin = pmax(rate - ci, 0), ymax = rate + ci, fill = spec), alpha = 0.15, color = NA) +
  scale_color_brewer(palette = "Set1") +
  scale_fill_brewer(palette = "Set1") +
  facet_wrap(~analysis_group, scales = "free_y") +
  labs(title = "Annual Follow-up Rates by Specialty (Years 1–20)",
       x = "Year Since Treatment", y = "Visits per Person-Year",
       color = "Specialty", fill = "Specialty",
       caption = "Error bands: 95% Poisson CIs. E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
  theme_bw() + theme(strip.text = element_text(face = "bold"))
ggsave("output/annual_rate_trends.png", annual_plot, width = 12, height = 8)

# 10.5 Optional: Time to first oncology follow-up (KM)
if (requireNamespace("survival", quietly = TRUE)) {
  cat("Computing Kaplan–Meier for time to first oncology follow-up...\n")
  suppressPackageStartupMessages(library(survival))
  first_onc <- joined_w %>%
    group_by(patient_id, analysis_group) %>%
    summarise(time = suppressWarnings(min(days_since[specialty_group_id == 2], na.rm = TRUE)),
              .groups = "drop") %>%
    left_join(covariates %>% transmute(patient_id, fu_time = as.numeric(fu_end - treatment_date)), by = "patient_id") %>%
    mutate(event = is.finite(time), time = ifelse(event, time, fu_time)) %>%
    filter(time >= 0)

  # KM fit by analysis_group
  km_fit <- survfit(Surv(time, event) ~ analysis_group, data = first_onc)
  # Summaries at 5 and 10 years
  km_5  <- summary(km_fit, times = 365.25*5)
  km_10 <- summary(km_fit, times = 365.25*10)
  km_summary <- data.frame(
    analysis_group = rep(names(km_fit$strata), each = 2),
    time_years = c(5, 10),
    surv = c(km_5$surv, km_10$surv),
    lower = c(km_5$lower, km_10$lower),
    upper = c(km_5$upper, km_10$upper)
  ) %>%
    mutate(pct_with_onc_followup = 100*(1 - surv),
           pct_l = 100*(1 - upper),
           pct_u = 100*(1 - lower))
  write.csv(km_summary, "output/km_first_oncology_summary.csv", row.names = FALSE)
} else {
  cat("survival package not available; skipping KM analysis.\n")
}

cat("Extended-window metrics exported to output/.\n")

# 10.6 Window participant counts and overall follow-up time
has1115 <- "py_y1115" %in% names(covariates)
has1620 <- "py_y1620" %in% names(covariates)
counts_by_window <- covariates %>%
  mutate(
    y1_any = py_y1 > 0,
    y25_any = py_y25 > 0,
    y610_any = py_y610 > 0,
    y1115_any = if (has1115) py_y1115 > 0 else FALSE,
    y1620_any = if (has1620) py_y1620 > 0 else FALSE
  ) %>%
  group_by(analysis_group) %>%
  summarise(
    n_total = dplyr::n(),
    n_year1 = sum(y1_any, na.rm = TRUE),
    n_years2_5 = sum(y25_any, na.rm = TRUE),
    n_years6_10 = sum(y610_any, na.rm = TRUE),
    n_years11_15 = sum(y1115_any, na.rm = TRUE),
    n_years16_20 = sum(y1620_any, na.rm = TRUE),
    median_followup_years = median(followup_days, na.rm = TRUE) / 365.25,
    .groups = "drop"
  )
write.csv(counts_by_window, "output/window_counts_and_followup.csv", row.names = FALSE)

# Overall follow-up time (median and IQR) across all patients
overall_followup <- covariates %>%
  summarise(
    median_followup_years = median(followup_days, na.rm = TRUE) / 365.25,
    q1_followup_years = quantile(followup_days, 0.25, na.rm = TRUE) / 365.25,
    q3_followup_years = quantile(followup_days, 0.75, na.rm = TRUE) / 365.25
  )
write.csv(overall_followup, "output/overall_followup_summary.csv", row.names = FALSE)


# 11. CANONICAL PAIR FOCUS: RP→UROLOGY VS RADIATION→ONCOLOGY
# ==============================================================================
cat("\nBuilding canonical-pair summaries (RP→Urology vs Radiation→Oncology)...\n")

# 11.1 Year 1 coverage and medians for canonical pairs only
canon_cov_y1 <- joined_w %>% filter(window == "Year1") %>%
  group_by(patient_id, analysis_group) %>%
  summarise(any_urol = any(specialty_group_id == 1),
            any_onc  = any(specialty_group_id == 2), .groups = "drop") %>%
  group_by(analysis_group) %>%
  summarise(coverage_u = 100*mean(any_urol),
            coverage_o = 100*mean(any_onc), .groups = "drop") %>%
  {
    bind_rows(
      filter(., analysis_group == "RP")        %>% transmute(pair_label = "RP→Urology",         coverage = coverage_u),
      filter(., analysis_group == "RP")        %>% transmute(pair_label = "RP→Oncology",        coverage = coverage_o),
      filter(., analysis_group == "Radiation")  %>% transmute(pair_label = "Radiation→Oncology",  coverage = coverage_o),
      filter(., analysis_group == "Radiation")  %>% transmute(pair_label = "Radiation→Urology",   coverage = coverage_u)
    )
  }

canon_med_y1 <- joined_w %>% filter(window == "Year1") %>%
  group_by(patient_id, analysis_group) %>%
  summarise(urology_visits = sum(specialty_group_id == 1),
            oncology_visits = sum(specialty_group_id == 2), .groups = "drop") %>%
  mutate(pair_label = dplyr::case_when(
    analysis_group == "RP" ~ "RP→Urology",
    analysis_group == "Radiation" ~ "Radiation→Oncology",
    TRUE ~ NA_character_
  )) %>%
  filter(!is.na(pair_label)) %>%
  group_by(pair_label) %>%
  summarise(
    median_visits = dplyr::if_else(pair_label == "RP→Urology",
                                   median(urology_visits), median(oncology_visits)),
    iqr_visits = dplyr::if_else(pair_label == "RP→Urology",
                                IQR(urology_visits), IQR(oncology_visits)),
    .groups = "drop"
  )

write.csv(canon_cov_y1, "output/canonical_year1_coverage.csv", row.names = FALSE)
write.csv(canon_med_y1, "output/canonical_year1_medians.csv", row.names = FALSE)

# 11.2 Window rates (Years 2–5, 6–10) for canonical pairs only
canon_rates_from <- function(rates_df) {
  rp_u <- rates_df %>% filter(analysis_group == "RP") %>%
    transmute(pair_label = "RP→Urology",  rate = u_rate, ci = u_ci)
  rp_o <- rates_df %>% filter(analysis_group == "RP") %>%
    transmute(pair_label = "RP→Oncology", rate = o_rate, ci = o_ci)
  rad_o <- rates_df %>% filter(analysis_group == "Radiation") %>%
    transmute(pair_label = "Radiation→Oncology", rate = o_rate, ci = o_ci)
  rad_u <- rates_df %>% filter(analysis_group == "Radiation") %>%
    transmute(pair_label = "Radiation→Urology",  rate = u_rate, ci = u_ci)
  bind_rows(rp_u, rp_o, rad_o, rad_u)
}

canon_rates_25   <- canon_rates_from(rates_25)
canon_rates_610  <- canon_rates_from(rates_610)
canon_rates_1115 <- canon_rates_from(rates_1115)
canon_rates_1620 <- canon_rates_from(rates_1620)

write.csv(canon_rates_25,   "output/canonical_rates_years2_5.csv",   row.names = FALSE)
write.csv(canon_rates_610,  "output/canonical_rates_years6_10.csv",  row.names = FALSE)
write.csv(canon_rates_1115, "output/canonical_rates_years11_15.csv", row.names = FALSE)
write.csv(canon_rates_1620, "output/canonical_rates_years16_20.csv", row.names = FALSE)

# 11.3 Simple pair plots
plot_canon_bars <- function(df, title, file, ylab) {
  p <- ggplot(df, aes(x = pair_label, y = rate, fill = pair_label)) +
    geom_col(width = 0.6) +
    geom_errorbar(aes(ymin = pmax(rate - ci, 0), ymax = rate + ci), width = 0.2) +
    scale_fill_brewer(palette = "Set1", guide = "none") +
    labs(title = title, x = NULL, y = ylab,
         caption = "Error bars: 95% Poisson CIs. E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
    theme_bw() + theme(axis.text.x = element_text(angle = 0, hjust = 0.5))
  ggsave(file, p, width = 7, height = 5)
}

# Coverage 
plot_cov <- ggplot(canon_cov_y1, aes(x = pair_label, y = coverage, fill = pair_label)) +
  geom_col(width = 0.6) +
  scale_fill_brewer(palette = "Set1", guide = "none") +
  labs(title = "Year 1 Coverage (Primary + Cross-Specialty)", x = NULL, y = "Percent of Patients",
       caption = "E&M-only, prostate-cancer–coded, post-treatment, non-interim encounters") +
  theme_bw()
ggsave("output/canonical_year1_coverage.png", plot_cov, width = 7, height = 5)

# Rates
plot_canon_bars(canon_rates_25,   "Years 2–5: Primary + Cross-Specialty Follow-up Rates",  "output/canonical_rates_2_5.png",   "Visits per Person-Year")
plot_canon_bars(canon_rates_610,  "Years 6–10: Primary + Cross-Specialty Follow-up Rates", "output/canonical_rates_6_10.png",  "Visits per Person-Year")
plot_canon_bars(canon_rates_1115, "Years 11–15: Primary + Cross-Specialty Follow-up Rates","output/canonical_rates_11_15.png", "Visits per Person-Year")
plot_canon_bars(canon_rates_1620, "Years 16–20: Primary + Cross-Specialty Follow-up Rates","output/canonical_rates_16_20.png", "Visits per Person-Year")

# 11.4 Radiation group adequacy checks: oncology subtype mix and no-oncology proportions
cat("Summarizing oncology subtype mix for Radiation group...\n")
radiation_onc_mix <- joined_w %>%
  filter(analysis_group == "Radiation", specialty_group_id == 2) %>%
  mutate(subtype = dplyr::case_when(
    prvdr_spclty == '92' ~ 'RadOnc',
    prvdr_spclty == '90' ~ 'MedOnc',
    prvdr_spclty == '91' ~ 'SurgOnc',
    prvdr_spclty == '83' ~ 'HemOnc',
    TRUE ~ 'OtherOnc'
  )) %>%
  group_by(window, subtype) %>%
  summarise(visits = n(), .groups = "drop") %>%
  group_by(window) %>%
  mutate(share = 100*visits/sum(visits)) %>%
  arrange(window, desc(share))
write.csv(radiation_onc_mix, "output/radiation_oncology_subtype_mix.csv", row.names = FALSE)

cat("Computing no-oncology follow-up proportions among Radiation patients...\n")
rad_any_by_window <- function(win_labels) {
  joined_w %>% filter(analysis_group == "Radiation", window %in% win_labels) %>%
    group_by(patient_id) %>% summarise(any_onc = any(specialty_group_id == 2), .groups = "drop")
}
rad_den <- analysis_cohort %>% filter(analysis_group == "Radiation") %>% summarise(n = n()) %>% pull(n)
rad_y1_any   <- rad_any_by_window(c("Year1"))
rad_y25_any  <- rad_any_by_window(c("Year1", "Years2_5"))
rad_y610_any <- rad_any_by_window(c("Year1", "Years2_5", "Years6_10"))

no_onc_df <- tibble::tibble(
  horizon = c("Year1", "Years1_5", "Years1_10"),
  pct_no_oncology = 100*c(
    1 - mean(rad_y1_any$any_onc),
    1 - mean(rad_y25_any$any_onc),
    1 - mean(rad_y610_any$any_onc)
  )
)
write.csv(no_onc_df, "output/radiation_no_oncology_followup_proportions.csv", row.names = FALSE)

cat("Canonical-pair outputs written to output/.\n")
