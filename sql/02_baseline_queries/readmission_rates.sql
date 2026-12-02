
-- DE04 Phase 2
-- Baseline Query 3: Readmission Rates
--
-- Business question:
-- Which specialties have the highest 30-day
-- readmission rates?

BEGIN TRANSACTION READ ONLY;

-- Determine the end of the observation period.
WITH observation_period AS (
    SELECT
        MAX(admission_date) AS observation_end
    FROM clinical.encounters
),

-- Identify eligible discharged encounters.
eligible_discharges AS (
    SELECT
        e.encounter_id,
        e.patient_id,
        e.specialty_id,
        e.discharge_date
    FROM clinical.encounters AS e

    INNER JOIN clinical.patients AS p
        ON e.patient_id = p.patient_id

    CROSS JOIN observation_period AS o

    WHERE e.admission_date IS NOT NULL
      AND e.discharge_date IS NOT NULL
      AND e.discharge_date >= e.admission_date
      AND e.discharge_date <= o.observation_end - 30
),

-- Identify discharges followed by at least
-- one new encounter within 30 days.
readmitted_encounters AS (
    SELECT DISTINCT
        e.encounter_id
    FROM eligible_discharges AS e

    INNER JOIN clinical.encounters AS r
        ON e.patient_id = r.patient_id
        AND e.encounter_id <> r.encounter_id

    WHERE r.admission_date > e.discharge_date
      AND r.admission_date <= e.discharge_date + 30
)

-- Calculate readmission rates by specialty.
SELECT
    e.specialty_id,
    s.specialty_name,

    COUNT(*) AS eligible_discharges,

    COUNT(r.encounter_id)
        AS readmitted_discharges,

    ROUND(
        100.0 * COUNT(r.encounter_id)
        / NULLIF(COUNT(*), 0),
        2
    ) AS readmission_rate_pct

FROM eligible_discharges AS e

LEFT JOIN readmitted_encounters AS r
    ON e.encounter_id = r.encounter_id

LEFT JOIN clinical.specialties AS s
    ON e.specialty_id = s.specialty_id

GROUP BY
    e.specialty_id,
    s.specialty_name

ORDER BY
    readmission_rate_pct DESC,
    e.specialty_id;

COMMIT;
