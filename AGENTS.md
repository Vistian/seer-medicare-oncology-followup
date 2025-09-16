# AGENTS.md

This file provides project context and guidance for AI agents working with code and data in this repository.

## Project: Quantifying Post-Treatment Follow-Up Care by Provider Specialty

### Research Question
How frequently are prostate cancer patients seen for follow-up care by urologists versus oncologists (hematology/oncology, medical, surgical, radiation) following definitive treatment?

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
The `post_treatment_encounters` table is built using permanent, indexed staging tables in `seer_follow_up`. See “ETL Build (build.sql) Overview” below for the current, authoritative steps.

#### Cohort Processing: Transition to R
Following the successful creation of the `post_treatment_encounters` table, the decision was made to transition the complex patient cohort processing (cleaning, filtering, feature engineering) from SQL to R. This leverages R's strengths in data manipulation and statistical computing, especially with the existing R script template (`endoscopic_complications_analysis.R`). The approach is a hybrid one: SQL for initial heavy data extraction and filtering, and R for nuanced cohort preparation.

### Key Technical Considerations & Lessons Learned

#### **Initial Query Discrepancy**
- **Discovery**: The first version included many non-specialty visits.
- **Root Cause**: A filtering clause to restrict to specialty claims was omitted in execution.
- **Resolution**: Rebuilt ETL with a strict INNER JOIN to the filtered specialty subset and staged materialization; only specialty-attributed E&M encounters flow into the final table.

#### **Resource Exhaustion and Staged Execution**
- **Problem**: During the query rewrite, steps that performed a `JOIN` and `SELECT DISTINCT` on multi-billion-row tables failed with "No space left on device" errors. This indicated the operation was too large to process in memory and was exhausting temporary disk space.
- **Solution**: The query was broken down into smaller, sequential steps that create permanent, indexed staging tables. By materializing the results at each stage (e.g., creating `temp_filtered_lines`), we force the database to complete one expensive operation at a time, drastically reducing the resources needed for any single step. This proved to be a successful and reliable strategy.

#### **Provider Specialty Mapping Strategy**
- **Current Approach**: Use a direct INNER JOIN to the filtered specialty subset and map provider specialties to a numeric `specialty_group_id` (1=Urology; 2=Oncology). This preserves one row per encounter while attributing specialty efficiently.

#### **Cohort Processing in R**
- **Approach**: Building `R/01_build_analysis_cohort.R` iteratively, integrating logic for date processing, staging, and treatment variables directly into a single, self-contained R script.
- **Lesson**: Careful attention is required to ensure the R logic precisely matches the project's specific cohort definition (e.g., excluding focal therapy if not part of the cohort).

#### **API Key Management**
- **Issue**: Progress was temporarily halted due to issues with API key configuration, preventing direct execution of shell commands for environment variable setup.
- **Resolution**: Requires manual setup of the `GEMINI_API_KEY` environment variable by the user in their terminal session.

###

## Project: Quantifying Prostate Cancer Follow-Up Care - Current State (September 2025)

### Project Name
- Quantifying Post-Treatment Follow-Up Care by Provider Specialty

### Core Research Question
- How frequently are prostate cancer patients seen for follow-up care by urologists versus a broader group of oncologists (medical, surgical, radiation, and hematology/oncology) following definitive treatment?

### Key Clarifications & Expanded Scope
- **Focus:** Measure visit frequency, not intensity of care.
- **Visit Type:** Include only Evaluation & Management (E&M) visits.
- **Diagnosis Specificity (new):** Keep only visits with a prostate cancer diagnosis (active disease or personal history) among `icd_dgns_cd1`–`icd_dgns_cd12`.

### Database Table Changes: `seer_follow_up.post_treatment_encounters`
- **Role:** Analytical foundation, purpose-built and pre-processed in SQL.
- **Row Granularity:** One row per post-treatment consultative E&M visit.
- **Fields:**
  - `patient_id`: Unique patient identifier.
  - `encounter_date`: Date of the follow-up visit.
  - `cpt_code`: E&M service code.
  - `specialty_group_id` (new): Grouped specialty identifier — `1=Urology`, `2=Oncology`.
  - `prvdr_spclty`: Original provider specialty code (e.g., '34' Urology, '92' RadOnc).
  - `icd_dgns_cd1`–`icd_dgns_cd12` (new): Up to 12 ICD diagnosis codes for encounter-level filtering.
  - `had_treatment_*`, `days_since_*`: Treatment history and timing relative to visit.
  - `is_interim_followup`: Visit between courses of therapy vs. after treatment completion.

