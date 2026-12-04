# DE04 Phase 6 Task 6.3 - Initial comparison

Execution status: SUCCESS. Comparison status: **PASS: reconciled under adopted business rules**.

Started (UTC): 2026-12-04T12:12:18.540910+00:00. Completed (UTC): 2026-12-04T12:12:28.228511+00:00.

## Execution and safety

Endpoint: 127.0.0.1:5434; PostgreSQL 16.15. Credentials were read using the existing project credential-reader logic without invoking the refresh process. Credentials are not included in this report. Both sessions used default_transaction_read_only=on and REPEATABLE READ. Every original source script executed its existing BEGIN TRANSACTION READ ONLY, unchanged SELECT/WITH, and COMMIT in order. Reporting queries and supplementary reporting inspections shared one explicit read-only transaction. All supplementary source inspections ran inside the associated original query transaction. No database writes, refresh, Git commands, or Phase 0-5 file changes were performed.

Only aggregate report rows, dimension attributes, metadata, and aggregate quality measures were fetched. No patient identifiers or billing-record identifiers were exported. CSVs use UTF-8, headers, exact numeric text, and \N for SQL NULL (never zero).

| Database | Query | Result rows | Elapsed ms | Read only | Isolation | Snapshot |
| --- | --- | --- | --- | --- | --- | --- |
| healthtech | specialty_activity | 864 | 1943.506 | on | repeatable read | 877:877: |
| healthtech | diagnosis_procedure_combinations | 555 | 2338.66 | on | repeatable read | 877:877: |
| healthtech | readmission_rates | 12 | 1377.957 | on | repeatable read | 877:877: |
| healthtech | monthly_specialty_revenue | 312 | 566.025 | on | repeatable read | 877:877: |
| healthtech_reporting | specialty_activity | 864 | 36.265 | on | repeatable read | 877:877: |
| healthtech_reporting | diagnosis_procedure_combinations | 555 | 17.29 | on | repeatable read | 877:877: |
| healthtech_reporting | readmission_rates | 12 | 9.976 | on | repeatable read | 877:877: |
| healthtech_reporting | monthly_specialty_revenue | 312 | 8.338 | on | repeatable read | 877:877: |

Execution timings are a single validation run, not a performance benchmark. Each source script owns its transaction; reporting has a separate database snapshot. There is no atomic cross-database snapshot. Source transaction snapshot identifiers were identical across all four originals.

Reporting publication metadata:

| Last successful refresh (UTC) | Source snapshot (UTC) |
| --- | --- |
| 2026-12-04T11:45:32.717047+00:00 | 2026-12-04T11:42:14.644560+00:00 |

Original and reporting query file SHA-256 hashes remained unchanged: True.

## Comparison rules and findings

Differences below are reporting minus source. Comparisons use the union of business keys, check missing groups explicitly, and compare counts and Decimal amounts exactly, including NULL versus zero. Row ordering, surrogate keys, and additional reporting descriptions are not metric differences. Unmatched/missing source specialties map to the reporting unknown specialty member (key 0); source specialty validity comes from clinical.specialties, not a possibly NULL label. Missing/blank visit types map to the reporting unknown visit-type member without trimming usable recorded values. Unknown dates remain NULL months. For merged specialty groups, readmission numerators/denominators are added and percentages recalculated; amounts are merged with SQL SUM NULL semantics. Distinct patients are recomputed directly from source encounters and matched source patients at the normalized grain, never summed across merged groups.

| Report | Compared groups | Exact groups | Different groups | Metrics |
| --- | --- | --- | --- | --- |
| Specialty activity | 864 | 864 | 0 | encounter_count; distinct valid patients |
| Diagnosis-procedure combinations | 555 | 555 | 0 | distinct encounter_count per code pair |
| Readmissions | 12 | 12 | 0 | eligible; readmitted; rounded percentage |
| Monthly specialty revenue | 312 | 312 | 0 | billing records; charges; payments |

Exact groups have zero differences for every compared metric. A group absent on either side is flagged even if its measures would otherwise resemble zero.

### Specialty activity

Original baseline encounter counts, after mapping unknown members: 864/864 groups match reporting; differing groups: 0. Additional source valid-patient calculation: 864 groups. Original-grain companion counts agree with saved raw baseline: True.

Expected raw-patient difference: 88 original-grain groups differ between raw non-NULL patient IDs and valid source patients. There are 95 source encounters with unresolved patient references. Sum of original group-level raw counts = 137389; sum of normalized valid group counts = 137294; reporting group-count sum = 137294. These sums describe report cells and are not network-wide distinct patient totals.

