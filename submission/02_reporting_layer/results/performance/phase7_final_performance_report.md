# Phase 7.5: Final reporting-layer performance report

Date: 2026-12-04 UTC. The four reporting queries passed correctness validation at 4x and 12x and completed all eight benchmark combinations successfully. At 12x, observed median warm latency was **0.611-4.119 ms**. The recommended decision is to retain the existing implementation; formal numerical latency compliance remains unconfirmed.

## Objective, evidence and methodology

Compare the original clinical reports with the reporting architecture using saved measurements only. No new benchmark, SQL, database connection or Docker operation was performed for this report.

| Layer | Scale | Database | Saved manifest |
| --- | --- | --- | --- |
| Original | 4x | healthtech_bench_4 | [Phase 2, 4x](../../../01_written_diagnosis/results/baseline/default_scale/measurements/run_20261202T160730746Z/measurements.json) |
| Original | 12x | healthtech_bench_12 | [Phase 2, 12x](../../../01_written_diagnosis/results/baseline/3x_scale/measurements/run_20261202T160730746Z/measurements.json) |
| Reporting | 4x | healthtech_reporting_4 | [Phase 7, 4x](../reporting/default_scale/measurements/run_20261204T145349893Z/measurements.json) |
| Reporting | 12x | healthtech_reporting_12 | [Phase 7, 12x](../reporting/3x_scale/measurements/run_20261204T145349893Z/measurements.json) |

Original run: `20261202T160730746Z`; reporting run: `20261204T145349893Z`. Original medians also reconcile to the Phase 2 combined summary (reference retained in working project or supplied separately). Reporting has two per-scale manifests; the runner did not generate a combined reporting summary. This document consolidates their evidence without replacing the manifests.

Both runs used PostgreSQL **16.15**, **1 CPU**, **1 GiB RAM** and 64 MiB container shared memory on the existing infrastructure. Settings were `shared_buffers=128MB`, `work_mem=4MB`, `max_parallel_workers_per_gather=2`, `jit=on` and server `statement_timeout=0`. Encounters increase from **554,752 at 4x** to **1,664,256 at 12x**; billing records increase from **546,448 to 1,639,344**. These are the generator's default factor and three times that factor.

Every query/scale combination ran sequentially using the same procedure:

1. Controlled PostgreSQL container restart and readiness polling, with a 90-second readiness timeout.
2. One timed cold-buffer execution.
3. One untimed priming execution.
4. Five timed warm executions; the median is the numeric middle sample.
5. One separate `EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)` execution.

The client execution watchdog was 120 seconds. The reporting run enabled fail-fast handling and exited with code 0. psql statement elapsed time includes result transfer/client handling, with report output discarded inside the container; connection, restart, transaction guards and COMMIT are outside statement timing. The real query is measured without an added COUNT wrapper or LIMIT. All measurement statements execute in read-only transactions with database identity guards.

Restarts clear PostgreSQL shared buffers but do **not** guarantee cold operating-system caches. Cold and warm measurements remain separate. EXPLAIN timings are instrumented additional executions, not warm samples. The two runs were on different dates; five warm samples do not establish confidence intervals or isolate every environmental effect. The saved runner identifies its procedure as user-reviewed and provisional because the original programme template/cold instructions were unavailable.

Existing [4x correctness](../validation/phase7_scale4_correctness/scale4_comparison_summary.md) and [12x correctness](../validation/phase7_scale12_correctness/scale12_comparison_summary.md) summaries report PASS: 864 activity groups, 555 code pairs, 12 readmission groups and 312 revenue groups, with no unexpected differences. Comparisons apply the adopted Phase 6 business rules, including valid patient relationships and unknown members; original and reporting SQL have different projections and are not asserted to be byte-identical result sets.

## Before-and-after warm performance

All times are milliseconds. Reduction = original median minus reporting median; reduction percentage = reduction / original median x 100; speedup = original median / reporting median. Decimal arithmetic was used for derived values. Percentages are rounded to four decimal places and speedups to one; both are approximate displays.

