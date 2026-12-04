# HealthTech Analytics - Storage Recommendation

**To:** Dr. Efua Mensah, Director of Clinical Informatics  
**Date:** 2026-12-04 UTC  
**Subject:** Retaining PostgreSQL for leadership reporting

## 1. The recommendation first

**Retain the existing PostgreSQL reporting database and its pre-computed reports; do not replace it with a NoSQL database for the current requirements.** Keep the clinical source unchanged and consider any future session, cache or document store as a separate, justified supporting service, subject to the brief's restriction on new products this year.

## 2. The data and business questions

HealthTech's patient encounters connect to providers, specialties, diagnoses, procedures and billing; one encounter can have several diagnoses, procedures and bills. Leadership needs monthly activity and distinct patient counts, common diagnosis-procedure combinations, readmission rates and monthly specialty charges and payments. These questions combine records across patients, dates and specialties, and future follow-up questions may require different combinations of the same information.

## 3. Why the recommendation makes sense

The existing reporting model keeps one encounter record per encounter and one billing record per bill. Separate lists of diagnosis and procedure associations prevent repeated codes from inflating encounter counts, while keeping billing out of those combinations protects financial totals. Observed provider department changes are retained as dated versions. This structure preserves the detail needed to explain and reconcile a report rather than storing only its final answer.

The reporting database, `healthtech_reporting.reporting`, already stores summaries for all four reports. The [Phase 7 final performance report](../../../02_reporting_layer/results/performance/phase7_final_performance_report.md) records the following median warm query times, each based on five repeated executions after warming the database. The default dataset is factor **4x**; factor **12x** is three times that default:

- **Specialty activity:** 3.755 ms at 4x; 4.119 ms at 12x.
- **Diagnosis-procedure combinations:** 2.209 ms at 4x; 3.233 ms at 12x.
- **Readmission rates:** 0.676 ms at 4x; 0.611 ms at 12x.
- **Monthly specialty revenue:** 2.174 ms at 4x; 1.836 ms at 12x.

For context, the original PostgreSQL clinical queries at 12x took 13,505.108, 31,652.584, 33,520.093 and 6,553.990 ms respectively. This is evidence for the reporting architecture, **not evidence that PostgreSQL outperforms MongoDB**. The [execution-plan analysis](../../../02_reporting_layer/results/performance/phase7_execution_plan_analysis.md) explains the improvement: report requests read small stored summaries and descriptive tables, avoiding the large detail scans, combinations and calculations performed by the original queries. The work has moved into refreshes; it has not disappeared.

The implemented refresh reads a consistent source snapshot without writing to the clinical database, prevents cooperating refresh jobs from overlapping, and publishes reporting data and its refresh timestamp together. Failed publication preserves the previous committed results. Reports presented together should be read from one consistent database snapshot. The documented schedule is daily at 02:00 UTC; that time remains an engineering assumption, not a verified quiet period or proof that scheduling is deployed.

**Retaining PostgreSQL has costs:** extra detail and summary tables, indexes, provider-history storage, full extraction and recalculation, validation, backups and a named person responsible for refresh failures and stale reports. Reports reflect the last successful extraction rather than live clinical changes. Both databases share the same server resources, so separation does not eliminate competition with clinical work. Total operating costs and savings have not been priced.

**Migrating has additional cost and risk:** redesigning relationships, rewriting loads and reports, transferring data, revalidating counts and money, training staff, and planning a reversible transition. A document model would still need to handle separate billing records, cross-encounter readmissions and shared provider history. Another service adds administration and synchronization responsibilities without a demonstrated benefit for these questions.

**Action:** continue with the current reporting model, queries and indexes. Assign a reporting/DBA owner for refresh outcomes, freshness and capacity; agree with leadership on acceptable report response time and maximum data age. Reconsider storage only if a defined workload cannot meet those agreed needs at an acceptable operating cost, and an alternative demonstrates a sufficient benefit to justify migration. This recommendation requires no new infrastructure.

