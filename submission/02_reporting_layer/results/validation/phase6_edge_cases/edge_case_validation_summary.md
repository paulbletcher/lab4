# DE04 Phase 6 Task 6.6 - Edge-case validation

Execution/comparison status: **PASS**. Absence of a scenario is not an empirical pass.

Started (UTC): 2026-12-04T12:39:16.956678+00:00. Completed (UTC): 2026-12-04T12:39:43.115959+00:00.

## Safety and scope

Used existing records only at 127.0.0.1:5434, PostgreSQL 16.15. Existing project credentials were read without importing/running the refresh module; no credentials are displayed or saved. Each source/reporting phase ran in explicit verified REPEATABLE READ READ ONLY transactions with default_transaction_read_only=on and UTC. No inserts, data modifications, refresh, changes to Phases 0-5, or Git commands occurred.

Live columns and primary/unique keys were inspected alongside source schema, reporting bridge DDL, Phase 5 transformations and business_requirements.md sections 6.3/6.5. Associations, per-encounter counts and index flags were compared using 2,000-row cursor batches. Identifiers were neither displayed nor saved. Each phase has its own source/reporting snapshot; no atomic cross-database snapshot is claimed.

| Phase | Database | Read only | Isolation | Snapshot |
| --- | --- | --- | --- | --- |
| multiplicity | healthtech | on | repeatable read | 877:877: |
| multiplicity | healthtech_reporting | on | repeatable read | 877:877: |
| billing_counts | healthtech | on | repeatable read | 877:877: |
| billing_counts | healthtech_reporting | on | repeatable read | 877:877: |
| readmission | healthtech | on | repeatable read | 877:877: |
| readmission | healthtech_reporting | on | repeatable read | 877:877: |

## A. Diagnosis and procedure multiplicity

| Association type | Encounters with multiple raw records | Encounters with multiple distinct usable codes | Expected associations | Reporting associations | Repeated usable source rows collapsed |
| --- | --- | --- | --- | --- | --- |
| diagnosis | 76267 | 75753 | 253512 | 253512 | 2100 |
| procedure | 32390 | 32390 | 126377 | 126377 | 0 |

Expected associations are distinct (valid encounter ID, original usable code) pairs. NULL/blank codes and nonexistent encounter references are excluded by the approved rules; usable codes are not trimmed or normalized. There is no primary-diagnosis restriction, so primary and secondary diagnoses are included. Repeated source rows intentionally collapse, while every distinct association is compared exactly to the bridges.

Passed: every source association matched; zero missing, extra, duplicated or dangling bridge associations.

## B. Multiple billing records

| Measure | Source | Reporting |
| --- | --- | --- |
| encounters_with_billing | 135882 | 135882 |
| associated_billing_records | 136301 | 136301 |
| distinct_associated_billing_records | 136301 | 136301 |
| encounters_with_multiple_billing_records | 419 | 419 |
| records_on_multiple_bill_encounters | 838 | 838 |
| maximum_bills_per_encounter | 2 | 2 |

Compared grouped billing counts and distinct billing-ID counts for every valid encounter with bills. This is a multiplicity check, not a repeat of completed per-billing-ID amount/mapping validation. Orphan bills are outside valid-encounter multiplicity groups and retain their completed billing-integrity evidence.

Passed: all per-encounter counts match and every group retains distinct billing records.

## C. Readmission boundaries and independent index assessment

Observation endpoint: **2026-08-31**, the maximum source admission date. Source eligibility independently requires a valid source patient, non-NULL non-reversed dates, and a complete 30-day window. Source outcome uses counted date differences in days 1-30 rather than copying the Phase 5 EXISTS flag. Ineligible outcomes must be NULL, not false.

| Flag measure | Source expected | Reporting actual |
| --- | --- | --- |
| index_encounters_compared | 138688 | 138688 |
| eligible_discharges | 132249 | 132249 |
| ineligible_encounters | 6439 | 6439 |
| readmitted_discharges | 32471 | 32471 |
| eligible_without_readmission | 99778 | 99778 |
| null_readmission_outcomes | 6439 | 6439 |

| Boundary | Valid index encounters observed | Eligible index encounters | Eligible return pairs | Isolating eligible indexes | Empirical status |
| --- | --- | --- | --- | --- | --- |
| day_0_return | 2221 | 2112 | 2136 | 1267 | OBSERVED; ISOLATING CASES PASS |
| day_1_return | 1423 | 1369 | 1396 | 752 | OBSERVED; ISOLATING CASES PASS |
| day_30_return | 1340 | 1340 | 1358 | 762 | OBSERVED; ISOLATING CASES PASS |
| day_31_return | 1379 | 1379 | 1398 | 703 | OBSERVED; ISOLATING CASES PASS |

