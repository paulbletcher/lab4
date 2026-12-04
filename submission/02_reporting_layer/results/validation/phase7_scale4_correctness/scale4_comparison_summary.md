# Phase 7: 4x reporting correctness comparison

Final result: **PASS**. Execution: SUCCESS.

## Objective and scope

Independent aggregate comparison using the existing four baseline and four reporting SELECTs. This is correctness validation, not a performance benchmark. No Phase 6 suites or refresh ran.

Started UTC: 2026-12-04T13:47:32.911965+00:00. Completed UTC: 2026-12-04T13:48:19.707998+00:00.
Endpoint: 127.0.0.1:5434. Factor: 4.

## Database identities and snapshots

| Role | Database | PostgreSQL | Read only / default read only | Isolation | Snapshot | Assigned XID |
| --- | --- | --- | --- | --- | --- | --- |
| source | healthtech_bench_4 | 16.15 (Debian 16.15-1.pgdg13+2) | on / on | repeatable read | 896:896: | None |
| reporting | healthtech_reporting_4 | 16.15 (Debian 16.15-1.pgdg13+2) | on / on | repeatable read | 896:896: | None |

One consistent REPEATABLE READ snapshot per database covers all four reports and supplementary SELECTs. Statements ran sequentially. Separate database transactions cannot share an atomic cross-database snapshot; matching snapshot identifiers do not establish atomicity or freshness relative to publication.

Publication metadata: [{"metadata_id": 1, "last_successful_refresh_at": "2026-12-04T13:25:44.224603+00:00", "source_snapshot_at": "2026-12-04T13:19:43.841952+00:00"}].

## Methodology

- Compare the union of normalized business keys; ignore ordering, surrogate keys and descriptions.
- Missing/unmatched source specialties map to NULL (the reporting unknown member). Unknown months remain NULL.
- NULL/space-only visit types map to unknown using Phase 6 btrim semantics. Preserve every usable value exactly.
- Activity: calculate distinct valid patients directly with a source patients LEFT JOIN at normalized grain. Compare original baseline encounter counts separately. Never add distinct counts across merged groups.
- Combinations: compare original ICD-10/CPT values and distinct encounter counts; exclude blank codes under the adopted rules.
- Readmission: reuse the original valid-patient/date, complete-observation and day-1–30 return calculation. Merge source numerators/denominators by original specialty and recalculate percentages with two-place Decimal rounding.
- Revenue: use billing month, retain orphan bills and negatives, merge charges/payments separately using SQL SUM NULL semantics, then derive charge-payment difference. NULL never becomes zero.
- Detect duplicate raw source and normalized business keys separately. Counts and Decimal metrics compare exactly.

## Report results

| Report | Source groups | Reporting groups | Exact groups | Different groups | Missing groups | Extra groups | Result |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| specialty_activity | 864 | 864 | 864 | 0 | 0 | 0 | PASS |
| diagnosis_procedure_combinations | 555 | 555 | 555 | 0 | 0 | 0 | PASS |
| readmission_rates | 12 | 12 | 12 | 0 | 0 | 0 | PASS |
| monthly_specialty_revenue | 312 | 312 | 312 | 0 | 0 | 0 | PASS |

Duplicate and formula checks, exact metric differences, missing/extra keys, all eight query hashes, and per-query fetched row counts are recorded in the companion JSON. No complete result sets are exported.

## Expected business-rule differences

Raw-versus-valid patients differ in 88 normalized groups. Raw report-cell sum: 137389; valid report-cell sum: 137294. Unresolved patient encounter references: 380. These cell sums are not network-wide distinct totals.
Non-NULL blank-code source rows: [{"record_type": "procedures", "blank_code_rows": 0}, {"record_type": "diagnoses", "blank_code_rows": 0}]. Excluded baseline code-pair groups: 0.

## Unexpected discrepancies and safety

Unexpected discrepancies: none.
Query hashes unchanged: True.
Write protection: Verified default/transaction read-only=on, REPEATABLE READ, unchanged per-database snapshots and no assigned transaction IDs at start/end. SELECT-only execution; rollback cleanup.
The validator issued SELECT statements only and rolled back/closed both read-only transactions. Snapshot/transaction checks verify this validator's behavior; they cannot rule out unrelated external writers.

## Diagnostic durations (not benchmark measurements)

Total validation duration: 46.794104 seconds. Per-query diagnostic durations and UTC timestamps are in JSON. No cold/warm procedure, EXPLAIN, ANALYZE, container restart, optimization or measurement runner was executed.

Error: null.
