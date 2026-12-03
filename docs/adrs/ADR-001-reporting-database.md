# ADR-001: Use a Separate Reporting Database

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech's existing PostgreSQL clinical database supports operational transactions and four business reporting requirements.

Running complex analytical queries against the clinical database creates performance concerns and can affect clinical operations.

The project requires a separate reporting environment that supports analytical workloads, improves reporting performance and preserves the original clinical database.

Two permitted architecture options were evaluated:

1. A separate reporting schema within the existing `healthtech` database.
2. A separate reporting database within the existing PostgreSQL instance.

A dedicated PostgreSQL instance was also considered as a possible future architecture.

## Decision

Create a separate PostgreSQL database named `healthtech_reporting` within the existing PostgreSQL instance.

The database will contain a dedicated `reporting` schema for fact tables, dimension tables, bridge tables, provider history and pre-computed reporting structures.

The original `healthtech` database and its `clinical` schema will remain unchanged. Data will be transferred through a controlled ETL process using read-only access to the clinical source.

## Alternatives considered

### Alternative A: Separate reporting schema

- **How it would work:** Create a `reporting` schema inside the existing `healthtech` database. Clinical and reporting objects would reside in separate schemas within the same database.
- **Why it is attractive:** Simpler implementation, direct SQL access between schemas, lower ETL transfer complexity and easier initial administration.
- **Why rejected:** Reporting objects would remain within the same database as operational clinical objects. Although schema-level permissions are available, this provides a weaker database-level separation and increases the risk of accidental interaction with clinical objects.

### Alternative B: Separate reporting database (selected)

- **How it would work:** Create `healthtech_reporting` within the existing PostgreSQL instance. Use separate database connections for source extraction and reporting data loading.
- **Why it is attractive:** Stronger logical separation, independent database-level permissions, independent backup and restoration, clearer operational boundaries and easier future migration to dedicated reporting infrastructure.
- **Why rejected:** Not rejected. Selected as the preferred approach despite the additional ETL complexity.

### Alternative C: Separate PostgreSQL instance

- **How it would work:** Run the reporting database on a dedicated PostgreSQL server with separate computing and storage resources.
- **Why it is attractive:** Provides stronger infrastructure-level isolation and reduces direct competition for CPU, memory and disk resources with clinical workloads.
- **Why rejected:** Introduces additional infrastructure and operational requirements beyond the current lab environment. A separate instance is not necessary to establish the required reporting architecture at this stage.

## Consequences

- **What this buys:** Stronger logical separation between operational clinical data and analytical reporting, independent database-level access control, clearer database administration and flexibility to migrate the reporting environment in the future.

- **What this costs:** Additional ETL complexity because ordinary SQL queries cannot directly join tables across the two databases. Separate connections and controlled data transfer are required. Both databases also continue sharing the same PostgreSQL instance resources.

- **What it costs the client if I am wrong:** The additional database boundary could introduce unnecessary ETL complexity, increase maintenance effort or delay reporting refreshes without delivering sufficient operational benefits. Since both databases share physical resources, this decision alone cannot guarantee protection against reporting-related performance interference.

- **What would make me revisit this:** Evidence that the additional ETL complexity creates unacceptable refresh delays, that the logical separation provides insufficient protection, or that reporting workloads continue affecting clinical operations despite controlled refreshes and query optimization. A dedicated PostgreSQL instance could then be evaluated.

## What this survives

The decision remains appropriate as the reporting dataset grows because the reporting database can be moved to a dedicated PostgreSQL instance later without requiring the entire dimensional model to be redesigned.

It also remains valid when reporting queries become more complex, provided that the reporting model, indexes, pre-computed structures and refresh processes are designed and maintained appropriately.

The architecture does not assume that database separation automatically improves query performance or provides physical resource isolation. Performance must be demonstrated through the project's benchmarking and validation activities.