The raw counts remain unchanged in source_specialty_activity.csv. The following table shows every normalized group where reporting differs from the independently calculated raw count, alongside the valid-patient expected count. This is an expected business-rule difference when the valid count matches reporting.

| (Month, mapped specialty ID, visit type) | Source raw patients | Source valid patients | Reporting patients | Reporting - raw |
| --- | --- | --- | --- | --- |
| (datetime.date(2024, 9, 1), 107, 'outpatient') | 296 | 295 | 295 | -1 |
| (datetime.date(2024, 9, 1), 108, 'emergency') | 126 | 125 | 125 | -1 |
| (datetime.date(2024, 10, 1), 104, 'outpatient') | 401 | 399 | 399 | -2 |
| (datetime.date(2024, 10, 1), 108, 'outpatient') | 322 | 321 | 321 | -1 |
| (datetime.date(2024, 11, 1), 102, 'outpatient') | 248 | 247 | 247 | -1 |
| (datetime.date(2024, 11, 1), 105, 'emergency') | 86 | 85 | 85 | -1 |
| (datetime.date(2024, 11, 1), 108, 'outpatient') | 332 | 331 | 331 | -1 |
| (datetime.date(2024, 12, 1), 101, 'outpatient') | 263 | 262 | 262 | -1 |
| (datetime.date(2024, 12, 1), 103, 'inpatient') | 135 | 134 | 134 | -1 |
| (datetime.date(2024, 12, 1), 105, 'outpatient') | 260 | 259 | 259 | -1 |
| (datetime.date(2024, 12, 1), 108, 'inpatient') | 167 | 166 | 166 | -1 |
| (datetime.date(2024, 12, 1), 111, 'emergency') | 86 | 85 | 85 | -1 |
| (datetime.date(2024, 12, 1), 112, 'outpatient') | 274 | 273 | 273 | -1 |
| (datetime.date(2025, 1, 1), 104, 'outpatient') | 398 | 397 | 397 | -1 |
| (datetime.date(2025, 1, 1), 110, 'inpatient') | 116 | 115 | 115 | -1 |
| (datetime.date(2025, 2, 1), 108, 'outpatient') | 321 | 320 | 320 | -1 |
| (datetime.date(2025, 2, 1), 112, 'outpatient') | 251 | 249 | 249 | -2 |
| (datetime.date(2025, 3, 1), 103, 'inpatient') | 101 | 100 | 100 | -1 |
| (datetime.date(2025, 3, 1), 106, 'outpatient') | 175 | 173 | 173 | -2 |
| (datetime.date(2025, 3, 1), 109, 'outpatient') | 284 | 283 | 283 | -1 |
| (datetime.date(2025, 4, 1), 104, 'inpatient') | 153 | 152 | 152 | -1 |
| (datetime.date(2025, 4, 1), 105, 'emergency') | 101 | 100 | 100 | -1 |
| (datetime.date(2025, 4, 1), 107, 'emergency') | 103 | 102 | 102 | -1 |
| (datetime.date(2025, 4, 1), 107, 'outpatient') | 288 | 287 | 287 | -1 |
| (datetime.date(2025, 4, 1), 111, 'emergency') | 72 | 71 | 71 | -1 |
| (datetime.date(2025, 5, 1), 108, 'inpatient') | 165 | 164 | 164 | -1 |
| (datetime.date(2025, 5, 1), 109, 'inpatient') | 103 | 102 | 102 | -1 |
| (datetime.date(2025, 5, 1), 112, 'outpatient') | 264 | 263 | 263 | -1 |
| (datetime.date(2025, 7, 1), 103, 'emergency') | 114 | 113 | 113 | -1 |
| (datetime.date(2025, 7, 1), 107, 'emergency') | 110 | 109 | 109 | -1 |
| (datetime.date(2025, 7, 1), 110, 'emergency') | 98 | 97 | 97 | -1 |
| (datetime.date(2025, 8, 1), 106, 'emergency') | 66 | 65 | 65 | -1 |
| (datetime.date(2025, 8, 1), 107, 'outpatient') | 299 | 298 | 298 | -1 |
| (datetime.date(2025, 8, 1), 109, 'emergency') | 112 | 111 | 111 | -1 |
| (datetime.date(2025, 9, 1), 104, 'inpatient') | 155 | 154 | 154 | -1 |
| (datetime.date(2025, 9, 1), 112, 'inpatient') | 90 | 89 | 89 | -1 |
| (datetime.date(2025, 10, 1), 103, 'outpatient') | 347 | 346 | 346 | -1 |
| (datetime.date(2025, 10, 1), 104, 'outpatient') | 406 | 405 | 405 | -1 |
| (datetime.date(2025, 10, 1), 106, 'outpatient') | 193 | 192 | 192 | -1 |
| (datetime.date(2025, 10, 1), 110, 'inpatient') | 120 | 119 | 119 | -1 |
| (datetime.date(2025, 10, 1), 112, 'outpatient') | 283 | 282 | 282 | -1 |
| (datetime.date(2025, 11, 1), 103, 'outpatient') | 300 | 299 | 299 | -1 |
| (datetime.date(2025, 11, 1), 105, 'outpatient') | 242 | 241 | 241 | -1 |
| (datetime.date(2025, 12, 1), 104, 'emergency') | 126 | 125 | 125 | -1 |
| (datetime.date(2025, 12, 1), 104, 'inpatient') | 129 | 128 | 128 | -1 |
| (datetime.date(2025, 12, 1), 106, 'emergency') | 72 | 71 | 71 | -1 |
| (datetime.date(2025, 12, 1), 106, 'outpatient') | 185 | 184 | 184 | -1 |
| (datetime.date(2026, 1, 1), 103, 'outpatient') | 323 | 322 | 322 | -1 |
| (datetime.date(2026, 1, 1), 104, 'inpatient') | 136 | 135 | 135 | -1 |
| (datetime.date(2026, 1, 1), 105, 'inpatient') | 79 | 78 | 78 | -1 |
| (datetime.date(2026, 1, 1), 108, 'outpatient') | 356 | 355 | 355 | -1 |
| (datetime.date(2026, 1, 1), 109, 'inpatient') | 118 | 117 | 117 | -1 |
| (datetime.date(2026, 1, 1), 110, 'outpatient') | 314 | 313 | 313 | -1 |
| (datetime.date(2026, 2, 1), 102, 'outpatient') | 233 | 232 | 232 | -1 |
| (datetime.date(2026, 2, 1), 103, 'inpatient') | 99 | 98 | 98 | -1 |
| (datetime.date(2026, 2, 1), 103, 'outpatient') | 291 | 290 | 290 | -1 |
| (datetime.date(2026, 2, 1), 104, 'inpatient') | 137 | 136 | 136 | -1 |
| (datetime.date(2026, 2, 1), 105, 'outpatient') | 257 | 256 | 256 | -1 |
| (datetime.date(2026, 2, 1), 108, 'outpatient') | 318 | 317 | 317 | -1 |
| (datetime.date(2026, 2, 1), 109, 'emergency') | 105 | 104 | 104 | -1 |
| (datetime.date(2026, 2, 1), 110, 'outpatient') | 280 | 279 | 279 | -1 |
| (datetime.date(2026, 2, 1), 112, 'outpatient') | 239 | 237 | 237 | -2 |
| (datetime.date(2026, 3, 1), 101, 'emergency') | 77 | 76 | 76 | -1 |
| (datetime.date(2026, 3, 1), 103, 'inpatient') | 108 | 107 | 107 | -1 |
| (datetime.date(2026, 3, 1), 110, 'emergency') | 114 | 113 | 113 | -1 |
| (datetime.date(2026, 4, 1), 103, 'outpatient') | 325 | 323 | 323 | -2 |
| (datetime.date(2026, 4, 1), 105, 'inpatient') | 100 | 99 | 99 | -1 |
| (datetime.date(2026, 4, 1), 112, 'emergency') | 99 | 97 | 97 | -2 |
| (datetime.date(2026, 4, 1), 112, 'outpatient') | 258 | 257 | 257 | -1 |
| (datetime.date(2026, 5, 1), 108, 'emergency') | 167 | 166 | 166 | -1 |
| (datetime.date(2026, 5, 1), 109, 'inpatient') | 110 | 109 | 109 | -1 |
| (datetime.date(2026, 5, 1), 112, 'emergency') | 100 | 99 | 99 | -1 |
| (datetime.date(2026, 6, 1), 104, 'inpatient') | 147 | 146 | 146 | -1 |
| (datetime.date(2026, 6, 1), 108, 'outpatient') | 377 | 376 | 376 | -1 |
| (datetime.date(2026, 6, 1), 109, 'outpatient') | 314 | 312 | 312 | -2 |
| (datetime.date(2026, 7, 1), 101, 'outpatient') | 244 | 243 | 243 | -1 |
| (datetime.date(2026, 7, 1), 103, 'emergency') | 102 | 101 | 101 | -1 |
| (datetime.date(2026, 7, 1), 103, 'inpatient') | 120 | 119 | 119 | -1 |
| (datetime.date(2026, 7, 1), 104, 'inpatient') | 133 | 132 | 132 | -1 |
| (datetime.date(2026, 7, 1), 107, 'outpatient') | 310 | 309 | 309 | -1 |
| (datetime.date(2026, 7, 1), 110, 'emergency') | 97 | 96 | 96 | -1 |
| (datetime.date(2026, 7, 1), 111, 'emergency') | 83 | 82 | 82 | -1 |
| (datetime.date(2026, 8, 1), 102, 'outpatient') | 250 | 249 | 249 | -1 |
| (datetime.date(2026, 8, 1), 105, 'emergency') | 80 | 79 | 79 | -1 |
| (datetime.date(2026, 8, 1), 108, 'outpatient') | 352 | 351 | 351 | -1 |
| (datetime.date(2026, 8, 1), 109, 'inpatient') | 100 | 99 | 99 | -1 |
| (datetime.date(2026, 8, 1), 110, 'outpatient') | 284 | 283 | 283 | -1 |
| (datetime.date(2026, 8, 1), 112, 'emergency') | 110 | 109 | 109 | -1 |

