# Phase 7.4: Clinical versus reporting execution-plan analysis

Analysis date: 2026-12-04 UTC. Scope: four reports at 4x and 12x, using existing evidence only. No database connections, SQL execution, container operations or new measurements were performed.

## Evidence and methodology

The four manifests identify the databases, query hashes, five warm samples, medians and executed plan paths:

| Layer | Scale | Database | Manifest |
| --- | --- | --- | --- |
| Clinical | 4x | healthtech_bench_4 | [Phase 2 manifest](../../../01_written_diagnosis/results/baseline/default_scale/measurements/run_20261202T160730746Z/measurements.json) |
| Clinical | 12x | healthtech_bench_12 | [Phase 2 manifest](../../../01_written_diagnosis/results/baseline/3x_scale/measurements/run_20261202T160730746Z/measurements.json) |
| Reporting | 4x | healthtech_reporting_4 | [Phase 7 manifest](../reporting/default_scale/measurements/run_20261204T145349893Z/measurements.json) |
| Reporting | 12x | healthtech_reporting_12 | [Phase 7 manifest](../reporting/3x_scale/measurements/run_20261204T145349893Z/measurements.json) |

All 16 plans were inspected at `<manifest directory>/<query>/explain_analyze_buffers.json`, using the four query filenames shown below. Clinical medians were also checked against the original combined summary (reference retained in working project or supplied separately). All query hashes match their current SQL files; all five-sample medians recalculate correctly. The eight SQL files, reporting index DDL and existing [4x](../validation/phase7_scale4_correctness/scale4_comparison_summary.md) and [12x](../validation/phase7_scale12_correctness/scale12_comparison_summary.md) correctness summaries were reviewed, without rerunning validation.

Both runs used PostgreSQL 16.15, one CPU, 1 GiB container memory, 64 MiB shared memory, `shared_buffers=128MB`, `work_mem=4MB`, `max_parallel_workers_per_gather=2`, `jit=on` and server `statement_timeout=0`; the client watchdog was 120 seconds and readiness timeout 90 seconds. Timings use psql statement elapsed time, including result transfer/client handling, with output discarded inside the container. Each combination had a restart, cold-buffer execution, untimed prime, five warm executions and a separate instrumented plan execution.

Latency comparisons below use warm medians only. EXPLAIN execution times describe separate executions and are not warm samples or substitutes for the medians. Runs occurred on different dates, with five warm samples each; ratios describe these observations, not a controlled estimate of every causal contribution. A restart clears PostgreSQL shared buffers, not necessarily operating-system caches. Shared reads likewise do not prove physical-device reads.

These are architectural comparisons under the adopted business rules, not identical SQL texts or output projections. Existing correctness evidence reconciles valid-patient counts, unknown members, blank-code exclusions and revenue NULL semantics. Reporting revenue omits the directly returned charge-payment difference; combination queries add descriptions. No claim of byte-identical result sets is made.

## Measured warm-latency comparisons

Reduction = clinical median minus reporting median; percentage = reduction / clinical median; speedup = clinical / reporting. All latencies are milliseconds.

| Report / query filename stem | Scale | Clinical | Reporting | Reduction | Reduction % | Approx. speedup |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| specialty_activity | 4x | 3564.370 | 3.755 | 3560.615 | 99.8947% | 949.2x |
| specialty_activity | 12x | 13505.108 | 4.119 | 13500.989 | 99.9695% | 3278.7x |
| diagnosis_procedure_combinations | 4x | 9805.943 | 2.209 | 9803.734 | 99.9775% | 4439.1x |
| diagnosis_procedure_combinations | 12x | 31652.584 | 3.233 | 31649.351 | 99.9898% | 9790.5x |
| readmission_rates | 4x | 5423.356 | 0.676 | 5422.680 | 99.9875% | 8022.7x |
| readmission_rates | 12x | 33520.093 | 0.611 | 33519.482 | 99.9982% | 54861.0x |
| monthly_specialty_revenue | 4x | 3101.410 | 2.174 | 3099.236 | 99.9299% | 1426.6x |
| monthly_specialty_revenue | 12x | 6553.990 | 1.836 | 6552.154 | 99.9720% | 3569.7x |

## Plan observations for all eight comparisons

Actual rows in parallel nodes are per-loop averages; multiply by loops when interpreting total work, allowing for rounding. Node times and buffers include descendants and must not be added across the tree. Times cited here are instrumented node times, not the warm measurements above.

