
-- DE04 Phase 2
-- Baseline Query 1: Specialty Activity
--
-- Business question:
-- How busy is each specialty, month by month?
--
-- Measures:
-- 1. Total encounters
-- 2. Distinct patients
--
-- Grouping:
-- Month, specialty and visit type

BEGIN TRANSACTION READ ONLY;

SELECT
    DATE_TRUNC('month', e.admission_date)::date
        AS encounter_month,

    e.specialty_id,
    s.specialty_name,
    e.visit_type,

    COUNT(*) AS encounter_count,

    COUNT(DISTINCT e.patient_id)
        AS distinct_patient_count

FROM clinical.encounters AS e

LEFT JOIN clinical.specialties AS s
    ON e.specialty_id = s.specialty_id

GROUP BY
    DATE_TRUNC('month', e.admission_date)::date,
    e.specialty_id,
    s.specialty_name,
    e.visit_type

ORDER BY
    encounter_month,
    s.specialty_name NULLS LAST,
    e.visit_type NULLS LAST,
    e.specialty_id;

COMMIT;
