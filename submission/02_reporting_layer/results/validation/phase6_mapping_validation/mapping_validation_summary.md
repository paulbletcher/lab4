# DE04 Phase 6 Task 6.4 - Encounter mapping validation

Execution/comparison status: **PASS**.

Started (UTC): 2026-12-04T12:23:16.587645+00:00. Completed (UTC): 2026-12-04T12:23:25.860683+00:00.

## Scope and safety

Actual PostgreSQL 16.15 columns and primary/unique keys were inspected. Phase 5 DDL, transformations and unresolved-provider reasoning were inspected as reference only. No refresh, completed Phase 5 test suite, synthetic history test, or Git command was run. No source/reporting data or Phase 0-5 file was modified.

Both connections used 127.0.0.1:5434 and existing project credentials, without displaying or saving credentials. Both used default_transaction_read_only=on, explicit REPEATABLE READ READ ONLY transactions, UTC, and a 120-second statement timeout. Database, version, read-only setting and isolation were verified before the validation SELECTs.

Identifiers were compared exactly only in process memory. No patient-level identifiers, encounter examples, or per-record hashes were saved or displayed. All output CSVs contain aggregate metrics only.

The initial runner preflight stopped before either validation query executed because its statement reader mishandled a semicolon in a SQL comment. The reader was corrected; both SQL files remained unchanged and each validation SELECT then executed once. This was not a data discrepancy.

| Database | Read only | Isolation | Snapshot | Aggregate rows |
| --- | --- | --- | --- | --- |
| healthtech | on | repeatable read | 877:877: | 19 |
| healthtech_reporting | on | repeatable read | 877:877: | 18 |

Each database used its own repeatable-read transaction; aggregate SQL and supplementary identifier reads shared that transaction. This is not an atomic cross-database snapshot.

## Expected versus actual

| Check | Expected | Actual | Difference | Status |
| --- | --- | --- | --- | --- |
| source_encounter_count | 138688 | 138688 | 0 | PASS |
| reporting_fact_encounter_count | 138688 | 138688 | 0 | PASS |
| source_duplicate_encounter_id_groups | 0 | 0 | 0 | PASS |
| reporting_duplicate_encounter_id_groups | 0 | 0 | 0 | PASS |
| missing_source_encounter_ids_in_reporting | 0 | 0 | 0 | PASS |
| extra_reporting_encounter_ids | 0 | 0 | 0 | PASS |
| source_encounters_with_exactly_one_reporting_fact | 138688 | 138688 | 0 | PASS |
| source_valid_patient_references | 138593 | 138593 | 0 | PASS |
| source_unmatched_patient_references | 95 | 95 | 0 | PASS |
| correct_valid_patient_key_mappings | 138593 | 138593 | 0 | PASS |
| unmatched_patients_with_null_patient_key | 95 | 95 | 0 | PASS |
| source_patient_id_mismatches | 0 | 0 | 0 | PASS |
| source_provider_id_mismatches | 0 | 0 | 0 | PASS |
| null_provider_key_encounters | 138688 | 138688 | 0 | PASS |
| nonnull_provider_key_encounters | 0 | 0 | 0 | PASS |
| unresolved_missing_source_provider_reference | 240 | 240 | 0 | PASS |
| unresolved_encounter_predates_first_observed_version | 138448 | 138448 | 0 | PASS |
| provider_unresolved_reasons_accounted_for | 138688 | 138688 | 0 | PASS |
| source_nonnull_recorded_departments | 81254 | 81254 | 0 | PASS |
| nonnull_recorded_departments_preserved | 81254 | 81254 | 0 | PASS |
| recorded_department_value_mismatches | 0 | 0 | 0 | PASS |
| nonnull_recorded_departments_lost | 0 | 0 | 0 | PASS |
| nonnull_recorded_departments_changed | 0 | 0 | 0 | PASS |
| recorded_department_values_invented | 0 | 0 | 0 | PASS |

## Findings and discrepancies

All requested checks passed. Exactly one reporting fact exists for each of the 138,688 source encounters. Missing, extra, NULL and duplicate encounter IDs: zero.

All 138,688 source_patient_id values are preserved exactly. All 138,593 valid source patient references resolve to the correct dimension key and patient identity. All 95 unmatched references have NULL patient_key; these represent 92 distinct unresolved source IDs.

All 138,688 source_provider_id values are preserved exactly and every provider_key is NULL. The reasons are disjoint and exhaustive: 240 encounters have missing/unmatched source provider references; 138,448 have a valid source provider but an admission date before that provider's first observed version in UTC. The 240 count is encounter references, not necessarily distinct provider identifiers. NULL original provider references: 0; non-NULL unmatched provider references: 240. No valid source provider lacks observed history; no other unresolved reason or invented assignment was found. No history was backdated or provider assignments created.

Every recorded department value matches source: all 81,254 non-NULL values and all 57,434 NULLs are preserved. No values were lost, changed, or invented. All 81,254 non-NULL source department references also match a source department record.

Unexpected discrepancies: **0**. No correction to data, SQL or business rules was attempted. All 69 count checks passed.

Reporting publication metadata:

| Last successful refresh (UTC) | Source snapshot (UTC) |
| --- | --- |
| 2026-12-04T11:45:32.717047+00:00 | 2026-12-04T11:42:14.644560+00:00 |

## Method and evidence

Completeness compares exact encounter-ID sets and multiplicities, not just totals. Patient validity is independently determined from clinical.patients; expected surrogate keys come from dim_patient only for those valid source identities. Raw source identifiers and recorded department values are compared with NULL-sensitive equality. Provider reasons use source provider membership and each provider's minimum valid_from in UTC; original source admission dates drive the classification, and reporting admission dates were checked for equality. The reporting-only lack-of-history count is not independently treated as proof of a missing source provider.

All detailed count checks are saved in mapping_comparison_counts.csv, including zero-mismatch checks. Difference = actual minus expected. Source/reporting aggregate CSVs preserve the results from the two saved SQL files. Existing protected project files and both validation SQL files were SHA-256 checked for changes during execution.

| Validation SQL file | SHA-256 |
| --- | --- |
| sql\08_validation\encounter_mapping_source.sql | 91e755e671dca29ec15ee8d5f7a65dd83c2fc8ea605a68254eb6dd2ad3e32e87 |
| sql\08_validation\encounter_mapping_reporting.sql | bfcc58e9a6309035e59e9dad4cfdd1182055ca15460cf98ef23a8ad345f9f53e |

## Files created

- sql/08_validation/encounter_mapping_source.sql
- sql/08_validation/encounter_mapping_reporting.sql
- results/validation/phase6_mapping_validation/source_encounter_mapping_aggregates.csv
- results/validation/phase6_mapping_validation/reporting_encounter_mapping_aggregates.csv
- results/validation/phase6_mapping_validation/mapping_comparison_counts.csv
- results/validation/phase6_mapping_validation/mapping_validation_summary.md
