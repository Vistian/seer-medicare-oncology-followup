-- ***********************************************************************************
-- This script builds the final encounters table in a series of durable, optimized
-- steps. This version has been updated to include a broader oncologist group, add
-- the original provider specialty code, and include all 12 diagnosis codes.
-- ***********************************************************************************

-- ***********************************************************************************
-- STEP 1 (CORRECTED): Create a permanent, indexed subset of ONLY the specialty claims we need.
-- The specialty list for Oncology has been corrected to exclude pure Hematology.
-- ***********************************************************************************
DROP TABLE IF EXISTS seer_follow_up.specialty_claims_subset;
CREATE TABLE seer_follow_up.specialty_claims_subset AS
SELECT
    patient_id,
    clm_id,
    hcpcs_cd,
    prvdr_spclty
FROM seer.nch_line_staging
WHERE prvdr_spclty IN (
    '34', -- Urology
    '83', -- Hematology/Oncology
    '90', -- Medical Oncology
    '91', -- Surgical Oncology
    '92'  -- Radiation Oncology
);

CREATE INDEX idx_specialty_claims_subset ON seer_follow_up.specialty_claims_subset (patient_id, clm_id, hcpcs_cd);
ANALYZE seer_follow_up.specialty_claims_subset;


-- ***********************************************************************************
-- STEP 2a: Create a permanent, smaller table of only the relevant claim line keys.
-- This step remains unchanged.
-- ***********************************************************************************
DROP TABLE IF EXISTS seer_follow_up.temp_filtered_lines;
CREATE TABLE seer_follow_up.temp_filtered_lines AS
SELECT DISTINCT
    line.patient_id,
    line.clm_id,
    line.hcpcs_cd
FROM seer.seer_carrier_line_unified AS line
WHERE EXISTS (
    SELECT 1 FROM seer_follow_up.treated_cancer_cohort cohort
    WHERE cohort.patient_id = line.patient_id
)
AND EXISTS (
    SELECT 1 FROM seer_follow_up.em_codes em
    WHERE em.cpt_code = line.hcpcs_cd
);

CREATE INDEX idx_temp_filtered_lines ON seer_follow_up.temp_filtered_lines (patient_id, clm_id);
ANALYZE seer_follow_up.temp_filtered_lines;


-- ***********************************************************************************
-- STEP 2b: Join to the base file to get the encounter date and diagnosis codes.
-- This step remains unchanged.
-- ***********************************************************************************
DROP TABLE IF EXISTS seer_follow_up.cohort_em_encounters;
CREATE TABLE seer_follow_up.cohort_em_encounters AS
SELECT
    fl.patient_id,
    fl.clm_id,
    fl.hcpcs_cd AS cpt_code,
    base.clm_from_dt AS encounter_date,
    base.icd_dgns_cd1,
    base.icd_dgns_cd2,
    base.icd_dgns_cd3,
    base.icd_dgns_cd4,
    base.icd_dgns_cd5,
    base.icd_dgns_cd6,
    base.icd_dgns_cd7,
    base.icd_dgns_cd8,
    base.icd_dgns_cd9,
    base.icd_dgns_cd10,
    base.icd_dgns_cd11,
    base.icd_dgns_cd12
FROM seer_follow_up.temp_filtered_lines AS fl
JOIN seer.seer_carrier_base_unified AS base
    ON fl.patient_id = base.patient_id AND fl.clm_id = base.clm_id;

CREATE INDEX idx_cohort_em_encounters ON seer_follow_up.cohort_em_encounters (patient_id, clm_id, cpt_code);
ANALYZE seer_follow_up.cohort_em_encounters;

-- Optional Cleanup:
DROP TABLE seer_follow_up.temp_filtered_lines;


-- ***********************************************************************************
-- STEP 3 (OPTIMIZED): Build the final table using a numeric specialty group identifier.
-- This is more storage-efficient and faster for queries than using a string.
-- ***********************************************************************************
DROP TABLE IF EXISTS seer_follow_up.post_treatment_encounters;
CREATE TABLE seer_follow_up.post_treatment_encounters AS
WITH cohort_with_final_date AS (
    SELECT
        *,
        GREATEST(treatment_ind_rp_date, treatment_ind_ebrt_date, treatment_ind_bt_date) AS final_treatment_date
    FROM seer_follow_up.treated_cancer_cohort
)
SELECT
    cohort.patient_id,
    enc.encounter_date,
    enc.cpt_code,
    -- Use a numeric ID for the specialty group for efficiency. 1=Urology, 2=Oncology.
    CASE
        WHEN scs.prvdr_spclty = '34' THEN 1 -- Urology
        ELSE 2 -- Oncology
    END AS specialty_group_id,
    scs.prvdr_spclty,
    cohort.treatment_ind_rp AS had_treatment_rp,
    cohort.treatment_ind_ebrt AS had_treatment_ebrt,
    cohort.treatment_ind_bt AS had_treatment_bt,
    CASE WHEN cohort.treatment_ind_rp = 1 THEN (enc.encounter_date - cohort.treatment_ind_rp_date) ELSE NULL END AS days_since_rp,
    CASE WHEN cohort.treatment_ind_ebrt = 1 THEN (enc.encounter_date - cohort.treatment_ind_ebrt_date) ELSE NULL END AS days_since_ebrt,
    CASE WHEN cohort.treatment_ind_bt = 1 THEN (enc.encounter_date - cohort.treatment_ind_bt_date) ELSE NULL END AS days_since_bt,
    cohort.final_treatment_date,
    CASE
        WHEN enc.encounter_date < cohort.final_treatment_date THEN 1
        ELSE 0
    END AS is_interim_followup,
    -- Select diagnosis codes directly from the encounters table
    enc.icd_dgns_cd1,
    enc.icd_dgns_cd2,
    enc.icd_dgns_cd3,
    enc.icd_dgns_cd4,
    enc.icd_dgns_cd5,
    enc.icd_dgns_cd6,
    enc.icd_dgns_cd7,
    enc.icd_dgns_cd8,
    enc.icd_dgns_cd9,
    enc.icd_dgns_cd10,
    enc.icd_dgns_cd11,
    enc.icd_dgns_cd12
FROM cohort_with_final_date AS cohort
JOIN seer_follow_up.cohort_em_encounters AS enc
    ON cohort.patient_id = enc.patient_id
-- Use a direct INNER JOIN to the specialty subset. This is a clean and efficient
-- way to both filter for relevant encounters and bring in the specialty data.
JOIN seer_follow_up.specialty_claims_subset AS scs
    ON enc.patient_id = scs.patient_id
    AND enc.clm_id = scs.clm_id
    AND enc.cpt_code = scs.hcpcs_cd
WHERE
    (cohort.treatment_ind_rp = 1 AND enc.encounter_date > cohort.treatment_ind_rp_date) OR
    (cohort.treatment_ind_ebrt = 1 AND enc.encounter_date > cohort.treatment_ind_ebrt_date) OR
    (cohort.treatment_ind_bt = 1 AND enc.encounter_date > cohort.treatment_ind_bt_date);