### Diagnosis-procedure combinations

Every code pair was compared by exact original ICD-10/CPT values and distinct encounter count: 555/555 pairs match. Original baseline checks codes for NULL only, while Phase 5 also excludes blank/whitespace-only codes; the following source inspection assesses that potential expected difference. Reporting descriptions are additional labels, not additional pairs.

| Source record type | Non-NULL blank-code rows |
| --- | --- |
| procedures | 0 |
| diagnoses | 0 |

### Readmissions

Original source observation endpoint: 2026-08-31. Each specialty numerator, denominator, and rounded percentage was compared. Percentage formula discrepancies: source 0; reporting 0. Network-wide percentages use total numerator / total denominator, never the average of specialty percentages.

| Dataset | Eligible discharges | Readmitted discharges | Percentage | Eligible difference vs reference | Readmitted difference vs reference | Percentage-point difference vs reference |
| --- | --- | --- | --- | --- | --- | --- |
| Documented reference | 132249 | 32471 | 24.55 | 0 | 0 | 0.00 |
| Source | 132249 | 32471 | 24.55 | 0 | 0 | 0.00 |
| Reporting | 132249 | 32471 | 24.55 | 0 | 0 | 0.00 |

### Monthly specialty revenue and orphan billing

Every billing-month/specialty group was compared for record count, charges and payments: 312/312 groups match. Charges and payments remain separate; no COALESCE-to-zero, absolute value, status filter, or billing-to-diagnosis/procedure join was used.

