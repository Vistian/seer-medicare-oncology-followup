# Packages
library(dplyr)
library(tidyr)
library(gtsummary)
library(gt)
library(survival)
library(survminer)
library(RColorBrewer)
library(lubridate)
library(patchwork)
library(nnet)
library(knitr)
library(kableExtra)

# Load post-processing functions
source("endoscopic_functions.R")

# ================================================================================
# ANALYSIS CONFIGURATION
# ================================================================================

# Grace period: Days after treatment where procedures are allowed (surgical recovery)
GRACE_PERIOD_DAYS <- 90

# Followup periods: Time points for analysis (days post-treatment)
FOLLOWUP_PERIODS <- c(365, 1095, 2555)  # 1 year, 3 years, 7 years

# Outcome windows: Days post-procedure to assess complications
OUTCOME_WINDOWS <- c(30)

# ================================================================================

# Data - Updated for endoscopy project with separated files
patient_cohort <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/070425_endoscopy_patient_level_cohort.csv")
endoscopy_events <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/070425_endoscopy_events.csv")
complications <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/061625_endoscopic_complications_v1.csv")
patient_zip <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052524_patient_zips.csv")
seer_zip <- read.csv("/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052524_zip_census.csv")

# Remove patients from registries with no staging info
patient_cohort <- patient_cohort %>% filter(!(seer_registry %in% c(61, 62, 63)))

# Create date of first HMO enrollment from month and year
patient_cohort$first_hmo_enrollment_date <- as.Date(paste(patient_cohort$first_hmo_enrollment_yr, 
                                                    patient_cohort$first_hmo_enrollment_month, 
                                                    "01", sep="-"), "%Y-%m-%d") # Use first day of the month

# Create date of first Medicare nonenrollment from month and year
patient_cohort$first_medicare_nonenrollment_date <- as.Date(paste(patient_cohort$first_medicare_non_enrollment_yr, 
                                                            patient_cohort$first_medicare_non_enrollment_month, 
                                                            "01", sep="-"), "%Y-%m-%d") # Again we will use first day of the month

# Prostate Cancer Diagnosis Date
# Month of diagnosis recoded by SEER using imputation
patient_cohort$prostate_cancer_diagnosis_date <- as.Date(paste(patient_cohort$year_of_diagnosis, patient_cohort$month_of_diagnosis_recode, "01", sep="-"), "%Y-%m-%d") # Assumes first day of the month

# Calculate stage
source("recode_stage_grade.R")

# Re-classifies pathological stages as "Unknown" since this would not be known prior to surgery
patient_cohort$tstage[patient_cohort$tstage == "Pathological stage"] <- "Unknown"
patient_cohort$met[patient_cohort$met == "Pathological stage"] <- "Unknown"
patient_cohort$metastatic[patient_cohort$metastatic == "Pathological stage"] <- "Unknown"

# Prostate Cancer Treatment Date
patient_cohort$treatment_ind_rp_date <- as.Date(patient_cohort$treatment_ind_rp_date)
patient_cohort$treatment_ind_ebrt_date <- as.Date(patient_cohort$treatment_ind_ebrt_date)
patient_cohort$treatment_ind_bt_date <- as.Date(patient_cohort$treatment_ind_bt_date)
patient_cohort$treatment_ind_focal_date <- as.Date(patient_cohort$treatment_ind_focal_date)

# Calculate the difference in days from diagnosis date to treatment dates
patient_cohort$days_to_rp <- as.numeric(patient_cohort$treatment_ind_rp_date - patient_cohort$prostate_cancer_diagnosis_date)
patient_cohort$days_to_ebrt <- as.numeric(patient_cohort$treatment_ind_ebrt_date - patient_cohort$prostate_cancer_diagnosis_date)
patient_cohort$days_to_bt <- as.numeric(patient_cohort$treatment_ind_bt_date - patient_cohort$prostate_cancer_diagnosis_date)
patient_cohort$days_to_focal <- as.numeric(patient_cohort$treatment_ind_focal_date - patient_cohort$prostate_cancer_diagnosis_date)

# Set treatment indicators to 0 if the days to treatment exceed 365 
patient_cohort$treatment_ind_rp[patient_cohort$days_to_rp > 365] <- 0
patient_cohort$treatment_ind_ebrt[patient_cohort$days_to_ebrt > 365] <- 0
patient_cohort$treatment_ind_bt[patient_cohort$days_to_bt > 365] <- 0
patient_cohort$treatment_ind_focal[patient_cohort$days_to_focal > 365] <- 0

