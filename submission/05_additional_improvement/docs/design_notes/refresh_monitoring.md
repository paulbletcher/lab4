# Reporting Refresh Monitoring System

Date: 2026-12-04. Improvement for Dr. Efua Mensah: make failed refreshes, old reporting data and potentially interrupted jobs visible through persistent, queryable evidence. This extends the existing PostgreSQL refresh; it is not a replacement system.

## Architecture and transaction boundaries

```mermaid
flowchart LR
    S[Clinical source: read-only snapshot] --> T[Reporting publication transaction]
    T --> V[Transform and independently validate]
    V --> P[Commit reporting data and publication metadata together]
    M[Separate reporting connection: autocommit] --> H[refresh_run_history]
    T -. snapshot and verified extraction progress .-> M
    P -. acknowledged outcome .-> M
```

The source connection remains read-only REPEATABLE READ. The reporting connection retains the existing transaction-level advisory lock for all extraction/loading/publication work. A third connection uses the same approved reporting destination and connection settings, with autocommit enabled. It never acquires the publication lock and never writes to the clinical database. Its history records therefore survive a reporting rollback.

After validating the pair and credentials, one UUID is generated per invocation. A RUNNING insert must be acknowledged before the publication connection opens. Initialization failure stops the refresh. History and publication are not one atomic transaction: the design deliberately favours failure visibility, with explicit reconciliation when the monitoring connection fails after publication.

The additive [DDL](../../../02_reporting_layer/sql/04_reporting_ddl/09_create_refresh_run_history.sql) installed successfully in `healthtech_reporting`. The [catalog validator](../../../02_reporting_layer/sql/04_reporting_ddl/08_validate_reporting_structure.sql) passed for 17 tables, 98 columns, 58 constraints and 19 explicit indexes. No benchmark database was changed. [Saved execution outputs](../../results/monitoring/) include the installation and full expected/actual structural checks. Original table definitions remain intact; 25 source/reporting ERD column-set comparisons also passed against the catalog.

## States and safety

| State | Meaning and handling |
| --- | --- |
| running | Independently recorded attempt; verified snapshot and completed-table progress are subsequently recorded. |
| succeeded | Set only after the publication commit has returned successfully. |
| failed | Pre-commit error; reporting changes roll back, then failure history is independently persisted. |
| skipped | The publication lock is already held; no clinical source connection opens, metadata stays unchanged, exit code is zero. |
| outcome_unknown | Commit acknowledgement was not obtained. Do not undo a publication that may have committed; reconcile against publication metadata. |

If monitoring fails during extraction, publication stops and rolls back. If the final monitoring write fails after successful publication, the publication is preserved, and the log records a sanitized discrepancy with its UUID. The history row may remain running. Connection cleanup errors do not replace the original failure. Error summaries contain internal check labels or exception class names, plus validated SQLSTATE where available; raw exception text, SQL parameters, credentials and clinical identifiers are excluded.

## Metrics

`records_processed` is the sum of completely extracted, staging-count-verified source records. Each of specialties, departments, providers, patients, encounters, diagnoses, procedures and billing contributes once; partial batches do not contribute. Target inserts, summaries and repeated transformations are excluded. Counts are persisted after each completed table in `source_row_counts` JSONB. Original-sized reference total is 698,172; the code computes it dynamically. Scaled reference totals remain 2,670,039 (4x) and 7,928,351 (12x); these benchmarks were not rerun.

Start/finish timestamps use PostgreSQL `clock_timestamp()` with time zones. Elapsed duration uses Python's monotonic clock in milliseconds, including initialization and refresh work rather than wall-clock subtraction.

## Operator queries and commands

[01_refresh_history.sql](../../sql/10_monitoring/01_refresh_history.sql) lists attempts. [02_latest_publication.sql](../../sql/10_monitoring/02_latest_publication.sql) starts from authoritative publication metadata, finds a matching snapshot and flags missing/disagreeing history. The latest attempt is not assumed to be the latest publication.

[03_reporting_freshness.sql](../../sql/10_monitoring/03_reporting_freshness.sql) calculates age from `source_snapshot_at`, returning FRESH, STALE or NEVER_PUBLISHED. Callers supply a positive maximum age. A failed or skipped attempt cannot renew the source snapshot. [04_interrupted_runs.sql](../../sql/10_monitoring/04_interrupted_runs.sql) lists RUNNING records older than a supplied operational threshold without changing their status. Such a record is a review candidate, not proof of failure.

Run from the working project root, with the existing container already available. The examples below use **demonstration thresholds only**; 24 hours and 60 minutes are not a verified HealthTech SLA. Credentials stay in the existing container environment and are not printed:

```powershell
Get-Content -Raw .\sql\10_monitoring\01_refresh_history.sql | docker exec -i healthtech_de04 sh -c 'psql -X -U "$POSTGRES_USER" -d healthtech_reporting -v ON_ERROR_STOP=1'
Get-Content -Raw .\sql\10_monitoring\02_latest_publication.sql | docker exec -i healthtech_de04 sh -c 'psql -X -U "$POSTGRES_USER" -d healthtech_reporting -v ON_ERROR_STOP=1'
Get-Content -Raw .\sql\10_monitoring\03_reporting_freshness.sql | docker exec -i healthtech_de04 sh -c 'psql -X -U "$POSTGRES_USER" -d healthtech_reporting -v ON_ERROR_STOP=1 -v max_age_hours=24'
Get-Content -Raw .\sql\10_monitoring\04_interrupted_runs.sql | docker exec -i healthtech_de04 sh -c 'psql -X -U "$POSTGRES_USER" -d healthtech_reporting -v ON_ERROR_STOP=1 -v running_age_minutes=60'
```

## Testing and evidence

Forty focused monitoring and eight existing mocked configuration tests executed successfully: **48 passed, zero failures/errors**. No live provider-mapping suite or performance benchmark was repeated. [Unit output](../../results/monitoring/isolated_unit_tests.txt) and [summary](../../results/monitoring/isolated_unit_tests.json) are saved.

The explicit [integration harness](../../tests/run_monitoring_lab_checks.py) calls the existing `refresh.run()`. Its guarded command is `python -B tests/run_monitoring_lab_checks.py --execute-local-de04-monitoring-tests`. It fixes the original-sized approved pair, observes committed RUNNING/progress rows from independent connections, and checks publication metadata and aggregate table fingerprints. Its injected cursor exists only in the test process: after executing the uncommitted metadata write it raises a fixed PostgreSQL P0001 exception. Normal refresh invocation cannot enable that cursor. It holds and releases the original advisory lock in a separate connection for the skip case. Consult the final evidence summary for which real scenarios completed and their results.

All four operator queries executed successfully. Read-only CTE fixtures exercised fresh (one-hour-old), stale (48-hour-old) and never-published metadata using a demonstration 24-hour threshold. No real metadata was edited for fixtures. [Fixture results](../../results/monitoring/freshness_fixtures.json) distinguish synthetic inputs from operational evidence. Running-age output during a live refresh shows why the query must not automatically mark an old running record failed.

## Business value, cost and limits

The team can distinguish a current published report from a recent failed attempt, see which extraction completed, and investigate a failure phase without relying on one analyst's memory. Controlled rollback evidence addresses trust in the published figures. No monetary saving, hours saved or notification-response guarantee is invented.

Costs include another database connection, independent writes, history/index storage, query review and an owner to investigate stale/running records. No retention/deletion policy is installed. Daily refresh remains a documented engineering schedule; there is no installed scheduler, automatic email/notification or automated interrupted-run reconciliation. A process killed abruptly or a monitoring outage can leave RUNNING records. Unknown commits require careful reconciliation, and later publications may limit what the latest metadata alone can establish. Full provider-history recovery, clinical rule approval, a numerical latency budget and a full clean-environment rebuild remain separate limitations.


## Completed real lab demonstrations

- **SUCCEEDED**: execution `5575e7bb-a8ca-48fa-b72f-bc732bdb5d7d`, 698,172 verified source records, 199,120 ms. [Full independent observations and before/after fingerprints](../../results/monitoring/succeeded_refresh.json).
- **FAILED**: execution `0ddc63e6-98e1-451f-80bb-3a43c0e2342e`, 698,172 verified source records, 260,594 ms. [Full independent observations and before/after fingerprints](../../results/monitoring/failed_refresh.json).
- **SKIPPED**: execution `b215c394-c4ec-41cf-bbc4-c2054018cda0`, 0 verified source records, 659 ms. [Full independent observations and before/after fingerprints](../../results/monitoring/skipped_refresh.json).

The failed run raised PostgreSQL P0001 at `publication_metadata`, after the uncommitted metadata write and before commit. Its sanitized summary is `RaiseException`. All 15 published data tables and publication metadata match the before-test fingerprints. The skip has zero source connections and zero processed records; it returned zero and preserved the same publication. Final queries distinguish the successful publication from these newer attempts. Freshness remains STALE under a deliberately tiny test threshold despite their recent timestamps; no business SLA is asserted. See [integration summary](../../results/monitoring/integration_summary.json) and [source postflight](../../results/monitoring/source_postflight.json).