| Measure | Source billing | Reporting billing facts | Difference |
| --- | --- | --- | --- |
| billing_record_count | 136612 | 136612 | 0 |
| total_charges | 265274207.01 | 265274207.01 | 0.00 |
| total_paid | 183612932.65 | 183612932.65 | 0.00 |
| null_charges | 0 | 0 | 0 |
| null_payments | 0 | 0 | 0 |
| negative_charges | 141 | 141 | 0 |
| negative_payments | 0 | 0 | 0 |

Orphans were independently inspected in reporting.fact_billing using encounter_key IS NULL, rather than inferred from unknown specialty totals. Source orphans were independently inspected by an unmatched encounter LEFT JOIN. Unknown specialty totals can contain other unattributed bills and must not be equated to orphan totals.

| Dataset | Orphan billing records | Orphan charges | Orphan payments | Count difference vs reference | Charge difference vs reference |
| --- | --- | --- | --- | --- | --- |
| Documented source evidence | 311 | 636177.56 | NULL | 0 | 0.00 |
| Current source | 311 | 636177.56 | 0.00 | 0 | 0.00 |
| Reporting NULL encounter_key | 311 | 636177.56 | 0.00 | 0 | 0.00 |

Reporting orphan bills in specialty key 0: 311. Orphan bills with NULL original encounter identifiers: source 0; reporting 0. Source/reporting orphan count, charges and payments match: True.

## Unresolved discrepancies