| Report | 4x clinical versus reporting | 12x clinical versus reporting |
| --- | --- | --- |
| Specialty activity | Sequentially scans 554,752 encounters, left hash-joins specialty, then sorts all encounters and performs grouped/distinct aggregation. The external-merge sort uses 26,104 kB of disk and reaches 3212.950 ms including its child. Reporting scans 864 rows from `agg_monthly_specialty_activity`, hash-joins three small dimensions, and sorts in 95 kB of memory. | Scans 1,664,256 encounters through parallel workers and Gather Merge. All three sort participants spill: 26,264 / 25,728 / 26,336 kB. Gather Merge reaches 13639.922 ms before the final aggregate completes. Reporting retains the same 864-row aggregate scan, dimension hash joins and 95 kB sort. |
| Diagnosis/procedure combinations | Sequential scans of encounters, diagnoses and procedures feed two inner hash joins. The joined stream reaches 948,072 rows before distinct aggregation to 555 groups. Both large hash builds use four batches; parallel external-merge sorts use 8136 / 8856 / 8120 kB. Gather Merge reaches 9623.203 ms. Reporting scans 555 stored pairs, left hash-joins 37 diagnoses and 15 procedures, then quicksorts in 98 kB. | The joined stream reaches 2,844,216 rows; the two large hashes now require 16 batches. External sorts use 25,368 / 24,192 / 25,800 kB, and Gather Merge reaches 43869.860 ms. Reporting still reads 555 stored pairs and the same dimensions, with the same 98 kB quicksort. |
| Readmission rates | Repeated encounter scans, a one-row observation-period nested loop, patient hash join and CTE scans establish eligibility. The patient self-join emits 699,264 qualifying return pairs and rejects 17,477,088 candidates. Deduplication takes five hash-aggregate batches and 3728 kB disk; the encounter hash uses eight batches. The self-join reaches 6244.670 ms. Reporting scans 12 stored specialty totals, uses a right hash join to the specialty dimension, calculates a percentage and quicksorts in 25 kB. The right join is the planner's implementation of the SQL left join. | The return-pair self-join emits 6,293,376 rows and rejects 157,293,792 candidates. Deduplication needs 21 hash-aggregate batches and 109,960 kB disk; the encounter hash uses 16 batches. The self-join reaches 26947.714 ms and deduplication 30567.186 ms. Reporting again reads 12 totals, with the same small join and 25 kB sort. |
| Monthly specialty revenue | Parallel sequential billing/encounter scans and left hash joins process 546,448 billing records; the encounter hash uses four batches. External sorts use 8264 / 7768 / 8224 kB before partial/final grouped aggregation. The sort node reaches 2801.613 ms including children. Reporting scans 312 monthly totals; a nested loop with Memoize performs date lookups, followed by a specialty hash join and 49 kB quicksort. | Processes 1,639,344 billing records with parallel sequential scans and left hash joins; the encounter hash uses 16 batches. Partial hashed aggregation reduces each participant to 312 rows before in-memory 83 kB sorts and final aggregation. Temporary I/O therefore persists despite no sort spill here; the outer hash join reaches 6891.149 ms. Reporting retains 312 totals and the same memoized date lookup, specialty join and 49 kB quicksort. |

The four aggregate tables replace request-time fact scans, many-to-many expansion, distinct counting, date grouping and readmission-window matching. Neither reporting scale accesses a fact or bridge table. All reporting hashes use one batch, with no hash spill. Reporting uses no parallel workers; the baseline plans launch two where parallel nodes occur. Parallelism on the one-CPU container does not remove the underlying scan, join and spill work.

### Estimates versus actual rows

| Report | Clinical root estimate / actual, both scales | Important internal discrepancy | Reporting estimate / actual, both scales |
| --- | --- | --- | --- |
| Activity | 315,360 / 864 | About 365x overestimation of grouped output; input encounter counts remain correct in total. | 864 / 864 |
| Combinations | 555 / 555 | Gather Merge estimates 931,688 / 2,795,063 versus actual 948,072 / 2,844,216 at 4x / 12x. Output estimates are good despite expensive intermediate work. | 555 / 555 |
| Readmission | 2400 / 12 | Eligible CTE estimates 61,370 / 184,141 versus actual 528,996 / 1,586,988. Distinct readmitted encounters estimate 200 versus actual 129,884 / 389,652, a much larger underestimate. | 12 / 12 |
| Revenue | 105,120 / 312 | Partial grouped output is also heavily overestimated; at 12x each participant produces 312 groups, not 105,120. | 312 / 312 |

Every reporting scan and join has matching estimated and actual rows per loop. Clinical estimation errors identify uncertainty in grouping and eligibility estimates, but are not sufficient evidence for a particular index or statistics change. Even accurate estimates in the combinations plan do not avoid its substantial computation.

## Buffer usage and separate plan timings

Buffers are execution-root counters, excluding the separate JSON `Planning` counters. H/R means shared hits/reads; T-R/W means temporary reads/writes. These are block accesses, not unique pages or sums of all nodes. All reporting execution roots have zero shared reads and zero temporary reads/writes.