# Now set dates to NA if the days to treatment exceed 365
patient_cohort$treatment_ind_rp_date[patient_cohort$days_to_rp > 365] <- NA
patient_cohort$treatment_ind_ebrt_date[patient_cohort$days_to_ebrt > 365] <- NA
patient_cohort$treatment_ind_bt_date[patient_cohort$days_to_bt > 365] <- NA
patient_cohort$treatment_ind_focal_date[patient_cohort$days_to_focal > 365] <- NA

# Define the treatment groups
patient_cohort$treatment_group <- NA

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) & 
                           (patient_cohort$treatment_ind_bt == 0) & 
                           (patient_cohort$treatment_ind_rp == 0) & 
                           (patient_cohort$treatment_ind_focal == 0)] <- "EBRT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 0) & 
                           (patient_cohort$treatment_ind_bt == 1) & 
                           (patient_cohort$treatment_ind_rp == 0) & 
                           (patient_cohort$treatment_ind_focal == 0)] <- "BT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) & 
                           (patient_cohort$treatment_ind_bt == 1) & 
                           (patient_cohort$treatment_ind_rp == 0) & 
                           (patient_cohort$treatment_ind_focal == 0)] <- "BT+EBRT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 0) & 
                           (patient_cohort$treatment_ind_bt == 0) & 
                           (patient_cohort$treatment_ind_rp == 1) & 
                           (patient_cohort$treatment_ind_focal == 0)] <- "RP"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 1) & 
                           (patient_cohort$treatment_ind_bt == 0) & 
                           (patient_cohort$treatment_ind_rp == 1) & 
                           (patient_cohort$treatment_ind_focal == 0)] <- "RP+EBRT"

patient_cohort$treatment_group[(patient_cohort$treatment_ind_ebrt == 0) & 
                           (patient_cohort$treatment_ind_bt == 0) & 
                           (patient_cohort$treatment_ind_rp == 0) & 
                           (patient_cohort$treatment_ind_focal == 1)] <- "Ablation"

# First treatment is the index date for treated patients - UPDATED to use pmax for latest date
patient_cohort$treatment_date <- NA
patient_cohort$treatment_date <- do.call(pmax, c(patient_cohort[c("treatment_ind_rp_date", 
                                                      "treatment_ind_ebrt_date", 
                                                      "treatment_ind_bt_date", 
                                                      "treatment_ind_focal_date")],
                                           na.rm = TRUE))

## For RP+EBRT, use RP as treatment date 
patient_cohort <- patient_cohort %>%
  mutate(treatment_date = if_else(treatment_group == "RP+EBRT",
                                  treatment_ind_rp_date,
                                  treatment_date))

# Create date of death from month and year
patient_cohort$seer_date_of_death <- as.Date(paste(patient_cohort$seer_date_of_death_year, 
                                             patient_cohort$seer_date_of_death_month, 
                                             "01", sep="-"), "%Y-%m-%d") # Again we will use first day of the month

# Convert subsequent pelvic cancer diagnosis variable to Date
patient_cohort$pelvic_cancer_diag_date <- as.Date(patient_cohort$pelvic_cancer_diag_date, "%Y-%m-%d")
patient_cohort$pelvic_cancer_diag_date <- ifelse(patient_cohort$pelvic_cancer_diag_date == "", NA, patient_cohort$pelvic_cancer_diag_date) # Blanks are NA

# Convert retreatment variable to Date
patient_cohort$retreatment_date <- as.Date(patient_cohort$retreatment_date, "%Y-%m-%d")
patient_cohort$retreatment_type <- ifelse(patient_cohort$retreatment_type == "", NA, patient_cohort$retreatment_type) # Blanks are NA

# Identify patients whose retreatment occurred before treatment, save them in a separate data frame, and remove them from the main cohort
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

# Create the computed_race_cd field and check if the individual 
# has a matching record in the Indian Health Services system
patient_cohort$computed_race_cd <- ifelse(patient_cohort$ihs_link == 1, 6, patient_cohort$rti_race_cd)

# Map the race_recode_w_b_ai_api to the corresponding rti_race_cd values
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

