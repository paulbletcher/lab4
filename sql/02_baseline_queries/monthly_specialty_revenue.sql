
-- DE04 Phase 2
-- Baseline Query 4: Monthly Specialty Revenue
--
-- Business question:
-- How much revenue does each specialty generate
-- every month?
--
-- Measures:
-- Total billing records, total charges,
-- recorded payments and charge-payment difference.

BEGIN TRANSACTION READ ONLY;

SELECT
    DATE_TRUNC('month', b.billed_at)::date
        AS billing_month,

    e.specialty_id,
    s.specialty_name,

    COUNT(*) AS billing_record_count,

    SUM(b.charge_amount) AS total_charges,

    SUM(b.paid_amount) AS total_paid,

    SUM(b.charge_amount) - SUM(b.paid_amount)
        AS charge_payment_difference

FROM clinical.billing AS b

LEFT JOIN clinical.encounters AS e
    ON b.encounter_id = e.encounter_id

LEFT JOIN clinical.specialties AS s
    ON e.specialty_id = s.specialty_id

GROUP BY
    DATE_TRUNC('month', b.billed_at)::date,
    e.specialty_id,
    s.specialty_name

ORDER BY
    billing_month NULLS LAST,
    s.specialty_name NULLS LAST,
    e.specialty_id;

COMMIT;