For days 1/30, an isolating index has all qualifying returns on that boundary day. For days 0/31, an isolating index has that boundary return and no day-1-through-30 return. An excluded boundary can coexist with a genuinely qualifying return; a true overall flag in that case is correct. Boundary cohorts may overlap and must not be added together.

| Special cohort | Observed index count | Correct reporting outcome |
| --- | --- | --- |
| Multiple qualifying returns | 8395 | 8395 |
| Incomplete observation window | 5599 | 5599 |
| Incomplete window with visible qualifying return | 708 | 708 |

Multiple qualifying returns contribute one true index flag. Incomplete windows contribute false eligibility and NULL outcomes even if a return is visible. Every index encounter was compared independently to the stored flags.

Overlapping windows observed:

| Measure | Count |
| --- | --- |
| shared_return_encounter_count | 8327 |
| shared_return_index_pairs | 19437 |
| index_discharges_qualified_by_shared_returns | 13205 |
| patients_with_multiple_eligible_discharges | 26826 |

An observed shared return can qualify more than one earlier discharge. The full per-index comparison verifies that these index outcomes are independently retained.

## Unavailable or non-isolating scenarios

None among the requested boundary/special cohorts that completed execution.

Static supplement: Phase 5 requires return admission > discharge and <= discharge + 30, excludes incomplete windows, and uses CASE WHEN eligible THEN EXISTS per index. This admits days 1-30 and excludes days 0/31 by predicate inspection. Static evidence is recorded separately and does not substitute for an unavailable empirical scenario.

## D. Historical departments/providers - reused evidence

| Completed evidence | Checks reused | Path | Summary SHA-256 |
| --- | --- | --- | --- |
| Task 6.4 | 69 | results\validation\phase6_mapping_validation\mapping_validation_summary.md | f5aef3196087f9befef175962922367e22707a7acfcfa3ba0a7cb2014da2edd8 |
| Billing fact integrity | 63 | results\validation\phase6_billing_validation\billing_validation_summary.md | 96f4a0dfec67e7994f1f3eed8e8a36bd174864d4e60b7985fd0344de8a68c88f |

Task 6.4 previously established exact preservation of source identifiers, 81,254 recorded non-NULL departments, all 138,688 NULL provider keys, and the disjoint 240 unmatched-provider / 138,448 pre-history reasons. Those tests were not rerun. No historical provider assignments were reconstructed. Billing-integrity evidence is reused to support global record distinctness; this task adds only grouped multiplicity checks.

## Discrepancies and files

Unexpected discrepancies: **0**. All 48 aggregate/exact-comparison checks passed. Scenario availability is reported separately above. No fix was attempted.

Publication metadata:

| Last refresh (UTC) | Source snapshot (UTC) |
| --- | --- |
| 2026-12-04T11:45:32.717047+00:00 | 2026-12-04T11:42:14.644560+00:00 |

SQL provenance:

| SQL file | SHA-256 |
| --- | --- |
| sql\08_validation\edge_case_multiplicity_source.sql | 82cf36256b483fbd1be967b200047038083dc0dbb4883976cf59aa3ce019e94c |
| sql\08_validation\edge_case_multiplicity_reporting.sql | 7e5b526b74578537098415f9753d032ea5582ffe6edb8ec9e562a0ef5ca6c247 |
| sql\08_validation\edge_case_billing_counts_source.sql | 82a9a24a5cc013f190d89e81df820f1d50fd5921b43f7ead05c98fc3f9e46233 |
| sql\08_validation\edge_case_billing_counts_reporting.sql | 32284a29d101466cd8778f089341514b2e4bd10bf75aab9243ccb74bd89d17cf |
| sql\08_validation\edge_case_readmission_source.sql | 3e73060069c570bf7b304b8d79636c2352220c7c85bea0a4fff097ef5cbd789a |
| sql\08_validation\edge_case_readmission_reporting.sql | 24cbf92ae69cf5cf61d9a1b4f7580c1a48f801c5975b1bd856a1cfc87fc91db6 |

SQL files contain clearly marked memory-only result sets. Do not export or display those record-level SELECT results; the validation runner persists aggregates only.

Aggregate files created:

- billing_multiplicity_aggregates.csv
- edge_case_comparison_results.csv
- multiplicity_reporting_aggregates.csv
- multiplicity_source_aggregates.csv
- readmission_boundary_results.csv
- readmission_flag_aggregate_results.csv
- readmission_overlap_aggregates.csv
- readmission_special_cohort_results.csv
- static_predicate_inspection.csv
- edge_case_validation_summary.md