# Handle cases where race_recode_w_b_ai_api is 7 or 9
patient_cohort$computed_race_cd <- ifelse(
  patient_cohort$computed_race_cd %in% c(0, 3) & patient_cohort$race_recode_w_b_ai_api %in% c(7, 9) &  
  patient_cohort$origin_recode_nhia_hispanic_nonhisp == 1,
  5,
  patient_cohort$computed_race_cd
)

# Transform all others into unknown
patient_cohort$computed_race_cd[patient_cohort$computed_race_cd == 3] <- 0

# Create factor version with proper labels
patient_cohort$computed_race_cd <- factor(patient_cohort$computed_race_cd,
                                  levels = c(0, 1, 2, 4, 5, 6),
                                  labels = c("Unknown",
                                           "Non-Hispanic White",
                                           "Black",
                                           "Asian/Pacific Islander",
                                           "Hispanic",
                                           "American Indian/Alaska Native"))

# Drop Unknown - save excluded patients first
patient_cohort_unknown_race <- patient_cohort %>% filter(computed_race_cd == "Unknown")
patient_cohort <- droplevels(subset(patient_cohort, computed_race_cd != "Unknown"))  # Remove Unknown and drop the unused level

# Display distribution
cat("Race distribution after coding:\n")
print(table(patient_cohort$computed_race_cd))

# Use computed_race_cd as race_recode for consistency with rest of code
patient_cohort$race_recode <- patient_cohort$computed_race_cd

# Age at diagnosis
patient_cohort <- patient_cohort %>%
  mutate(
    year_of_diagnosis = year(prostate_cancer_diagnosis_date),  
    age_at_diagnosis = year_of_diagnosis - year_of_birth  
  )

# Age at treatment (and create categorical variable)
patient_cohort <- patient_cohort %>%
  mutate(
    year_of_treatment = year(treatment_date),  # Extract year from treatment_date
    age_at_treatment = year_of_treatment - year_of_birth,  # Calculate age at treatment
    age_category = case_when(
      age_at_treatment >= 65 & age_at_treatment <= 69 ~ "65-69",
      age_at_treatment >= 70 & age_at_treatment <= 74 ~ "70-74",
      age_at_treatment >= 75 & age_at_treatment <= 79 ~ "75-79",
      age_at_treatment >= 80 ~ "80+",
      TRUE ~ "Under 65"  # Accounts for ages under 65
    )
  )

# Stage categorical
patient_cohort <- patient_cohort %>%
  mutate(
    tstage_recode = case_when(
      tstage %in% c("Unknown") ~ "Unknown",  # Group all undefined or missing stages as "Unknown"
      tstage == "1" ~ "1",  # Stage 1 remains "1"
      tstage == "2x" ~ "2x",  # Stage 2x remains "2x"
      tstage == "2y" ~ "2y",  # Stage 2y remains "2y"
      tstage == "2z" ~ "2z",  # Stage 2z remains "2z"
      tstage %in% c("3", "4") ~ "3 or 4",  # Group stages 3 and 4 as "3 or 4"
      TRUE ~ NA  # Catch-all for any cases not explicitly handled above
    )
  )

# Grade categorical
patient_cohort <- patient_cohort %>%
  mutate(
    grade_recode = case_when(
      grade == 1 ~ "1",        # Grade 1 remains "1"
      grade == 2 ~ "2",        # Grade 2 remains "2"
      grade == 3 | grade == 4 ~ "3 or 4",        # Grade 3 remains "3"
      grade %in% c(6, 9) ~ "Unknown",  # Group other grades as "Unknown"
      TRUE ~ NA
    )
  )

## IDENTIFICATION

# SEER-Medicare these patients would have never been enrolled in our target trial since they were not enrolled in Medicare/enrolled in HMO before diagnosed 
hmo_before_diagnosis <- patient_cohort$first_hmo_enrollment_date < patient_cohort$prostate_cancer_diagnosis_date & !is.na(patient_cohort$first_hmo_enrollment_date)
patient_cohort_hmo_before_diagnosis <- patient_cohort[hmo_before_diagnosis, ]
patient_cohort <- patient_cohort[!hmo_before_diagnosis, ]

nonenrollment_before_diagnosis <- patient_cohort$first_medicare_nonenrollment_date < patient_cohort$prostate_cancer_diagnosis_date & !is.na(patient_cohort$first_medicare_nonenrollment_date)
patient_cohort_nonenrollment_before_diagnosis <- patient_cohort[nonenrollment_before_diagnosis, ]
patient_cohort <- patient_cohort[!nonenrollment_before_diagnosis, ]