| Report | Scale | Original median ms | Reporting median ms | Reduction ms | Reduction % | Speedup |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Specialty activity | 4x | 3564.370 | 3.755 | 3560.615 | 99.8947% | 949.2x |
| Specialty activity | 12x | 13505.108 | 4.119 | 13500.989 | 99.9695% | 3278.7x |
| Diagnosis/procedure | 4x | 9805.943 | 2.209 | 9803.734 | 99.9775% | 4439.1x |
| Diagnosis/procedure | 12x | 31652.584 | 3.233 | 31649.351 | 99.9898% | 9790.5x |
| Readmissions | 4x | 5423.356 | 0.676 | 5422.680 | 99.9875% | 8022.7x |
| Readmissions | 12x | 33520.093 | 0.611 | 33519.482 | 99.9982% | 54861.0x |
| Monthly revenue | 4x | 3101.410 | 2.174 | 3099.236 | 99.9299% | 1426.6x |
| Monthly revenue | 12x | 6553.990 | 1.836 | 6552.154 | 99.9720% | 3569.7x |

These are measured warm-to-warm improvements. Their attribution to removed joins, aggregation and I/O is an explanation supported by the plans, not an experiment isolating individual optimizations.

## Individual reporting measurements

These are the eight saved cold samples and all 40 saved warm samples, in execution order within each query. Three-decimal formatting preserves the manifest values; no values were estimated. Priming is untimed and is recorded as successful in each manifest.

| Report | Scale | Cold ms | Warm 1 | Warm 2 | Warm 3 | Warm 4 | Warm 5 | Median ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Specialty activity | 4x | 11.189 | 5.586 | 3.605 | 5.259 | 3.515 | 3.755 | 3.755 |
| Specialty activity | 12x | 7.533 | 3.385 | 5.409 | 4.825 | 3.163 | 4.119 | 4.119 |
| Diagnosis/procedure | 4x | 48.722 | 2.209 | 2.685 | 1.747 | 2.199 | 2.744 | 2.209 |
| Diagnosis/procedure | 12x | 15.994 | 5.230 | 3.233 | 5.169 | 2.368 | 2.482 | 3.233 |
| Readmissions | 4x | 8.602 | 0.558 | 0.644 | 0.684 | 0.676 | 0.700 | 0.676 |
| Readmissions | 12x | 5.117 | 0.495 | 0.540 | 0.611 | 0.748 | 0.702 | 0.611 |
| Monthly revenue | 4x | 16.783 | 2.506 | 1.657 | 2.175 | 2.154 | 2.174 | 2.174 |
| Monthly revenue | 12x | 3.972 | 1.887 | 1.259 | 1.972 | 1.360 | 1.836 | 1.836 |

Eight cold runs, eight primes, 40 warm runs and eight reporting plans succeeded, with no timeouts or SQL errors. The console log (reference retained in working project or supplied separately) retains the invocation, actual process exit code and postflight preservation checks. Plan files are retained under each manifest directory at `<query filename stem>/explain_analyze_buffers.json` for `specialty_activity`, `diagnosis_procedure_combinations`, `readmission_rates` and `monthly_specialty_revenue`.

## Scalability from 4x to 12x

| Report | Reporting median change ms | Reporting 12x / 4x | Original 12x / 4x |
| --- | ---: | ---: | ---: |
| Specialty activity | +0.364 | 1.10x | 3.79x |
| Diagnosis/procedure | +1.024 | 1.46x | 3.23x |
| Readmissions | -0.065 | 0.90x | 6.18x |
| Monthly revenue | -0.338 | 0.84x | 2.11x |

The threefold increase in encounter volume did not produce a comparable deterioration in these reporting latencies: all 12x warm medians remain below 5 ms. The largest observed increase is 1.024 ms for combinations. Without a confirmed budget or statistical uncertainty estimate, this is evidence of small absolute changes in this workload, not a formal claim of statistical or business insignificance. The slightly faster larger-scale readmission/revenue medians do not mean larger databases are inherently faster.

The aggregate row counts remain 864 / 555 / 12 / 312 at both scales, so each reporting request performs nearly the same work. This result is specific to the scaled data: greater month, specialty, visit-type or code diversity could increase aggregate cardinality. Reused patient IDs and dates amplify the clinical readmission self-join: qualifying pairs rise from 699,264 to 6,293,376, ninefold, helping explain its 6.18x clinical latency growth. This is not a forecast for independently generated patient populations.

## Execution-plan findings

All 16 saved plans were reviewed; the [detailed analysis](phase7_execution_plan_analysis.md) contains buffer counts, estimates, sort/hash details and separate planning/execution times. Node totals include descendants and must not be summed as independent costs; parallel node rows/times must be interpreted with loops.

