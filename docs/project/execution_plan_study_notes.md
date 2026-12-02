# DE04 PostgreSQL Execution Plan Study Notes

## 1. Introduction and purpose of execution-plan analysis

This study explains all eight saved baseline execution plans: four original reporting queries at factors 4 and 12. Every JSON was reopened and verified on 2026-12-02. A plan shows how PostgreSQL obtains rows, joins them, groups them and orders its report. A small final report can require millions of intermediate rows.

This is an offline study of saved evidence. No SQL was executed, no database was accessed, and no optimization was performed. The original queries and benchmark evidence remain unchanged.

The earlier abbreviated note is expanded here. Its factor-4 diagnosis/procedure estimate is corrected: **931,688 estimated joined rows versus 948,072 actual**, rather than 948,072 estimated.

## 2. Benchmark environment and dataset scales

The saved manifests record PostgreSQL **16.15**, container **healthtech_de04**, schema **clinical**, a **1 CPU** quota, **1 GiB RAM**, and **64 MiB Docker shared memory**. Recorded settings include shared_buffers=128MB, work_mem=4MB, max_parallel_workers_per_gather=2 and jit=on. These are historical observations, not settings changed during this study. Two launched workers do not provide two additional CPU cores under the one-CPU quota.

| Scale | Database | Manifest |
| --- | --- | --- |
| Factor 4: default | healthtech_bench_4 | [default_scale](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/measurements.json) |
| Factor 12: three times default | healthtech_bench_12 | [3x_scale](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/measurements.json) |

The run identifier is run_20261202T160730746Z. Counts below come from its database metadata, rather than rounded parallel averages.

| Table | Factor 4 rows | Factor 12 rows |
| --- | ---: | ---: |
| specialties | 12 | 12 |
| departments | 33 | 33 |
| providers | 318 | 318 |
| patients | 40,520 | 40,520 |
| encounters | 554,752 | 1,664,256 |
| diagnoses | 1,022,448 | 3,067,344 |
| procedures | 505,508 | 1,516,524 |
| billing | 546,448 | 1,639,344 |

Activity grows threefold, while patients/reference entities do not. Scaling reuses patient IDs and encounter dates. In particular, encounter self-joins by patient can grow disproportionately. These are synthetic performance datasets, not independent clinical populations.

**Timing categories remain separate.** Official cold-buffer and warm-median results come from the saved manifests. Cold-buffer statements followed a container restart and readiness check. Restart resets PostgreSQL shared buffers but does not guarantee cleared OS caches. Five warm statements followed an untimed priming run. Each separate EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) followed those runs and includes instrumentation overhead. Its Execution Time is neither a cold-buffer result nor a warm median.

The official programme measurement template and official cold-run instructions were not found. The baseline used the user's reviewed provisional procedure and a 120-second execution-stage deadline. All eight plan captures succeeded. No missing measurement is estimated here.

## 3. Important PostgreSQL execution-plan terminology