## DIAGNOSIS

# Filter patients under 66 at diagnosis
patient_cohort_younger_66 <- patient_cohort %>% filter(!age_at_diagnosis >= 66)
patient_cohort <- patient_cohort %>%
  filter(age_at_diagnosis >= 66)

# Excludes non-cancerous and in-situ tumors
patient_cohort_noncancers <- patient_cohort %>% filter(!(patient_cohort$tstage != 0 & patient_cohort$tstage != 'In situ'))
patient_cohort <- patient_cohort %>% filter(patient_cohort$tstage != 0 & patient_cohort$tstage != 'In situ') 

# Excludes metastatic (including `met` lymph node involvement) tumors
patient_cohort_metastatic <- patient_cohort %>% filter(met == '1' | metastatic == '1')
patient_cohort <- patient_cohort %>% filter(!(met == '1' | metastatic == '1'))

## TREATMENT

# Identify records with all treatment indicators set to 0 (control group)
all_treatments_zero <- with(patient_cohort, 
                            (treatment_ind_rp == 0) & 
                              (treatment_ind_ebrt == 0) & 
                              (treatment_ind_bt == 0) & 
                              (treatment_ind_focal == 0))

# Save and exclude untreated patients
patient_cohort_untreated <- patient_cohort[all_treatments_zero, ]
patient_cohort <- patient_cohort[!all_treatments_zero, ]

# Identify atypical treatment combos, save them in a separate data frame, and remove them from the main cohort
non_categorized <- is.na(patient_cohort$treatment_group)  
patient_cohort_atypical_treatment <- patient_cohort[non_categorized, ]
patient_cohort <- patient_cohort[!non_categorized, ]

# Identify patients whose first_hmo_enrollment_date is earlier than treatment_date, save them in a separate data frame, and remove them from the main cohort
hmo_before_treatment <- patient_cohort$first_hmo_enrollment_date <= patient_cohort$treatment_date & !is.na(patient_cohort$first_hmo_enrollment_date)
patient_cohort_hmo_before_treatment <- patient_cohort[hmo_before_treatment, ]
patient_cohort <- patient_cohort[!hmo_before_treatment, ]

# Same logic for nonenrollment/gap in Medicare coverage
nonenrollment_before_treatment <- patient_cohort$first_medicare_nonenrollment_date <= patient_cohort$treatment_date & !is.na(patient_cohort$first_medicare_nonenrollment_date)
patient_cohort_nonenrollment_before_treatment <- patient_cohort[nonenrollment_before_treatment, ]
patient_cohort <- patient_cohort[!nonenrollment_before_treatment, ]

# Identify patients whose seer_date_of_death is before or on treatment_date, save them in a separate data frame, and remove them from the main cohort
patients_to_remove <- patient_cohort$seer_date_of_death <= patient_cohort$treatment_date & !is.na(patient_cohort$seer_date_of_death)
patient_cohort_died_before_treatment <- patient_cohort[patients_to_remove, ]
patient_cohort <- patient_cohort[!patients_to_remove, ]

## RANDOMIZATION
table(patient_cohort$treatment_group)

# REMOVED: Filter our non RP or RP+EBRT
# REMOVED: 2010 and later represent the mature phase of robotic-assisted RP

# Marvin Q: can we add comorbidities

# Set to NA since these are not accurate
patient_cohort$zip_cd <- NA

# Filter patient_zip based on seer_zip
filtered_patient_zip <- patient_zip[patient_zip$zip_code %in% seer_zip$zip5, ]
filtered_patient_zip <- filtered_patient_zip[filtered_patient_zip$patient_id %in% patient_cohort$patient_id, ]

# Add prostate cancer year of diagnosis
filtered_patient_zip <- left_join(filtered_patient_zip, patient_cohort %>% select(patient_id, year_of_diagnosis), by = "patient_id")

# Calculate the difference and filter for the closest zip code where bene_enrollmt_ref_yr <= year_of_diagnosis simulating target trial baseline zip code
filtered_patient_zip <- filtered_patient_zip %>%
  mutate(year_diff = year_of_diagnosis - bene_enrollmt_ref_yr) %>%
  filter(year_diff >= 0) %>%
  group_by(patient_id) %>%
  filter(year_diff == min(year_diff)) %>%
  ungroup()