| Report | Scale | Original plan work | Reporting plan work |
| --- | --- | --- | --- |
| Activity | 4x | 554,752 encounters, specialty hash join, external sort and distinct aggregation | 864 aggregate rows, three small dimension hash joins, 95 kB memory sort |
| Activity | 12x | 1,664,256 encounters, parallel external sorts and Gather Merge | Same 864 rows and small joins/sort |
| Combinations | 4x | 948,072 joined rows, four-batch large hashes, external sorts and distinct aggregation | 555 aggregate rows, two small dimension hash joins, 98 kB memory sort |
| Combinations | 12x | 2,844,216 joined rows, 16-batch large hashes and larger external sorts | Same 555 rows and small joins/sort |
| Readmissions | 4x | Repeated scans, self-join rejecting 17,477,088 candidates, spilled deduplication | 12 stored totals, small specialty hash join, 25 kB memory sort |
| Readmissions | 12x | Self-join rejecting 157,293,792 candidates; 21-batch deduplication | Same 12 totals and small join/sort |
| Revenue | 4x | 546,448 billing records, four-batch encounter hash, external sorts and grouped aggregation | 312 stored totals, memoized date index lookups, specialty hash join, 49 kB memory sort |
| Revenue | 12x | 1,639,344 billing records, 16-batch encounter hash; partial hash aggregation and memory sorts | Same 312 totals and memoized joins/sort |

Reporting plans scan no facts or bridges, have accurate scan/join row estimates, single-batch hashes, and zero execution-root shared reads or temporary reads/writes. Their execution-root shared hits are 15 for activity, five for combinations, two for readmissions and 76 for revenue, at each scale. These are block accesses, not unique pages. Shared reads in original plans do not necessarily mean physical-device reads.

Revenue uses `dim_date_pkey` with 24 index lookups and Memoize's 288 hits/24 misses at both scales. Sequential scans of complete small aggregates are appropriate; unused aggregate indexes do not demonstrate a defect. Remaining reporting work is small joins, sorting, planning and result handling. No additional query/index optimization has a demonstrated measurable benefit for these full-report queries.

## Latency requirement and assessment limitations

The original brief (reference retained in working project or supplied separately) asks for reports fast enough during leadership meetings and references a latency budget in its rubric, but states no numerical threshold. The supplied DE04 phase plan (reference retained in working project or supplied separately) and local README roadmap (reference retained in working project or supplied separately) also give no numerical target. Topic 9 (reference retained in working project or supplied separately) (PDF pages 40-45) references a fixed latency budget without assigning a value. Numerical examples in the learning material illustrate measurement traps, not HealthTech acceptance limits.

The numerical target therefore remains **unconfirmed**. The four sub-5-ms warm medians at 12x are observed performance, not an invented 5-ms requirement or proof of formal budget compliance.

An index-only alternative on a disposable clinical copy was **not separately benchmarked**. The supplied phase plan explicitly requests it and an indexes-alone comparison column; these remain an assessment gap requiring assessor acceptance of the omission or a separately authorized experiment. No indexes-alone speedup, relative superiority over an indexed clinical design, or full assessment completion is claimed. The original programme measurement template/cold instructions also remain unavailable for reconciliation with the saved provisional procedure.

## Conclusion and preservation

The principal improvement is architectural: requests read already-computed results from small tables instead of repeatedly joining and aggregating clinical records. Correctness has passed at both scales; the saved performance evidence supports retaining the current design, queries and indexes. [Optimization decisions](phase7_optimization_decisions.md) distinguish these observations from engineering judgement and document the costs of extra indexing and refresh work.

Refresh processing, storage and freshness delay are costs of this approach and are excluded from query speedup ratios. Existing preparation evidence records refresh durations separately; these timings are not a proof of concurrent clinical-workload isolation on the shared instance.

This task adds only the two requested Markdown reports. Existing evidence, plans, manifests, SQL, scripts and assessment sources remain unchanged under before/after SHA-256 verification. Calculations, all reporting samples and medians were checked against the saved manifests; `git diff --check` is part of final verification. No databases, indexes, PostgreSQL settings or Docker resources were accessed or modified, and no commit or push was performed. Documentation is complete; formal assessment closure remains subject to the acceptance items above. Project completion status was not changed.
