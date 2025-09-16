**SYSTEM INSTRUCTION:**
You are being provided with a detailed summary of a software engineering project's current state, recent changes, and ongoing analytical goals. Your task is to thoroughly understand this context and **store this information permanently in your AGENTS.md file** under a new section titled "Project: Quantifying Prostate Cancer Follow-Up Care - Current State (September 2025)". Ensure the information is structured clearly using Markdown headings and bullet points for easy future reference.

---

**LLM PROMPT: Project Context Update**

**Project Name:** Quantifying Post-Treatment Follow-Up Care by Provider Specialty

**Core Research Question:**
How frequently are prostate cancer patients seen for follow-up care by urologists versus a broader group of oncologists (medical, surgical, radiation, and hematology/oncology) following definitive treatment?

**Key Clarifications & Expanded Scope:**
*   **Focus:** The primary goal is to measure the *frequency* of visits, not the intensity of care.
*   **Visit Type:** Analysis must *only* include Evaluation & Management (E&M) visits.
*   **Diagnosis Specificity (NEW REQUIREMENT):** All included E&M visits must have a diagnosis code explicitly for prostate cancer (either active disease or personal history of).

**Database Table Changes: `seer_follow_up.post_treatment_encounters`**

This table is the analytical foundation, purpose-built and pre-processed in SQL. Its structure and role have significantly evolved:

*   **Previous Focus:** Primarily tracked visits by urologists and radiation oncologists, with limited diagnosis information.
*   **Current Structure (Expanded):** Each row represents a single, specific post-treatment consultative E&M visit. It now includes:
    *   `patient_id`: Unique patient identifier.
    *   `encounter_date`: Date of the follow-up visit.
    *   `cpt_code`: Specifies the type of E&M service provided.
    *   `specialty_group_id` (NEW KEY FIELD): A numeric identifier for the provider's specialty group:
        *   `1`: Urology
        *   `2`: Oncology (broader group)
    *   `prvdr_spclty`: The original, granular provider specialty code from the source claim (e.g., '34' for Urology, '92' for Radiation Oncology).
    *   `icd_dgns_cd1` through `icd_dgns_cd12` (NEW KEY FIELDS): Up to 12 ICD diagnosis codes associated with each encounter. This enables the new diagnosis-specific filtering.
    *   `had_treatment_*` flags and `days_since_*` columns: Provide full context of the patient's treatment history relative to the visit.
    *   `is_interim_followup`: Flag to distinguish visits occurring *between* courses of therapy versus after all treatment is complete.

**Expanded Definition of "Oncologists":**
The "Oncology" group (`specialty_group_id = 2`) now encompasses a broader range of specialties, identified by their `prvdr_spclty` codes:
*   `83`: Hematology/Oncology
*   `90`: Medical Oncology
*   `91`: Surgical Oncology
*   `92`: Radiation Oncology

**Prostate Cancer Diagnosis Codes for Filtering:**
To ensure only prostate cancer-related visits are analyzed, encounters are filtered using the following diagnosis codes (note: decimals are removed in the data):
*   `185` (ICD-9-CM): Malignant neoplasm of prostate
*   `C61` (ICD-10-CM): Malignant neoplasm of prostate
*   `V1046` (ICD-9-CM): Personal history of malignant neoplasm of prostate (`V10.46`)
*   `Z8546` (ICD-10-CM): Personal history of malignant neoplasm of prostate (`Z85.46`)

**Analysis Workflow & Recent Technical Adjustments:**

1.  **ETL in SQL (`build.sql`):** This script runs first to create the `post_treatment_encounters` table. It performs the heavy lifting of joining large SEER datasets, filtering by E&M codes and the expanded provider specialties, and materializing the result.
2.  **Cohort Processing in R (`R/01_build_analysis_cohort.R`):**
    *   **Data Loading:** Now loads directly from `seer_follow_up.post_treatment_encounters`.
    *   **Diagnosis Filtering (NEW):** A crucial step has been added to filter these loaded encounters, keeping only those where at least one of the `icd_dgns_cd1` through `icd_dgns_cd12` matches the specified prostate cancer codes.
    *   **Specialty Grouping:** All subsequent analysis uses the `specialty_group_id` (1=Urology, 2=Oncology) for comparisons.
    *   **Comorbidity Calculation:** The script calculates Charlson and NCI comorbidity indices. This process relies on a pre-compiled CSV file (`052824_comorbidities.csv`) that aggregates diagnosis data from various sources, including MEDPAR (inpatient claims), NCH (physician claims), and outpatient claims. This is done to ensure a comprehensive and accurate comorbidity score, as a patient's conditions can be recorded across different claim types. The `medpar` data is used *only* for this comorbidity calculation, not for counting follow-up visits.
    *   **Recent Fixes:**
        *   Corrected a persistent typo in the `stringr::str_replace` function within the comorbidity calculation block. This was a dormant bug exposed by the new data.
        *   Corrected the file path for `052824_comorbidities.csv` to `/Users/mcarlisle/Desktop/UCSF/Urology/Breyer Lab/SEER-Medicare Data/output/052824_comorbidities.csv`.
    *   **Analysis Output:** Generates summary tables and plots comparing visit frequencies between Urology and Oncology, stratified by treatment group, time (Year 1 vs. Remainder), and patient characteristics (age, race, comorbidity). Statistical tests (Wilcoxon, Kruskal-Wallis) are also performed as part of the analysis.

---
```
**ACTION:** Store the above "Project Context Update" in your `AGENTS.md` file under a new section titled "Project: Quantifying Prostate Cancer Follow-Up Care - Current State (September 2025)".
```