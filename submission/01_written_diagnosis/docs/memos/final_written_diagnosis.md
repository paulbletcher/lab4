# HealthTech Analytics - Written diagnosis and original report answers

Date: 2026-12-04. This consolidation uses saved evidence; the original analysis and measurements were not repeated.

## Source system and analytical limitations

The [source ERD](../architecture/source_erd.md) and [schema analysis](../architecture/source_schema_analysis.md) describe eight clinical tables. They record patients, encounters, providers, specialties, departments, diagnoses, procedures and billing. Primary keys exist, but clinical foreign keys are not declared. Current provider department is stored without effective dates. Hospital descriptions repeat across departments; diagnosis/procedure descriptions repeat across occurrences. The [normalization assessment](../architecture/normalization_assessment.md) distinguishes demonstrated dependencies from assumptions: repeated text is not by itself proof that a particular normal form has been violated.

The source supports recording individual care events. Leadership questions cross several independently repeating relationships. Direct joins can multiply bills and encounters; readmissions compare each discharge with later encounters for the same patient. Large scans, intermediate combinations and temporary sorting/hashing explain the original reporting cost. A faster report also needs correct definitions, not only a different index.

## Answers to the four questions

The complete original-sized answers are saved in the four `source_*.csv` files in [Phase 6 initial comparison](../../results/validation/phase6_initial_comparison/). These are aggregate reports, not patient-level exports. The original SQL remains in [baseline queries](../../sql/02_baseline_queries/). Their timings below use the larger required benchmark scales; do not mistake the original-sized result exports for 4x or 12x data.

1. **Monthly specialty activity:** the source output contains 864 month/specialty/visit-type groups. All 138,688 original encounters remain represented. Original distinct-patient counts include unmatched non-NULL patient identifiers; reporting counts only verified patients. The 95 unmatched encounter references explain differences in 88 groups. Sums of group distinct counts are not network-wide distinct patients.
2. **Diagnosis-procedure combinations:** 555 code pairs. The first ranked pair in the saved output is ICD-10 `C50.911` with CPT `96413`, in 1,568 distinct encounters. This is co-occurrence, not proof that the procedure treated that diagnosis. Repeated codes are counted once per encounter/pair.
3. **Readmissions:** 32,471 qualifying readmitted discharges out of 132,249 eligible discharges, or 24.55%, across 12 specialty groups. This adopts the documented 1-30-day, valid-patient, complete-observation-window rule; it is not a certified penalty measure.
4. **Monthly specialty revenue:** 312 month/specialty groups. Recorded charges total 265,274,207.01 and payments 183,612,932.65 in the original-sized snapshot. The source does not establish currency, recognized accounting revenue, collection dates or receivables. The 311 orphan bills remain unattributed rather than silently disappearing.

The [Phase 6 reconciliation](../../../02_reporting_layer/results/validation/phase6_final_summary.md) explains differences between the untouched original definitions and adopted reporting rules. No missing result is estimated.

## Original performance and scale

`scale_up.py` defines `DEFAULT_SCALE_FACTOR = 4`. Thus the brief's default dataset is **factor 4**, and three times default is **factor 12**, not factor 3. Static lookup/patient tables are retained while clinical event tables scale. Default/12x encounter counts are 554,752/1,664,256.

Median warm original query timings, milliseconds, from five samples per combination:

| Report | Default 4x | Three-times-default 12x |
| --- | ---: | ---: |
| Specialty activity | 3564.370 | 13505.108 |
| Diagnosis-procedure combinations | 9805.943 | 31652.584 |
| Readmission rates | 5423.356 | 33520.093 |
| Monthly revenue | 3101.410 | 6553.990 |

The [final performance report](../../../02_reporting_layer/results/performance/phase7_final_performance_report.md) and underlying manifests retain cold executions, all warm samples, medians, plans and limitations. The reporting-layer handover explains the before/after comparison. No numerical business latency limit was supplied. An indexes-only scratch-copy experiment remains missing; no indexes-only result is claimed or fabricated.

## Ranked findings, detection and business impact

The [full findings memo](../diagnosis/data_quality_findings.md) provides F01-F17, SQL section identifiers, denominators, overlaps and risk priorities. The [investigation SQL](../../sql/03_data_quality/01_data_quality_investigation.sql), [aggregate evidence](../../results/data_quality/investigation.json) and [preservation checks](../../results/data_quality/validation.json) support the conclusions.

| Priority | Finding and detection | Measured evidence and business consequence |
| --- | --- | --- |
| High | Unmatched parents; LEFT JOIN/reference partitions | 95 encounter-patient and 240 encounter-provider references; 311 bills lack encounters, carrying 636,177.56 charges. Inner joins lose records or misstate attribution. |
| High | Historical assignment gaps; temporal coverage and ambiguity analysis | 57,434 encounters lack departments before July 2025. Fifty conflicting provider-days prevent exclusive assignment inference. Current departments cannot safely be substituted for past ones. |
| High | Duplicate candidates; complete business-key grouping | 261 encounter candidate groups, 2,100 diagnosis candidate groups and 420 billing candidate groups. These require adjudication; they do not justify deleting clinical events or financial transactions. |
| High | Payment-label/amount comparisons | Of 54,113 paid-labelled bills, 36,256 have positive charges exceeding recorded payments. Financial lifecycle meanings are unverified; labels cannot establish settled debt. |
| Medium | Missing dates, chronology and categories; column profiling/date comparisons | 565 missing discharge dates; 180 reversed encounter intervals; 139 encounters before matched birth dates; sex representations require a codebook. Eligibility and comparisons need disclosed exclusions. |
| Medium | Medical-code formatting and coverage | Formatting families can fragment code counts; missing code associations and extract coverage do not establish that care did not occur. No unsupported terminology mapping is applied. |

These populations overlap. Their counts and associated amounts must not be added as if they represented independent losses.

## Suspicious conditions that are not proven errors

Negative charges (141 records) may be credits; overpayments (577 records, including the negative-charge population) may reflect allocation or adjustments. Repeat demographics may identify different people; repeat procedures or bills may be legitimate. Missing discharge can describe an open encounter. Current inactive providers may have delivered past care. Historical absence of department values corresponds to source-system coverage, not necessarily bad entry. The findings memo preserves these distinctions and records that no source corrections were made.

## Readmission and history limitations

All visit types are included; transfers, planned returns, routine follow-up and external encounters cannot be comprehensively distinguished. Same-day returns are excluded, days 1 and 30 qualify, and day 31 does not. Missing/reversed dates and incomplete follow-up windows are excluded; the maximum source admission date is a provisional observation endpoint, not proof of complete network coverage. Specialty attribution is to the original discharge and does not imply causation.

The [recoverability assessment](../architecture/provider_history_recoverability.md) supports high confidence in the missing pre-July-2025 event departments and recorded later event references, moderate confidence in unambiguous observed provider-event associations, and low confidence in exclusive assignments for ambiguous periods. Event departments exist from 2025-07-01 through 2026-08-31, but do not establish continuous employment/assignment intervals. No complete historical provider assignment timeline can be recovered from the supplied evidence. Observed versions are therefore tracked going forward, without inventing a backfill.

This is a reporting-layer response to the evidence. Identity adjudication, authoritative assignment records, terminology mappings, billing lifecycle rules and the approved clinical readmission definition remain business follow-up work.
