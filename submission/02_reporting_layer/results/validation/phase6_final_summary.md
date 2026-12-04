# DE04 Phase 6 — Reporting Accuracy Validation: Final Summary

**Status:** COMPLETED  
**Completion date:** 2026-12-04 (UTC)  
**Conclusion:** All completed Phase 6 validation tasks passed. No unexplained reporting, mapping, billing or edge-case discrepancies remain in the saved evidence.

This document consolidates existing results only. No additional validation, SQL execution, database connection or refresh was performed for closure. Earlier executions used verified read-only transactions against `healthtech` and `healthtech_reporting`; identifiers were compared only in memory and saved results contain aggregates. Phases 0–5 implementation and original baseline queries remain unchanged.

## 1. Four reporting query reconciliations

The [initial comparison report](phase6_initial_comparison/comparison_summary.md) records successful execution of all eight original/reporting queries. Every reporting group matches after applying the approved valid-patient and unknown-member rules; all compared metric differences are zero.

| Report | Source / reporting rows | Reconciled metrics | SQL: baseline / reporting | Saved CSVs: source / reporting |
| --- | ---: | --- | --- | --- |
| Specialty activity | 864 / 864 | Encounter counts and independently calculated distinct valid patients | [Baseline](../../../01_written_diagnosis/sql/02_baseline_queries/specialty_activity.sql) / [Reporting](../../sql/07_reporting_queries/specialty_activity.sql) | [Source](../../../01_written_diagnosis/results/validation/phase6_initial_comparison/source_specialty_activity.csv) / [Reporting](phase6_initial_comparison/reporting_specialty_activity.csv) |
| Diagnosis-procedure combinations | 555 / 555 | Every original ICD-10/CPT pair and its distinct encounter count | [Baseline](../../../01_written_diagnosis/sql/02_baseline_queries/diagnosis_procedure_combinations.sql) / [Reporting](../../sql/07_reporting_queries/diagnosis_procedure_combinations.sql) | [Source](../../../01_written_diagnosis/results/validation/phase6_initial_comparison/source_diagnosis_procedure_combinations.csv) / [Reporting](phase6_initial_comparison/reporting_diagnosis_procedure_combinations.csv) |
| Readmissions | 12 / 12 | Eligible discharges, readmitted discharges and rounded percentages by original specialty | [Baseline](../../../01_written_diagnosis/sql/02_baseline_queries/readmission_rates.sql) / [Reporting](../../sql/07_reporting_queries/readmission_rates.sql) | [Source](../../../01_written_diagnosis/results/validation/phase6_initial_comparison/source_readmission_rates.csv) / [Reporting](phase6_initial_comparison/reporting_readmission_rates.csv) |
| Monthly specialty revenue | 312 / 312 | Billing record counts, charges and payments by billing month and specialty | [Baseline](../../../01_written_diagnosis/sql/02_baseline_queries/monthly_specialty_revenue.sql) / [Reporting](../../sql/07_reporting_queries/monthly_specialty_revenue.sql) | [Source](../../../01_written_diagnosis/results/validation/phase6_initial_comparison/source_monthly_specialty_revenue.csv) / [Reporting](phase6_initial_comparison/reporting_monthly_specialty_revenue.csv) |

Specialty attribution uses the original encounter. Missing/unmatched specialties map to unknown specialty key `0`; unknown dates and visit types remain represented. Distinct patient counts were recomputed from source records at the normalized reporting grain rather than added across merged groups. Readmission percentages were recalculated from numerators and denominators. Billing uses `billed_at`, with charges and payments kept separate.

## 2. Expected specialty patient-count differences

The original activity query counts distinct non-NULL patient IDs without checking source patient membership. Reporting counts verified source patients only. Consequently, **88 original-grain groups** differ from the raw baseline. The 95 unresolved encounter references represent 92 distinct unmatched patient IDs.

| Sum of activity report-cell patient counts | Count |
| --- | ---: |
| Original raw baseline | 137,389 |
| Independent source calculation using valid patients | 137,294 |
| Reporting | 137,294 |
| Reporting minus raw baseline | -95 |

These are sums of report cells, not network-wide distinct patient totals. The difference is expected under the adopted identity rule and is not an ETL failure. Raw counts remain in the original source CSV; the [initial comparison report](phase6_initial_comparison/comparison_summary.md) preserves the independent calculation and all differing groups.

## 3. Readmission reference

Both databases reproduce **32,471 readmitted discharges / 132,249 eligible discharges = 24.55%**. All 12 specialty-level numerators, denominators and percentages match. Network-wide percentages use total numerator divided by total denominator.

