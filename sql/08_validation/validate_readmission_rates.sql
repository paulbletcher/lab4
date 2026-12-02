
-- Validate the baseline readmission calculation
-- using EXISTS instead of a self-join with DISTINCT.

BEGIN TRANSACTION READ ONLY;

WITH observation_period AS (
    SELECT
        MAX(admission_date) AS observation_end
    FROM clinical.encounters
),

eligible_discharges AS (
    SELECT
        e.encounter_id,
        e.patient_id,
        e.specialty_id,
        e.discharge_date
    FROM clinical.encounters AS e

    JOIN clinical.patients AS p
        ON e.patient_id = p.patient_id

    CROSS JOIN observation_period AS o

    WHERE e.admission_date IS NOT NULL
      AND e.discharge_date IS NOT NULL
      AND e.discharge_date >= e.admission_date
      AND e.discharge_date <= o.observation_end - 30
),

validated_readmissions AS (
    SELECT
        e.encounter_id
    FROM eligible_discharges AS e

    WHERE EXISTS (
        SELECT 1
        FROM clinical.encounters AS r
        WHERE r.patient_id = e.patient_id
          AND r.encounter_id <> e.encounter_id
          AND r.admission_date > e.discharge_date
          AND r.admission_date <= e.discharge_date + 30
    )
)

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

LEFT JOIN validated_readmissions AS r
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