### Expanded Definition of "Oncologists"
- `specialty_group_id = 2` includes:
  - `83`: Hematology/Oncology
  - `90`: Medical Oncology
  - `91`: Surgical Oncology
  - `92`: Radiation Oncology

### Prostate Cancer Diagnosis Codes for Filtering
- `185` (ICD-9-CM): Malignant neoplasm of prostate
- `C61` (ICD-10-CM): Malignant neoplasm of prostate
- `V1046` (ICD-9-CM): Personal history of malignant neoplasm of prostate (V10.46)
- `Z8546` (ICD-10-CM): Personal history of malignant neoplasm of prostate (Z85.46)

### Analysis Workflow & Recent Technical Adjustments
1. **ETL in SQL (`build.sql`):**
   - Creates `seer_follow_up.post_treatment_encounters` by joining large SEER datasets, filtering by E&M codes and expanded specialties, and materializing results.
2. **Cohort Processing in R (`R/01_build_analysis_cohort.R`):**
   - **Data Loading:** Reads from `seer_follow_up.post_treatment_encounters`.
   - **Diagnosis Filtering (new):** Retain encounters with at least one prostate cancer diagnosis among `icd_dgns_cd1`–`icd_dgns_cd12`.
   - **Specialty Grouping:** Use `specialty_group_id` (1=Urology, 2=Oncology) for comparisons.
   - **Comorbidity Calculation:** Compute Charlson and NCI indices using precompiled CSV `052824_comorbidities.csv` aggregating MEDPAR/NCH/Outpatient diagnoses; MEDPAR used only for comorbidity, not visit counts.
   - **Recent Fixes:**
     - Corrected a typo in `stringr::str_replace` within comorbidity logic.
     - Corrected CSV path to `/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052824_comorbidities.csv`.
   - **Outputs:** Summary tables and plots of visit frequencies by specialty, stratified by treatment group, time (Year 1 vs. remainder), and patient characteristics; includes Wilcoxon/Kruskal-Wallis tests.

### ETL Build (build.sql) Overview
- Step 1 — `specialty_claims_subset`: Filters `seer.nch_line_staging` to target specialties (`'34'` Urology; `'83'` Hem/Onc; `'90'` Medical Onc; `'91'` Surgical Onc; `'92'` Radiation Onc) and materializes only needed columns (`patient_id`, `clm_id`, `hcpcs_cd`, `prvdr_spclty`). Indexed on `(patient_id, clm_id, hcpcs_cd)` and analyzed.
- Step 2a — `temp_filtered_lines`: Distinct `(patient_id, clm_id, hcpcs_cd)` from `seer.seer_carrier_line_unified` where the patient is in `seer_follow_up.treated_cancer_cohort` AND HCPCS is in `seer_follow_up.em_codes` (E&M-only). Indexed and analyzed.
- Step 2b — `cohort_em_encounters`: Joins Step 2a to `seer.seer_carrier_base_unified` to add `encounter_date` (`clm_from_dt`) and `icd_dgns_cd1`–`icd_dgns_cd12`. Indexed and analyzed; Step 2a dropped afterward.
- Step 3 — `post_treatment_encounters`:
  - Adds `final_treatment_date = GREATEST(rp_date, ebrt_date, bt_date)` from `treated_cancer_cohort`.
  - Inner-joins to `specialty_claims_subset` on `(patient_id, clm_id, cpt/hcpcs)` to attach provider specialty and filter to relevant specialties.
  - Defines `specialty_group_id`: `1` for Urology (`'34'`), `2` for all oncologies (`'83','90','91','92'`). Keeps `prvdr_spclty`.
  - Computes `had_treatment_*`, `days_since_*`, `final_treatment_date`, and `is_interim_followup` (1 if `encounter_date < final_treatment_date`, else 0).
  - Restricts to strictly post-treatment encounters via WHERE conditions requiring `encounter_date >` each applicable treatment date.

