# Initial Architecture Considerations

This note preserves the initial architecture rationale. The accepted Phase 3.2
architecture is documented in the [architecture overview](architecture/architecture_overview.md)
and [ADR-001](adrs/ADR-001-reporting-database.md).

We initially favour a separate reporting database within the
existing PostgreSQL instance because it provides clearer
separation between clinical operations and analytical workloads
without requiring additional infrastructure.

This approach also provides future migration flexibility, allowing
the reporting database to be moved to a dedicated server if the
existing server struggles to support both workloads as demand grows.

However, both databases will initially share CPU, memory and disk
resources, so this preference will be reassessed based on
performance measurements, data refresh requirements and
implementation complexity.
