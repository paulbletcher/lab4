### Phase 2 — Task 1.1: Specialty Activity

Status: Completed

The baseline query returned 864 reporting rows covering
24 months, 12 specialties and three visit types.

Validation confirmed that the report accounted for all
138,688 source encounters, with no difference between
the reported and source encounter totals.

Outpatient encounters were the most common visit type
in the reviewed output.

Distinct patient counts are not additive across reporting
groups because patients may appear in multiple months,
specialties or visit types.

Orphaned patient references may also affect the accuracy
of distinct patient counts. This will be investigated
during the data quality assessment.

Formal performance measurements will be conducted
during Phase 2, Task 2.

### Phase 2 — Task 1.2: Diagnosis and Procedure Combinations

Status: Completed

The baseline query returned 555 distinct diagnosis-procedure
code combinations, representing 235,126 encounter-combination
occurrences.

The most frequent combination was ICD-10 code C50.911
and CPT code 96413, occurring in 1,568 distinct encounters.

Validation using deduplicated diagnosis and procedure records
produced identical results, with zero mismatched combinations.

The total combination count exceeds the source encounter count
because a single encounter can contain multiple diagnoses
and procedures. This is expected behaviour.

Inconsistent ICD-10 code formatting was observed. For example,
C50.911 and C50911 are reported separately despite appearing
to represent the same diagnosis code.

This inconsistency may distort combination frequencies and
rankings. It will be investigated during the data quality
assessment.

The baseline preserves original code formats, excludes NULL
codes and includes both primary and secondary diagnoses.

Co-occurrence does not establish that a procedure was
performed specifically to treat a particular diagnosis.

Formal performance measurements will be conducted during
Phase 2, Task 2.

### Phase 2 — Task 1.3: Readmission Rates

Status: Completed

Of the 138,688 source encounters, 132,249 qualified
for the 30-day readmission calculation.

A total of 32,471 eligible discharges were followed
by at least one qualifying return encounter, resulting
in a network-wide readmission rate of 24.55%.

Oncology recorded the highest readmission rate at
27.37%, followed by General Surgery at 25.36%.
Nephrology recorded the lowest rate at 23.65%.

Validation using EXISTS produced identical results
across all 12 specialties.

A total of 6,439 encounters (4.64%) were excluded
under the defined eligibility rules. The individual
reasons for these exclusions will be investigated
during the data quality assessment.

Reporting assumptions:

- All three visit types are eligible.
- Patient references must exist in the patients table.
- Admission and discharge dates must be valid.
- Returns occurring 1–30 days after discharge qualify.
- Multiple returns count as one readmitted discharge.
- Readmissions are attributed to the original specialty.
- Discharges without 30 days of observable follow-up
  are excluded.
- The latest admission date is used provisionally
  as the observation endpoint.

Limitations:

- Planned visits and transfers may inflate rates.
- Same-day readmissions cannot be reliably identified
  because the source records dates without times.
- Encounters outside the hospital network may not
  be captured.
- The observation endpoint requires further verification.
- Higher readmission rates do not necessarily indicate
  poorer quality of care.

The results should not be used directly to calculate
regulatory penalties without refining and approving
the readmission definition.

Formal performance measurements will be conducted
during Phase 2, Task 2.

### Phase 2 — Task 1.4: Monthly Specialty Revenue

Status: Completed

The baseline query returned 312 reporting rows covering
24 billing months.

Validation confirmed that all 136,612 billing records
were accounted for, with no differences between the
reported and source financial totals.

Total charges: 265,274,207.01
Recorded payments: 183,612,932.65
Charge-payment difference: 81,661,274.36
Payment-to-charge ratio: 69.22%

A total of 311 billing records could not be attributed
to a known specialty. These records accounted for
636,177.56 in charges and 0.00 in recorded payments.

The number matches the orphaned billing record count
identified during Phase 1. Further investigation is
required to confirm the underlying cause.

Reporting assumptions:

- Billing month is determined by billed_at.
- Specialty is obtained from the associated encounter.
- All billing records are retained using LEFT JOIN.
- Charges and recorded payments are reported separately.
- Negative amounts are retained pending investigation.
- SUM ignores individual NULL amounts.

Limitations:

- The charge-payment difference does not necessarily
  represent outstanding debt.
- The source has no payment date, so actual monthly
  cash receipts cannot be established.
- Missing encounter or specialty references prevent
  accurate financial attribution.
- Reconciliation confirms the preservation of recorded
  amounts, not their underlying financial accuracy.

Formal performance measurements will be conducted
during Phase 2, Task 2.
