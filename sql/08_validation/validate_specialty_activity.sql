-- Validate the specialty activity baseline totals.

WITH specialty_activity AS (
    SELECT
        DATE_TRUNC('month', e.admission_date)::date
            AS encounter_month,
        e.specialty_id,
        s.specialty_name,
        e.visit_type,
        COUNT(*) AS encounter_count
    FROM clinical.encounters AS e
    LEFT JOIN clinical.specialties AS s
        ON e.specialty_id = s.specialty_id
    GROUP BY
        DATE_TRUNC('month', e.admission_date)::date,
        e.specialty_id,
        s.specialty_name,
        e.visit_type
)

SELECT
    COUNT(*) AS report_rows,
    COUNT(DISTINCT encounter_month) AS total_months,
    SUM(encounter_count) AS reported_encounters,
    (SELECT COUNT(*) FROM clinical.encounters)
        AS source_encounters
FROM specialty_activity;