# Update patient_cohort dataframe with the closest zip codes
patient_cohort <- left_join(patient_cohort, filtered_patient_zip %>% select(patient_id, zip_code), by = "patient_id")

# REMOVED: Split by year 2008 and separate joins

# Perform left join with seer_zip - simplified without year-based splitting
patient_cohort <- left_join(patient_cohort, seer_zip, by = c("zip_code" = "zip5", "state" = "state"))

# Save the rows with NA in the zip_code column to a separate dataframe
patient_cohort_no_zip_matched <- patient_cohort %>% filter(is.na(zip_code))

# Exclude these rows from the patient_cohort dataframe
patient_cohort <- patient_cohort %>% filter(!is.na(zip_code))

# Create quartiles for household income and highschool completion rate

# Separate rows with NA in zpmed or zpnon
patient_cohort_no_zip_info <- patient_cohort[is.na(patient_cohort$zpmed) | is.na(patient_cohort$zpnon), ]

# Separate rows without NA in zpmed and zpnon
patient_cohort <- patient_cohort[!is.na(patient_cohort$zpmed) & !is.na(patient_cohort$zpnon), ]

patient_cohort$household_income_quartile <- cut(patient_cohort$zpmed, 
                                          breaks=quantile(patient_cohort$zpmed, probs=0:4/4, na.rm=TRUE), 
                                          include.lowest=TRUE, 
                                          labels=c("Q1", "Q2", "Q3", "Q4"))

patient_cohort$hs_education_quartile <- cut(patient_cohort$zpnon, 
                                      breaks=quantile(patient_cohort$zpnon, probs=0:4/4, na.rm=TRUE), 
                                      include.lowest=TRUE, 
                                      labels=c("Q1", "Q2", "Q3", "Q4"))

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
filtered_charlson <- filtered_charlson %>%
  left_join(patient_cohort %>% select(patient_id, prostate_cancer_diagnosis_date), by = "patient_id")

# Filter out when claim_start_date is not within 1 year before prostate_cancer_diagnosis_date
# Break this into steps to avoid memory issues
filtered_charlson <- filtered_charlson %>%
  mutate(
    days_before_diagnosis = as.numeric(prostate_cancer_diagnosis_date - claim_start_date)
  ) %>%
  filter(days_before_diagnosis >= 0 & days_before_diagnosis <= 365) %>%
  select(-days_before_diagnosis)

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
  rename_with(~ stringr::str_replace(., "medpar_", ""), starts_with("medpar_"))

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

# Convert endoscopic procedure date to Date type
endoscopy_events$procedure_date <- as.Date(endoscopy_events$procedure_date)

# Step 2: Create landmark cohort function
create_landmark_cohort <- function(patient_cohort_data, endoscopy_events_data, followup_days, grace_period_days = 90) {
  # Find patients who had procedures during the clean observation period (after grace period)
  # These patients will be excluded from the analysis
  patients_with_procedures_during_clean_period <- endoscopy_events_data %>%
    inner_join(patient_cohort_data %>% select(patient_id, treatment_date), by = "patient_id") %>%
    mutate(days_from_treatment = as.numeric(procedure_date - treatment_date)) %>%
    filter(days_from_treatment > grace_period_days & days_from_treatment <= followup_days) %>%
    select(patient_id) %>%
    distinct()
  
  # Count procedures during grace period (these are allowed)
  grace_period_procedure_counts <- endoscopy_events_data %>%
    inner_join(patient_cohort_data %>% select(patient_id, treatment_date), by = "patient_id") %>%
    mutate(days_from_treatment = as.numeric(procedure_date - treatment_date)) %>%
    filter(days_from_treatment > 0 & days_from_treatment <= grace_period_days) %>%
    group_by(patient_id) %>%
    summarise(n_grace_period_procedures = n(), .groups = 'drop')
  
  # Join patient data with their endoscopy events, excluding patients with procedures during clean period
  patient_with_procedures <- patient_cohort_data %>%
    # Exclude patients who had procedures during the clean observation period
    anti_join(patients_with_procedures_during_clean_period, by = "patient_id") %>%
    inner_join(endoscopy_events_data, by = "patient_id") %>%
    # Calculate days from treatment to procedure
    mutate(days_from_treatment = as.numeric(procedure_date - treatment_date)) %>%
    # Filter procedures that occur after followup period
    filter(days_from_treatment > followup_days) %>%
    # For each patient, select the earliest qualifying procedure
    group_by(patient_id) %>%
    arrange(procedure_date) %>%
    slice(1) %>%
    ungroup() %>%
    # Add landmark_date column and treatment year
    mutate(
      landmark_date = procedure_date,
      treatment_year = as.factor(year(treatment_date))
    ) %>%
    # Add grace period procedure counts (0 if no procedures during grace period)
    left_join(grace_period_procedure_counts, by = "patient_id") %>%
    mutate(n_grace_period_procedures = ifelse(is.na(n_grace_period_procedures), 0, n_grace_period_procedures))
  
  return(patient_with_procedures)
}

