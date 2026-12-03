# HealthTech Analytics — Architecture Overview

## Status and scope

The Phase 3.2 reporting architecture is accepted in [ADR-001: Use a Separate Reporting Database](../adrs/ADR-001-reporting-database.md). This overview describes that decision; it does not record database creation or implementation.

Business objectives, report definitions, system constraints, performance requirements and adopted business rules remain in [business_requirements.md](business_requirements.md), including Sections 6.1–6.5. The [project progress log](../project/project_progress.md) records completion status.

## Accepted deployment boundary

| Role | Database | Schema |
| --- | --- | --- |
| Clinical source | `healthtech` | `clinical` |
| Reporting destination | `healthtech_reporting` | `reporting` |

Both databases reside within the existing PostgreSQL instance. The original `healthtech` database, its `clinical` schema and source data must remain unchanged.

The reporting schema is intended to contain fact tables, dimension tables, bridge tables, provider history and pre-computed reporting structures, as recorded in ADR-001. This overview does not select their detailed designs.

## Data flow

Data will move through a controlled ETL process using read-only access to the clinical source and separate connections to the source and reporting databases. Reporting users will query the reporting database.

```mermaid
flowchart LR
    subgraph pg["Existing PostgreSQL instance — shared CPU, memory and disk"]
        clinical["Clinical database: healthtech<br/>Schema: clinical<br/>Original source unchanged"]
        reporting["Reporting database: healthtech_reporting<br/>Schema: reporting"]
    end
    etl["Controlled ETL process"]
    users["Reporting users"]
    clinical -->|Read-only extraction| etl
    etl -->|Load through separate reporting connection| reporting
    users -->|Reporting queries| reporting
```

The diagram expresses data flow and database placement. It does not select an ETL tool, execution host or refresh schedule.

## Rationale and limitations

A separate reporting database was selected over a separate schema because it provides stronger logical separation, independent database-level access control, independent backup and restoration, clearer operational boundaries and easier future migration. ADR-001 preserves the evaluated alternatives and their tradeoffs.

The database boundary adds ETL complexity: ordinary SQL queries cannot directly join tables across the two databases, so separate connections and controlled data transfer are required.

Both databases continue sharing the same physical PostgreSQL resources. Database separation alone does not improve query performance, provide physical resource isolation or eliminate resource contention.

Reporting performance will be addressed through dimensional modeling, denormalization, indexing, pre-computation and controlled refresh operations. Performance must be demonstrated through the project's benchmarking and validation activities.

## Initial rationale and future reassessment

The [initial architecture considerations](../initial_architecture.md) are retained as historical context. They identified the benefit of separation without additional infrastructure, future migration flexibility, and the need to assess performance measurements, refresh requirements and implementation complexity.

As ADR-001 records, unacceptable refresh delays, insufficient logical separation or continued interference with clinical operations would justify revisiting the decision. A dedicated PostgreSQL instance remains a possible future option, not the accepted deployment for this phase.
