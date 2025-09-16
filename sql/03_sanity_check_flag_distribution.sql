-- Sanity Check 3: Specialty Flag Distribution
-- Summarizes the number of visits by specialty combination.
SELECT
    is_urology_visit,
    is_radonc_visit,
    COUNT(*) AS number_of_visits
FROM seer_follow_up.post_treatment_encounters
GROUP BY 1, 2
ORDER BY 3 DESC;