# Example: Create a cohort using a 1-year followup period with 90-day grace period
landmark_cohort_365 <- create_landmark_cohort(patient_cohort, endoscopy_events, followup_days = 365, grace_period_days = GRACE_PERIOD_DAYS)

# Landmark cohort created

# Step 3: Process complications data and create survival analysis function
process_complications_for_landmark <- function(landmark_cohort, complications_data, outcome_window_days) {
  # Convert complication date to Date type
  complications_data$complication_date <- as.Date(complications_data$complication_date)
  
  # Join complications with landmark cohort to get landmark dates
  complications_with_landmark <- complications_data %>%
    inner_join(landmark_cohort %>% select(patient_id, landmark_date, earliest_censored_date), by = "patient_id")
  
  # Filter complications to those occurring within the outcome window after landmark
  post_landmark_complications <- complications_with_landmark %>%
    filter(complication_date > landmark_date & 
           complication_date <= (landmark_date + outcome_window_days)) %>%
    group_by(patient_id) %>%
    summarise(
      first_complication_date = min(complication_date),
      had_complication = 1,
      # Preserve all unique complication categories and descriptions
      complication_categories = paste(unique(complication_category), collapse = "; "),
      complication_descriptions = paste(unique(complication_description), collapse = "; "),
      n_complications = n(),
      n_unique_categories = n_distinct(complication_category),
      .groups = 'drop'
    )
  
  # Create binary indicators for each complication category
  complication_category_indicators <- complications_with_landmark %>%
    filter(complication_date > landmark_date & 
           complication_date <= (landmark_date + outcome_window_days)) %>%
    select(patient_id, complication_category) %>%
    distinct() %>%
    mutate(value = 1) %>%
    pivot_wider(names_from = complication_category, 
                values_from = value, 
                values_fill = 0,
                names_prefix = "complication_")
  
  # Add complication status to landmark cohort
  analysis_cohort <- landmark_cohort %>%
    left_join(post_landmark_complications, by = "patient_id") %>%
    left_join(complication_category_indicators, by = "patient_id") %>%
    mutate(
      had_complication = ifelse(is.na(had_complication), 0, had_complication),
      # Calculate survival time from landmark date
      survival_time_days = ifelse(
        had_complication == 1,
        as.numeric(first_complication_date - landmark_date),
        pmin(outcome_window_days, 
             as.numeric(earliest_censored_date - landmark_date), 
             na.rm = TRUE)
      ),
      # Cap survival time at outcome window
      survival_time_days = pmin(survival_time_days, outcome_window_days, na.rm = TRUE),
      # Handle any negative or NA survival times
      survival_time_days = ifelse(is.na(survival_time_days) | survival_time_days < 0, 
                                 outcome_window_days, 
                                 survival_time_days)
    )
  
  # Fill NA values in complication category columns with 0
  complication_cols <- names(analysis_cohort)[grep("^complication_", names(analysis_cohort))]
  analysis_cohort[complication_cols] <- lapply(analysis_cohort[complication_cols], function(x) ifelse(is.na(x), 0, x))
  
  return(analysis_cohort)
}

