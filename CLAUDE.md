# GEMINI.md

This file provides guidance to Gemini when working with code in this repository.

## Project: Quantifying Post-Treatment Follow-Up Care by Provider Specialty

### Research Question
How frequently are prostate cancer patients seen for follow-up care by urologists (after surgery) versus radiation oncologists (after radiation)?

**Key Clarification**: The goal is to measure **frequency** of visits, not intensity of care.

### Data Sources

#### 1. Patient Cohort Table: `prostate_cancer_treatment_cohort`
- Contains all patients diagnosed with prostate cancer
- Treatment indicators (binary flags) and corresponding dates.

#### 2. Carrier Claims: `seer.seer_carrier_base_unified` & `seer.seer_carrier_line_unified`
- **PRIMARY DATA SOURCE** for this analysis.
- Contains Part B physician/supplier claims data.

#### 3. Provider Specialty Lookup: `seer.nch_line_staging`
- **Purpose**: Dedicated lookup table containing provider specialty codes for claims.
- **Structure**: 651+ million records.
- **Critical Data Characteristic**: One-to-many relationship (a single claim can have multiple provider specialties).

#### 4. E&M Codes Reference: `seer_follow_up.em_codes`
- **Purpose**: Defines what constitutes a "follow-up visit" using Evaluation & Management codes to filter out procedures.

### Analysis Approach: Refined Strategy

**Core Decision**: Use SEER Carrier file exclusively, as it captures the professional claim for a physician's service, which aligns with the goal of measuring visit frequency rather than care intensity (which would be over-counted by including facility charges from the Outpatient file).

#### ETL Implementation: A Staged, Optimized Approach
The final `post_treatment_encounters` table is built using a series of permanent, indexed staging tables in the `seer_follow_up` schema. This approach was adopted to handle the massive scale of the source tables and to overcome initial resource exhaustion errors.

1.  **`specialty_claims_subset`**: A table containing only claims from the 651M+ record `nch_line_staging` table that match our target specialties (Urology: '34', RadOnc: '92'). This "filter first" step is the most critical optimization.
2.  **`temp_filtered_lines`**: A table containing the unique `(patient_id, clm_id, hcpcs_cd)` keys for all E&M encounters belonging to our treated patient cohort. This step materializes the result of filtering the main carrier line file.
3.  **`cohort_em_encounters`**: A table created by joining `temp_filtered_lines` with the carrier base file to add the `encounter_date`.
4.  **`temp_encounters_with_flags`**: A table created by joining `cohort_em_encounters` with `specialty_claims_subset` and grouping to produce the `is_urology_visit` and `is_radonc_visit` boolean flags.
5.  **`post_treatment_encounters`**: The final table, created by joining `temp_encounters_with_flags` with the main `treated_cancer_cohort` to add treatment dates and calculate `days_since_*` metrics.

#### Cohort Processing: Transition to R
Following the successful creation of the `post_treatment_encounters` table, the decision was made to transition the complex patient cohort processing (cleaning, filtering, feature engineering) from SQL to R. This leverages R's strengths in data manipulation and statistical computing, especially with the existing R script template (`endoscopic_complications_analysis.R`). The approach is a hybrid one: SQL for initial heavy data extraction and filtering, and R for nuanced cohort preparation.

### Key Technical Considerations & Lessons Learned

#### **Initial Query Discrepancy**
- **Discovery**: The first version of the analysis table contained a very large number of visits where both `is_urology_visit` and `is_radonc_visit` were 0.
- **Root Cause**: This was traced back to the initial query, where a final `AND EXISTS (...)` clause intended to filter for only specialty visits had been omitted during execution.
- **Resolution**: The decision was made to re-run the ETL process with an explicit, multi-step approach that guarantees only specialty visits are included in the final table.

#### **Resource Exhaustion and Staged Execution**
- **Problem**: During the query rewrite, steps that performed a `JOIN` and `SELECT DISTINCT` on multi-billion-row tables failed with "No space left on device" errors. This indicated the operation was too large to process in memory and was exhausting temporary disk space.
- **Solution**: The query was broken down into smaller, sequential steps that create permanent, indexed staging tables. By materializing the results at each stage (e.g., creating `temp_filtered_lines`), we force the database to complete one expensive operation at a time, drastically reducing the resources needed for any single step. This proved to be a successful and reliable strategy.

#### **Provider Specialty Lookup Strategy**
- **Correct Approach**: Use `MAX(CASE WHEN ...)` with a `GROUP BY` clause when joining to the specialty subset table. This correctly handles claims that may have multiple relevant specialty codes, pivoting them into a single row with multiple flags.

#### **Cohort Processing in R**
- **Approach**: Building `R/01_build_analysis_cohort.R` iteratively, integrating logic for date processing, staging, and treatment variables directly into a single, self-contained R script.
- **Lesson**: Careful attention is required to ensure the R logic precisely matches the project's specific cohort definition (e.g., excluding focal therapy if not part of the cohort).

#### **API Key Management**
- **Issue**: Progress was temporarily halted due to issues with API key configuration, preventing direct execution of shell commands for environment variable setup.
- **Resolution**: Requires manual setup of the `GEMINI_API_KEY` environment variable by the user in their terminal session.

### Current Status: PAUSED
**Analysis Table**: `seer_follow_up.post_treatment_encounters` ✅
- **Status**: Table creation re-run and completed successfully using the staged, optimized ETL process described above.
- **Content**: All post-treatment consultative visits with verified urology or radiation oncology specialty attribution.
- **Structure**: Includes specialty flags and treatment timing data.
- **Capability**: Ready for frequency analysis by provider type.

**Cohort Processing**: `R/01_build_analysis_cohort.R` in progress.
- **Status**: The R script for building the final analysis cohort has been substantially updated. Logic for date processing, staging, grading, treatment variables, clinical events, censor dates, race/ethnicity, and age has been implemented. The script now includes final filtering steps to define the `analysis_cohort`.
- **Next**: The script is paused pending integration of external data sources, specifically the `comorbidities.csv` file. The path for this file is currently a placeholder and needs to be updated.

### Next Analysis Steps

1.  **Complete Cohort Processing in R**:
    -   Update the placeholder path in `R/01_build_analysis_cohort.R` to load the `comorbidities.csv` file.
    -   Ensure all other external data dependencies (e.g., `recode_stage_grade.R`, `patient_zip.csv`) are correctly handled.

2.  **Data Validation & Sanity Checks (on R Cohort)**:
    -   Once the R script is runnable, execute it to produce the final `analysis_cohort`.
    -   Verify the total row count of the processed R cohort.
    -   Inspect a sample of rows to confirm data integrity and new variable creation.
    -   Check the distribution of key variables (e.g., `treatment_group`, `race_recode`, `age_category`).

3.  **Baseline Frequency Analysis**:
    -   Calculate the number of unique patients in each treatment cohort (e.g., surgery-only, radiation-only).
    -   Calculate the total number of urology and radiation oncology visits for each cohort.
    -   Compute the average visits per patient per cohort (Total Visits / Total Patients).

4.  **Temporal Analysis**:
    -   Analyze follow-up intensity over time using the `days_since_*` columns (e.g., visits in Year 1 vs. Years 2-5).
    -   Chart the duration of active follow-up by specialty.

5.  **Treatment-Specific Patterns**:
    -   Analyze post-surgical follow-up patterns (urologists) vs. post-radiation patterns (radiation oncologists).
    -   Investigate cross-specialty follow-up for patients who see both.