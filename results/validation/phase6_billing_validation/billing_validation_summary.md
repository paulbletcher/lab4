# DE04 Phase 6 - Billing fact integrity validation

Execution/comparison status: **PASS**.

Started (UTC): 2026-12-04T12:30:01.598567+00:00. Completed (UTC): 2026-12-04T12:30:11.369760+00:00.

## Execution and safety

Endpoint: 127.0.0.1:5434; PostgreSQL 16.15. Existing project credential-reader logic was reused without importing or running the refresh module. Credentials were neither displayed nor saved. Both sessions used default_transaction_read_only=on and explicit REPEATABLE READ READ ONLY transactions in UTC, with a 120-second statement timeout. Database, version, read-only state, isolation, live numeric types and required primary/unique keys were verified before validation.

Each saved SQL file was executed on its correct database. Aggregate SELECTs and supplementary ordered billing streams shared the same transaction on each database. The two databases have separate snapshots, not an atomic cross-database snapshot. No data, Phase 0-5 files, or business rules were changed. No refresh or Git command was run.

Only aggregates, schema names and publication metadata are persisted. Billing/encounter identifiers and individual amounts were compared only in memory using SQL cursors fetched in batches of 2000 records per database; complete billing tables were not loaded into Python. No patient identifiers were queried. CSV NULL marker is \N; numeric values use exact Decimal arithmetic, not floating-point tolerances.

| Database | Read only | Isolation | Snapshot | Aggregate output rows |
| --- | --- | --- | --- | --- |
| healthtech | on | repeatable read | 877:877: | 19 |
| healthtech_reporting | on | repeatable read | 877:877: | 25 |

## Aggregate source versus reporting results

| Measure | Source | Reporting | Reporting minus source |
| --- | --- | --- | --- |
| billing_record_count | 136612 | 136612 | 0 |
| nonnull_charge_count | 136612 | 136612 | 0 |
| nonnull_payment_count | 136612 | 136612 | 0 |
| null_charge_count | 0 | 0 | 0 |
| null_payment_count | 0 | 0 | 0 |
| total_charges | 265274207.01 | 265274207.01 | 0.00 |
| total_payments | 183612932.65 | 183612932.65 | 0.00 |
| negative_charge_count | 141 | 141 | 0 |
| negative_payment_count | 0 | 0 | 0 |
| payments_exceeding_charges | 577 | 577 | 0 |
| valid_encounter_associations | 136301 | 136301 | 0 |
| orphan_billing_records | 311 | 311 | 0 |
| orphan_charges | 636177.56 | 636177.56 | 0.00 |
| orphan_payments | 0.00 | 0.00 | 0.00 |

## Exact comparison findings

Every one of the 136612 source billing IDs appears exactly once in reporting.fact_billing. Ordered identifier comparisons found zero missing or extra IDs; independent aggregate duplicate and NULL-ID counts are zero on both sides.

Charge amounts and payment amounts were each compared individually for every billing ID, with NULL-sensitive equality: zero mismatches. All 141 negative-charge records and all 577 records with payments exceeding charges retain their exact amounts. No absolute-value correction, payment cap, status filter, or NULL-to-zero substitution was applied. Current source NULL charge/payment counts are 0 / 0; those match reporting. Because this snapshot has no NULL amounts, preservation of hypothetical NULL-valued rows is not empirically exercised.

All original encounter IDs are preserved exactly. The 136301 valid source encounter references receive the expected reporting encounter_key and resolve to the original source encounter identity. All 311 source orphan bills retain NULL encounter_key and remain identifiable. No dangling or incorrect encounter key was found.

No billing multiplication was found. The Phase 5 billing load joins staged billing only to retained/new key mappings and fact_encounter, whose encounter ID is unique. Neither that load, the revenue-summary derivation nor the monthly reporting query joins diagnoses or procedures. Current facts contain exactly one row per source billing ID, and revenue-summary record counts, charges and payments equal the billing-fact totals.

Unexpected discrepancies: **0**. All 63 checks passed. No correction was attempted.

Reporting publication metadata:

| Last successful refresh (UTC) | Source snapshot (UTC) |
| --- | --- |
| 2026-12-04T11:45:32.717047+00:00 | 2026-12-04T11:42:14.644560+00:00 |

## Method and provenance

Inspected sql/00_setup/schema.sql; sql/04_reporting_ddl/03_create_fact_tables.sql and 07_add_constraints_indexes.sql; sql/05_data_loading/transform_and_load.sql; and sql/07_reporting_queries/monthly_specialty_revenue.sql. Live catalogs confirmed source billing/encounter primary keys, reporting billing/encounter surrogate primary keys, unique source IDs, and numeric(12,2) financial columns.

The source stream is ordered by clinical.billing.billing_id and includes source encounter existence. The reporting stream is ordered by fact_billing.billing_id and independently resolves the expected fact_encounter key through source_encounter_id and the assigned encounter through encounter_key. Stream exhaustion, ID alignment and uniqueness establish completeness; individual exact values establish amount preservation; source encounter validity establishes orphan status. No record identifiers or record hashes are exported.

All successful and failed aggregate checks are in billing_comparison_results.csv. Difference = actual minus expected; for shared metrics, source is expected and reporting is actual. NULL differences remain undefined rather than being coerced to zero. Required orphan count is checked against 311. Existing protected project files and both validation SQL files were SHA-256 checked for changes during execution.

| Validation SQL file | SHA-256 |
| --- | --- |
| sql\08_validation\billing_integrity_source.sql | 9e95b85811c68c6e899b3f44735f35fc471ba0221aed3c0487515152fa6f010e |
| sql\08_validation\billing_integrity_reporting.sql | c7b68ae5e560704286e19553cee4ef94f6c1ae4d51d743b511cb5fa060f3c093 |

## Files created

- sql/08_validation/billing_integrity_source.sql
- sql/08_validation/billing_integrity_reporting.sql
- results/validation/phase6_billing_validation/source_billing_aggregates.csv
- results/validation/phase6_billing_validation/reporting_billing_aggregates.csv
- results/validation/phase6_billing_validation/billing_comparison_results.csv
- results/validation/phase6_billing_validation/billing_validation_summary.md