### R Analysis Pipeline (September 2025)
- Load Encounters: `SELECT * FROM seer_follow_up.post_treatment_encounters`.
- ICD Filtering: Normalize `icd_dgns_cd1`–`icd_dgns_cd12` (uppercase, trim, remove dots) and keep encounters with any of `{185, C61, V1046, Z8546}`.
- Interim Removal: Drop `is_interim_followup == 1` to focus on post-treatment follow-up (not between-therapy).
- Cohort Prep: Load `seer_follow_up.treated_cancer_cohort`; apply staging/grade logic; construct treatment groups and index dates.
- Analysis Groups: Map `treatment_group` to `analysis_group` with three levels: `RP`, `Radiation` (EBRT/BT/BT+EBRT), `RP+EBRT`. Filter to these only.
- One Row Per Patient: Deduplicate `analysis_cohort` by `patient_id` to prevent many-to-many merges.
- Covariates: Build patient follow-up (`followup_end`, `followup_days`) and join encounters to compute `days_since` and windows: `Year1` (≤365 days) vs `Remainder` (>365 days) until censor/death/study end.
- Comorbidity: Read `/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052824_comorbidities.csv`; identify conditions across MEDPAR/NCH/Outpatient; fix `stringr::str_replace` rename bug; compute Charlson and NCI indices; join by distinct `(patient_id)`.
- ZIP Enrichment: Attach a single ZIP per patient from `052524_patient_zips.csv`; deduplicate `052524_zip_census.csv` on `(zip5,state)` before joining; compute area-level income and education quartiles.
- Specialty Comparison: Use `specialty_group_id` (1=Urology, 2=Oncology) to compute per-patient visit counts, medians/IQRs, and person-year rates, grouped by `analysis_group` and window.
- Visuals & Stats: Save bar charts and time-intensity plots to `output/`; run Wilcoxon (paired within group, Year 1) and Kruskal–Wallis (across groups, Year 1).

### Sanity Checks & Scale (observed)
- `post_treatment_encounters`: 5,499,663 encounters; specialties: Urology 3,350,273; Oncology 2,149,390; E&M-only confirmed (0 outside reference).
- Prostate-cancer diagnosis present in ~73.6% of encounters pre-R filter; interim distribution (0=5,422,978; 1=76,685).
- Analysis proceeds on prostate-cancer–coded, non-interim E&M encounters only.

### Results Snapshot (with deduped cohort)
- Cohort size: 129,950 patients (RP 39,506; Radiation 85,967; RP+EBRT 4,477).
- Year 1 medians (per patient): RP 2 (2–3) vs 0 (0–0); Radiation 2 (1–3) vs 1 (0–2); RP+EBRT 2 (1–3) vs 1 (0–1) [Urology vs Oncology].
- Remainder medians: RP 6 (3–11) vs 0 (0–0); Radiation 6 (2–12) vs 1 (0–4); RP+EBRT 7 (3–12) vs 2 (0–5).
- Rates (visits/person-year): RP 1.17/0.11; Radiation 1.26/0.52; RP+EBRT 1.36/0.65 (Urology/Oncology).
- Care coordination (Year 1): Saw both specialties — RP 4.8%; Radiation 50.8%; RP+EBRT 42.0%.
- Significance: Within-group (Year 1) paired Wilcoxon p < 2e-16; across-group Kruskal–Wallis p < 2e-16.
- Outputs: `output/median_visits_barcharts.png`, `output/visit_intensity_over_time.png`.

### Latest Updates (20-year framing and canonical focus)
- Canonical pairs: RP→Urology and Radiation→Oncology (primary question). Cross‑pairings tracked as context: Radiation→Urology and RP→Oncology.
- Time windows: Year 1 (coverage + medians) and Years 2–5, 6–10, 11–15, 16–20 (rates per person‑year, 95% CIs). Annual rates computed for Years 1–20.
- Canonical + cross‑specialty figures:
  - `output/canonical_year1_coverage.png` (Year 1: RP→Urol, RP→Onc, Rad→Onc, Rad→Urol).
  - `output/canonical_rates_6_10.png`, `output/canonical_rates_11_15.png`, `output/canonical_rates_16_20.png` (late‑window rates with 95% CIs).
