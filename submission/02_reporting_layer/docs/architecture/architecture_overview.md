# HealthTech Analytics — Architecture Overview

## Status and scope

The reporting architecture is accepted in [ADR-001: Use a Separate Reporting Database](../../../03_decision_notes/docs/adrs/ADR-001-reporting-database.md). The core model is implemented and has saved Phase 6 correctness and Phase 7 performance evidence. On 2026-12-04, Phase 9 additive monitoring DDL and the extended 17-table structural validator executed successfully against the operational reporting database. See the [implementation handover](../memos/reporting_layer_handover.md) and [monitoring evidence](../../../05_additional_improvement/results/monitoring/).

The approved [consolidated reporting model](reporting_model.md) defines table names, columns, keys, grains and reporting rules. The [reporting ERD and table definitions](reporting_erd.md) provide the consolidated relationship diagram and matching definitions. These documents resolve implementation options left provisional in earlier logical designs; they do not change the accepted ADR decisions.

Business objectives, report definitions, system constraints, performance requirements and adopted business rules remain in [business_requirements.md](business_requirements.md), including Sections 6.1–6.5. The project progress log (reference retained in working project or supplied separately) records completion status.

The accepted fact-table grains are documented in
[grain_definition.md](grain_definition.md) and
[ADR-002: Separate Encounter and Billing Fact Tables](../../../03_decision_notes/docs/adrs/ADR-002-separate-encounter-and-billing-facts.md).
These accepted grains are implemented in the existing reporting DDL and refresh.

The accepted logical dimension design is documented in
[dimension_design.md](dimension_design.md).

The accepted many-to-many relationship design is documented in
[bridge_design.md](bridge_design.md) and
[ADR-003](../../../03_decision_notes/docs/adrs/ADR-003-diagnosis-procedure-bridges.md).

Separate encounter-diagnosis and encounter-procedure bridges
preserve independent clinical code associations without
changing the encounter fact grain or duplicating financial
measurements.

The reporting model uses two fact tables, seven dimensions
and separate diagnosis and procedure bridge structures.
Detailed provider-history rules, bridge constraints and
pre-computation strategies are defined in the accepted design
documents linked below and consolidated in the reporting model.

Provider department history will be maintained using SCD Type 2,
as documented in [provider_history_design.md](provider_history_design.md)
and [ADR-004](../../../03_decision_notes/docs/adrs/ADR-004-provider-department-history.md).

Observed provider assignment history will remain distinguishable
from recorded encounter departments. Unsupported historical
assignments will remain explicitly unknown.

The accepted pre-computation and refresh strategy is documented
in [refresh_design.md](refresh_design.md),
[ADR-005](../../../03_decision_notes/docs/adrs/ADR-005-precomputed-reporting-summaries.md)
and [ADR-006](../../../03_decision_notes/docs/adrs/ADR-006-refresh-concurrency.md).

The reporting layer will maintain four pre-computed summary
tables through controlled daily refreshes. Transaction-level
advisory locking and atomic publication will protect reporting
consistency and prevent overlapping refresh executions.

## Accepted deployment boundary

| Role                  | Database               | Schema      |
| --------------------- | ---------------------- | ----------- |
| Clinical source       | `healthtech`           | `clinical`  |
| Reporting destination | `healthtech_reporting` | `reporting` |

Both databases reside within the existing PostgreSQL instance. The original `healthtech` database, its `clinical` schema and source data must remain unchanged.

The reporting schema is intended to contain fact tables, dimension tables, bridge tables, provider history and pre-computed reporting structures, as recorded in ADR-001. Their detailed designs are consolidated in [reporting_model.md](reporting_model.md) and [reporting_erd.md](reporting_erd.md).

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

The diagram expresses data flow and database placement. The accepted [refresh design](refresh_design.md) specifies daily refreshes at 02:00 UTC using a consistent read-only source snapshot; the scheduled time is an engineering assumption. ETL tooling and the execution host remain implementation details.

## Rationale and limitations

A separate reporting database was selected over a separate schema because it provides stronger logical separation, independent database-level access control, independent backup and restoration, clearer operational boundaries and easier future migration. ADR-001 preserves the evaluated alternatives and their tradeoffs.

The database boundary adds ETL complexity: ordinary SQL queries cannot directly join tables across the two databases, so separate connections and controlled data transfer are required.

Both databases continue sharing the same physical PostgreSQL resources. Database separation alone does not improve query performance, provide physical resource isolation or eliminate resource contention.

Reporting performance will be addressed through dimensional modeling, denormalization, indexing, pre-computation and controlled refresh operations. Performance must be demonstrated through the project's benchmarking and validation activities.

## Initial rationale and future reassessment

The initial architecture considerations (reference retained in working project or supplied separately) are retained as historical context. They identified the benefit of separation without additional infrastructure, future migration flexibility, and the need to assess performance measurements, refresh requirements and implementation complexity.

As ADR-001 records, unacceptable refresh delays, insufficient logical separation or continued interference with clinical operations would justify revisiting the decision. A dedicated PostgreSQL instance remains a possible future option, not the accepted deployment for this phase.