None in the requested aggregate comparisons, readmission reference, orphan reference, or billing-quality checks. The raw-versus-valid patient difference is explained by the adopted valid-patient rule and is not classified as an ETL failure.

## Supplementary source SQL

These additional SELECTs were executed in read-only source transactions. They did not replace or modify original queries. Their aggregate results support the comparisons above.

### Valid-patient counts at reporting grain

```sql
SELECT date_trunc('month',e.admission_date)::date AS encounter_month,
       s.specialty_id,
       CASE WHEN btrim(e.visit_type) <> '' THEN e.visit_type END AS visit_type,
       count(*) AS encounter_count,
       count(DISTINCT e.patient_id) AS raw_distinct_patient_count,
       count(DISTINCT p.patient_id) AS distinct_patient_count,
       count(*) FILTER (WHERE p.patient_id IS NULL) AS unresolved_patient_encounters
FROM clinical.encounters e
LEFT JOIN clinical.specialties s ON s.specialty_id=e.specialty_id
LEFT JOIN clinical.patients p ON p.patient_id=e.patient_id
GROUP BY 1,2,3 ORDER BY 1 NULLS LAST,2 NULLS LAST,3 NULLS LAST;
```

### Valid-patient counts at original grain

```sql
SELECT date_trunc('month',e.admission_date)::date AS encounter_month,
       e.specialty_id,s.specialty_name,e.visit_type,
       count(*) AS encounter_count,
       count(DISTINCT e.patient_id) AS raw_distinct_patient_count,
       count(DISTINCT p.patient_id) AS distinct_patient_count
FROM clinical.encounters e
LEFT JOIN clinical.specialties s ON s.specialty_id=e.specialty_id
LEFT JOIN clinical.patients p ON p.patient_id=e.patient_id
GROUP BY 1,2,3,4;
```

### Source orphan billing

```sql
SELECT count(*) AS billing_record_count, sum(b.charge_amount) AS total_charges,
       sum(b.paid_amount) AS total_paid,
       count(*) FILTER (WHERE b.encounter_id IS NULL) AS null_source_encounter_ids
FROM clinical.billing b LEFT JOIN clinical.encounters e ON e.encounter_id=b.encounter_id
WHERE e.encounter_id IS NULL;
```

### Independent reporting orphan inspection

```sql
SELECT count(*) AS billing_record_count, sum(charge_amount) AS total_charges,
       sum(paid_amount) AS total_paid,
       count(*) FILTER (WHERE source_encounter_id IS NULL) AS null_source_encounter_ids,
       count(*) FILTER (WHERE specialty_key=0) AS unknown_specialty_records
FROM reporting.fact_billing WHERE encounter_key IS NULL;
```

## Query provenance

| Query file | SHA-256 |
| --- | --- |
| sql\02_baseline_queries\specialty_activity.sql | e0fe533c881085973510bf7a6ad2450149e52cc9c3ed3f2e6c0675008879c46e |
| sql\02_baseline_queries\diagnosis_procedure_combinations.sql | b7821f88c4e450103979ec2205e672acfda03157c516ca6699d9651669860673 |
| sql\02_baseline_queries\readmission_rates.sql | 38e94bf7d5d378ccb3f7ab02ed810667d0690d2d1579b621e704afb653b5da66 |
| sql\02_baseline_queries\monthly_specialty_revenue.sql | 91accf1d540abc2bef890dfad53019efdd44ed6cae477c20f99a59568426f0e1 |
| sql\07_reporting_queries\specialty_activity.sql | c7ed86ff2ab7e412a204cb1357b88803a91fc21988c69dcfa040f1ca19701a26 |
| sql\07_reporting_queries\diagnosis_procedure_combinations.sql | ae018c7f9c9ed67a231073efb5a46cab1f658fc5f39d5ae7b4aae58819d7a872 |
| sql\07_reporting_queries\readmission_rates.sql | fe8a56e3f3ed4210a52bb597834f28224fc76f31dab9c4f015e636bae4239026 |
| sql\07_reporting_queries\monthly_specialty_revenue.sql | 2ab9bc7d3a7e2f68219b2a53e894b3cbebc9f8038f638012679af9879539fd7e |

## Files created

- reporting_diagnosis_procedure_combinations.csv
- reporting_monthly_specialty_revenue.csv
- reporting_readmission_rates.csv
- reporting_specialty_activity.csv
- source_diagnosis_procedure_combinations.csv
- source_monthly_specialty_revenue.csv
- source_readmission_rates.csv
- source_specialty_activity.csv
- comparison_summary.md