# Function to run stratified Cox models
run_stratified_analysis <- function(analysis_cohort, stratum_name) {
  # Create three-way treatment comparison variable
  analysis_cohort <- analysis_cohort %>%
    mutate(
      treatment_comparison = case_when(
        treatment_group == "RP" ~ "Surgery",
        treatment_group == "RP+EBRT" ~ "Combination",
        treatment_group %in% c("EBRT", "BT", "BT+EBRT") ~ "Radiation",
        TRUE ~ "Other"
      )
    ) %>%
    filter(treatment_comparison %in% c("Surgery", "Radiation", "Combination")) %>%
    # Set Surgery as reference category
    mutate(treatment_comparison = factor(treatment_comparison, 
                                       levels = c("Surgery", "Radiation", "Combination")))
  
  # Fit Cox model
  cox_model <- coxph(
    Surv(survival_time_days, had_complication) ~ 
      treatment_comparison + 
      age_at_treatment + 
      race_recode + 
      household_income_quartile + 
      Charlson_category +
      tstage_recode +
      grade_recode +
      days_from_treatment +
      n_grace_period_procedures +
      treatment_year,
    data = analysis_cohort
  )
  
  # Create survival plot
  km_fit <- survfit(Surv(time = survival_time_days, 
                        event = had_complication) ~ 
                   treatment_comparison, 
                   data = analysis_cohort)
  
  # Extract results for both comparisons
  cox_summary <- summary(cox_model)
  
  # Radiation vs Surgery
  hr_radiation <- exp(coef(cox_model)["treatment_comparisonRadiation"])
  ci_radiation_lower <- exp(confint(cox_model)["treatment_comparisonRadiation", 1])
  ci_radiation_upper <- exp(confint(cox_model)["treatment_comparisonRadiation", 2])
  p_radiation <- cox_summary$coefficients["treatment_comparisonRadiation", "Pr(>|z|)"]
  
  # Combination vs Surgery
  hr_combination <- exp(coef(cox_model)["treatment_comparisonCombination"])
  ci_combination_lower <- exp(confint(cox_model)["treatment_comparisonCombination", 1])
  ci_combination_upper <- exp(confint(cox_model)["treatment_comparisonCombination", 2])
  p_combination <- cox_summary$coefficients["treatment_comparisonCombination", "Pr(>|z|)"]
  
  # Get complication breakdown by treatment group
  complication_summary <- analysis_cohort %>%
    filter(had_complication == 1) %>%
    group_by(treatment_comparison) %>%
    summarise(
      n_with_complications = n(),
      categories = paste(unique(unlist(strsplit(complication_categories, "; "))), collapse = ", ")
    )
  
  return(list(
    model = cox_model,
    km_fit = km_fit,
    km_data = analysis_cohort,  # Store the data for plotting
    stratum = stratum_name,
    # Radiation results
    hr_radiation = hr_radiation,
    ci_radiation_lower = ci_radiation_lower,
    ci_radiation_upper = ci_radiation_upper,
    p_radiation = p_radiation,
    # Combination results
    hr_combination = hr_combination,
    ci_combination_lower = ci_combination_lower,
    ci_combination_upper = ci_combination_upper,
    p_combination = p_combination,
    # Sample sizes
    n_surgery = sum(analysis_cohort$treatment_comparison == "Surgery"),
    n_radiation = sum(analysis_cohort$treatment_comparison == "Radiation"),
    n_combination = sum(analysis_cohort$treatment_comparison == "Combination"),
    n_events = sum(analysis_cohort$had_complication),
    complication_summary = complication_summary
  ))
}

# Step 4: Define procedure risk stratification
stratify_by_procedure_risk <- function(landmark_cohort) {
  # Define low-risk procedures (diagnostic)
  low_risk_procedures <- c("Diagnostic_Lower_Tract", "Diagnostic_Upper_Tract")
  
  # Define high-risk procedures (therapeutic - strictures, contractures, resections, etc.)
  high_risk_procedures <- c(
    "Prostate_Resection_BPH",
    "Prostate_Incision_BPH", 
    "Prostate_Ablation_BPH",
    "Prostate_Mechanical_BPH",
    "Bladder_Tumor_Management",
    "Urethral_Stricture_Management",
    "Bladder_Neck_Contracture_Mgmt",
    "Upper_Tract_Tumor_Management",
    "Ureteral_Stone_Management",
    "Ureteral_Stricture_Management",
    "Ureteral_Stent_Management",
    "Other_Therapeutic_Procedures"
  )
  
  # Add risk stratum to landmark cohort
  landmark_cohort_with_risk <- landmark_cohort %>%
    mutate(
      procedure_risk_stratum = case_when(
        procedure_category %in% low_risk_procedures ~ "Low-Risk",
        procedure_category %in% high_risk_procedures ~ "High-Risk",
        procedure_category == "Unlisted_Procedures" ~ "Unlisted",
        TRUE ~ "Unknown"
      )
    )
  
  return(landmark_cohort_with_risk)
}