- **Plan tree:** scans supply joins, sorts and aggregates above them. The root produces the report. Estimated rows describe node output, not every candidate examined.
- **Estimates and actuals:** cost units are not milliseconds. Actual Startup Time is time until first output; Actual Total Time includes the input subtree. Repeated-node actual rows and times are per-loop averages. Rounded row averages multiplied by loops can differ slightly from exact totals. [PostgreSQL 16: Using EXPLAIN](https://www.postgresql.org/docs/16/using-explain.html)
- **Sequential and index scans:** sequential scans visit table blocks; index scans navigate indexes. None of these eight plans uses index, index-only or bitmap access. The manifests still record the original primary-key indexes.
- **Hash join:** builds a keyed lookup from its inner input and probes it with outer rows. Inner joins retain matches; left joins also retain unmatched outer rows. Inner Unique means at most one inner match per outer key, not that all outer rows are unique.
- **Parallel work:** parallel-aware scans divide input. A parallel-aware Hash builds a shared table; an ordinary Hash inside a parallel section can be built privately by each participant. Gather collects streams; Gather Merge preserves sorted order. Partial aggregates produce states; Finalize combines them. DISTINCT aggregate calls restrict partial aggregation in PostgreSQL 16. [PostgreSQL 16: Parallel Plans](https://www.postgresql.org/docs/16/parallel-plans.html)
- **Aggregation and sorting:** sorted aggregation consumes group-ordered rows; hashed aggregation stores group states by key. External merge sorts use temporary storage; quicksort here uses memory. HashAgg Batches is separate from a join's Hash Batches.
- **Buffers:** shared hits find blocks in PostgreSQL shared buffers; shared reads bring blocks into those buffers, possibly from OS cache. Parent counters include children. Temporary blocks measure temporary I/O, not peak disk footprint. [PostgreSQL 16: EXPLAIN](https://www.postgresql.org/docs/16/sql-explain.html)
- **Memory:** reported sizes below use PostgreSQL kB units and describe operations, not total query/process memory. More batches can accompany lower peak memory because work is partitioned. Batches are not workers.
- **Timing discipline:** parallel times overlap. Never add inclusive parent/child times, multiply execution time by workers, or sum buffer counters across tree levels. Timings below are inclusive, not isolated operation costs. Buffer counters are used as reported without multiplying by loops. No I/O latency figures are present, so physical-disk time cannot be reconstructed.
- **JIT:** just-in-time compilation prepares execution expressions. Its reported timing is not extra time to add to overall execution; parallel compilation statistics may overlap.

The node tables retain per-loop actual rows and loop counts. Whole-result totals are explicitly identified in prose. Node IDs such as 0.0.1 identify positions in the JSON tree: 0 is the root and suffixes identify successive children. A dash means unreported or inapplicable, rather than zero. Sort-space tables show the leader instance separately from worker values stated in the text.

## 4. Specialty Activity — Factor 4

Source: [JSON plan](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/specialty_activity/explain_analyze_buffers.json). Statement: [specialty_activity.sql](../../sql/02_baseline_queries/specialty_activity.sql).

### 1. Overall execution strategy

A serial pipeline scans encounters, left-hash-joins specialties, externally sorts detail and performs one sorted aggregate. All 554,752 encounter rows reach the join and sort, producing 864 groups.

### 2. Sequential scans versus index scans

Both encounters and specialties use ordinary sequential scans, emitting 554,752 and 12 rows respectively. There is no index access or parallel scan.

### 3. Join methods and join order

PostgreSQL hashes the 12 specialties, then encounters probe on e.specialty_id = s.specialty_id. The left join retains encounters without a specialty match. Inner Unique=true means the lookup does not multiply encounter rows.

### 4. Sorting and aggregation

External merge sorting orders admission month, specialty name, visit type, specialty ID and patient ID. The last key supports COUNT(DISTINCT patient_id) within groups. A Simple Sorted aggregate calculates encounter/distinct-patient counts. Its ordering supplies report order without a separate final Sort.

### 5. Estimated rows versus actual rows

The scan/join/sort estimate of 554,752 rows is exact. Final groups are heavily overestimated: 315,360 versus 864. Accurate table-size estimates do not guarantee accurate group estimates.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Simple Sorted aggregate | 315,360 | 864 | 1 |
| 0.0 | Sort | 554,752 | 554,752 | 1 |
| 0.0.0 | Left Hash Join | 554,752 | 554,752 | 1 |
| 0.0.0.0 | Seq Scan e | 554,752 | 554,752 | 1 |
| 0.0.0.1 | Hash | 12 | 12 | 1 |
| 0.0.0.1.0 | Seq Scan s | 12 | 12 | 1 |

### 6. Shared buffer hits and reads

The root records 225 shared hits / 5,872 reads. Encounters account for 224/5,872 and specialties 1/0. Reads do not establish physical-disk latency.

### 7. Temporary blocks, hash batches and memory usage

The specialty hash fits one batch, peak memory 9 kB. External sorting reports 26,104 kB disk space. Root temporary activity is 3,263 reads / 3,275 writes; the join subtree reports zero temporary blocks, locating this work in the sort/aggregation portion.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0.0 | Sort | — | — | 26,104 |
| 0.0.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

The encounter scan takes 88.760 ms inclusive; the join reaches 569.814 ms, sort 3,212.950 ms and aggregate 3,370.904 ms. Sorting and consuming ordered detail account for substantially more elapsed work than scanning or the tiny hash. Timings are inclusive, not additive.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Simple Sorted aggregate | 2,496.195 | 3,370.904 | 1 |
| 0.0 | Sort | 2,495.695 | 3,212.950 | 1 |
| 0.0.0 | Left Hash Join | 15.988 | 569.814 | 1 |

**EXPLAIN Execution Time: 3,375.878 ms; Planning Time: 0.198 ms.**

Reported JIT total: **17.052 ms**; not an extra duration to add.

## 5. Specialty Activity — Factor 12

Source: [JSON plan](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/specialty_activity/explain_analyze_buffers.json). Statement: [specialty_activity.sql](../../sql/02_baseline_queries/specialty_activity.sql).

### 1. Overall execution strategy

Parallel scan/join/sort processing replaces the serial input pipeline. Two workers are planned/launched, with three parallel loops. Local sorts feed Gather Merge and then one serial sorted aggregate. Gather Merge reports exactly 1,664,256 detail rows; output remains 864 groups.

### 2. Sequential scans versus index scans

Encounters use a parallel sequential scan: 554,752 actual rows per loop, three loops. Specialties use an ordinary 12-row sequential scan in each participant. No index access appears.

### 3. Join methods and join order

The left hash join still matches encounters to specialties by specialty ID. It is inside the parallel section but is not parallel-aware. Each participant builds a private specialty hash, rather than one shared parallel hash. Encounter cardinality is preserved.

### 4. Sorting and aggregation

Each participant externally sorts detail by month, specialty name, visit type, specialty ID and patient ID. Gather Merge preserves order. The Simple Sorted aggregate remains serial above it; there are no Partial/Finalize group aggregate stages for the distinct-patient report.

### 5. Estimated rows versus actual rows

Gather Merge estimates and returns exactly 1,664,256 rows. Parallel scan/join estimates are 693,440 versus 554,752 actual per loop. Final groups remain 315,360 estimated versus 864 actual: more activity does not introduce additional reused grouping combinations.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Simple Sorted aggregate | 315,360 | 864 | 1 |
| 0.0 | Gather Merge | 1,664,256 | 1,664,256 | 1 |
| 0.0.0 | Sort | 693,440 | 554,752 | 3 |
| 0.0.0.0 | Left Hash Join | 693,440 | 554,752 | 3 |
| 0.0.0.0.0 | Seq Scan e | 693,440 | 554,752 | 3 |
| 0.0.0.0.1 | Hash | 12 | 12 | 3 |
| 0.0.0.0.1.0 | Seq Scan s | 12 | 12 | 3 |

### 6. Shared buffer hits and reads

Root buffers are 877 hits / 17,584 reads. The encounter scan reports 672/17,584; repeated specialty scans collectively 3/0. Other execution overhead contributes hits; parent counters are not added again.

### 7. Temporary blocks, hash batches and memory usage

Leader/worker external sorts report 26,264 / 25,728 / 26,336 kB disk space, totaling 78,328 kB (derived sum). Root temporary I/O is 9,791 reads / 9,826 writes. Each private specialty hash stays one batch, 9 kB. Join subtree temporary blocks are zero. Sort-space sums are not a whole-query disk peak.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0.0.0 | Sort | — | — | 26,264 |
| 0.0.0.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

Average inclusive local sort time is 10,655.933 ms versus 2,220.265 ms for its input join. Gather Merge reaches 13,639.922 ms; serial aggregation 14,248.867 ms. The sort/merge pipeline is a major visible contributor. The 219.410 ms average encounter scan is much shorter. Do not multiply these times by three.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Simple Sorted aggregate | 9,449.127 | 14,248.867 | 1 |
| 0.0 | Gather Merge | 9,448.347 | 13,639.922 | 1 |
| 0.0.0 | Sort | 9,318.432 | 10,655.933 | 3 |
| 0.0.0.0 | Left Hash Join | 50.931 | 2,220.265 | 3 |

**EXPLAIN Execution Time: 14,254.755 ms; Planning Time: 0.225 ms.**

Reported JIT total: **156.710 ms**; not an extra duration to add.

## 6. Specialty Activity — Scale comparison

| Metric | Factor 4 | Factor 12 |
| --- | --- | --- |
| EXPLAIN Execution Time ms | 3,375.878 | 14,254.755 |
| Final estimated / actual rows | 315,360 / 864 | 315,360 / 864 |
| Root shared hits / reads | 225 / 5,872 | 877 / 17,584 |
| Root temporary reads / writes | 3,263 / 3,275 | 9,791 / 9,826 |
| Workers planned / launched | No Gather; serial | 2 / 2 |
| Whole encounter/join rows | 554,752 | 1,664,256 |
| Specialty hash batches / memory kB | 1 / 9 | 1 / 9 per private hash |
| External sort spaces, sum kB | 26,104 | 78,328 |
| Aggregation | Serial Simple Sorted | Serial Simple Sorted after Gather Merge |

The input strategy changes to parallel processing, but join semantics and final serial aggregation remain. Input, sort space and temporary I/O grow about threefold; final groups and their inaccurate estimate remain unchanged. More workers do not prove a speedup or slowdown by themselves: these are different dataset sizes under a one-CPU quota, not a controlled same-size comparison.

EXPLAIN execution grows **4.22 times** (derived ratio, rounded). This describes two instrumented executions, not official warm medians or a general scaling law.

## 7. Diagnosis/Procedure Combinations — Factor 4

Source: [JSON plan](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/diagnosis_procedure_combinations/explain_analyze_buffers.json). Statement: [diagnosis_procedure_combinations.sql](../../sql/02_baseline_queries/diagnosis_procedure_combinations.sql).

### 1. Overall execution strategy

Two shared parallel hash joins combine encounters, procedures and diagnoses. Two workers are planned/launched, with three parallel loops. External sorts feed Gather Merge, serial sorted aggregation and a small final sort. Gather Merge returns exactly 948,072 raw joined rows, reduced to 555 code-pair groups.

### 2. Sequential scans versus index scans

All three base scans are parallel sequential scans. Actual rows per loop are encounters 184,917; procedures 168,503; diagnoses 340,816. Procedure/diagnosis scans filter NULL CPT/ICD-10 codes and report zero removals. Rounded averages are not exact whole-table counts. No index access appears.

### 3. Join methods and join order

First, PostgreSQL hashes encounters and joins procedures on p.encounter_id = e.encounter_id (Inner Unique=true). It hashes that result and joins diagnoses on d.encounter_id = e.encounter_id (Inner Unique=false). Both joins/hashes are parallel-aware and shared. A hypothetical encounter with two diagnosis rows and three procedure rows can yield six pairs. Pairing is encounter co-occurrence, not proof that a procedure treated a particular diagnosis. Inner joins exclude unmatched records; some diagnoses can multiply while others have no procedure match.

### 4. Sorting and aggregation

Local external sorts order diagnosis code, procedure code and encounter ID. Gather Merge feeds a Simple Sorted aggregate performing COUNT(DISTINCT encounter_id) within code pairs. Raw joined rows differ from distinct encounter/code-pair occurrences. Final quicksort orders the 555 groups by count descending and codes, using 51 kB memory.

### 5. Estimated rows versus actual rows

Gather Merge estimates 931,688 rows versus 948,072 actual, approximately 1.76% more than estimated (derived). The upper join has 388,203 estimated versus 316,024 actual average rows per loop. Final-group estimate 555 is exact.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 555 | 555 | 1 |
| 0.0 | Simple Sorted aggregate | 555 | 555 | 1 |
| 0.0.0 | Gather Merge | 931,688 | 948,072 | 1 |
| 0.0.0.0 | Sort | 388,203 | 316,024 | 3 |
| 0.0.0.0.0 | Inner Hash Join | 388,203 | 316,024 | 3 |
| 0.0.0.0.0.0 | Seq Scan d | 426,020 | 340,816 | 3 |
| 0.0.0.0.0.1 | Hash | 210,628 | 168,503 | 3 |
| 0.0.0.0.0.1.0 | Inner Hash Join | 210,628 | 168,503 | 3 |
| 0.0.0.0.0.1.0.0 | Seq Scan p | 210,628 | 168,503 | 3 |
| 0.0.0.0.0.1.0.1 | Hash | 231,147 | 184,917 | 3 |
| 0.0.0.0.0.1.0.1.0 | Seq Scan e | 231,147 | 184,917 | 3 |

### 6. Shared buffer hits and reads

Root buffers are 2,202 hits / 21,264 reads. Encounter, procedure and diagnosis scans respectively report 672/5,424; 672/5,232; and 672/10,608 hits/reads. Scan reads sum to root reads; adding parent counters would double-count activity.

### 7. Temporary blocks, hash batches and memory usage

The shared encounter hash uses four batches / 7,552 kB peak memory; the encounter/procedure hash four batches / 8,000 kB. Root temporary I/O is 11,965 reads / 12,053 writes. The upper join subtree already reports 8,826/8,900, so temporary work is not confined to sorting. External sort spaces are 8,136 / 8,856 / 8,120 kB, totaling 25,112 kB; this excludes hash-batch footprint.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0 | Sort | — | 51 | — |
| 0.0.0.0 | Sort | — | — | 8,136 |
| 0.0.0.0.0.1 | Hash | 4 | 8,000 | — |
| 0.0.0.0.0.1.0.1 | Hash | 4 | 7,552 | — |

### 8. Operations consuming the most execution time

Average inclusive lower/upper join times are 1,726.082/3,685.251 ms, versus 8,396.294 ms for the external sort. Gather Merge reaches 9,623.203 ms; aggregate 9,860.185 ms; final sort 9,861.205 ms. The large external-sort pipeline is a major contributor; the 555-row final sort inherits most of its time. JIT inlining/optimization are disabled in this plan.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 9,837.805 | 9,861.205 | 1 |
| 0.0 | Simple Sorted aggregate | 8,164.280 | 9,860.185 | 1 |
| 0.0.0 | Gather Merge | 8,160.180 | 9,623.203 | 1 |
| 0.0.0.0 | Sort | 7,990.070 | 8,396.294 | 3 |
| 0.0.0.0.0 | Inner Hash Join | 3,000.265 | 3,685.251 | 3 |
| 0.0.0.0.0.1.0 | Inner Hash Join | 1,271.766 | 1,726.082 | 3 |

**EXPLAIN Execution Time: 9,864.297 ms; Planning Time: 0.458 ms.**

Reported JIT total: **294.573 ms**; not an extra duration to add.

## 8. Diagnosis/Procedure Combinations — Factor 12

Source: [JSON plan](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/diagnosis_procedure_combinations/explain_analyze_buffers.json). Statement: [diagnosis_procedure_combinations.sql](../../sql/02_baseline_queries/diagnosis_procedure_combinations.sql).

### 1. Overall execution strategy

The broad factor-4 strategy remains: two shared parallel hash joins, parallel external sorts, Gather Merge, serial sorted aggregation and final quicksort. Two workers are planned/launched, with three parallel loops. The whole joined result is 2,844,216 rows; final output remains 555 groups.

### 2. Sequential scans versus index scans

Encounters, procedures and diagnoses use parallel sequential scans, with 554,752; 505,508; and 1,022,448 actual rows per loop respectively. Here those averages multiplied by three give the exact manifest counts. NULL-code filters again report zero removals. No index access appears.

### 3. Join methods and join order

Procedures probe the shared encounter hash first; diagnoses then probe the shared hash of encounter/procedure rows. Both joins use encounter IDs. Inner Unique remains true for the lower join and false for the upper join. Pairing stays within encounters. Whole raw joined rows grow exactly threefold, unlike the ninefold growth in the later patient-based readmission join.

### 4. Sorting and aggregation

Three external merge sorts order code pairs and encounter IDs. Gather Merge supplies the serial Simple Sorted distinct-encounter aggregate. The final count-descending/code quicksort still handles only 555 groups and uses 51 kB memory.

### 5. Estimated rows versus actual rows

Gather Merge estimates 2,795,063 joined rows versus 2,844,216 actual, approximately 1.76% more in reality (derived). The upper join reports 1,164,610 estimated versus 948,072 actual per loop. The 555-group estimate remains exact.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 555 | 555 | 1 |
| 0.0 | Simple Sorted aggregate | 555 | 555 | 1 |
| 0.0.0 | Gather Merge | 2,795,063 | 2,844,216 | 1 |
| 0.0.0.0 | Sort | 1,164,610 | 948,072 | 3 |
| 0.0.0.0.0 | Inner Hash Join | 1,164,610 | 948,072 | 3 |
| 0.0.0.0.0.0 | Seq Scan d | 1,278,060 | 1,022,448 | 3 |
| 0.0.0.0.0.1 | Hash | 631,885 | 505,508 | 3 |
| 0.0.0.0.0.1.0 | Inner Hash Join | 631,885 | 505,508 | 3 |
| 0.0.0.0.0.1.0.0 | Seq Scan p | 631,885 | 505,508 | 3 |
| 0.0.0.0.0.1.0.1 | Hash | 693,440 | 554,752 | 3 |
| 0.0.0.0.0.1.0.1.0 | Seq Scan e | 693,440 | 554,752 | 3 |

### 6. Shared buffer hits and reads

Root buffers are 2,202 hits / 67,600 reads. Scans report encounters 672/17,584; procedures 672/16,944; diagnoses 672/33,072. More block traffic accompanies larger input, but no I/O timings establish its precise disk-time contribution.

### 7. Temporary blocks, hash batches and memory usage

Both shared hashes now use sixteen batches. Encounter hash peak memory is 6,144 kB; encounter/procedure hash 6,528 kB. More batches can accompany lower reported memory because work is partitioned. Root temporary I/O is 47,474 reads / 47,772 writes; the upper join subtree alone reports 28,666/28,920. External sorts use 25,368 / 24,192 / 25,800 kB disk space, totaling 75,360 kB. Shared memory is not multiplied by loops.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0 | Sort | — | 51 | — |
| 0.0.0.0 | Sort | — | — | 25,368 |
| 0.0.0.0.0.1 | Hash | 16 | 6,528 | — |
| 0.0.0.0.0.1.0.1 | Hash | 16 | 6,144 | — |

### 8. Operations consuming the most execution time

Average inclusive lower/upper join times rise to 5,647.911/14,161.040 ms; local external sort reaches 39,154.008 ms. Gather Merge reaches 43,869.860 ms and aggregation 45,209.046 ms. Both multi-batch joining and the sort pipeline contribute substantial work. JIT inlining/optimization are enabled, unlike factor 4; reported JIT total rises from 294.573 to 3,679.263 ms. This difference does not isolate the cause of the entire slowdown.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 45,013.810 | 45,211.173 | 1 |
| 0.0 | Simple Sorted aggregate | 38,670.702 | 45,209.046 | 1 |
| 0.0.0 | Gather Merge | 38,664.463 | 43,869.860 | 1 |
| 0.0.0.0 | Sort | 38,551.043 | 39,154.008 | 3 |
| 0.0.0.0.0 | Inner Hash Join | 10,766.974 | 14,161.040 | 3 |
| 0.0.0.0.0.1.0 | Inner Hash Join | 4,321.301 | 5,647.911 | 3 |

**EXPLAIN Execution Time: 45,218.026 ms; Planning Time: 0.518 ms.**

Reported JIT total: **3,679.263 ms**; not an extra duration to add.

## 9. Diagnosis/Procedure Combinations — Scale comparison

| Metric | Factor 4 | Factor 12 |
| --- | --- | --- |
| EXPLAIN Execution Time ms | 9,864.297 | 45,218.026 |
| Final estimated / actual rows | 555 / 555 | 555 / 555 |
| Root shared hits / reads | 2,202 / 21,264 | 2,202 / 67,600 |
| Root temporary reads / writes | 11,965 / 12,053 | 47,474 / 47,772 |
| Workers planned / launched | 2 / 2 | 2 / 2 |
| Whole joined rows: estimated / actual | 931,688 / 948,072 | 2,795,063 / 2,844,216 |
| Encounter hash batches / memory kB | 4 / 7,552 | 16 / 6,144 |
| Encounter/procedure hash batches / memory kB | 4 / 8,000 | 16 / 6,528 |
| External sort spaces, sum kB | 25,112 | 75,360 |
| Final quicksort memory kB | 51 | 51 |

Join order, inner-join semantics, worker count and serial distinct aggregation remain the same. Whole joined rows and sort space grow about threefold; both hashes increase from four to sixteen batches. Temporary block activity grows about fourfold. Final-group estimates remain exact. Batching, external sorting and JIT behavior are visible alongside the slowdown, but their individual causal contributions are not isolated.

EXPLAIN execution grows **4.58 times** (derived ratio, rounded). This describes two instrumented executions, not official warm medians or a general scaling law.

## 10. Readmission Rates — Factor 4

Source: [JSON plan](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/readmission_rates/explain_analyze_buffers.json). Statement: [readmission_rates.sql](../../sql/02_baseline_queries/readmission_rates.sql).

### 1. Overall execution strategy

The plan computes the latest admission date, builds a reusable eligible_discharges CTE, finds returns through a patient-based encounter self-join, deduplicates readmitted discharge IDs, and left-joins those IDs and specialties back to all eligible discharges. Final aggregation/sorting produces 12 rows. Only the MAX-date calculation launches two workers; the main self-join is serial.

### 2. Sequential scans versus index scans

All base access is sequential. Encounters are scanned separately for MAX(admission_date), eligibility and return candidates. Only the MAX scan is parallel-aware: 184,917 average rows, three loops. Patients/specialties use ordinary scans. Two CTE scans reuse the stored eligible result. No index access appears.

### 3. Join methods and join order

The one-row MAX result joins date-valid encounters through Nested Loop. This is not an all-encounters-by-all-encounters nested loop. The eligibility scan rejects 2,980 invalid-date rows, emitting 551,772; the follow-up join filter rejects 22,420, leaving 529,352. An inner hash join to 40,520 patients leaves 528,996 eligible discharges. The serial self Hash Join hashes return encounters r by patient ID and probes with eligible discharges e_1. Its filter requires a different encounter ID and admission after discharge within 30 days. It emits 699,264 qualifying pairs and rejects 17,477,088 candidate pairs. DISTINCT reduces matches to 129,884 discharge IDs. Left hash joins attach those IDs and specialties while preserving all 528,996 eligible discharges.

### 4. Sorting and aggregation

MAX uses Partial Plain aggregates, Gather and Finalize Plain aggregation. Readmitted IDs are deduplicated by a Simple Hashed aggregate; another Simple Hashed aggregate creates 12 specialty groups. Only the final 12-row report is sorted: quicksort, 25 kB memory. Temporary I/O does not imply a large external sort here.

### 5. Estimated rows versus actual rows

Eligibility is estimated at 61,370 versus 528,996 actual. The self-join estimates 144,332 pairs versus 699,264 actual. DISTINCT estimates only 200 IDs versus 129,884. Final groups are 2,400 estimated versus 12 actual. Main-processing counts are serial whole-node counts and must not be multiplied by workers.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 2,400 | 12 | 1 |
| 0.0 | Inner Hash Join [CTE eligible_discharges] | 61,370 | 528,996 | 1 |
| 0.0.0 | Inner Nested Loop | 61,370 | 529,352 | 1 |
| 0.0.0.0 | Finalize Plain aggregate | 1 | 1 | 1 |
| 0.0.0.0.0 | Gather | 2 | 3 | 1 |
| 0.0.0.0.0.0 | Partial Plain aggregate | 1 | 1 | 3 |
| 0.0.0.0.0.0.0 | Seq Scan encounters | 231,147 | 184,917 | 3 |
| 0.0.0.1 | Seq Scan e_2 | 184,110 | 551,772 | 1 |
| 0.0.1 | Hash | 40,520 | 40,520 | 1 |
| 0.0.1.0 | Seq Scan p | 40,520 | 40,520 | 1 |
| 0.1 | Simple Hashed aggregate | 2,400 | 12 | 1 |
| 0.1.0 | Left Hash Join | 61,370 | 528,996 | 1 |
| 0.1.0.0 | Left Hash Join | 61,370 | 528,996 | 1 |
| 0.1.0.0.0 | CTE Scan e | 61,370 | 528,996 | 1 |
| 0.1.0.0.1 | Hash | 200 | 129,884 | 1 |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 200 | 129,884 | 1 |
| 0.1.0.0.1.0.0 | Inner Hash Join | 144,332 | 699,264 | 1 |
| 0.1.0.0.1.0.0.0 | CTE Scan e_1 | 61,370 | 528,996 | 1 |
| 0.1.0.0.1.0.0.1 | Hash | 554,752 | 554,752 | 1 |
| 0.1.0.0.1.0.0.1.0 | Seq Scan r | 554,752 | 554,752 | 1 |
| 0.1.0.1 | Hash | 12 | 12 | 1 |
| 0.1.0.1.0 | Seq Scan s | 12 | 12 | 1 |

### 6. Shared buffer hits and reads

Root buffers are 3,986 hits / 14,703 reads. Base scans report MAX encounters 1,120/4,976; eligibility encounters 1,248/4,848; return encounters 1,217/4,879; patients 400/0; specialties 1/0. The separate encounter scans are separate accesses; the root already includes them.

### 7. Temporary blocks, hash batches and memory usage

Patient hash fits one batch (1,937 kB). Return-encounter hash uses eight batches (5,019 kB). DISTINCT HashAggregate uses five batches, 10,305 kB peak memory and 3,728 kB disk. The later hash of deduplicated IDs fits one batch (5,591 kB). Final specialty aggregation fits one batch, 121 kB, disk usage zero; specialty hash is one batch, 9 kB. Root temporary I/O is 5,821 reads / 6,169 writes. CTE scan e_1 reports 1,678 writes; outer CTE scan e reports 1,679 reads/1 write. Temporary work includes stored CTE traffic and hash spilling, without detail external sorting.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0 | Sort | — | 25 | — |
| 0.0.1 | Hash | 1 | 1,937 | — |
| 0.1 | Simple Hashed aggregate | 1 | 121 | 0 |
| 0.1.0.0.1 | Hash | 1 | 5,591 | — |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 5 | 10,305 | 3,728 |
| 0.1.0.0.1.0.0.1 | Hash | 8 | 5,019 | — |
| 0.1.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

The self-join reaches 6,244.670 ms inclusive; DISTINCT reaches 6,618.936 ms. Left joins reach 7,410.774 and 7,583.578 ms; final aggregation 7,819.937 ms. Candidate-pair matching/filtering is the principal visible workload, rather than the 12-row sort. CTE production is demand-driven, so subtree timings are not independent sequential stages. JIT inlining/optimization are disabled.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 7,819.953 | 7,820.112 | 1 |
| 0.0 | Inner Hash Join [CTE eligible_discharges] | 358.253 | 958.931 | 1 |
| 0.0.0 | Inner Nested Loop | 320.452 | 632.679 | 1 |
| 0.0.0.0 | Finalize Plain aggregate | 320.381 | 320.530 | 1 |
| 0.0.0.0.0 | Gather | 252.647 | 320.483 | 1 |
| 0.0.0.0.0.0 | Partial Plain aggregate | 171.009 | 171.010 | 3 |
| 0.1 | Simple Hashed aggregate | 7,819.904 | 7,819.937 | 1 |
| 0.1.0 | Left Hash Join | 6,998.415 | 7,583.578 | 1 |
| 0.1.0.0 | Left Hash Join | 6,998.363 | 7,410.774 | 1 |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 6,557.692 | 6,618.936 | 1 |
| 0.1.0.0.1.0.0 | Inner Hash Join | 275.881 | 6,244.670 | 1 |

**EXPLAIN Execution Time: 7,830.988 ms; Planning Time: 0.737 ms.**

Reported JIT total: **45.616 ms**; not an extra duration to add.

## 11. Readmission Rates — Factor 12

Source: [JSON plan](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/readmission_rates/explain_analyze_buffers.json). Statement: [readmission_rates.sql](../../sql/02_baseline_queries/readmission_rates.sql).

### 1. Overall execution strategy

The same CTE/self-join/deduplication strategy remains. MAX launches two workers, but eligibility processing, patient self-join, ID deduplication and final grouping remain serial. There are 1,586,988 eligible discharges and 12 final specialty rows.

### 2. Sequential scans versus index scans

All base access remains sequential. Only the MAX scan is parallel-aware: 554,752 average rows, three loops. The eligibility scan emits 1,655,316 after rejecting 8,940 invalid-date rows. Return scanning reads all 1,664,256 encounters. Patients/specialties use ordinary scans; eligible CTE is scanned twice. No index access appears.

### 3. Join methods and join order

The one-row endpoint joins date-valid encounters through Nested Loop; its follow-up rule rejects 67,260, leaving 1,588,056. Patient hash matching leaves 1,586,988 eligible discharges. The serial self Hash Join matches patient IDs then checks different encounter IDs and the 30-day window. It emits 6,293,376 qualifying pairs and rejects 157,293,792 pairs. DISTINCT reduces matches to 389,652 discharge IDs. Left hash joins retain the full eligible set and attach specialties.

### 4. Sorting and aggregation

MAX retains Partial/Gather/Finalize aggregation. Hashed deduplication reduces qualifying pairs to readmitted IDs; final hashed aggregation produces 12 groups. The only Sort remains a 25 kB quicksort of final rows. Large temporary work comes from hashing and CTE materialization, not external merge sorting.

### 5. Estimated rows versus actual rows

Eligible discharges are estimated at 184,141 versus 1,586,988 actual. The self-join estimates 1,293,971 pairs versus 6,293,376 actual. DISTINCT still estimates 200 IDs versus 389,652. Final groups remain 2,400 estimated versus 12 actual. The return scan estimate is exact at 1,664,256.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 2,400 | 12 | 1 |
| 0.0 | Inner Hash Join [CTE eligible_discharges] | 184,141 | 1,586,988 | 1 |
| 0.0.0 | Inner Nested Loop | 184,141 | 1,588,056 | 1 |
| 0.0.0.0 | Finalize Plain aggregate | 1 | 1 | 1 |
| 0.0.0.0.0 | Gather | 2 | 3 | 1 |
| 0.0.0.0.0.0 | Partial Plain aggregate | 1 | 1 | 3 |
| 0.0.0.0.0.0.0 | Seq Scan encounters | 693,440 | 554,752 | 3 |
| 0.0.0.1 | Seq Scan e_2 | 552,422 | 1,655,316 | 1 |
| 0.0.1 | Hash | 40,520 | 40,520 | 1 |
| 0.0.1.0 | Seq Scan p | 40,520 | 40,520 | 1 |
| 0.1 | Simple Hashed aggregate | 2,400 | 12 | 1 |
| 0.1.0 | Left Hash Join | 184,141 | 1,586,988 | 1 |
| 0.1.0.0 | Left Hash Join | 184,141 | 1,586,988 | 1 |
| 0.1.0.0.0 | CTE Scan e | 184,141 | 1,586,988 | 1 |
| 0.1.0.0.1 | Hash | 200 | 389,652 | 1 |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 200 | 389,652 | 1 |
| 0.1.0.0.1.0.0 | Inner Hash Join | 1,293,971 | 6,293,376 | 1 |
| 0.1.0.0.1.0.0.0 | CTE Scan e_1 | 184,141 | 1,586,988 | 1 |
| 0.1.0.0.1.0.0.1 | Hash | 1,664,256 | 1,664,256 | 1 |
| 0.1.0.0.1.0.0.1.0 | Seq Scan r | 1,664,256 | 1,664,256 | 1 |
| 0.1.0.1 | Hash | 12 | 12 | 1 |
| 0.1.0.1.0 | Seq Scan s | 12 | 12 | 1 |

### 6. Shared buffer hits and reads

Root buffers are 3,842 hits / 51,327 reads. MAX, eligibility and return encounter scans report 1,072/17,184; 1,200/17,056; and 1,169/17,087 respectively. Patients report 400/0, specialties 1/0. Reads represent several passes over the larger table, not unique blocks or measured physical-disk latency.

### 7. Temporary blocks, hash batches and memory usage

The return-encounter hash uses sixteen batches, peak memory 6,475 kB. DISTINCT uses twenty-one batches, peak memory 10,305 kB and disk usage 109,960 kB. The later readmitted-ID hash grows from one originally planned batch to four actual batches, peak memory 6,145 kB. Patient/specialty hashes remain one batch, 1,937/9 kB. Final aggregation remains one batch, 121 kB and zero disk. Root temporary I/O is 41,779 reads / 52,053 writes. CTE scan e_1 reports 5,036 writes; outer scan e reports 5,037 reads/1 write. The tiny final aggregate does not spill.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0 | Sort | — | 25 | — |
| 0.0.1 | Hash | 1 | 1,937 | — |
| 0.1 | Simple Hashed aggregate | 1 | 121 | 0 |
| 0.1.0.0.1 | Hash | 4 | 6,145 | — |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 21 | 10,305 | 109,960 |
| 0.1.0.0.1.0.0.1 | Hash | 16 | 6,475 | — |
| 0.1.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

The self-join reaches 26,947.714 ms inclusive; DISTINCT reaches 30,567.186 ms. The hash of IDs reaches 30,675.487 ms; downstream left joins 35,090.279 and 35,471.498 ms; final aggregation 35,998.963 ms. The pair workload and spilling deduplication dominate the visible pipeline. JIT reports 3,009.397 ms with inlining/optimization enabled, versus 45.616 ms and those options disabled at factor 4. No exact CPU-versus-I/O attribution is possible.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Sort | 35,998.974 | 35,999.096 | 1 |
| 0.0 | Inner Hash Join [CTE eligible_discharges] | 2,312.811 | 3,724.191 | 1 |
| 0.0.0 | Inner Nested Loop | 1,465.330 | 2,118.450 | 1 |
| 0.0.0.0 | Finalize Plain aggregate | 1,465.261 | 1,465.374 | 1 |
| 0.0.0.0.0 | Gather | 1,464.978 | 1,465.339 | 1 |
| 0.0.0.0.0.0 | Partial Plain aggregate | 1,421.062 | 1,421.063 | 3 |
| 0.1 | Simple Hashed aggregate | 35,998.938 | 35,998.963 | 1 |
| 0.1.0 | Left Hash Join | 32,988.420 | 35,471.498 | 1 |
| 0.1.0.0 | Left Hash Join | 32,988.360 | 35,090.279 | 1 |
| 0.1.0.0.1.0 | Simple Hashed aggregate | 29,357.020 | 30,567.186 | 1 |
| 0.1.0.0.1.0.0 | Inner Hash Join | 887.094 | 26,947.714 | 1 |

**EXPLAIN Execution Time: 36,025.205 ms; Planning Time: 0.728 ms.**

Reported JIT total: **3,009.397 ms**; not an extra duration to add.

## 12. Readmission Rates — Scale comparison

| Metric | Factor 4 | Factor 12 |
| --- | --- | --- |
| EXPLAIN Execution Time ms | 7,830.988 | 36,025.205 |
| Final estimated / actual rows | 2,400 / 12 | 2,400 / 12 |
| Root shared hits / reads | 3,986 / 14,703 | 3,842 / 51,327 |
| Root temporary reads / writes | 5,821 / 6,169 | 41,779 / 52,053 |
| Workers planned / launched | 2 / 2 for MAX only | 2 / 2 for MAX only |
| Main self-join | Serial inner hash, patient ID | Same |
| Eligible rows: estimated / actual | 61,370 / 528,996 | 184,141 / 1,586,988 |
| Qualifying pairs: estimated / actual | 144,332 / 699,264 | 1,293,971 / 6,293,376 |
| Pairs rejected by join filter | 17,477,088 | 157,293,792 |
| Distinct readmitted IDs: estimated / actual | 200 / 129,884 | 200 / 389,652 |
| Return hash batches / memory kB | 8 / 5,019 | 16 / 6,475 |
| DISTINCT batches / memory / disk kB | 5 / 10,305 / 3,728 | 21 / 10,305 / 109,960 |
| Readmitted-ID hash batches: original to actual | 1 to 1 | 1 to 4 |
| Final quicksort memory kB | 25 | 25 |

Eligible discharges grow exactly threefold, but qualifying and rejected self-join pairs each grow ninefold (derived from observed counts). Both join inputs grow while patient IDs/dates are reused. Deduplication eventually produces only three times as many readmitted IDs, hiding the larger intermediate workload. The strategy stays largely serial; deduplication batches rise from 5 to 21 and disk usage from 3,728 to 109,960 kB. The 12-row sort stays tiny. This is not a forecast for growth in unique patients or a longer date range.

EXPLAIN execution grows **4.60 times** (derived ratio, rounded). This describes two instrumented executions, not official warm medians or a general scaling law.

## 13. Monthly Specialty Revenue — Factor 4

Source: [JSON plan](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/monthly_specialty_revenue/explain_analyze_buffers.json). Statement: [monthly_specialty_revenue.sql](../../sql/02_baseline_queries/monthly_specialty_revenue.sql).

### 1. Overall execution strategy

Two workers are planned/launched. A shared parallel hash join attaches encounters to billing; ordinary specialty hashes attach names within each participant. Participants externally sort billing detail and partially aggregate. Gather Merge returns 936 partial group states; Finalize Sorted aggregation produces 312 report rows.

### 2. Sequential scans versus index scans

Billing/encounters use parallel sequential scans: average actual rows 182,149/184,917 across three loops. Specialties use an ordinary 12-row scan in each participant. No index access appears. Exact manifest billing count is 546,448; multiplying 182,149 by three is one row short because of rounding.

### 3. Join methods and join order

The first left hash join matches b.encounter_id = e.encounter_id using a shared parallel encounter hash. The next matches e.specialty_id = s.specialty_id using private specialty hashes. Left joins retain billing without encounter/specialty attribution instead of silently excluding it.

### 4. Sorting and aggregation

External merge sorting orders detailed rows by billing month, specialty name and specialty ID. Partial Sorted aggregates calculate local COUNT/SUM states: 312 groups per participant. Gather Merge emits 936 states; Finalize Sorted combines them into 312 rows. This query partially aggregates its counts/sums, unlike the distinct-count reports. The order also supplies report ordering without a separate final Sort.

### 5. Estimated rows versus actual rows

Final groups are estimated at 105,120 versus 312 actual. Gather Merge estimates 210,240 states versus 936 actual. Detail join/sort estimates are 227,687 versus 182,149 actual per loop. Group-count errors are much larger than detail-row discrepancies.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Finalize Sorted aggregate | 105,120 | 312 | 1 |
| 0.0 | Gather Merge | 210,240 | 936 | 1 |
| 0.0.0 | Partial Sorted aggregate | 105,120 | 312 | 3 |
| 0.0.0.0 | Sort | 227,687 | 182,149 | 3 |
| 0.0.0.0.0 | Left Hash Join | 227,687 | 182,149 | 3 |
| 0.0.0.0.0.0 | Left Hash Join | 227,687 | 182,149 | 3 |
| 0.0.0.0.0.0.0 | Seq Scan b | 227,687 | 182,149 | 3 |
| 0.0.0.0.0.0.1 | Hash | 231,147 | 184,917 | 3 |
| 0.0.0.0.0.0.1.0 | Seq Scan e | 231,147 | 184,917 | 3 |
| 0.0.0.0.0.1 | Hash | 12 | 12 | 3 |
| 0.0.0.0.0.1.0 | Seq Scan s | 12 | 12 | 3 |

### 6. Shared buffer hits and reads

Root buffers are 1,513 hits / 9,888 reads. Billing reports 672/4,464; encounters 672/5,424; specialty scans collectively 3/0. The root includes scan activity and execution overhead.

### 7. Temporary blocks, hash batches and memory usage

The shared encounter hash uses four batches, peak memory 7,520 kB. Private specialty hashes use one batch/9 kB each. External sorts report 8,264 / 7,768 / 8,224 kB disk space, totaling 24,256 kB. Root temporary I/O is 7,359 reads / 7,398 writes, with 4,327/4,356 already in the join subtree. Both joining and sorting contribute. Sorted aggregates do not report a hash-aggregate memory value; none is inferred.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0.0.0.0 | Sort | — | — | 8,264 |
| 0.0.0.0.0.0.1 | Hash | 4 | 7,520 | — |
| 0.0.0.0.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

Average inclusive encounter/billing join time is 1,208.144 ms; specialty join 1,815.552 ms; sort 2,801.613 ms; partial aggregation 3,078.720 ms. Gather Merge reaches 3,167.968 ms; final aggregation 3,170.197 ms. Joining and detail sorting are substantial, while final merging handles only 936 states.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Finalize Sorted aggregate | 2,701.814 | 3,170.197 | 1 |
| 0.0 | Gather Merge | 2,701.151 | 3,167.968 | 1 |
| 0.0.0 | Partial Sorted aggregate | 2,659.562 | 3,078.720 | 3 |
| 0.0.0.0 | Sort | 2,659.278 | 2,801.613 | 3 |
| 0.0.0.0.0 | Left Hash Join | 829.845 | 1,815.552 | 3 |
| 0.0.0.0.0.0 | Left Hash Join | 829.793 | 1,208.144 | 3 |

**EXPLAIN Execution Time: 3,172.395 ms; Planning Time: 0.313 ms.**

No JIT section is present; no JIT timing is inferred.

## 14. Monthly Specialty Revenue — Factor 12

Source: [JSON plan](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/monthly_specialty_revenue/explain_analyze_buffers.json). Statement: [monthly_specialty_revenue.sql](../../sql/02_baseline_queries/monthly_specialty_revenue.sql).

### 1. Overall execution strategy

The aggregation strategy changes. Two workers are planned/launched. The joins feed Partial Hashed aggregation before sorting. Each participant reduces detail to 312 states, sorts those states in memory and sends them through Gather Merge to Finalize Sorted aggregation. Output stays 312 rows.

### 2. Sequential scans versus index scans

Billing/encounters retain parallel sequential scans: 546,448/554,752 average actual rows, three loops. Here multiplying by three yields exact manifest totals of 1,639,344/1,664,256. Specialties retain ordinary 12-row scans in each participant. No index access appears.

### 3. Join methods and join order

Billing still left-joins encounters then specialties. The encounter hash is shared/parallel-aware; specialty hashes are ordinary/private. Unattributed billing is retained. Joined billing rows of 546,448 are per-loop average, not the whole-query total.

### 4. Sorting and aggregation

Partial Hashed aggregation groups month, specialty name and specialty ID before sorting. Each participant produces 312 states. Each following quicksort uses 83 kB memory. Gather Merge emits 936 states; Finalize Sorted aggregation produces 312 groups. Factor 4 instead externally sorts detail before Partial Sorted aggregation.

### 5. Estimated rows versus actual rows

Detail join estimates are 683,060 versus 546,448 actual average rows per loop. Partial/final group estimates remain 105,120 versus 312. Gather Merge again estimates 210,240 versus 936 states. Group estimates stay inaccurate even though the algorithm changes.

| Node | Operation | Estimated rows | Actual rows per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Finalize Sorted aggregate | 105,120 | 312 | 1 |
| 0.0 | Gather Merge | 210,240 | 936 | 1 |
| 0.0.0 | Sort | 105,120 | 312 | 3 |
| 0.0.0.0 | Partial Hashed aggregate | 105,120 | 312 | 3 |
| 0.0.0.0.0 | Left Hash Join | 683,060 | 546,448 | 3 |
| 0.0.0.0.0.0 | Left Hash Join | 683,060 | 546,448 | 3 |
| 0.0.0.0.0.0.0 | Seq Scan b | 683,060 | 546,448 | 3 |
| 0.0.0.0.0.0.1 | Hash | 693,440 | 554,752 | 3 |
| 0.0.0.0.0.0.1.0 | Seq Scan e | 693,440 | 554,752 | 3 |
| 0.0.0.0.0.1 | Hash | 12 | 12 | 3 |
| 0.0.0.0.0.1.0 | Seq Scan s | 12 | 12 | 3 |

### 6. Shared buffer hits and reads

Root buffers are 1,393 hits / 32,352 reads. Billing reports 672/14,768; encounters 672/17,584; specialty scans collectively 3/0. Higher-level counter differences include execution overhead, not additional full table scans.

### 7. Temporary blocks, hash batches and memory usage

The encounter hash uses sixteen batches/6,144 kB peak memory; specialty hashes remain one batch/9 kB. Partial HashAggregate reports one batch/657 kB/zero disk for the leader and each worker. All three quicksorts use 83 kB memory; none reports disk sort space. Nevertheless, root temporary I/O is 14,066 reads / 14,244 writes, already present in the join subtree. In-memory aggregation/sorting does not remove multi-batch join I/O.

| Node | Operation | Batches | Reported memory kB | Reported disk/sort kB |
| --- | --- | --- | --- | --- |
| 0.0.0 | Sort | — | 83 | — |
| 0.0.0.0 | Partial Hashed aggregate | 1 | 657 | 0 |
| 0.0.0.0.0.0.1 | Hash | 16 | 6,144 | — |
| 0.0.0.0.0.1 | Hash | 1 | 9 | — |

### 8. Operations consuming the most execution time

Average inclusive billing/encounter join time is 5,152.141 ms; specialty join 6,891.149 ms; partial hash aggregation 8,661.304 ms; state sort 8,661.771 ms. Gather Merge reaches 8,782.822 ms and final aggregation 8,852.825 ms. Most work precedes the small sort; its large inclusive total is inherited from children.

| Node | Operation | Startup ms per loop | Inclusive total ms per loop | Loops |
| --- | --- | --- | --- | --- |
| 0 | Finalize Sorted aggregate | 8,753.395 | 8,852.825 | 1 |
| 0.0 | Gather Merge | 8,753.317 | 8,782.822 | 1 |
| 0.0.0 | Sort | 8,661.469 | 8,661.771 | 3 |
| 0.0.0.0 | Partial Hashed aggregate | 8,660.609 | 8,661.304 | 3 |
| 0.0.0.0.0 | Left Hash Join | 3,010.735 | 6,891.149 | 3 |
| 0.0.0.0.0.0 | Left Hash Join | 3,010.636 | 5,152.141 | 3 |

**EXPLAIN Execution Time: 8,855.760 ms; Planning Time: 0.448 ms.**

Reported JIT total: **167.766 ms**; not an extra duration to add.

## 15. Monthly Specialty Revenue — Scale comparison

| Metric | Factor 4 | Factor 12 |
| --- | --- | --- |
| EXPLAIN Execution Time ms | 3,172.395 | 8,855.760 |
| Final estimated / actual rows | 105,120 / 312 | 105,120 / 312 |
| Root shared hits / reads | 1,513 / 9,888 | 1,393 / 32,352 |
| Root temporary reads / writes | 7,359 / 7,398 | 14,066 / 14,244 |
| Workers planned / launched | 2 / 2 | 2 / 2 |
| Join order | Billing to encounters to specialties | Same |
| Whole billing rows: manifest | 546,448 | 1,639,344 |
| Encounter hash batches / memory kB | 4 / 7,520 | 16 / 6,144 |
| Before Gather Merge | Detail external sort, then Partial Sorted aggregate | Partial Hashed aggregate, then state quicksort |
| Partial groups per loop / Gather total | 312 / 936 | 312 / 936 |
| External sort spaces, sum kB | 24,256 | None: all sorts use memory |
| State quicksort memory per participant kB | Not applicable | 83 |
| Partial hash batches / memory / disk kB | Not applicable | 1 / 657 / 0 |

Join order, left-join preservation and worker count remain unchanged, but aggregation order changes materially. Factor 12 sorts only small states, avoiding external detail sorting. The larger encounter hash still spills across sixteen batches, so temporary I/O remains. The report/state counts stay 312/936 and group estimates remain poor. This is an observed planner choice for unchanged SQL, not an optimization made during this study.

EXPLAIN execution grows **2.79 times** (derived ratio, rounded). This describes two instrumented executions, not official warm medians or a general scaling law.

## 16. Overall findings across all eight execution plans

All times below are milliseconds. EXPLAIN values come from the original JSON plans; cold-buffer and warm medians come from the two saved manifests. Every row succeeded. No missing or failed measurement has been replaced.

| Query | Factor | Final rows | EXPLAIN ms | Cold-buffer ms | Warm median ms | Shared hits / reads | Temp reads / writes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Specialty Activity | 4 | 864 | 3,375.878 | 5,274.976 | 3,564.370 | 225 / 5,872 | 3,263 / 3,275 |
| Specialty Activity | 12 | 864 | 14,254.755 | 13,749.281 | 13,505.108 | 877 / 17,584 | 9,791 / 9,826 |
| Diagnosis/Procedure Combinations | 4 | 555 | 9,864.297 | 10,339.846 | 9,805.943 | 2,202 / 21,264 | 11,965 / 12,053 |
| Diagnosis/Procedure Combinations | 12 | 555 | 45,218.026 | 34,415.095 | 31,652.584 | 2,202 / 67,600 | 47,474 / 47,772 |
| Readmission Rates | 4 | 12 | 7,830.988 | 5,635.914 | 5,423.356 | 3,986 / 14,703 | 5,821 / 6,169 |
| Readmission Rates | 12 | 12 | 36,025.205 | 32,317.932 | 33,520.093 | 3,842 / 51,327 | 41,779 / 52,053 |
| Monthly Specialty Revenue | 4 | 312 | 3,172.395 | 3,678.968 | 3,101.410 | 1,513 / 9,888 | 7,359 / 7,398 |
| Monthly Specialty Revenue | 12 | 312 | 8,855.760 | 13,937.928 | 6,553.990 | 1,393 / 32,352 | 14,066 / 14,244 |

The principal observations are:

1. **All eight plans use sequential table access.** Parallel scanning appears in seven, but Readmission Rates parallelizes only its MAX-date subquery. Worker count does not describe the entire query's parallelism.
2. **Small output does not imply little work.** Final reports stay at 864, 555, 12 and 312 rows across scales, while detail processing, pairing and temporary storage increase.
3. **Join keys determine multiplication.** Diagnosis/procedure rows pair within an encounter and grow threefold here. Readmission encounters pair by reused patient IDs and grow ninefold before deduplication. Co-occurrence does not establish clinical causation.
4. **Temporary I/O has several sources.** Specialty Activity spills sorting; Diagnosis/Procedure Combinations spills hashes and sorts; Readmission Rates uses stored CTE data and spilling hashes/aggregates without a large external sort. Revenue factor 12 avoids external detail sorting but retains multi-batch join I/O.
5. **Aggregation strategies differ.** Specialty Activity and Diagnosis/Procedure Combinations have serial Simple Sorted aggregation above parallel input where present. Revenue uses Partial/Finalize stages at both scales and changes its partial algorithm at factor 12. Readmission deduplicates IDs using hashed aggregation before final grouping.
6. **Estimate quality is local.** Diagnosis/procedure group counts are exact. Specialty Activity estimates 315,360 versus 864 groups; Revenue 105,120 versus 312; Readmission 2,400 versus 12. Readmission's 200-ID deduplication estimate is particularly far from both actual counts.
7. **More batches need not mean more peak hash memory.** Larger encounter-based shared hashes move from four to sixteen batches while reporting lower peak memory. Their values are not total query memory budgets.
8. **Runtime rankings depend on measurement.** Diagnosis/Procedure Combinations factor 12 has the longest saved EXPLAIN execution (45,218.026 ms); Readmission Rates factor 12 has the longest official warm median (33,520.093 ms). Instrumentation and execution variation mean these metrics cannot be substituted.
9. **Compilation behavior also changes.** Diagnosis/procedure and readmission factor-12 plans enable JIT inlining/optimization and report much more compilation timing. That alone cannot assign the entire slowdown to compilation.

No plan was unavailable or unreadable. These findings describe the baseline without recommending query, index, schema or configuration changes.

## 17. Important lessons for a beginner data engineer

Read a plan from row sources upward, following large intermediate streams. Ask whether joins preserve, remove or multiply rows. Identify what DISTINCT means: joined pairs, unique discharge IDs and distinct encounters within a code pair are different quantities.

Check loops before interpreting actual rows. Prefer an appropriate Gather/Gather Merge for exact whole-result parallel totals. A rounded average does not establish an exact table count. A serial node with loops=1 does not need multiplication because another subquery launched workers.

Use inclusive timing as a map of where elapsed work accumulates, not independent stopwatch readings. A final sort can show nearly the whole duration because its children did the work first. Shared reads are not measured physical-disk latency, and many hits do not prove a cheap query.

Check temporary blocks even if no sort spills. Hash joins, hashed aggregation and materialized intermediates can use temporary storage. Compare batches and memory alongside rows. A 12-row report can hide millions of accepted pairs and over a hundred million rejected candidates.

Keep correctness and performance separate. The datasets preserve source quality problems and reuse patients/dates. Left joins preserve unattributed billing; diagnosis/procedure pairings express co-occurrence. A plan does not establish clinical validity. Keep original plans and official timing evidence for later reporting-layer comparisons.

Remaining Phase 2 activities are the documented data-quality diagnosis and business-impact assessment, reconciliation of reporting assumptions/exclusions, and consolidation of baseline findings for architecture/design work. The official measurement template remains unavailable; reconcile provisional evidence if it is later supplied. This study does not declare the broader Phase 2 assessment complete.

## 18. Appendix: Original analysis prompts

These prompts come from the available project conversation. The factor-12 diagnosis/procedure prompt was explicitly supplied for preservation in the current request; its earlier historical submission is not independently established here. Separate historical Readmission Rates or Monthly Specialty Revenue analysis prompts were not available in the inspected documentation or visible conversation. Their analyses were authorized by the current combined assignment. No historical prompts have been invented.

### A. Specialty Activity — Factor 4

```text
I want to study the PostgreSQL execution plans from our completed DE04 baseline benchmarks.

Start with the Specialty Activity query at factor 4.

Locate its saved explain_analyze_buffers.json file under:

results/baseline/default_scale/

Read the execution plan and explain:

1. The overall execution strategy.
2. Whether PostgreSQL uses sequential scans or index scans.
3. Which join methods it uses.
4. Whether sorting or aggregation occurs.
5. Estimated rows versus actual rows.
6. Shared buffer hits versus reads.
7. Which operations consume the most time.
8. The most important performance observations.

Do not modify any files, queries, indexes or database settings.

Do not optimize the query or suggest changes yet.

I want a technical explanation that a beginner data engineer can understand, supported by the actual execution plan values.

Only inspect this one execution plan.
```

### B. Specialty Activity — Factor 12

```text
Let's continue studying PostgreSQL execution plans.

Inspect the Specialty Activity execution plan at factor 12.

Locate the saved explain_analyze_buffers.json under:

results/baseline/3x_scale/

Analyze it using the same eight-part structure as the previous Specialty Activity factor 4 analysis.

Pay particular attention to:

1. Overall execution strategy.
2. Sequential scans versus index scans.
3. Join methods.
4. Sorting and aggregation.
5. Estimated rows versus actual rows.
6. Shared buffers and temporary blocks.
7. Operations consuming the most time.
8. Important performance observations.

Then compare the factor 12 plan with the factor 4 plan.

Identify what changed and what remained the same.

Use actual values from both execution plans. Do not assume that the execution strategy remained unchanged.

Do not modify any files, queries, indexes or database settings. Do not optimize anything yet.
```

### C. Diagnosis/Procedure Combinations — Factor 4

```text
Continue our DE04 PostgreSQL execution-plan study.

Inspect the Diagnosis/Procedure Combinations query at factor 4.

Locate its saved explain_analyze_buffers.json under:

results/baseline/default_scale/

Analyze the actual execution plan and explain:

1. Overall execution strategy.
2. Sequential scans versus index scans.
3. Join methods and join order.
4. Sorting and aggregation operations.
5. Estimated rows versus actual rows.
6. Shared buffer hits and reads.
7. Temporary blocks and disk usage.
8. Operations consuming the most execution time.

Pay particular attention to how PostgreSQL combines diagnosis and procedure records.

Explain the technical concepts in beginner-friendly language, using actual values from the execution plan.

Do not modify files, SQL queries, indexes or database settings.

Do not optimize anything yet.

Only inspect this execution plan.
```

### D. Diagnosis/Procedure Combinations — Factor 12 (supplied verbatim)

```text
Continue our DE04 execution-plan study.

Inspect the Diagnosis/Procedure Combinations query at factor 12.

Locate its saved explain_analyze_buffers.json under:

results/baseline/3x_scale/

Use the same eight-part analysis structure as the factor 4 investigation.

Pay particular attention to:

1. Overall execution strategy.
2. Sequential scans versus index scans.
3. Join methods and join order.
4. Hash batches and memory usage.
5. Sorting and aggregation.
6. Estimated versus actual rows.
7. Shared buffers and temporary I/O.
8. Operations consuming the most time.

Compare the factor 12 plan with the factor 4 plan.

I particularly want to understand how the intermediate join result, hash batching, temporary storage and execution strategy change as the dataset grows.

Use actual values from both execution plans.

Explain everything in beginner-friendly language.

Do not modify queries, indexes, files or database settings. Do not optimize anything yet.
```