- Extended outputs: window rate CSVs for all windows; share‑of‑care CSVs; annual rates to 20y; oncology subtype mix for Radiation; no‑oncology proportions for Radiation.
- One‑pager: `output/results_insert.html` embeds the key table and figures (ready to share).
- Window counts and follow‑up: `output/window_counts_and_followup.csv` includes n per window by group and median follow‑up years; `output/overall_followup_summary.csv` (median/IQR follow‑up overall). Note: identical n for Year 1 and Years 2–5 reflect the ≥36‑month follow‑up inclusion filter; can be relaxed if window‑specific denominators are preferred.
- Significance language for communications: “Primary contrasts (RP→Urology vs Radiation→Oncology) are statistically significant (p<0.001), with non‑overlapping 95% CIs and large effect sizes; cross‑pairings differ significantly as well (p<0.001).”

### Caveats & Data Integrity
- Deduping to one row per patient in `analysis_cohort` and deduping ZIP reference removed many-to-many join inflation without changing authentic encounter rows.
- MEDPAR used only for comorbidity derivation, not encounter counting.
- Results reflect E&M-only, prostate-cancer–coded, non-interim visits after definitive therapy.

### Database Tables
- `seer_follow_up.treated_cancer_cohort`: Patient-level cohort with diagnosis and treatment indicators/dates; used to define index dates, treatment groups, censoring windows, and to restrict encounters to treated patients.
- `seer.seer_carrier_line_unified`: Line-level Part B claims (HCPCS/CPT). Key fields: `patient_id`, `clm_id`, `hcpcs_cd`.
- `seer.seer_carrier_base_unified`: Claim header with service dates and diagnoses. Key fields: `patient_id`, `clm_id`; includes `clm_from_dt` (as `encounter_date`) and `icd_dgns_cd1`–`icd_dgns_cd12`.
- `seer.nch_line_staging`: Provider specialty by claim line. Fields include `patient_id`, `clm_id`, `hcpcs_cd`, `prvdr_spclty`. One-to-many per claim/line.
- `seer_follow_up.em_codes`: E&M CPT/HCPCS reference used to include only evaluation/management visits (e.g., 99202–99205, 99211–99215, 99231–99233, 99242–99245, 99441–99443).
- `seer_follow_up.specialty_claims_subset` (staging): Filtered subset of `nch_line_staging` for target specialties (`'34'` urology; `'83'`, `'90'`, `'91'`, `'92'` oncology). Columns: `patient_id`, `clm_id`, `hcpcs_cd`, `prvdr_spclty`.
- `seer_follow_up.temp_filtered_lines` (staging): Distinct `(patient_id, clm_id, hcpcs_cd)` from `seer_carrier_line_unified` restricted to cohort patients and E&M codes.
- `seer_follow_up.cohort_em_encounters` (staging): Join of `temp_filtered_lines` to `seer_carrier_base_unified` to add `encounter_date` and all 12 diagnosis fields.
- `seer_follow_up.post_treatment_encounters` (final): Analysis fact table. Columns include `patient_id`, `encounter_date`, `cpt_code`, `specialty_group_id` (1=urology, 2=oncology), `prvdr_spclty`, `icd_dgns_cd1`–`icd_dgns_cd12`, `had_treatment_*`, `days_since_*`, `final_treatment_date`, `is_interim_followup`. Built by joining `cohort_em_encounters` to `specialty_claims_subset` and restricting to post-treatment service dates.

Reference CSVs (non-DB)
- `/.../052824_comorbidities.csv`: Precompiled comorbidity claims spanning MEDPAR/NCH/Outpatient; used only to derive Charlson/NCI indices.
- `/.../052524_patient_zips.csv` and `/.../052524_zip_census.csv`: ZIP-level enrichment for socioeconomic context; zip census file deduped by `(zip5,state)` before join.
