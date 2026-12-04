--Hypothesis H01 — Orphaned patient references
SELECT
    COUNT(*) AS orphaned_patient_references
FROM clinical.encounters AS e
LEFT JOIN clinical.patients AS p
    ON e.patient_id = p.patient_id
WHERE e.patient_id IS NOT NULL
    AND p.patient_id IS NULL;

--Hypothesis H04 — Specialty inconsistencies
SELECT
    COUNT(*) AS comparable_encounters,
    COUNT(*) FILTER (
        WHERE e.specialty_id <> p.specialty_id
    ) AS specialty_mismatches
FROM clinical.encounters AS e
JOIN clinical.providers AS p
    ON e.provider_id = p.provider_id
WHERE e.specialty_id IS NOT NULL
    AND p.specialty_id IS NOT NULL;

--Hypothesis H06 — Historical department information
SELECT
    DATE_TRUNC('month', admission_date)::date AS encounter_month,
    COUNT(*) AS total_encounters,
    COUNT(*) FILTER (
        WHERE department_id IS NULL
    ) AS missing_department,
    COUNT(department_id) AS recorded_department
FROM clinical.encounters
WHERE admission_date IS NOT NULL
GROUP BY 1
ORDER BY 1;