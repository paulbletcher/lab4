-- DE04 Phase 6.4: aggregate encounter and reference evidence.
-- Execute only against healthtech. The runner must verify the database and
-- transaction_read_only before fetching results. No record identifiers leave
-- this query; exact cross-database comparisons are performed only in memory.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH duplicate_ids AS (
    SELECT encounter_id, COUNT(*) AS occurrences
    FROM clinical.encounters
    GROUP BY encounter_id
    HAVING COUNT(*) > 1
), counts AS (
    SELECT
        COUNT(*) AS encounter_count,
        COUNT(DISTINCT e.encounter_id) AS distinct_encounter_ids,
        COUNT(*) FILTER (WHERE e.encounter_id IS NULL) AS null_encounter_ids,
        COUNT(*) FILTER (WHERE p.patient_id IS NOT NULL) AS valid_patient_references,
        COUNT(*) FILTER (WHERE p.patient_id IS NULL) AS unmatched_patient_references,
        COUNT(*) FILTER (WHERE e.patient_id IS NULL) AS null_patient_references,
        COUNT(*) FILTER (WHERE e.patient_id IS NOT NULL AND p.patient_id IS NULL)
            AS orphan_patient_references,
        COUNT(DISTINCT e.patient_id) FILTER (WHERE p.patient_id IS NULL)
            AS distinct_orphan_patient_ids,
        COUNT(*) FILTER (WHERE v.provider_id IS NOT NULL) AS valid_provider_references,
        COUNT(*) FILTER (WHERE v.provider_id IS NULL) AS unmatched_provider_references,
        COUNT(*) FILTER (WHERE e.provider_id IS NULL) AS null_provider_references,
        COUNT(*) FILTER (WHERE e.provider_id IS NOT NULL AND v.provider_id IS NULL)
            AS orphan_provider_references,
        COUNT(*) FILTER (WHERE e.department_id IS NOT NULL) AS recorded_departments,
        COUNT(*) FILTER (WHERE e.department_id IS NULL) AS null_recorded_departments,
        COUNT(*) FILTER (WHERE d.department_id IS NOT NULL) AS valid_recorded_departments,
        COUNT(*) FILTER (WHERE e.department_id IS NOT NULL AND d.department_id IS NULL)
            AS orphan_recorded_departments,
        COUNT(*) FILTER (WHERE e.admission_date IS NULL) AS null_admission_dates
    FROM clinical.encounters AS e
    LEFT JOIN clinical.patients AS p ON e.patient_id = p.patient_id
    LEFT JOIN clinical.providers AS v ON e.provider_id = v.provider_id
    LEFT JOIN clinical.departments AS d ON e.department_id = d.department_id
), duplicates AS (
    SELECT COUNT(*) AS duplicate_id_groups,
           COALESCE(SUM(occurrences - 1), 0)::bigint AS duplicate_extra_rows
    FROM duplicate_ids
)
SELECT m.metric, m.actual_count
FROM counts AS c
CROSS JOIN duplicates AS x
CROSS JOIN LATERAL (VALUES
    ('source_encounter_count', c.encounter_count),
    ('source_distinct_encounter_ids', c.distinct_encounter_ids),
    ('source_null_encounter_ids', c.null_encounter_ids),
    ('source_duplicate_encounter_id_groups', x.duplicate_id_groups),
    ('source_duplicate_encounter_extra_rows', x.duplicate_extra_rows),
    ('source_valid_patient_references', c.valid_patient_references),
    ('source_unmatched_patient_references', c.unmatched_patient_references),
    ('source_null_patient_references', c.null_patient_references),
    ('source_orphan_patient_references', c.orphan_patient_references),
    ('source_distinct_orphan_patient_ids', c.distinct_orphan_patient_ids),
    ('source_valid_provider_references', c.valid_provider_references),
    ('source_unmatched_provider_references', c.unmatched_provider_references),
    ('source_null_provider_references', c.null_provider_references),
    ('source_orphan_provider_references', c.orphan_provider_references),
    ('source_nonnull_recorded_departments', c.recorded_departments),
    ('source_null_recorded_departments', c.null_recorded_departments),
    ('source_valid_recorded_departments', c.valid_recorded_departments),
    ('source_orphan_recorded_departments', c.orphan_recorded_departments),
    ('source_null_admission_dates', c.null_admission_dates)
) AS m(metric, actual_count)
ORDER BY m.metric;

COMMIT;
