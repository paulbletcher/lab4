# DE04 Phase 7 - 12x reporting preparation

**Outcome: PASS.** Created and populated healthtech_reporting_12 from healthtech_bench_12 using the existing local implementation. Built-in reconciliation and four reporting smoke tests passed. Independent 12x correctness validation remains a separate next task.

## Execution and identity

- Endpoint: 127.0.0.1:5434; container healthtech_de04; PostgreSQL 16.15 (Debian 16.15-1.pgdg13+2).
- The destination was confirmed absent before creation. No existing database was dropped, replaced, truncated or reused.
- Identity was verified before bootstrap, each DDL script, ETL, ANALYZE, and smoke execution. Source access used the existing read-only repeatable-read configuration.
- ETL invocation UTC: 2026-12-04T13:54:49.440679+00:00.
- Advisory lock acquired UTC: 2026-12-04T13:54:50.155Z.
- ETL completed UTC: 2026-12-04T14:20:11.823Z.
- Existing ETL elapsed duration: 1521.707 seconds (25 minutes 21.707 seconds). This is refresh duration, not a query performance measurement.
- Batch size 5,000; idempotency repetition disabled, matching the successful 4x preparation. Credentials were read by the existing project helper and are not included.

## DDL and publication

Applied the same scripts used for 4x, in order: 01 database/schema, 02 dimensions, 03 facts, 04 bridges, 05 aggregates, 06 publication metadata, 07 constraints/indexes. All succeeded without runtime warnings; all 15 data tables plus publication metadata were verified present before loading.

Reused the existing SCD Type 2 behavior, surrogate mapping, bridge loading, aggregate calculations, advisory lock, reconciliation and atomic publication. No implementation or reporting SQL files were changed.

Built-in reconciliation: **PASS**. Log evidence: 2026-12-04 14:19:25,824Z INFO validation passed: counts mappings bridges billing summaries provider_history stable_keys.

Source snapshot UTC: 2026-12-04T13:54:50.255336+00:00. Successful publication UTC: 2026-12-04T14:20:10.876716+00:00. Publication metadata singleton ID: 1.

## Source row counts

| Clinical table | Rows |
| --- | ---: |
| specialties | 12 |
| departments | 33 |
| providers | 318 |
| patients | 40,520 |
| encounters | 1,664,256 |
| diagnoses | 3,067,344 |
| procedures | 1,516,524 |
| billing | 1,639,344 |

Total source rows: 7,928,351. Counts and table mutation counters match the post-execution read-only check.

## Reporting table counts

| Reporting data table | Rows |
| --- | ---: |
| dim_date | 733 |
| dim_specialty | 13 |
| dim_patient | 40,520 |
| dim_visit_type | 4 |
| dim_diagnosis | 37 |
| dim_procedure | 15 |
| dim_provider | 318 |
| fact_encounter | 1,664,256 |
| fact_billing | 1,639,344 |
| bridge_encounter_diagnosis | 3,042,144 |
| bridge_encounter_procedure | 1,516,524 |
| agg_monthly_specialty_activity | 864 |
| agg_diagnosis_procedure | 555 |
| agg_specialty_readmission | 12 |
| agg_monthly_specialty_revenue | 312 |

Both fact counts match the expected source populations exactly. Dimension and aggregate counts are measured values; they were not assumed to triple.

Final observed database size: **1,112,415,255 bytes**, displayed by PostgreSQL as **1061 MB**.

## Statistics and smoke tests

ANALYZE completed on all 15 reporting data tables after successful publication. Per-table timestamps are in JSON. Publication metadata remained unchanged during ANALYZE. No indexes, resource limits or PostgreSQL configuration were changed.

| Existing reporting query | Returned rows | Executions | Result |
| --- | ---: | ---: | --- |
| specialty_activity | 864 | 1 | PASS |
| diagnosis_procedure_combinations | 555 | 1 | PASS |
| readmission_rates | 12 | 1 | PASS |
| monthly_specialty_revenue | 312 | 1 | PASS |

Each query executed once in a verified read-only repeatable-read destination transaction. All returned results, with no SQL errors, no assigned transaction ID and rollback cleanup. Aggregate rows were consumed in memory and not exported. No query execution timings, EXPLAIN, benchmark runner or correctness validator were used.

## Errors and retained data-quality warnings

No execution errors or preparation blockers. The ETL retained these existing source-quality conditions under the approved rules:

| Quality metric | Count |
| --- | ---: |
| billing_negative_charges | 1,692 |
| billing_payments_exceed_charges | 6,924 |
| billing_unmatched_encounters | 3,732 |
| encounter_unresolved_patients | 1,140 |
| encounter_unresolved_provider_versions | 1,664,256 |

Historical provider versions were not backdated: 2,880 source provider references are unmatched, and 1,661,376 encounter references predate first observation. No manual corrections were attempted.

## Preservation and final verification

- The 12x source row counts and table insert/update/delete counters are unchanged; extraction used read-only source access.
- The 4x reporting row counts, publication metadata and table mutation counters are unchanged.
- All 394 pre-existing protected files retain their SHA-256 hashes, including Phase 7.2a implementation/tests, Phase 7.2b evidence, 4x correctness evidence, original inputs and Phase 2 baseline evidence.
- The existing refresh-log prefix is unchanged; only this run's aggregate log lines were appended.
- Docker resources remain 1 CPU, 1 GiB memory and 64 MiB shared memory. Original clinical and reporting databases were not write targets.
- git diff --check passed. No fetch, pull, commit or push was performed.

**Next:** independent 12x correctness validation using the existing validate_reporting_scale.py. That validator and performance benchmarks were not run in this task.
