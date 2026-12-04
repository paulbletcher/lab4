# DE04 HealthTech Analytics - NoSQL Evaluation

**Phase:** 8, Task 2  
**Date:** 2026-12-04 UTC  
**Scope:** Evaluate the four NoSQL families against the existing reporting workload. PostgreSQL remains the implemented database. This design note supports the later storage recommendation memo; it does not create that memo or change an accepted ADR.

## 1. Evaluation basis and evidence boundaries

The current HealthTech reporting workload fits the implemented PostgreSQL dimensional model. None of the four required reports establishes a need to replace it with a NoSQL database. Document and key-value stores have credible supporting uses; wide-column and graph stores become relevant only if different access patterns become requirements.

The supplied **DE04 Learning Path, Topic 11: NoSQL data models**, is on PDF pages **55-57** of data modeling.pdf (reference retained in working project or supplied separately). Its printed chapter heading is **12. NoSQL data models**, while the topic banner says **Topic 11 of 13**. This note follows the topic banner. The material asks engineers to choose storage by access pattern and consistency needs, recognize query-first modelling, identify a genuine non-relational workload, and explain why a general scalability claim is insufficient.

This evaluation uses three kinds of support:

| Support | Meaning in this document |
| --- | --- |
| Accepted design | The six accepted ADRs and architecture documents define the intended grains, relationships, history and refresh rules. A design statement alone is not execution evidence. |
| Implementation and recorded evidence | Existing DDL, transformation SQL, Python refresh code, reporting SELECTs and saved Phase 6/7 reports show what was implemented and previously validated. Files were inspected as text; no database was connected to or revalidated. |
| Architectural reasoning | Proposed NoSQL structures and future workloads below are explanations of possible fit. They are not implemented features, benchmarks or commitments. |

No MongoDB, Redis, Cassandra, Neo4j or other NoSQL installation or benchmark was performed. No SQL was executed, no Phase 7 testing was repeated, and existing SQL, scripts and ADRs were not modified. Product names illustrate families; transaction, replication and query capabilities must be checked for the particular product and deployment rather than inferred from its family name.

## 2. Existing HealthTech application and PostgreSQL implementation

### 2.1 Deployment and accepted decisions

The source is `healthtech.clinical`; the reporting destination is `healthtech_reporting.reporting`. Both use the existing PostgreSQL instance and share CPU, memory and disk. The scaled evidence uses reporting databases `healthtech_reporting_4` and `healthtech_reporting_12`. A separate database supplies logical separation and separate connections, not physical resource isolation.

The [architecture overview](../../../02_reporting_layer/docs/architecture/architecture_overview.md), [reporting model](../../../02_reporting_layer/docs/architecture/reporting_model.md) and [reporting ERD](../../../02_reporting_layer/docs/architecture/reporting_erd.md) describe seven dimensions, two facts, two bridges, four summaries and publication metadata. These decisions are already accepted:

| ADR | Accepted decision | Relevance to a NoSQL alternative |
| --- | --- | --- |
| [ADR-001](../adrs/ADR-001-reporting-database.md) | Separate PostgreSQL reporting database, rather than only another schema or a new instance. | Any replacement adds a transfer and administration boundary; it must preserve source protection. |
| [ADR-002](../adrs/ADR-002-separate-encounter-and-billing-facts.md) | Separate encounter and billing fact grains. | Nesting records does not remove their different meanings or prevent double-counting automatically. |
| [ADR-003](../adrs/ADR-003-diagnosis-procedure-bridges.md) | Independent encounter-diagnosis and encounter-procedure bridges. | An alternative must preserve independent code associations and distinct encounter-pair counts. |
| [ADR-004](../adrs/ADR-004-provider-department-history.md) | Observed provider department history using SCD Type 2. | Another database cannot supply missing assignment evidence or justify backdating history. |
| [ADR-005](../adrs/ADR-005-precomputed-reporting-summaries.md) | Physical summaries for all four reports and encounter readmission indicators. | Reporting requests already avoid repeated detail-level analysis. |
| [ADR-006](../adrs/ADR-006-refresh-concurrency.md) | Non-blocking transaction-level advisory locking and atomic publication. | A new store would need equivalent publication and overlapping-refresh controls. |

All six ADRs are Accepted, dated 2026-12-03. This evaluation neither adds another ADR nor changes their status.

### 2.2 How the implemented structures handle the data

