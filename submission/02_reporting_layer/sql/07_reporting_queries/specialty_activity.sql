-- DE04 Phase 6.2: Monthly specialty activity.
-- Grain: one row per admission month, specialty and visit type.
-- Phase 5 counts distinct matched patient keys; do not sum those counts
-- across groups. LEFT JOINs retain unknown members, including key 0.
SELECT
    d.full_date AS encounter_month,
    a.specialty_key,
    s.specialty_id,
    s.specialty_name,
    a.visit_type_key,
    v.visit_type,
    a.encounter_count,
    a.distinct_patient_count
FROM reporting.agg_monthly_specialty_activity AS a
LEFT JOIN reporting.dim_date AS d
    ON a.month_key = d.date_key
LEFT JOIN reporting.dim_specialty AS s
    ON a.specialty_key = s.specialty_key
LEFT JOIN reporting.dim_visit_type AS v
    ON a.visit_type_key = v.visit_type_key
ORDER BY
    encounter_month NULLS LAST,
    s.specialty_name NULLS LAST,
    v.visit_type NULLS LAST,
    a.specialty_key,
    a.visit_type_key;