The approved provisional observation endpoint is **2026-08-31**, the maximum source admission date. The calculation includes all visit types, requires valid patient relationships and valid index dates, and assesses each eligible discharge independently. It remains a project encounter-based measure, not a validated regulatory penalty measure; the endpoint does not independently establish complete network coverage.

Evidence: [initial reconciliation](phase6_initial_comparison/comparison_summary.md), per-index flag aggregates (reference retained in working project or supplied separately), and [edge-case report](phase6_edge_cases/edge_case_validation_summary.md).

## 4. Encounter and patient mappings

Task 6.4 completed **69 checks**, all passing. Exact identifier comparisons established:

- All **138,688** source encounters have exactly one reporting fact, with zero missing, extra, NULL or duplicate encounter IDs.
- All **138,593** valid patient references resolve to the correct patient key and identity.
- All **95** unmatched references have NULL `patient_key`.
- Every original `source_patient_id` and `source_provider_id` is preserved exactly.
- All **81,254** non-NULL recorded departments and **57,434** NULL departments are preserved; none were lost, changed or invented.

SQL: [source mappings](../../sql/08_validation/encounter_mapping_source.sql) and [reporting mappings](../../sql/08_validation/encounter_mapping_reporting.sql). Evidence: [mapping report](phase6_mapping_validation/mapping_validation_summary.md), expected-versus-actual counts (reference retained in working project or supplied separately), source aggregates (reference retained in working project or supplied separately), and reporting aggregates (reference retained in working project or supplied separately).

## 5. Provider history limitations and policy

All **138,688** encounter `provider_key` values correctly remain NULL. The reasons are disjoint and exhaustive:

| Reason | Encounter references |
| --- | ---: |
| Non-NULL provider ID unmatched in the source provider table | 240 |
| Valid provider, but encounter predates that provider's first observed version | 138,448 |
| Other unresolved reasons | 0 |

The 240 figure counts encounter references, not necessarily distinct provider IDs. Provider observation starts on 2026-12-04, after the latest source encounter. Recorded encounter departments are separate event evidence, not proof of complete provider assignment intervals. The [approved provider-history design](../../docs/architecture/provider_history_design.md) prohibits backdating versions, substituting current assignments for unsupported history, or inventing effective dates.

Task 6.6 reused the completed [Task 6.4 evidence](phase6_mapping_validation/mapping_validation_summary.md); it did not reconstruct historical assignments or rerun those mapping tests.

## 6. Billing integrity and orphan billing

Billing integrity completed **63 checks**, all passing. Every source billing ID appears exactly once in reporting; missing, extra and duplicate IDs are zero. Streaming comparisons confirmed exact charge, payment and original encounter-ID preservation for every record.

| Measure | Source | Reporting | Difference |
| --- | ---: | ---: | ---: |
| Billing records | 136,612 | 136,612 | 0 |
| Non-NULL charge count | 136,612 | 136,612 | 0 |
| Non-NULL payment count | 136,612 | 136,612 | 0 |
| Total charges | 265,274,207.01 | 265,274,207.01 | 0.00 |
| Total payments | 183,612,932.65 | 183,612,932.65 | 0.00 |
| Negative-charge records | 141 | 141 | 0 |
| Payments exceeding charges | 577 | 577 | 0 |
| Orphan bills | 311 | 311 | 0 |
| Orphan charges | 636,177.56 | 636,177.56 | 0.00 |
| Orphan payments | 0.00 | 0.00 | 0.00 |

All **136,301** valid encounter associations receive the correct encounter key. The **311** source orphan bills retain NULL `encounter_key`, independently verified from billing facts rather than inferred from unknown-specialty totals. Neither billing loading nor revenue aggregation joins diagnosis/procedure bridges; billing facts and summary totals show no multiplication.

The current snapshot contains zero NULL charge/payment amounts on either side. Comparisons were NULL-sensitive and SQL did not substitute zero, but a NULL-valued financial scenario was **not empirically observed**. Recorded payments are associated with billing dates and do not establish actual monthly cash receipts.

SQL: [source billing integrity](../../sql/08_validation/billing_integrity_source.sql) and [reporting billing integrity](../../sql/08_validation/billing_integrity_reporting.sql). Evidence: [billing report](phase6_billing_validation/billing_validation_summary.md), comparison results (reference retained in working project or supplied separately), source aggregates (reference retained in working project or supplied separately), and reporting aggregates (reference retained in working project or supplied separately).

## 7. Diagnosis/procedure bridge validation