| Report | Scale | Clinical H/R | Clinical T-R/W | Reporting H/R | Planning ms clinical / reporting | EXPLAIN execution ms clinical / reporting |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Activity | 4x | 225 / 5872 | 3263 / 3275 | 15 / 0 | 0.198 / 0.476 | 3375.878 / 3.029 |
| Activity | 12x | 877 / 17584 | 9791 / 9826 | 15 / 0 | 0.225 / 0.473 | 14254.755 / 2.202 |
| Combinations | 4x | 2202 / 21264 | 11965 / 12053 | 5 / 0 | 0.458 / 0.370 | 9864.297 / 1.634 |
| Combinations | 12x | 2202 / 67600 | 47474 / 47772 | 5 / 0 | 0.518 / 0.202 | 45218.026 / 1.124 |
| Readmission | 4x | 3986 / 14703 | 5821 / 6169 | 2 / 0 | 0.737 / 0.317 | 7830.988 / 0.069 |
| Readmission | 12x | 3842 / 51327 | 41779 / 52053 | 2 / 0 | 0.728 / 0.269 | 36025.205 / 0.100 |
| Revenue | 4x | 1513 / 9888 | 7359 / 7398 | 76 / 0 | 0.313 / 0.338 | 3172.395 / 1.103 |
| Revenue | 12x | 1393 / 32352 | 14066 / 14244 | 76 / 0 | 0.448 / 0.333 | 8855.760 / 0.776 |

The small reporting working sets explain why their saved post-warm plans are fully served from shared buffers. Clinical reads persist after warming: large scans and temporary work remain. The largest clinical temporary traffic is the 12x combinations/readmission workload. Differences between EXPLAIN execution time and the corresponding warm median are expected from separate executions, instrumentation and environmental variability; they must not be used to calculate exact client-overhead percentages. Clinical JIT compilation is recorded in seven plans (not 4x revenue); no reporting plan records JIT compilation. Its avoided overhead is secondary to the removed scans, joins and aggregations.

## Scaling from 4x to 12x

| Report | Clinical warm median ratio | Reporting warm median ratio |
| --- | ---: | ---: |
| Activity | 3.79x | 1.10x |
| Combinations | 3.23x | 1.46x |
| Readmission | 6.18x | 0.90x |
| Revenue | 2.11x | 0.84x |

Clinical encounter and billing volumes triple, while the four reporting aggregate cardinalities remain 864, 555, 12 and 312. This explains the reporting layer's nearly fixed amount of query work. The faster 12x readmission/revenue medians do not demonstrate inverse scaling; their plans perform the same small work and the sub-millisecond/millisecond measurements are sensitive to variation. The combinations ratio likewise does not establish proportional growth in aggregate work.

Readmission's clinical self-join qualifying pairs and rejected candidates both increase ninefold, consistent with the scaled datasets reusing patient IDs and dates; the resulting 6.18x measured latency growth should not be generalized to independently generated patient populations. Changing month, specialty, visit-type or code diversity could enlarge aggregate tables even if this particular scale-up does not.

## Index assessment, remaining costs and next phase

All eight clinical plans use sequential relation scans rather than index scans. These are network-wide, largely unfiltered reports; the plans support substantial scan/join/aggregation costs, not a blanket diagnosis of missing indexes.

All eight reporting plans sequentially scan their aggregate table. The activity, combination, readmission and revenue aggregate scans touch only 7, 3, 1 and 3 shared blocks respectively, at either scale. Reading all 864/555/12/312 rows makes sequential access reasonable. Unused aggregate indexes are not evidence of a problem, nor evidence that they should be removed from other workloads.

Revenue uses the existing `dim_date_pkey` at both scales: 24 index-scan executions serve 312 aggregate rows, with Memoize recording 288 hits, 24 misses and no evictions or overflows. Its 76 shared hits include repeated date-index/heap accesses; they are not 76 unique pages. Other dimension joins scan and hash small relations (733 dates, 13 specialties, four visit types, 37 diagnoses, 15 procedures) instead of repeatedly probing indexes. The reporting fact/bridge indexes are bypassed because these reports never read those tables, not because those indexes have been shown ineffective.

Remaining query costs are small dimension joins, output sorting, planning and result handling. Activity is the slowest reporting median (3.755 / 4.119 ms); its 95 kB in-memory sort and dimension joins remain small, with no spilling or row-estimation problem. Readmission planning (0.317 / 0.269 ms) exceeds its instrumented execution time (0.069 / 0.100 ms), making a new data-access index an especially weak candidate there. Planning/client handling may matter at these latencies, but these separate executions do not quantify their shares of warm elapsed time.

**Recommendation:** retain the current queries and indexes. No additional index or query rewrite has an evidenced, measurable benefit for these four full-report access patterns; none is recommended now. In particular, adding aggregate indexes to avoid tiny sorts is unsupported, and dimension-based ordering would not automatically be satisfied by an aggregate-table index. Any future filtered/drill-down workload needs its own selectivity and plan evidence before an index decision.

The architectural advantage is strongly supported by the removal of request-time work, rather than an increased index count. That work is paid during ETL and consumes storage; these query measurements exclude refresh cost and freshness delay. The next phase should record acceptance criteria and assess workload/freshness requirements before authorizing optimization. No numerical latency target is established in the inspected benchmark manifests, so this analysis establishes relative improvements, not compliance with a defined latency SLA. No optimization, configuration or framework changes are proposed by this task.

## Preservation verification

The analysis was performed entirely from local files. Existing plans, manifests, query SQL, scripts and prior evidence were protected by before/after SHA-256 checks; only this report was added. Database contents and Docker were not accessed. `git diff --check` was included in final verification; no commit or push was performed.
