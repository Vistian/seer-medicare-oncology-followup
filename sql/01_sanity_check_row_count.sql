-- Sanity Check 1: Total Row Count
-- Verifies the total number of post-treatment encounters captured.
SELECT
    COUNT(*) AS total_post_treatment_encounters
FROM seer_follow_up.post_treatment_encounters;
