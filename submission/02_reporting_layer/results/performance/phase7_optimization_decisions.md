# Phase 7.5: Optimization decisions

Date: 2026-12-04 UTC. Decision: **retain the current reporting implementation, queries and indexes**. This is an engineering recommendation supported by the saved two-scale results, not proof that every alternative would be slower.

## Evidence reviewed

The [execution-plan analysis](phase7_execution_plan_analysis.md) links the four measurement manifests and covers all 16 original/reporting plans. The [final performance report](phase7_final_performance_report.md) consolidates the verified timings. Existing correctness summaries report PASS for all four reports at both scales.

Assessment sources were read locally: original lab brief (reference retained in working project or supplied separately) (Problem Statement, Resources Given, Constraints and Rubric); DE04 phase plan (reference retained in working project or supplied separately) (Phases 2 and 6); and learning material (reference retained in working project or supplied separately) (Topic 8, PDF pages 36-38; Topic 9 and continuation, pages 40-45). The project README roadmap (reference retained in working project or supplied separately) uses different phase numbering from the supplied phase plan; this decision follows the current local Phase 7 task sequence.

## Principal optimization already implemented

[ADR-005](../../../03_decision_notes/docs/adrs/ADR-005-precomputed-reporting-summaries.md) moves repeated analytical work into the controlled ETL refresh. Four physical aggregate tables store:

| Aggregate | Work already calculated | Rows at 4x / 12x |
| --- | --- | ---: |
| agg_monthly_specialty_activity | Monthly encounter and valid distinct-patient counts by specialty and visit type | 864 / 864 |
| agg_diagnosis_procedure | Distinct encounter counts per diagnosis/procedure pair | 555 / 555 |
| agg_specialty_readmission | Eligible and readmitted discharge counts by original specialty | 12 / 12 |
| agg_monthly_specialty_revenue | Monthly specialty billing counts, charges and recorded payments | 312 / 312 |

**Measured evidence:** all eight reporting plans read these aggregates and small dimensions, without fact/bridge scans, shared-buffer reads or temporary I/O in the saved post-warm executions. Reporting warm medians range from 0.611 to 4.119 ms; reductions against clinical medians range from 99.8947% to 99.9982%.

**Engineering judgement:** pre-computation is the principal performance optimization. It removes request-time clinical joins, distinct aggregation, date grouping and readmission-window matching. It transfers work into refreshes and adds stored data and freshness responsibilities; it does not eliminate that work from the overall system.

## Indexing decisions

**Measured evidence:** the four aggregate scans touch only 7, 3, 1 and 3 shared blocks respectively at either scale. The queries retrieve every aggregate group, so their sequential scans read small complete relations. All reporting hashes use one batch, sorts stay in memory, and scan/join row estimates match actual rows per loop.

Revenue uses the existing `dim_date_pkey` at both scales. Memoize records 288 hits and 24 misses for 312 aggregate rows, with 24 underlying date index lookups and no evictions or overflows. Other dimensions are small enough for sequential scans and hash joins. Fact and bridge indexes are not accessed by these four aggregate queries; their value for other operations has not been disproved.

**Decision:** add no indexes and remove none. There is no demonstrated selective-access problem or material sort spill in these reporting plans. An extra aggregate index would still need to retrieve nearly all groups, and ordering involving joined dimension labels is not automatically satisfied by an aggregate-table index. No measurable incremental benefit has been established.

**Costs considered:** Topic 8 explains that additional indexes consume disk and require write maintenance as refreshes insert, update or delete data; building and maintaining them also adds operational work. Those incremental storage and refresh costs were not separately measured here, so no numerical cost or benefit is claimed. A new index should require a specific workload, supporting plan evidence and an authorized before/after experiment.

## Query optimization decisions

**Decision:** do not rewrite the four reporting SELECTs. They already use the intended aggregate grain, small dimension joins and inexpensive in-memory ordering. No fact-table fan-out, repeated clinical calculation or spilling remains in their saved plans. Existing independent correctness checks protect the adopted valid-patient, unknown-member, readmission and monetary NULL rules.

Activity has the highest reporting medians, 3.755 / 4.119 ms, but its sort uses only 95 kB. Readmission's separate instrumented execution is 0.069 / 0.100 ms; further data-access tuning has little demonstrated work to remove. Client/result handling and planning may matter at these latencies, but separate EXPLAIN executions cannot quantify their shares of the warm medians.

Topic 9 supports measuring the real statement, preserving plans, inspecting loops and distinguishing a node's own work from time inherited from children. The existing runner preserves output work through output redirection, without a COUNT wrapper or added LIMIT. No further rewrite experiment is justified by the current reporting evidence.

## Statistics already prepared

ANALYZE was completed on **all 15 reporting data tables at both scales**, before benchmarking:

- 4x preparation evidence (reference retained in working project or supplied separately) records successful analysis of 16 reporting tables, including publication metadata, from 13:26:07.875503 to 13:26:08.801350 UTC on 2026-12-04.
- 12x preparation evidence (reference retained in working project or supplied separately) records all 15 data-table timestamps, from 14:20:41.742631 to 14:20:48.295464 UTC on that date.

Both reporting benchmark manifests retain a non-NULL `last_analyze` for every data table. Reporting row estimates agree with actual scan/join counts. No statistics operation was performed for this documentation task. Clinical estimation errors are described in the plan analysis; they do not establish that an additional reporting index is needed.

## Unperformed index-only alternative

An **index-only alternative against a disposable clinical database copy was not separately benchmarked**. Here, index-only means a design alternative that changes clinical indexing alone, not a claim about PostgreSQL's `Index Only Scan` operator. There is no indexes-alone timing column or plan evidence, and no claim that this alternative was tested or defeated experimentally.

The supplied phase plan explicitly requests a scratch-copy index experiment in Phase 2 and an indexes-alone comparison column in Phase 6. Topic 8/9 also calls for evaluating simpler alternatives. This remains an assessment evidence gap; the current reporting results do not waive it. If the assessor requires that comparison, obtain separate authorization for an isolated disposable-copy experiment under the same method. Otherwise record the assessor's acceptance of the documented omission. No experiment is authorized or performed by this task.

## Final decision and open acceptance items

Retain the existing design: it has independently validated results at both scales and substantial measured latency reductions, without a reporting-plan bottleneck that supports another index or query change. Revisit for materially different filters, larger aggregate cardinalities, unacceptable refresh/freshness costs or a confirmed latency requirement that is not met.

The numerical latency target remains **unconfirmed**: the original brief and phase plan provide no explicit number, and Topic 9 references a fixed budget without specifying one. The observed sub-5-ms 12x warm medians are results, not a newly invented acceptance threshold. The programme's original shared template and official cold-cache instructions remain unavailable in the reviewed materials; the saved runner describes its local procedure as provisional.

The two documentation deliverables are complete. Assessment closure still needs disposition of the index-only experiment and confirmation of the numerical latency budget; reconcile the original programme template/cold procedure if supplied. No project completion status was changed. Existing evidence and source materials are preserved; no database access, SQL, benchmark, index, configuration or Docker operation occurred.