The [DDL](../../../02_reporting_layer/sql/04_reporting_ddl/), [load transformation](../../../02_reporting_layer/sql/05_data_loading/transform_and_load.sql), [refresh script](../../../02_reporting_layer/scripts/refresh_reporting.py) and [reporting queries](../../../02_reporting_layer/sql/07_reporting_queries/) provide implementation evidence for the following behaviour.

| Component | Implemented treatment and reporting consequence |
| --- | --- |
| Encounters | `fact_encounter` has one row per unique source `encounter_id`. It retains original source identifiers and `recorded_department_id`. Missing patient/provider mappings do not delete the encounter. Encounter counts remain independent of the number of associated bills or codes. |
| Billing | `fact_billing` has one row per `billing_id`, retaining separate `charge_amount` and `paid_amount` values using `numeric(12,2)`. Multiple bills remain separate. Orphan bills keep `source_encounter_id` with NULL `encounter_key`; unresolved specialties use the unknown member. Negatives and overpayments remain recorded values, not automatic corrections. |
| Diagnoses and procedures | `dim_diagnosis` and `dim_procedure` identify usable recorded codes. `bridge_encounter_diagnosis` and `bridge_encounter_procedure` use composite primary keys and distinct encounter-code associations. Joining the bridges through `encounter_key` counts each code pair once per encounter. Billing is excluded from that pairing. |
| Provider department history | `dim_provider` holds observed assignment versions with `provider_key`, `valid_from`, `valid_to` and `is_current`. A changed raw department identifier closes the old version and creates another; descriptive corrections can update the current version without creating a department-change event. Full refreshes retain history. |
| Reporting summaries | Four physical `agg_*` tables store the required measures at explicit grains. Reporting SELECTs read these tables and small dimensions instead of recalculating from clinical detail. |
| Publication | `publication_metadata` stores `last_successful_refresh_at` and `source_snapshot_at`, updated in the transaction that publishes reporting data. |

The four summaries are:

| Table | Grain and measures |
| --- | --- |
| `agg_monthly_specialty_activity` | Admission month, specialty and visit type: encounter count and distinct matched patient count. Distinct patients cannot be added across groups to obtain a broader distinct total. |
| `agg_diagnosis_procedure` | Diagnosis-procedure pair: distinct encounter count. Co-occurrence does not establish which procedure treated which diagnosis. |
| `agg_specialty_readmission` | Original discharge specialty: eligible and readmitted discharge counts. Rates use these numerators and denominators; a zero denominator produces NULL. |
| `agg_monthly_specialty_revenue` | Billing month and encounter specialty: billing record count, total charges and total recorded payments. These are separate financial measures, not a verified accounting definition of recognized revenue. |

The [business requirements](../../../02_reporting_layer/docs/architecture/business_requirements.md), [grain definitions](../../../02_reporting_layer/docs/architecture/grain_definition.md) and [bridge design](../../../02_reporting_layer/docs/architecture/bridge_design.md) explain these semantics. A NoSQL migration would have to preserve them; a change of data format cannot resolve business-rule uncertainty.

### 2.3 Refreshes, history and consistency

The [refresh design](../../../02_reporting_layer/docs/architecture/refresh_design.md) adopts a daily 02:00 UTC schedule and supports manual runs. That time is an engineering assumption, not a confirmed off-peak window or evidence of a deployed scheduler.

Inspection of `refresh_reporting.py` shows that the reporting connection first acquires `pg_try_advisory_xact_lock`. An overlapping cooperating refresh is skipped. Source extraction uses a separate `REPEATABLE READ`, read-only connection and one consistent snapshot. The target stages the data, applies transformations, validates reconciliation/history and commits reporting data and publication metadata together. Dependency-safe transactional `DELETE`/`INSERT` rebuilds are used rather than `TRUNCATE`. Failure handling attempts rollback, preserving the previous publication; logs are outside that publication transaction. All writers must respect the same lock protocol.

Ordinary readers can use previously committed rows while rebuilding proceeds. A consumer needing several reports from exactly one publication must also use a consistent read transaction. Source freshness and internal publication consistency are different: a complete, consistent report can still reflect yesterday's source snapshot. Shared-resource contention remains possible.

Provider mapping is deliberately conservative because encounter dates lack event times. The transformation requires a supported provider version covering the full admission day without contradicting a recorded department or extrapolating beyond the observed snapshot. The [recoverability assessment](../../../01_written_diagnosis/docs/architecture/provider_history_recoverability.md) explains why encounter observations do not establish exclusive assignment intervals.