| Association type | Encounters with multiple raw records | Distinct source associations | Reporting associations | Repeated usable rows collapsed |
| --- | ---: | ---: | ---: | ---: |
| Diagnosis | 76,267 | 253,512 | 253,512 | 2,100 |
| Procedure | 32,390 | 126,377 | 126,377 | 0 |

Every distinct usable encounter-code association matches exactly. Missing, extra, duplicated and dangling bridge associations are zero. Both primary and secondary diagnoses are included. Repeated diagnosis rows intentionally collapse once per encounter-code association; original code values remain unchanged. Clinical co-occurrence does not establish that a procedure treated a particular diagnosis.

SQL: [source multiplicity](../../sql/08_validation/edge_case_multiplicity_source.sql) and [reporting multiplicity](../../sql/08_validation/edge_case_multiplicity_reporting.sql). Evidence: source aggregates (reference retained in working project or supplied separately), reporting aggregates (reference retained in working project or supplied separately), and edge-case comparisons (reference retained in working project or supplied separately).

## 8. Readmission boundary testing

All **138,688** stored eligibility/outcome flag pairs match independent source calculations. Eligible encounters without returns have false outcomes; all **6,439** ineligible encounters have NULL outcomes.

| Return boundary | Eligible index encounters observed | Isolating eligible indexes | Empirical result |
| --- | ---: | ---: | --- |
| Same day | 2,112 | 1,267 | Excluded |
| Day 1 | 1,369 | 752 | Qualifies |
| Day 30 | 1,340 | 762 | Qualifies |
| Day 31 | 1,379 | 703 | Excluded |

For days 1/30, isolating indexes have all qualifying returns on that day. For days 0/31, isolating indexes have that boundary return and no day-1-through-30 return. Cohorts can overlap and must not be summed. All four boundaries had observed isolating cases; none of the requested readmission boundary/special cohorts was unavailable. Static inspection separately confirms `admission_date > discharge_date` and `admission_date <= discharge_date + 30`.

All **5,599** valid-date/patient discharges with incomplete observation windows are excluded, including **708** with visible qualifying returns. Their eligibility is false and outcome NULL.

SQL: [independent source assessment](../../sql/08_validation/edge_case_readmission_source.sql) and [stored reporting flags](../../sql/08_validation/edge_case_readmission_reporting.sql). Evidence: boundary results (reference retained in working project or supplied separately), flag aggregates (reference retained in working project or supplied separately), special cohorts (reference retained in working project or supplied separately), and static predicate inspection (reference retained in working project or supplied separately).

## 9. Multiple billing and multiple return scenarios

- **419** encounters have two distinct bills each (**838** records); every per-encounter source/reporting count matches. Completed per-billing-ID integrity evidence was reused, rather than repeating financial validation.
- **8,395** eligible discharges have multiple qualifying returns, representing **19,628** returns; each contributes one readmitted index discharge.
- **8,327** shared return encounters qualify multiple earlier discharge windows, producing **19,437** index-return pairs across **13,205** index discharges. Outcomes remain independently assessed per discharge.

SQL: [source billing counts](../../sql/08_validation/edge_case_billing_counts_source.sql), [reporting billing counts](../../sql/08_validation/edge_case_billing_counts_reporting.sql), and [source readmission cohorts](../../sql/08_validation/edge_case_readmission_source.sql). Evidence: billing multiplicity (reference retained in working project or supplied separately), special cohorts (reference retained in working project or supplied separately), and overlapping windows (reference retained in working project or supplied separately). The [edge-case report](phase6_edge_cases/edge_case_validation_summary.md) records **48** passing aggregate/exact-comparison/static checks.

## 10. Phase 6 conclusion and closure boundary

**Phase 6 is COMPLETED for the supplied source/reporting snapshot.** All four reports reconcile under the approved project rules. Mapping, billing integrity, bridges and observed edge cases have zero unexplained discrepancies. The raw-patient difference is explained, orphan billing remains identifiable, and provider-history limitations remain explicit.

Existing Phase 5 idempotency evidence was reused rather than unnecessarily rerunning it: logs/refresh.log (reference retained in working project or supplied separately) records `idempotency passed: exact comparison of all 15 data tables` at **2026-12-04 11:45:11 UTC**, followed by successful completion at **11:45:32 UTC**. As recorded in project progress (reference retained in working project or supplied separately), this comparison excludes publication metadata timestamps. No refresh or idempotency rerun was needed for Phase 6 closure.

The saved executions used separate repeatable-read transactions, not an atomic cross-database snapshot. Financial interpretation, provisional source coverage and unsupported historical assignments remain documented limitations, not unresolved ETL failures. Performance benchmarking and later project phases are outside this accuracy closure; Phases 7–10 remain pending.