## 4. Where NoSQL does fit

These are future possibilities, not implemented services or current procurement requests:

- **Session state:** a key-value store could hold temporary login sessions and selected filters for a future reporting portal. Expiry and access revocation would need explicit rules.
- **Cached report outputs:** a key-value store could reuse a prepared response for repeated identical requests if measured application traffic justifies it. Outputs must identify their reporting publication and access permissions, expire or be invalidated safely, and fall back to PostgreSQL when absent. The current summaries already avoid repeated analytical calculations.
- **Flexible documents:** a document store could suit variable questionnaires or imported forms usually retrieved as whole records. Occasional variable fields may also fit PostgreSQL's existing JSON capabilities; they do not automatically require another product.

These workloads concern temporary state, repeated delivery or document shape. They do not replace the connected, reconciled encounter and billing records that underpin leadership reporting. Any supporting store would need a specific requirement, an owner and an agreed cost before adoption.

## 5. What could not be verified

- **No comparative NoSQL benchmarks:** no NoSQL database was benchmarked. No speed, scalability or cost superiority over MongoDB or another alternative is established.
- **No confirmed numerical latency budget:** the observed timings are not proof of compliance with an agreed service target. They measure local query execution, not complete portal response time or simultaneous-user performance.
- **Unknown future workloads:** request volumes, new reports, document sizes and freshness needs are unspecified. The two tested scales retain the same number of summary groups; new dates, specialties or codes could enlarge those summaries. Five warm samples and the provisional measurement procedure do not establish every future operating condition. A separate indexes-only clinical comparison remains untested.
- **Provider-history limits:** historical encounters predate the first observed provider assignment snapshot. Recorded encounter departments are retained, but complete assignment periods cannot be reconstructed reliably; daily snapshots may also miss changes between observations. Some history rules rely on refresh validation rather than complete database enforcement. Changing storage cannot supply missing evidence.
- **Other uncertainties:** refresh-window suitability, concurrent clinical impact, recovery objectives and total operating cost are not established by the query timings. The adopted readmission measure is not verified as a regulatory penalty calculation, and billed charges and recorded payments are not a confirmed accounting definition of recognized revenue.

The current architecture uses one PostgreSQL instance, so communication failures between independent database replicas are not a present storage trade-off. If replicas were introduced later, their failure policy would need to specify whether isolated copies refuse operations or may answer with older information. That is a future design question, not a reason to migrate the clinical system or add infrastructure now.

**Evidence and guidance consulted**

- [NoSQL evaluation, including the CAP explanation](../design_notes/nosql_evaluation.md); [architecture overview](../../../02_reporting_layer/docs/architecture/architecture_overview.md); [reporting model](../../../02_reporting_layer/docs/architecture/reporting_model.md); [refresh design](../../../02_reporting_layer/docs/architecture/refresh_design.md). Architecture records establish accepted design; the later saved implementation and performance evidence supports the operational statements above.
- Six accepted decisions: [ADR-001, database separation](../adrs/ADR-001-reporting-database.md); [ADR-002, separate facts](../adrs/ADR-002-separate-encounter-and-billing-facts.md); [ADR-003, clinical associations](../adrs/ADR-003-diagnosis-procedure-bridges.md); [ADR-004, observed history](../adrs/ADR-004-provider-department-history.md); [ADR-005, summaries](../adrs/ADR-005-precomputed-reporting-summaries.md); [ADR-006, refresh coordination](../adrs/ADR-006-refresh-concurrency.md).
- Saved Phase 7 performance and execution-plan reports linked above. Their measurements and limitations are reused; no tests were repeated for this memo.
- Supplied DE04 lab brief (reference retained in working project or supplied separately) and DE04 Learning Path (reference retained in working project or supplied separately): Topic 11, PDF pages 55-57; Topic 12, pages 58-60; and its five-part memo guidance, pages 61-63, printed section 13.1. These assessment sources are local files outside the repository.
