# HealthTech reporting layer - Implementation and evidence handover

Date: 2026-12-04. Retain PostgreSQL and the separate `healthtech_reporting.reporting` database on existing infrastructure. Clinical extraction remains read-only. The original preference in initial_architecture.md (reference retained in working project or supplied separately) is upheld by measured reporting results, with its shared-resource limitation still applicable.

## Model and operation

The [source ERD](../../../01_written_diagnosis/docs/architecture/source_erd.md), [reporting ERD](../architecture/reporting_erd.md), [consolidated model](../architecture/reporting_model.md), [grain definitions](../architecture/grain_definition.md), [bridge design](../architecture/bridge_design.md) and [provider-history design](../architecture/provider_history_design.md) explain the original 16-table reporting model. Its structures are seven dimensions, two facts, two bridges, four summaries and publication metadata. Phase 9 adds one separate monitoring table; it does not change their grains or business rules.

`fact_encounter` represents one encounter; `fact_billing` represents one bill, including unattributed orphan bills. Independent diagnosis/procedure bridges represent distinct encounter-code associations. Financial measures are never multiplied through those bridges. Provider versions preserve observed department changes; unsupported historical links stay NULL. Current descriptions may be corrected separately from assignment-version changes.

The [reporting DDL](../../sql/04_reporting_ddl/) supplies tables, constraints and indexes. The [refresh script](../../scripts/refresh_reporting.py) reads a consistent source snapshot into temporary staging, applies [transformations](../../sql/05_data_loading/transform_and_load.sql), validates independently and publishes reporting data and timestamps in one transaction. The shared transaction-level advisory lock rejects overlapping refreshes. Stable surrogate keys and retained provider history survive full reloads. Publication failure retains previously committed data. Readers needing several reports from one publication use a consistent read transaction.

The [refresh design](../architecture/refresh_design.md) sets a daily 02:00 UTC engineering assumption and supports manual runs. No scheduler is installed. Assign a named reporting/DBA owner; review history, last publication and source age before using reports. Investigate failed or interrupted runs, then retry through the same guarded refresh entry point. Do not run source `schema.sql` or `load.sql` against an existing database. Do not rerun benchmark scripts as part of ordinary refresh operations.

## Report outputs and correctness

The four [reporting queries](../../sql/07_reporting_queries/) answer activity, code combinations, readmissions and revenue using stored summaries. [Saved source/reporting outputs](../../../01_written_diagnosis/results/validation/phase6_initial_comparison/) contain 864, 555, 12 and 312 groups respectively. These CSVs are original-sized aggregate outputs; benchmarks use larger scales.

The [Phase 6 final summary](../../results/validation/phase6_final_summary.md) reconciles all groups, 138,688 encounters, 136,612 bills, billing values, bridge associations, readmission boundaries and unknown mappings. It records exact repeated-load equality across 15 data tables using existing Phase 5 evidence; publication timestamps and monitoring history are intentionally excluded from idempotency comparisons. [4x correctness](../../results/validation/phase7_scale4_correctness/scale4_comparison_summary.md) and [12x correctness](../../results/validation/phase7_scale12_correctness/scale12_comparison_summary.md) support the measured scales. Completed correctness and performance work was not repeated for packaging.

## Performance and costs

Default scale is generator factor 4; three times default is factor 12. These labels describe event replication, not independent new patient populations. Static tables stay fixed.

| Report | Original 4x warm median ms | Reporting 4x warm median ms | Original 12x warm median ms | Reporting 12x warm median ms |
| --- | ---: | ---: | ---: | ---: |
| Activity | 3564.370 | 3.755 | 13505.108 | 4.119 |
| Combinations | 9805.943 | 2.209 | 31652.584 | 3.233 |
| Readmissions | 5423.356 | 0.676 | 33520.093 | 0.611 |
| Revenue | 3101.410 | 2.174 | 6553.990 | 1.836 |

The [performance report](../../results/performance/phase7_final_performance_report.md) retains every cold timing, every warm sample, medians, evidence paths and measured scale comparisons. The [plan analysis](../../results/performance/phase7_execution_plan_analysis.md) covers all 16 saved original/reporting plans. The [optimization decision](../../results/performance/phase7_optimization_decisions.md) retains current queries and indexes: requests read 864/555/12/312 summary rows rather than scanning and combining large facts. Costs move into refresh time, storage and freshness delay; summary cardinalities happen to remain fixed in these scaled datasets.

Five warm samples and restart-based cold-buffer measurements do not establish cold OS caches or all workload variability. Runs occurred on different dates. No numerical business latency threshold, high-concurrency guarantee or superiority over MongoDB is established. The required indexes-only alternative was not separately measured; the omission remains open. No Phase 7 benchmarks were repeated.

## Reproducibility and remaining limits

The original 16 tables are verified by the existing catalog validator; Phase 9 extends it to 17 tables. Its constraints still do not fully enforce every provider-history rule: interval overlaps and nullable fields require refresh validation. Original encounter provider keys remain unknown where encounters predate the first observed assignments. See the [history recoverability assessment](../../../01_written_diagnosis/docs/architecture/provider_history_recoverability.md) and [business requirements](../architecture/business_requirements.md) for readmission, finance and identity assumptions.

Monitoring installation, controlled success/failure/skip tests, source-protection checks and operational query evidence are documented in [refresh monitoring](../../../05_additional_improvement/docs/design_notes/refresh_monitoring.md). The packaged source/schema and ERD definitions must be read with that monitoring addendum, which describes the additional table without changing the original relationships.

A full clean-database rebuild was not performed: the current instruction protects existing databases and prohibits destructive source loading. Such reproduction requires a separately approved disposable environment and source-handling arrangement. No recovery SLA, automatic notification, scheduler or automated interrupted-run reconciliation is claimed.
