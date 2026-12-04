# Phase 7: 12x reporting correctness comparison

Final result: **PASS**. Execution: SUCCESS.

## Objective and scope

Independent aggregate comparison using the existing four baseline and four reporting SELECTs. This is correctness validation, not a performance benchmark. No Phase 6 suites or refresh ran.

Started UTC: 2026-12-04T14:29:13.900950+00:00. Completed UTC: 2026-12-04T14:31:00.736098+00:00.
Endpoint: 127.0.0.1:5434. Factor: 12.

## Database identities and snapshots

| Role | Database | PostgreSQL | Read only / default read only | Isolation | Snapshot | Assigned XID |
| --- | --- | --- | --- | --- | --- | --- |
| source | healthtech_bench_12 | 16.15 (Debian 16.15-1.pgdg13+2) | on / on | repeatable read | 924:924: | None |
| reporting | healthtech_reporting_12 | 16.15 (Debian 16.15-1.pgdg13+2) | on / on | repeatable read | 924:924: | None |

One consistent REPEATABLE READ snapshot per database covers all four reports and supplementary SELECTs. Statements ran sequentially. Separate database transactions cannot share an atomic cross-database snapshot; matching snapshot identifiers do not establish atomicity or freshness relative to publication.

Publication metadata: [{"metadata_id": 1, "last_successful_refresh_at": "2026-12-04T14:20:10.876716+00:00", "source_snapshot_at": "2026-12-04T13:54:50.255336+00:00"}].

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

Raw-versus-valid patients differ in 88 normalized groups. Raw report-cell sum: 137389; valid report-cell sum: 137294. Unresolved patient encounter references: 1140. These cell sums are not network-wide distinct totals.
Non-NULL blank-code source rows: [{"record_type": "diagnoses", "blank_code_rows": 0}, {"record_type": "procedures", "blank_code_rows": 0}]. Excluded baseline code-pair groups: 0.

## Unexpected discrepancies and safety

Unexpected discrepancies: none.
Query hashes unchanged: True.
Write protection: Verified default/transaction read-only=on, REPEATABLE READ, unchanged per-database snapshots and no assigned transaction IDs at start/end. SELECT-only execution; rollback cleanup.
The validator issued SELECT statements only and rolled back/closed both read-only transactions. Snapshot/transaction checks verify this validator's behavior; they cannot rule out unrelated external writers.

## Diagnostic durations (not benchmark measurements)

Total validation duration: 106.834777 seconds. Per-query diagnostic durations and UTC timestamps are in JSON. No cold/warm procedure, EXPLAIN, ANALYZE, container restart, optimization or measurement runner was executed.

Error: null.

## Final preservation verification

- Insert/update/delete counters remained unchanged for healthtech_bench_12, healthtech_reporting_12 and healthtech_reporting_4. Database statistics reset timestamps also remained unchanged.
- The 12x and 4x reporting publication metadata remained unchanged. Only read-only identity, metadata and mutation-counter checks accessed the 4x reporting database; factor 4 validation was not rerun.
- All 396 pre-existing protected files retained their SHA-256 hashes, including all prior Phase 7 evidence. The validator and all eight query files are unchanged.
- Before/after counter snapshots, preservation results and prior Phase 7 evidence hashes are included in the companion JSON final_verification section.
- No new offline tests were run. The unchanged validator's previously completed focused tests were not rerun.
- git diff --check passed. No ETL, refresh, maintenance, optimization, configuration changes, performance benchmark, GitHub access, commit or push occurred.
