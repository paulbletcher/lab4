-- DE04 Phase 6: aggregate reporting billing integrity evidence.
-- Execute against healthtech_reporting in a verified read-only session.
-- Preserve one fact per billing_id. Join only encounter primary/unique keys.
-- The expected encounter key is derived independently from source_encounter_id.
-- NULL amounts remain NULL and charges/payments are aggregated separately.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH duplicate_ids AS (
    SELECT billing_id, COUNT(*) AS occurrences
    FROM reporting.fact_billing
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
        COUNT(*) FILTER (WHERE expected.encounter_key IS NOT NULL) AS valid_encounter_associations,
        COUNT(*) FILTER (WHERE b.encounter_key IS NULL) AS orphan_billing_records,
        SUM(b.charge_amount) FILTER (WHERE b.encounter_key IS NULL) AS orphan_charges,
        SUM(b.paid_amount) FILTER (WHERE b.encounter_key IS NULL) AS orphan_payments,
        COUNT(*) FILTER (WHERE b.source_encounter_id IS NULL) AS null_source_encounter_ids,
        COUNT(*) FILTER (WHERE b.encounter_key IS DISTINCT FROM expected.encounter_key)
            AS incorrect_encounter_keys,
        COUNT(*) FILTER (WHERE b.encounter_key IS NOT NULL AND assigned.encounter_key IS NULL)
            AS dangling_encounter_keys,
        COUNT(*) FILTER (
            WHERE b.encounter_key IS NOT NULL
              AND assigned.encounter_id IS DISTINCT FROM b.source_encounter_id
        ) AS assigned_encounter_identity_mismatches
    FROM reporting.fact_billing AS b
    LEFT JOIN reporting.fact_encounter AS expected
        ON b.source_encounter_id = expected.encounter_id
    LEFT JOIN reporting.fact_encounter AS assigned
        ON b.encounter_key = assigned.encounter_key
), summary_totals AS (
    -- Billing summaries do not join diagnosis or procedure bridges.
    SELECT SUM(billing_record_count) AS summary_billing_record_count,
           SUM(total_charges) AS summary_total_charges,
           SUM(total_paid) AS summary_total_payments
    FROM reporting.agg_monthly_specialty_revenue
)
SELECT m.metric, m.actual_value
FROM counts AS c
CROSS JOIN duplicates AS d
CROSS JOIN summary_totals AS s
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
    ('null_source_encounter_ids', c.null_source_encounter_ids),
    ('incorrect_encounter_keys', c.incorrect_encounter_keys),
    ('dangling_encounter_keys', c.dangling_encounter_keys),
    ('assigned_encounter_identity_mismatches', c.assigned_encounter_identity_mismatches),
    ('summary_billing_record_count', s.summary_billing_record_count),
    ('summary_total_charges', s.summary_total_charges),
    ('summary_total_payments', s.summary_total_payments)
) AS m(metric, actual_value)
ORDER BY m.metric;

COMMIT;