The [Phase 6 final summary](../../../02_reporting_layer/results/validation/phase6_final_summary.md) records all 138,688 encounter provider-version keys as NULL: 240 references have unmatched provider IDs and 138,448 encounters predate the first observed versions. The first observation is 2026-12-04, after the latest supplied encounter on 2026-08-31. A graph or document store cannot recover facts that are absent from the source.

Integrity is not fully guaranteed by DDL alone. The ERD and constraint SQL identify unresolved cross-row interval-overlap enforcement and nullable provider fields that can bypass some checks. The refresh script explicitly validates missing provider fields, intervals and mappings. This is evidence of application-level validation alongside constraints, not a claim that every writer is protected by complete temporal enforcement.

### 2.4 What the saved performance evidence establishes

The [Phase 7 final performance report](../../../02_reporting_layer/results/performance/phase7_final_performance_report.md) records these existing PostgreSQL median warm statement timings:

| Report | 4x reporting median, ms | 12x reporting median, ms |
| --- | ---: | ---: |
| Specialty activity | 3.755 | 4.119 |
| Diagnosis-procedure combinations | 2.209 | 3.233 |
| Readmission rates | 0.676 | 0.611 |
| Monthly specialty revenue | 2.174 | 1.836 |

These are reused measurements, not new tests or PostgreSQL-versus-NoSQL results. The saved [plan analysis](../../../02_reporting_layer/results/performance/phase7_execution_plan_analysis.md) and [optimization decisions](../../../02_reporting_layer/results/performance/phase7_optimization_decisions.md) attribute the principal architectural benefit to reading small summaries. Those summaries have 864, 555, 12 and 312 rows at both scales. Growing month/code/specialty diversity could increase these counts; the result is not a general scale-out guarantee.

The two PostgreSQL runs used constrained existing infrastructure, five warm samples per query/scale and a provisional measurement procedure. Refresh costs, high-concurrency behaviour, network/application latency and storage costs are not quantified by these query medians. A numerical business latency target remains unconfirmed, and the separate indexes-only clinical alternative was not benchmarked. These limitations do not provide evidence that NoSQL would be faster.

## 3. Document databases

### Data model, strengths and weaknesses

A document database stores records as documents with named fields, nested objects and arrays, commonly represented as JSON-like data. Documents in one collection can have different optional fields. Related information can be embedded together or linked through identifiers. MongoDB is an example, not an installed project component.

Embedding can match a whole-record read and keep related changes inside one document. Flexible fields suit records whose shapes vary. However, flexibility still requires rules for field meaning, validation and schema evolution. Copying shared descriptions into many documents creates update and reconciliation responsibilities; referencing them restores cross-document access. MongoDB's [modelling guidance](https://www.mongodb.com/docs/manual/data-modeling/best-practices/) explicitly treats embedding and references as design choices.

MongoDB supports single-document atomic writes and multi-document transactions. It is therefore inaccurate to reject it on the claim that it cannot transact. The question is whether the model makes HealthTech's cross-record work simpler. Multi-document publication would need deliberate transaction and read/write settings, rather than inheriting the existing PostgreSQL workflow. See [MongoDB atomicity and transactions](https://www.mongodb.com/docs/manual/core/write-operations-atomicity/).

### Suitable HealthTech workloads

**Architectural reasoning:** variable questionnaires, imported clinical forms or integration payloads could be stored as separately versioned documents when consumers mostly retrieve one complete record. Their original shape, source identifier and schema version would need to remain traceable. These inputs are plausible future workloads; they are not present requirements of the four implemented reports.

