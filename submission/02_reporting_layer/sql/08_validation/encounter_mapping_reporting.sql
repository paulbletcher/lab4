-- DE04 Phase 6.4: aggregate encounter-fact mapping evidence.
-- Execute only against healthtech_reporting in a verified read-only session.
-- Local patient checks are supplemented by exact source comparisons in memory.
-- Missing provider history is not proof of a missing source provider; source
-- membership is checked independently before classifying unresolved mappings.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH duplicate_ids AS (
    SELECT encounter_id, COUNT(*) AS occurrences
    FROM reporting.fact_encounter
    GROUP BY encounter_id
    HAVING COUNT(*) > 1
), provider_history AS (
    SELECT provider_id, MIN(valid_from) AS first_observed
    FROM reporting.dim_provider
    GROUP BY provider_id
), counts AS (
    SELECT
        COUNT(*) AS encounter_count,
        COUNT(DISTINCT f.encounter_id) AS distinct_encounter_ids,
        COUNT(*) FILTER (WHERE f.encounter_id IS NULL) AS null_encounter_ids,
        COUNT(*) FILTER (WHERE f.patient_key IS NOT NULL) AS nonnull_patient_keys,
        COUNT(*) FILTER (WHERE f.patient_key IS NULL) AS null_patient_keys,
        COUNT(*) FILTER (WHERE f.patient_key IS NOT NULL AND p.patient_key IS NULL)
            AS dangling_patient_keys,
        COUNT(*) FILTER (
            WHERE f.patient_key IS NOT NULL
              AND p.patient_id IS DISTINCT FROM f.source_patient_id
        ) AS patient_key_identity_mismatches,
        COUNT(*) FILTER (WHERE f.patient_key IS DISTINCT FROM expected.patient_key)
            AS patient_dimension_lookup_mismatches,
        COUNT(*) FILTER (WHERE f.provider_key IS NULL) AS null_provider_keys,
        COUNT(*) FILTER (WHERE f.provider_key IS NOT NULL) AS nonnull_provider_keys,
        COUNT(*) FILTER (WHERE h.provider_id IS NULL) AS without_provider_history,
        COUNT(*) FILTER (
            WHERE h.first_observed IS NOT NULL
              AND d.full_date < (h.first_observed AT TIME ZONE 'UTC')::date
        ) AS predates_provider_history,
        COUNT(*) FILTER (
            WHERE h.provider_id IS NOT NULL
              AND (h.first_observed IS NULL OR d.full_date IS NULL
                   OR d.full_date >= (h.first_observed AT TIME ZONE 'UTC')::date)
        ) AS other_provider_reason,
        COUNT(*) FILTER (WHERE f.recorded_department_id IS NOT NULL)
            AS recorded_departments,
        COUNT(*) FILTER (WHERE f.recorded_department_id IS NULL)
            AS null_recorded_departments,
        COUNT(*) FILTER (WHERE d.date_key IS NULL) AS missing_admission_date_members
    FROM reporting.fact_encounter AS f
    LEFT JOIN reporting.dim_patient AS p ON f.patient_key = p.patient_key
    LEFT JOIN reporting.dim_patient AS expected ON f.source_patient_id = expected.patient_id
    LEFT JOIN provider_history AS h ON f.source_provider_id = h.provider_id
    LEFT JOIN reporting.dim_date AS d ON f.admission_date_key = d.date_key
), duplicates AS (
    SELECT COUNT(*) AS duplicate_id_groups,
           COALESCE(SUM(occurrences - 1), 0)::bigint AS duplicate_extra_rows
    FROM duplicate_ids
)
SELECT m.metric, m.actual_count
FROM counts AS c
CROSS JOIN duplicates AS x
CROSS JOIN LATERAL (VALUES
    ('reporting_fact_encounter_count', c.encounter_count),
    ('reporting_distinct_encounter_ids', c.distinct_encounter_ids),
    ('reporting_null_encounter_ids', c.null_encounter_ids),
    ('reporting_duplicate_encounter_id_groups', x.duplicate_id_groups),
    ('reporting_duplicate_encounter_extra_rows', x.duplicate_extra_rows),
    ('reporting_nonnull_patient_keys', c.nonnull_patient_keys),
    ('reporting_null_patient_keys', c.null_patient_keys),
    ('reporting_dangling_patient_keys', c.dangling_patient_keys),
    ('reporting_patient_key_identity_mismatches', c.patient_key_identity_mismatches),
    ('reporting_patient_dimension_lookup_mismatches', c.patient_dimension_lookup_mismatches),
    ('reporting_null_provider_keys', c.null_provider_keys),
    ('reporting_nonnull_provider_keys', c.nonnull_provider_keys),
    ('reporting_references_without_observed_provider_history', c.without_provider_history),
    ('reporting_encounters_predating_first_observed_provider_version', c.predates_provider_history),
    ('reporting_other_provider_mapping_reason_count', c.other_provider_reason),
    ('reporting_nonnull_recorded_departments', c.recorded_departments),
    ('reporting_null_recorded_departments', c.null_recorded_departments),
    ('reporting_missing_admission_date_members', c.missing_admission_date_members)
) AS m(metric, actual_count)
ORDER BY m.metric;

COMMIT;
