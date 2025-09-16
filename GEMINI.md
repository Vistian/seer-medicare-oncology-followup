# GEMINI.md

This file provides guidance to Gemini when working with code in this repository.

## Project: Quantifying Post-Treatment Follow-Up Care by Provider Specialty

### Research Question
How frequently are prostate cancer patients seen for follow-up care by urologists versus a broader group of oncologists (medical, surgical, radiation, and hematology/oncology) following definitive treatment?

**Key Clarifications**:
1.  The goal is to measure **frequency** of visits, not intensity of care.
2.  The analysis must only include E&M visits where the primary or secondary diagnosis is explicitly for prostate cancer (active or history of).

### Data Sources

#### 1. Analytical Base Table: `seer_follow_up.post_treatment_encounters`
- **Purpose**: This is the primary, purpose-built table for the entire analysis.
- **Content**: Each row represents a single post-treatment E&M visit by a prostate cancer patient to a urologist or oncologist.
- **Key Columns**:
    - `patient_id`: Unique patient identifier.
    - `encounter_date`: Date of the follow-up visit.
    - `cpt_code`: Specifies the E&M service provided.
    - `specialty_group_id`: A numeric identifier for the provider's specialty (1 = Urology, 2 = Oncology).
    - `prvdr_spclty`: The original specialty code from the source claim.
    - `icd_dgns_cd1` - `icd_dgns_cd12`: The 12 diagnosis codes associated with the visit.
    - `had_treatment_*` flags and `days_since_*` columns: Provide full context of the patient's treatment history relative to the visit.
    - `is_interim_followup`: A flag to distinguish visits that occur *between* treatments versus after all treatment is complete.

#### 2. Patient Cohort Table: `seer_follow_up.treated_cancer_cohort`
- **Purpose**: Contains the base cohort of all patients diagnosed with prostate cancer, including their treatment history and dates. This table is joined to the claims data to build the `post_treatment_encounters` table.

#### 3. Provider Specialty Definitions
- **Urology**: `prvdr_spclty = '34'`
- **Oncology (Group)**: Includes a range of specialties:
    - `'83'`: Hematology/Oncology
    - `'90'`: Medical Oncology
    - `'91'`: Surgical Oncology
    - `'92'`: Radiation Oncology

#### 4. Prostate Cancer Diagnosis Codes
- **Purpose**: To filter the `post_treatment_encounters` table to include only visits specifically for prostate cancer.
- **Codes (no decimals)**:
    - `185`: Malignant neoplasm of prostate (ICD-9-CM)
    - `C61`: Malignant neoplasm of prostate (ICD-10-CM)
    - `V1046`: Personal history of malignant neoplasm of prostate (ICD-9-CM)
    - `Z8546`: Personal history of malignant neoplasm of prostate (ICD-10-CM)

### Analysis Approach: Refined Strategy

The analysis is a two-part process:
1.  **ETL in SQL**: A robust, multi-step SQL script (`build.sql`) runs first. It joins the massive SEER carrier files with the patient cohort, filters for relevant E&M codes and provider specialties, and materializes the results into the clean, efficient `post_treatment_encounters` table. This handles the heaviest part of the data processing.
2.  **Cohort Analysis in R**: The `R/01_build_analysis_cohort.R` script then loads this pre-processed table. Its job is to perform the detailed work of:
    - Filtering encounters based on the prostate cancer diagnosis codes.
    - Applying complex inclusion/exclusion criteria to define the final patient analysis cohort.
    - Engineering features (e.g., categorizing age, race, comorbidities).
    - Conducting the final statistical analysis and generating plots.

This hybrid SQL-R approach is essential for managing the scale of the data while leveraging the statistical power of R.

### ETL Implementation (`build.sql`)

The `post_treatment_encounters` table is built using a series of durable staging tables to prevent resource exhaustion.

1.  **`specialty_claims_subset`**: Filters the 651M+ record `nch_line_staging` table to only include claims for the target Urology and Oncology specialties. This is the most critical optimization.
2.  **`temp_filtered_lines`**: Creates a temporary list of all E&M encounter keys (`patient_id`, `clm_id`, `hcpcs_cd`) for the treated patient cohort.
3.  **`cohort_em_encounters`**: Joins the filtered lines with the carrier base file to attach the encounter date and the 12 ICD diagnosis codes.
4.  **`post_treatment_encounters` (Final Table)**: Joins the `cohort_em_encounters` with the `treated_cancer_cohort` and the `specialty_claims_subset`. This final step calculates days since treatment, assigns the `specialty_group_id`, and filters for visits that occur post-treatment.

### Current Status: Refactoring in Progress

-   **Analysis Table**: `seer_follow_up.post_treatment_encounters` ✅
    -   **Status**: The new version of the table has been successfully built using the updated `build.sql` script.
    -   **Content**: Contains all post-treatment E&M visits for the cohort with Urology or the expanded Oncology group, and now includes 12 diagnosis codes.
-   **Cohort Processing**: `R/01_build_analysis_cohort.R` needs refactoring.
    -   **Status**: The script is based on the old data structure (`is_urology_visit`, `is_radonc_visit`).
    -   **Next**: The script must be updated to use the new `specialty_group_id` and to implement the crucial filtering step based on the prostate cancer ICD codes.

### Next Analysis Steps

1.  **Refactor `R/01_build_analysis_cohort.R`**:
    -   Modify the data loading step to pull from `post_treatment_encounters`.
    -   **Crucially**, add a filter to keep only encounters where at least one of the `icd_dgns_cd1` through `icd_dgns_cd12` columns matches one of the four specified prostate cancer codes.
    -   Replace all logic using `is_urology_visit`/`is_radonc_visit` with logic based on `specialty_group_id` (1 for Urology, 2 for Oncology).
    -   Regenerate all summaries, tables, and plots based on the new grouping.

2.  **Data Validation & Sanity Checks**:
    -   After refactoring, run the R script.
    -   Verify that the number of visits decreases after applying the diagnosis code filter.
    -   Check the distribution of visits between Urology and the new Oncology group.

3.  **Execute Analysis**:
    -   Perform the baseline frequency analysis (average visits per patient).
    -   Analyze follow-up intensity over time.
    -   Compare patterns between the two specialty groups across different treatment cohorts.