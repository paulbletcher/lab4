-- DE04 Phase 6.2: Readmission rates by original discharge specialty.
-- Grain: one row per original discharge specialty, including unknown key 0.
-- Phase 5 assesses valid-patient discharges independently for days 1-30
-- with complete follow-up. A zero denominator gives a NULL percentage.
SELECT
    a.specialty_key,
    s.specialty_id,
    s.specialty_name,
    a.eligible_discharge_count AS eligible_discharges,
    a.readmitted_discharge_count AS readmitted_discharges,
    ROUND(
        100.0 * a.readmitted_discharge_count
        / NULLIF(a.eligible_discharge_count, 0),
        2
    ) AS readmission_rate_pct
FROM reporting.agg_specialty_readmission AS a
LEFT JOIN reporting.dim_specialty AS s
    ON a.specialty_key = s.specialty_key
ORDER BY
    readmission_rate_pct DESC NULLS LAST,
    a.specialty_key;
