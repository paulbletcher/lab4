-- DE04 Phase 6: aggregate source billing integrity evidence.
-- Execute against healthtech in a verified read-only session.
-- One source row per billing_id. Only the encounter primary key is joined.
-- SUM preserves recorded negative values and SQL NULL semantics.
-- Exact identifiers and amounts are compared separately by a memory-only stream.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH duplicate_ids AS (
    SELECT billing_id, COUNT(*) AS occurrences
    FROM clinical.billing
    GROUP BY billing_id
    HAVING COUNT(*) > 1
), duplicates AS (
    SELECT COUNT(*) AS duplicate_id_groups,
           COALESCE(SUM(occurrences - 1), 0)::bigint AS duplicate_extra_rows
    FROM duplicate_ids
), counts AS (
    SELECT
        COUNT(*) AS billing_record_count,
        COUNT(DISTINCT b.billing_id) AS distinct_billing_ids,
        COUNT(*) FILTER (WHERE b.billing_id IS NULL) AS null_billing_ids,
        COUNT(b.charge_amount) AS nonnull_charge_count,
        COUNT(b.paid_amount) AS nonnull_payment_count,
        COUNT(*) FILTER (WHERE b.charge_amount IS NULL) AS null_charge_count,
        COUNT(*) FILTER (WHERE b.paid_amount IS NULL) AS null_payment_count,
        SUM(b.charge_amount) AS total_charges,
        SUM(b.paid_amount) AS total_payments,
        COUNT(*) FILTER (WHERE b.charge_amount < 0) AS negative_charge_count,
        COUNT(*) FILTER (WHERE b.paid_amount < 0) AS negative_payment_count,
        COUNT(*) FILTER (WHERE b.paid_amount > b.charge_amount) AS payments_exceeding_charges,
        COUNT(*) FILTER (WHERE e.encounter_id IS NOT NULL) AS valid_encounter_associations,
        COUNT(*) FILTER (WHERE e.encounter_id IS NULL) AS orphan_billing_records,
        SUM(b.charge_amount) FILTER (WHERE e.encounter_id IS NULL) AS orphan_charges,
        SUM(b.paid_amount) FILTER (WHERE e.encounter_id IS NULL) AS orphan_payments,
        COUNT(*) FILTER (WHERE b.encounter_id IS NULL) AS null_source_encounter_ids
    FROM clinical.billing AS b
    LEFT JOIN clinical.encounters AS e ON b.encounter_id = e.encounter_id
)
SELECT m.metric, m.actual_value
FROM counts AS c
CROSS JOIN duplicates AS d
CROSS JOIN LATERAL (VALUES
    ('billing_record_count', c.billing_record_count),
    ('distinct_billing_ids', c.distinct_billing_ids),
    ('null_billing_ids', c.null_billing_ids),
    ('duplicate_billing_id_groups', d.duplicate_id_groups),
    ('duplicate_billing_extra_rows', d.duplicate_extra_rows),
    ('nonnull_charge_count', c.nonnull_charge_count),
    ('nonnull_payment_count', c.nonnull_payment_count),
    ('null_charge_count', c.null_charge_count),
    ('null_payment_count', c.null_payment_count),
    ('total_charges', c.total_charges),
    ('total_payments', c.total_payments),
    ('negative_charge_count', c.negative_charge_count),
    ('negative_payment_count', c.negative_payment_count),
    ('payments_exceeding_charges', c.payments_exceeding_charges),
    ('valid_encounter_associations', c.valid_encounter_associations),
    ('orphan_billing_records', c.orphan_billing_records),
    ('orphan_charges', c.orphan_charges),
    ('orphan_payments', c.orphan_payments),
    ('null_source_encounter_ids', c.null_source_encounter_ids)
) AS m(metric, actual_value)
ORDER BY m.metric;

COMMIT;
