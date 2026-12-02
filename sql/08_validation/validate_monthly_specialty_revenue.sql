-- Validate monthly specialty revenue against
-- the original billing table.

BEGIN TRANSACTION READ ONLY;

WITH revenue_report AS (
    SELECT
        DATE_TRUNC('month', b.billed_at)::date
            AS billing_month,
        e.specialty_id,
        s.specialty_name,
        COUNT(*) AS billing_record_count,
        SUM(b.charge_amount) AS total_charges,
        SUM(b.paid_amount) AS total_paid

    FROM clinical.billing AS b

    LEFT JOIN clinical.encounters AS e
        ON b.encounter_id = e.encounter_id

    LEFT JOIN clinical.specialties AS s
        ON e.specialty_id = s.specialty_id

    GROUP BY
        DATE_TRUNC('month', b.billed_at)::date,
        e.specialty_id,
        s.specialty_name
)

SELECT
    COUNT(*) AS report_rows,

    COUNT(DISTINCT billing_month) AS total_months,

    SUM(billing_record_count) AS reported_billing_records,

    (SELECT COUNT(*) FROM clinical.billing)
        AS source_billing_records,

    SUM(total_charges) AS reported_charges,

    (SELECT SUM(charge_amount) FROM clinical.billing)
        AS source_charges,

    SUM(total_paid) AS reported_payments,

    (SELECT SUM(paid_amount) FROM clinical.billing)
        AS source_payments,

    SUM(billing_record_count) FILTER (
        WHERE specialty_name IS NULL
    ) AS unattributed_billing_records,

    SUM(total_charges) FILTER (
        WHERE specialty_name IS NULL
    ) AS unattributed_charges,

    SUM(total_paid) FILTER (
        WHERE specialty_name IS NULL
    ) AS unattributed_payments

FROM revenue_report;

COMMIT;