PostgreSQL 16 also supports [`json` and `jsonb`, including JSON indexing](https://www.postgresql.org/docs/16/datatype-json.html). Occasional variable fields would not alone establish a need for another database. No JSON storage change is proposed or implemented here.

### Would replacing the relational reporting model make sense?

An illustrative encounter document could contain encounter fields, diagnosis-code and procedure-code arrays, and embedded billing records. It might suit a complete encounter view. For the actual reports:

- Monthly billing groups use billing dates, while activity uses admission dates. Embedded bills retain their own grain and update lifecycle; orphan bills still need representation outside an encounter.
- Expanding diagnosis and procedure arrays forms combinations. Expanding bills in that same operation could multiply financial totals, reproducing the problem addressed by ADR-002/003.
- Readmissions compare encounters belonging to the same verified patient over time. They are not isolated document lookups.
- Shared specialties, code descriptions and provider assignment versions require references, duplicated attributes or additional reconciliation.
- Publishing all summaries and their supporting data consistently still requires coordination.

**Evaluation:** replacing the reporting model is unjustified for the current scope. Documents could support a future whole-record ingestion workload, but do not remove the analytical relationships or replace evidence-based history rules. No comparative performance advantage has been measured.

## 4. Key-value databases

### Data model, strengths and weaknesses

A key-value store retrieves a value by a unique key. The simplest model treats the value as opaque bytes: the caller knows how to interpret it. Some products provide richer structures; Redis, for example, supports more than plain strings. The core fit remains direct lookup, rather than arbitrary joins and grouping.

The model suits small independent values and predictable keys. Expiration can remove temporary state. Weaknesses include limited analytical access in the basic model, key-design responsibility, cache misses, stale copies and memory/capacity management. Durability, replication and multi-key guarantees depend on the product and configuration. Redis documents [TTL-based expiration](https://redis.io/docs/latest/commands/expire/) and [cache-aside reads](https://redis.io/docs/latest/develop/use-cases/cache-aside/).

### Session state

**Architectural reasoning:** a future reporting portal could use a key such as `session:<opaque-token>` for server-side user state, expiry time and selected filters. Shared session storage could support several application instances. A time-to-live (TTL) expires inactive state; authorization still needs explicit enforcement, including revocation. A lost session may require a new login, which is different from losing a clinical or billing record.

No multi-user portal or session workload was identified in the inspected implementation. Session storage is a credible extension, not a current reason to install Redis. Redis lists session storage among its [documented use cases](https://redis.io/docs/latest/develop/use-cases/).

### Cached report outputs

**Architectural reasoning:** serialized report output could be cached for repeated requests with the same filters. An illustrative key is `report:<publication>:<report-name>:<filters>:<access-scope>`. Publication identity, parameters and permission scope must be included so results from different snapshots or authorized populations are not confused.

The database summaries remain authoritative. A cache should be populated only from committed results, retain source/refresh timestamps, and use a publication-aware key or invalidation after successful publication. TTL alone does not guarantee that all report outputs represent the same refresh. Failed refreshes must not announce a new successful publication. On a cache miss, the application can read PostgreSQL; session failures instead require an explicit authentication policy.

**Evaluation:** a cache may help a future measured repeated-request or serialization bottleneck. It is unnecessary for the present database-only workload: physical summaries already avoid repeated analytical computation, and no application concurrency or cache benefit has been measured. Replacing facts, billing or SCD history with opaque values would move analytical and integrity work into application code.

## 5. Wide-column databases

### Data model, strengths and weaknesses

A wide-column database organizes data into partitioned rows with columns. A partition key determines placement and access; clustering keys can order records within a partition. The family accommodates sparse or varying columns, but a specific product may still require declared column types. Cassandra's CQL tables are therefore not schema-free JSON documents. Wide-column storage is also distinct from a column-oriented analytical warehouse.

The model suits large distributed writes and queries that retrieve bounded partitions, such as events for one device over a time range. Partition selection is central: hot or oversized partitions undermine the intended distribution. In Cassandra, queries drive table design, joins are unsupported, and alternative access patterns often require duplicated tables. See [Apache Cassandra data modelling](https://cassandra.apache.org/doc/3.11/cassandra/data_modeling/intro.html). This older reference is used for modelling concepts, not as a version recommendation.

Replication and consistency require explicit choices. Cassandra offers configurable replica acknowledgement levels; this does not automatically provide one consistent publication across independently maintained report tables. See [Cassandra replication and tunable consistency](https://cassandra.apache.org/doc/stable/cassandra/architecture/dynamo).

### Relevance to HealthTech

**Architectural reasoning:** a future continuous stream of device observations or append-only operational events could suit a partition such as `(device_id, day)` with event time ordering. Such a design would require measured ingestion volume, retention, replay/deduplication rules, bounded partitions and known read patterns. No such workload is established by the supplied clinical extract.

Current requirements span specialties, months, patients, code associations and independently dated billing records. Moving them into query-specific distributed tables would introduce duplicated projections and coordinated update work. The four PostgreSQL summaries already provide query-first projections inside a transactional reporting database.

**Evaluation:** wide-column storage is unnecessary for this project. A larger row count alone does not justify a cluster; a demonstrated partition-oriented workload and operational need would be required. No Cassandra throughput, cost or latency was measured.

## 6. Graph databases

### Data model, strengths and weaknesses

A graph database represents entities as nodes and connections as relationships or edges. In a property graph, nodes and relationships can carry attributes. Traversal follows relationships to answer path or neighbourhood questions. Neo4j's [graph concepts](https://neo4j.com/docs/getting-started/appendix/graphdb-concepts/) explain this model.

Graphs can express multi-step relationships directly and support exploration when path structure is the question. They still require identity rules, relationship definitions, indexes and bounded queries. Highly connected nodes or unconstrained traversals can create large result sets. Financial grouping and regular monthly summaries do not automatically become simpler by representing their data as edges.

Graph storage does not imply weak transactions. Neo4j documents [ACID transactions](https://neo4j.com/docs/operations-manual/current/database-internals/transaction-management/). Transaction support alone also does not justify replacing an already suitable reporting model.

### Clinical relationships and diagnosis-procedure analysis

**Architectural reasoning:** a graph projection could connect Patient to Encounter, Encounter to DiagnosisCode, and Encounter to ProcedureCode. A path from a diagnosis through an encounter to a procedure represents co-occurrence. It does not establish a direct `TREATS` relationship. The source lacks that causal link; a graph cannot legitimately invent it.

The current report asks for frequencies of code pairs across encounters, not variable-length clinical paths. The two bridges already represent those associations, and `agg_diagnosis_procedure` stores the resulting counts. Any graph calculation must deduplicate encounter-code associations and count distinct encounters for each pair. Including billing paths without respecting billing grain would still risk multiplication.

Potential future uses include multi-step referral networks, care-path exploration or a terminology knowledge graph, if authoritative relationships and an actual traversal requirement become available. Provider department edges would also need observed validity and uncertainty rules; converting history into edges does not restore unknown effective dates.

**Evaluation:** graph storage is conceptually relevant to relationship exploration but unnecessary for the four current reports. A future derived graph could complement PostgreSQL for a defined research question, with provenance and refresh controls. No graph workload, comparative benchmark or migration benefit has been established.

## 7. Relational versus non-relational comparison

This table compares modelling fit, not measured product speed. Capabilities vary across products and configurations.

| Criterion | PostgreSQL relational model | Document model | Key-value model | Wide-column model | Graph model |
| --- | --- | --- | --- | --- | --- |
| Data relationships | Explicit facts, dimensions, keys and bridges; joins preserve independent grains when correctly written. | Embedded ownership or references; shared and many-to-many data require deliberate handling. | Relationships encoded in keys/values and maintained by callers. | Denormalized query tables; Cassandra has no joins. | Relationships are explicit edges; paths are central. |
| Query patterns | SQL grouping, distinct counts, joins, date comparisons and summary reads match all four reports. | Whole-record reads fit well; cross-document analytics require pipelines, references or projections. | Direct session/output lookup fits; arbitrary analytics need another layer. | Known partition/range reads fit; new access patterns may require another table. | Multi-hop and neighbourhood exploration fit; pair-frequency summaries alone do not require traversal. |
| Consistency requirements | Existing code uses one read-only source snapshot and one atomic target publication; multi-report readers also need a consistent snapshot. | MongoDB supports transactions; cross-document publication and replica-read settings need explicit design. | Per-key behaviour can suit ephemeral state; cache freshness and publication agreement remain application responsibilities. | Replica acknowledgement choices do not by themselves coordinate all query projections. | Products such as Neo4j support ACID; a derived graph still needs synchronization with its source. |
| Flexibility | Explicit schemas and migrations make rules visible; PostgreSQL JSON types can hold selected variable data. | Optional/nested fields adapt readily, with validation and versioning still required. | Flexible payloads, but interpretation and evolution belong to the caller. | Access-pattern flexibility is constrained by partition/table design. | New relationship types can support exploration, but meanings and identity must remain controlled. |
| Scalability | Saved results cover two local scales and small summaries. Current deployment shares resources; this does not test every future workload or PostgreSQL topology. | Sharding is an option in products such as MongoDB; key choice and cross-shard work matter. No project test. | Partitionable keys may distribute independent lookups; memory and hot keys matter. No project test. | Distribution is a core use case; partition balance, replication and operations matter. No project test. | Traversal scale depends on topology, query bounds and deployment. No project test. |
| Operational complexity | Existing DDL, refresh, validation and reporting workflow; current limits still need management. | Replacement requires remodelling, migration and equivalent validation; an auxiliary store adds synchronization. | Another service adds expiry, eviction, outage and invalidation behaviour to manage. | Cluster capacity, repair, partition design and duplicated projections add work without a present requirement. | Graph loading, relationship governance, query skills and synchronized projections add work without a present traversal requirement. |

### Query-first modelling is already present

Topic 11 emphasizes designing around the questions that will be asked. HealthTech already does this in PostgreSQL: dimensions provide reporting context, bridges protect association grain, and summaries store each report's measures. Denormalizing department/hospital descriptions and storing aggregate outputs are deliberate choices with consistency costs. These techniques are not exclusive to NoSQL.

The comparison therefore asks whether another model improves a specific unmet access pattern enough to justify its costs. It does not equate flexible schemas with automatic simplicity, or distribution with guaranteed speed.

### Consistency, freshness and distributed alternatives

The supplied **DE04 Learning Path, Topic 12** (PDF pages 58-60 (reference retained in working project or supplied separately)) explains CAP as a constraint on distributed systems during communication failures. Its printed chapter heading is **13. CAP, and what consistency costs**. The three terms describe different promises:

| CAP property | Meaning |
| --- | --- |
| **Consistency (C)** | Every reader sees the latest completed write in the distributed system. More precisely, operations behave as though they occurred against one up-to-date copy in an order that respects completed operations. A read started after a successful write cannot return the value that write replaced. Concurrent operations must also fit a consistent order. This strong guarantee is called linearizability. |
| **Availability (A)** | Every request reaching a non-failed node eventually receives a successful response rather than being refused because another node cannot be reached. Returning an error or rejecting the operation does not satisfy CAP availability. This is a request-handling guarantee, not a claim about a particular latency target or annual uptime percentage. |
| **Partition tolerance (P)** | The distributed system continues operating despite communication failures that prevent groups of nodes from exchanging messages. Surviving nodes must handle the split according to a defined policy; this does not promise that every operation will succeed on every side. |

**Why the trade-off occurs.** Consider two hypothetical reporting replicas, A and B, which cannot communicate. A accepts and acknowledges an updated report value. B then receives a read but cannot learn whether A has accepted that write. If B returns its older value, the system remains responsive but violates strong consistency. To preserve consistency, the system must prevent that stale response, for example by refusing the read on B until it can safely establish the current state. Alternatively, it could refuse the write on A while coordination is unavailable. In either case, some requests lose availability. Waiting indefinitely for communication to recover also cannot guarantee a response while the partition persists.

A distributed system therefore cannot guarantee both strong consistency and availability for all affected operations during a network partition. The trade-off arises when communication breaks; it is not a rule that a database permanently selects any two properties in normal operation. Replication settings and routing determine which operations a particular deployment permits during the failure. This example is architectural reasoning, not a description of replicas deployed in this project.

**Eventual consistency.** A system can accept a write before all replicas receive it. Until propagation catches up, a reader using another replica may temporarily see an older value. If communication recovers, updates are delivered and conflicts are resolved, replicas eventually converge once further updates stop. For example, a hypothetical asynchronously updated report copy could still show the previous revenue total after another copy has acknowledged a newer total. Eventual consistency alone gives no fixed bound on that delay; a continuing partition can prolong it. NoSQL families are not uniformly eventually consistent, and replication lag can also arise in relational deployments.

**CAP consistency versus ACID consistency.** CAP consistency concerns whether clients observe operations as one up-to-date distributed copy. ACID consistency concerns whether a transaction preserves the database's declared rules, such as keys, valid relationships and CHECK constraints. Atomic publication is the A in ACID: changes commit together or roll back together. A valid committed transaction can preserve all declared rules while a lagging replica still returns an older committed result. Conversely, agreement between replicas does not prove that every required business rule was declared and enforced. Transaction isolation may also intentionally preserve an earlier read snapshot; ACID compliance alone does not promise that every read sees the latest write.

**Application to HealthTech.** The current `healthtech` and `healthtech_reporting` databases run within one PostgreSQL instance, not on independent database replicas. That instance cannot suffer a communication partition between copies of its own reporting database, so the implementation does not face this replica-level CAP choice. It still has server-failure, client-network, availability and shared-resource risks. The separate source and target connections, read-only source snapshot and atomic reporting transaction address extraction and publication correctness. Daily reporting delay is scheduled extraction lag, not eventual consistency between database replicas. PostgreSQL remains the implemented reporting database and the recommendation is unchanged.

If HealthTech later introduced database replicas on separate nodes, the issue would become relevant when those nodes could not communicate. An asynchronously updated reporting replica could return an older publication; a policy requiring the latest acknowledged publication might instead reject reads on an isolated replica or refuse writes that cannot obtain the required acknowledgements. Failover and any writable-replica design would also need to prevent incompatible accepted histories. The required transaction scope, replica read/write settings, routing and partition behaviour would need explicit evaluation for that workload. These are conditions to assess if a distributed design is proposed, not infrastructure introduced or recommended by this note.

A replaceable report cache may tolerate agreed, visible staleness, while session revocation may need stricter freshness. Neither permits silently mixing report publications. This evaluation remains about reporting storage; it does not propose moving or modifying the source clinical system.

## 8. Engineering conclusion and remaining information gaps

**Retain PostgreSQL as the implemented reporting database.** The current data is highly related, the required queries cross entity and time boundaries, financial measures have independent grains, and publication must keep multiple structures consistent. The existing implementation addresses those needs and has recorded correctness and two-scale performance evidence. Replacing it with documents, key-value pairs, wide-column tables or a graph has no demonstrated benefit for the present reports.

| Family | Relevance | Current engineering conclusion |
| --- | --- | --- |
| Document | Future variable forms, integration payloads or whole-record views. | Potential auxiliary fit; no case for replacing the current relational reporting layer. |
| Key-value | Future portal sessions and repeated serialized report outputs. | Credible supporting uses; no present workload evidence requiring another service. |
| Wide-column | Future high-volume, partition-oriented telemetry or append-only events. | Unnecessary for the current batch reporting workload. |
| Graph | Future multi-step clinical/referral or terminology exploration. | Relevant to a different question; unnecessary for current code-pair frequency reporting. |

Topic 11 also identifies append-only audit logs as a possible non-relational use. That is a workload category, not a complete design: authoritative logging would need durable retention, ordering/provenance and controlled updates. An expiring report cache would not satisfy those needs. Existing refresh logs are evidence of operations, not an implemented distributed audit store.

The following gaps limit stronger conclusions:

- No NoSQL implementation, migration experiment or benchmark exists in the reviewed project evidence. There are no verified NoSQL latency, cost or capacity comparisons.
- Session traffic, report-request concurrency, payload sizes, cache hit rates and acceptable cache staleness are unspecified. Benefits from those auxiliary stores remain conditional.
- No device-ingestion, flexible-form or graph-traversal requirement has been established. These examples illustrate fit rather than new project scope.
- Numerical reporting latency acceptance is unconfirmed. Saved medians do not measure total refresh cost, high-concurrency behaviour or future aggregate-cardinality growth; the Phase 7 report records further methodology and assessment gaps.
- Provider history remains observed history, not reconstructed employment history. DDL temporal-enforcement limits and adopted business assumptions remain relevant under every storage model.
- Some architecture documents retain Phase 3/4 preparation wording, and `project_progress.md` still identifies Phase 7 as next. Later SQL/code and saved Phase 6/7 reports provide the implementation evidence used here. Status inconsistencies were not edited as part of this task.
- The supplied phase plan and local README use different phase numbering. This document follows the user's current Phase 8 Task 2 scope. The later storage recommendation memo remains a separate deliverable.

This note covers all four families, the six requested comparison criteria, the actual HealthTech structures, genuine conditional NoSQL workloads, and an evidence-qualified engineering conclusion. It satisfies the **Task 2 NoSQL comparison requirements**; it does not claim completion of the separate storage recommendation memo or all Phase 8 work.

## 9. Sources and references

### Supplied learning and assessment material

- DE04 Learning Path / Learning Path, AmaliTech Moodle (reference retained in working project or supplied separately): Topic 11, **PDF pages 55-57**, printed chapter 12, provides the four-family definitions, access-pattern criteria, query-first modelling and supporting-workload examples. Topic 12, **pages 58-60**, provides consistency/CAP context. Local PDF text was read and Topic 11 pages were visually inspected. This is a local source path and may need relocation when the project is packaged.
- HealthTech Analytics lab brief (reference retained in working project or supplied separately): decision-note requirements specify 3-6 ADRs plus NoSQL reasoning about document/key-value workloads and why the remainder stays relational.
- HealthTech Reporting Layer Lab Phase Plan (reference retained in working project or supplied separately): its Phase 8 decision-note section requests justified choices, genuine supporting NoSQL uses, consistency reasoning and disclosure of unverified claims. Its numbering differs from the local implementation sequence.
- Topic 11 links MongoDB's NoSQL overview and Ilya Katsov's *NoSQL Data Modeling Techniques*. They are identified here as readings listed by the supplied material; their complete external content and embedded videos are not claimed as reviewed. Product-specific checks below use primary documentation instead.

### Internal project documents and implementation

- README (reference retained in working project or supplied separately): project context and local roadmap.
- [Architecture overview](../../../02_reporting_layer/docs/architecture/architecture_overview.md), [reporting model](../../../02_reporting_layer/docs/architecture/reporting_model.md), [reporting ERD](../../../02_reporting_layer/docs/architecture/reporting_erd.md), [business requirements](../../../02_reporting_layer/docs/architecture/business_requirements.md), [grain definitions](../../../02_reporting_layer/docs/architecture/grain_definition.md), [bridge design](../../../02_reporting_layer/docs/architecture/bridge_design.md), [provider history design](../../../02_reporting_layer/docs/architecture/provider_history_design.md), [history recoverability](../../../01_written_diagnosis/docs/architecture/provider_history_recoverability.md) and [refresh design](../../../02_reporting_layer/docs/architecture/refresh_design.md).
- Accepted [ADR-001](../adrs/ADR-001-reporting-database.md), [ADR-002](../adrs/ADR-002-separate-encounter-and-billing-facts.md), [ADR-003](../adrs/ADR-003-diagnosis-procedure-bridges.md), [ADR-004](../adrs/ADR-004-provider-department-history.md), [ADR-005](../adrs/ADR-005-precomputed-reporting-summaries.md) and [ADR-006](../adrs/ADR-006-refresh-concurrency.md).
- [Reporting DDL](../../../02_reporting_layer/sql/04_reporting_ddl/), particularly fact/bridge/summary definitions and `07_add_constraints_indexes.sql`; [transform_and_load.sql](../../../02_reporting_layer/sql/05_data_loading/transform_and_load.sql); [refresh_reporting.py](../../../02_reporting_layer/scripts/refresh_reporting.py); and the four [reporting SELECTs](../../../02_reporting_layer/sql/07_reporting_queries/). These were read, not executed.
- [Phase 6 final summary](../../../02_reporting_layer/results/validation/phase6_final_summary.md): recorded report reconciliation, mapping, billing integrity and history limitations.
- [Phase 7 final performance report](../../../02_reporting_layer/results/performance/phase7_final_performance_report.md), [execution-plan analysis](../../../02_reporting_layer/results/performance/phase7_execution_plan_analysis.md) and [optimization decisions](../../../02_reporting_layer/results/performance/phase7_optimization_decisions.md): saved PostgreSQL evidence, limitations and supporting interpretation. No measurements were rerun.
- Project progress (reference retained in working project or supplied separately): historical completion record and known status-wording gap.

### Primary technical references

Accessed 2026-12-04. These support capability descriptions, not product-selection or benchmark claims:

- MongoDB: [data modelling best practices](https://www.mongodb.com/docs/manual/data-modeling/best-practices/) and [atomicity and transactions](https://www.mongodb.com/docs/manual/core/write-operations-atomicity/).
- Redis: [use cases](https://redis.io/docs/latest/develop/use-cases/), [EXPIRE](https://redis.io/docs/latest/commands/expire/) and [cache-aside](https://redis.io/docs/latest/develop/use-cases/cache-aside/).
- Apache Cassandra: [data modelling introduction, version 3.11](https://cassandra.apache.org/doc/3.11/cassandra/data_modeling/intro.html), used for model concepts, and [replication/tunable consistency](https://cassandra.apache.org/doc/stable/cassandra/architecture/dynamo).
- Neo4j: [graph database concepts](https://neo4j.com/docs/getting-started/appendix/graphdb-concepts/) and [database transactions](https://neo4j.com/docs/operations-manual/current/database-internals/transaction-management/).
- PostgreSQL 16: [JSON types](https://www.postgresql.org/docs/16/datatype-json.html). JSON capability is discussed as an option; it is not a claim that the reporting schema currently stores these workloads in JSON.