# Function to run analysis separately by risk stratum
run_stratified_analysis_by_risk <- function(landmark_cohort, complications_data, outcome_window_days) {
  # Add risk stratification
  landmark_cohort_with_risk <- stratify_by_procedure_risk(landmark_cohort)
  
  # Process complications for the full cohort
  analysis_cohort <- process_complications_for_landmark(
    landmark_cohort_with_risk, 
    complications_data, 
    outcome_window_days
  )
  
  # Initialize results list
  results <- list()
  
  # Run analysis for each risk stratum (Low-Risk, High-Risk, and optionally Unlisted)
  for (risk_level in c("Low-Risk", "High-Risk", "Unlisted")) {
    # Filter to specific risk stratum
    stratum_cohort <- analysis_cohort %>%
      filter(procedure_risk_stratum == risk_level)
    
    # Check if there are enough patients
    if (nrow(stratum_cohort) >= 50) {
      # Run the stratified analysis
      stratum_results <- run_stratified_analysis(stratum_cohort, risk_level)
      results[[risk_level]] <- stratum_results
      
    } else {
      results[[risk_level]] <- NULL
    }
  }
  
  # Also run overall analysis (all procedures combined)
  overall_results <- run_stratified_analysis(analysis_cohort, "Overall")
  results[["Overall"]] <- overall_results
  
  return(results)
}

# Step 5: Create comparative analysis workflow
run_comparative_analysis <- function(patient_cohort_data, endoscopy_events_data, complications_data) {
  # Use configuration variables
  followup_periods <- FOLLOWUP_PERIODS
  outcome_windows <- OUTCOME_WINDOWS
  
  # Initialize results storage
  all_results <- list()
  summary_results <- data.frame()
  
  # Nested loops for all scenario combinations
  for (followup_days in followup_periods) {
    for (outcome_days in outcome_windows) {
      
      scenario_name <- paste0("Followup", followup_days, "_Outcome", outcome_days)
      
      
      # Create landmark cohort for this followup period
      landmark_cohort <- create_landmark_cohort(patient_cohort_data, endoscopy_events_data, followup_days, GRACE_PERIOD_DAYS)
      
      # Run stratified analysis for this scenario
      scenario_results <- run_stratified_analysis_by_risk(
        landmark_cohort, 
        complications_data, 
        outcome_days
      )
      
      # Store detailed results
      all_results[[scenario_name]] <- scenario_results
      
      # Extract key metrics for summary table
      for (stratum in names(scenario_results)) {
        if (!is.null(scenario_results[[stratum]])) {
          result <- scenario_results[[stratum]]
          
          # Create summary row
          summary_row <- data.frame(
            Followup_Days = followup_days,
            Outcome_Window = outcome_days,
            Stratum = stratum,
            N_Total = result$n_surgery + result$n_radiation + result$n_combination,
            N_Surgery = result$n_surgery,
            N_Radiation = result$n_radiation,
            N_Combination = result$n_combination,
            N_Events = result$n_events,
            Event_Rate = round(100 * result$n_events / (result$n_surgery + result$n_radiation + result$n_combination), 1),
            HR_Radiation = round(result$hr_radiation, 2),
            CI_Radiation = paste0("(", round(result$ci_radiation_lower, 2), "-", round(result$ci_radiation_upper, 2), ")"),
            P_Radiation = ifelse(result$p_radiation < 0.001, "<0.001", round(result$p_radiation, 3)),
            HR_Combination = round(result$hr_combination, 2),
            CI_Combination = paste0("(", round(result$ci_combination_lower, 2), "-", round(result$ci_combination_upper, 2), ")"),
            P_Combination = ifelse(result$p_combination < 0.001, "<0.001", round(result$p_combination, 3)),
            stringsAsFactors = FALSE
          )
          
          summary_results <- rbind(summary_results, summary_row)
        }
      }
    }
  }
  
  return(list(
    detailed_results = all_results,
    summary_table = summary_results
  ))
}

# Main analysis function
run_complete_endoscopic_analysis <- function() {
  # Run the comparative analysis with all scenarios
  comparative_results <- run_comparative_analysis(patient_cohort, endoscopy_events, complications)
  
  # Save results to file
  saveRDS(comparative_results, "endoscopic_analysis_results.rds")
  
  return(comparative_results)
}

# To run the heavy computation (run once):
results <- run_complete_endoscopic_analysis()