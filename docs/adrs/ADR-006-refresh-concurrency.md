# ADR-006: Serialize Refreshes Using Transaction-Level Advisory Locks

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech's reporting database must support scheduled and manual refreshes without publishing inconsistent results.

If two refresh jobs execute simultaneously, they may compete to update fact tables, rebuild summaries or create provider assignment versions.

Concurrent execution introduces risks of duplicate records, inconsistent aggregates, conflicting historical versions and unnecessary resource consumption.

The reporting layer must also preserve previously committed results when a refresh fails.

## Decision

Use a non-blocking, transaction-level PostgreSQL advisory lock to permit only one cooperating refresh process at a time.

Publish reporting changes through a single transaction, and skip overlapping refresh attempts rather than allowing them to execute concurrently.

## Alternatives considered

### Alternative A: Allow concurrent refreshes

- **How it would work:** Permit scheduled and manual refreshes to execute independently without coordination.
- **Why it is attractive:** Requires no additional locking logic.
- **Why rejected:** Introduces avoidable risks of conflicting writes, inconsistent reporting data and duplicated computation.

### Alternative B: Use a control-table row lock

- **How it would work:** Acquire a row-level lock on a designated refresh-control record before processing.
- **Why it is attractive:** Provides an explicit database-backed coordination mechanism.
- **Why rejected:** Requires a dedicated coordination record and additional management logic. Advisory locking provides a simpler mechanism for the selected single-refresh policy.

### Alternative C: Use serializable transactions with retries

- **How it would work:** Allow concurrent refreshes while relying on serializable isolation to detect conflicting transactions and retry failed operations.
- **Why it is attractive:** Provides strong transactional consistency guarantees.
- **Why rejected:** Conflict detection and retries could result in expensive duplicated extraction and transformation work. There is no business requirement to run simultaneous refreshes.

## Consequences

- **What this buys:** Controlled refresh execution, reduced conflicting writes, protection against overlapping provider history updates and simpler failure recovery.

- **What this costs:** Only one refresh may execute at a time. A refresh attempt occurring during an active refresh must be skipped or manually retried later.

- **What it costs the client if I am wrong:** Refresh windows could be missed, leaving reporting data older than expected. Incorrect use of the lock could also allow competing processes to bypass the intended protection.

- **What would make me revisit this:** A requirement for independent refresh processes, unacceptable missed refresh windows, prolonged refresh execution or evidence that advisory locking does not adequately coordinate all reporting writers.

## What this survives

The design supports overlapping scheduled and manual refresh attempts without requiring both jobs to perform expensive processing.

The transaction-level lock is automatically released when its transaction commits, rolls back or its database connection terminates.

Transactional publication preserves previously committed reporting results when a refresh fails.

Ordinary readers can continue accessing committed results during transactional summary rebuilding, although shared-resource contention remains possible.

All refresh entry points must follow the same advisory-lock protocol. Advisory locking does not independently protect against writers that ignore this protocol.
