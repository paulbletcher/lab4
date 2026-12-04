"""Independent report correctness comparison, not a performance benchmark.

Run with explicit --factor 4 or --factor 12. Only the fixed benchmark pair is
accessible. Reuses credentials/connection setup, never refresh. Evidence contains
aggregate differences only; complete results stay in memory.
"""

import argparse
from collections import defaultdict
from datetime import date, datetime, timezone
from decimal import Decimal, ROUND_HALF_UP, localcontext
import hashlib
import json
from pathlib import Path
import re
import sys
import time

if __package__:
    from . import refresh_reporting as refresh
else:
    import refresh_reporting as refresh


ROOT = Path(__file__).resolve().parents[1]
REPORTS = ("specialty_activity", "diagnosis_procedure_combinations",
           "readmission_rates", "monthly_specialty_revenue")
METRICS = {
    REPORTS[0]: ("encounter_count", "distinct_patient_count"),
    REPORTS[1]: ("encounter_count",),
    REPORTS[2]: ("eligible_discharges", "readmitted_discharges", "readmission_rate_pct"),
    REPORTS[3]: ("billing_record_count", "total_charges", "total_paid", "charge_payment_difference"),
}
PAIRS = {4: ("healthtech_bench_4", "healthtech_reporting_4"),
         12: ("healthtech_bench_12", "healthtech_reporting_12")}

# Phase 6's independent aggregation, directly at normalized reporting grain.
# btrim's default removes spaces only; usable recorded values are never trimmed.
VALID_PATIENT_SQL = """
SELECT date_trunc('month', e.admission_date)::date AS encounter_month,
       s.specialty_id,
       CASE WHEN btrim(e.visit_type) <> '' THEN e.visit_type END AS visit_type,
       count(*) AS encounter_count,
       count(DISTINCT e.patient_id) AS raw_distinct_patient_count,
       count(DISTINCT p.patient_id) AS distinct_patient_count,
       count(*) FILTER (WHERE p.patient_id IS NULL) AS unresolved_patient_encounters
FROM clinical.encounters e
LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
LEFT JOIN clinical.patients p ON p.patient_id = e.patient_id
GROUP BY 1, 2, 3;
"""
BLANK_CODES_SQL = """
SELECT 'diagnoses' AS record_type, count(*) FILTER
       (WHERE icd10_code IS NOT NULL AND btrim(icd10_code) = '') AS blank_code_rows
FROM clinical.diagnoses
UNION ALL
SELECT 'procedures', count(*) FILTER
       (WHERE cpt_code IS NOT NULL AND btrim(cpt_code) = '')
FROM clinical.procedures;
"""
SESSION_SQL = """
SELECT current_database() AS database,
       current_setting('transaction_read_only') AS transaction_read_only,
       current_setting('default_transaction_read_only') AS default_transaction_read_only,
       current_setting('transaction_isolation') AS isolation,
       current_setting('server_version') AS server_version,
       pg_current_snapshot()::text AS snapshot,
       pg_current_xact_id_if_assigned()::text AS assigned_transaction_id,
       clock_timestamp() AS captured_at_utc;
"""


class ValidationError(Exception):
    """Fixed non-sensitive error labels only."""


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def database_pair(factor):
    if factor not in PAIRS:
        raise ValidationError("unapproved_factor")
    pair = PAIRS[factor]
    refresh.validate_database_pair(*pair)
    return pair


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def extract_statement(text, *, wrapped=False):
    """Fail-closed SQL subset matching the eight existing report files.

    Mask comments/ordinary literals for inspection, preserving offsets so the
    returned statement is unchanged. No psql commands, variable expansion,
    dollar/identifier quoting, block comments or arbitrary routines.
    """
    masked = re.sub(r"--[^\r\n]*|'(?:''|[^'\\])*'",
                    lambda m: re.sub(r"[^\r\n]", " ", m[0]), text)
    match = re.fullmatch(
        r"\s*(?P<opening>BEGIN\s+TRANSACTION\s+READ\s+ONLY\s*;)"
        r"(?P<body>.*?)\b(?P<closing>COMMIT\s*;)\s*",
        masked, re.I | re.S)
    if match:
        outside = text[:match.start("opening")] + text[match.end("closing"):]
        if re.sub(r"--[^\r\n]*", "", outside).strip():
            raise ValidationError("unexpected_text_outside_wrapper")
        body = text[match.start("body"):match.end("body")]
        check = match["body"].strip()
    elif wrapped:
        raise ValidationError("unsupported_transaction_wrapper")
    else:
        body, check = text, masked.strip()
    forbidden = (
        r"\b(INSERT|UPDATE|DELETE|MERGE|CREATE|ALTER|DROP|TRUNCATE|COPY|CALL|DO|"
        r"SET|RESET|INTO|BEGIN|COMMIT|END|ROLLBACK|ABORT|START|SAVEPOINT|RELEASE|"
        r"GRANT|REVOKE|VACUUM|ANALYZE|EXPLAIN|EXECUTE|PREPARE|DEALLOCATE|"
        r"DISCARD|LOAD|IMPORT|REFRESH|REINDEX|CLUSTER|LOCK|SHARE|LISTEN|UNLISTEN|"
        r"NOTIFY|CHECKPOINT|COMMENT|SECURITY|REASSIGN)\b"
    )
    if (not re.match(r"(SELECT|WITH)\b", check, re.I)
            or not check.endswith(";") or check.count(";") != 1
            or not re.fullmatch(r"[\sA-Za-z0-9_.,()*+/%<>=!|&^~:;\-]+", check)
            or re.search(r"/\*|\*/|(?<!:):(?!:)", check)
            or re.search(forbidden, check, re.I)
            or re.search(r"\b[A-Za-z_]\w*\s*\.\s*[A-Za-z_]\w*\s*\(", check)):
        raise ValidationError("unsafe_or_multiple_statements")
    allowed = {"COUNT", "SUM", "MAX", "DATE_TRUNC", "ROUND", "NULLIF", "AS", "IN", "EXISTS"}
    if any(name.upper() not in allowed
           for name in re.findall(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*\(", check)):
        raise ValidationError("unsupported_sql_function")
    return body


def sql_blank(value):
    """Match Phase 6 / PostgreSQL btrim(value) = '', including NULL."""
    return value is None or value.strip(" ") == ""


def normalize_visit_type(value):
    return None if sql_blank(value) else value


def normalize_specialty(value, valid_specialties):
    return value if value in valid_specialties else None


def sql_sum(values):
    """SQL SUM: ignore NULL inputs, return NULL for an empty/all-NULL set."""
    present = [value for value in values if value is not None]
    with localcontext() as context:
        context.prec = 80
        return sum(present) if present else None


def subtract(left, right):
    if left is None or right is None:
        return None
    with localcontext() as context:
        context.prec = 80
        return left - right


def percentage(readmitted, eligible):
    if eligible in (None, 0) or readmitted is None:
        return None
    with localcontext() as context:
        context.prec = 80
        return (Decimal(readmitted) * 100 / Decimal(eligible)).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP)


def compare_groups(source, reporting, metric_names):
    """Rows are (business-key tuple, metric tuple); duplicates always fail."""
    indexes = []
    for rows in (source, reporting):
        index = defaultdict(list)
        for key, values in rows:
            if len(values) != len(metric_names):
                raise ValidationError("unexpected_metric_shape")
            index[key].append(values)
        indexes.append(index)
    left, right = indexes
    missing, extra = set(left) - set(right), set(right) - set(left)
    duplicates = [
        [{"business_key": key, "rows": len(values)} for key, values in sorted(index.items(), key=repr)
         if len(values) > 1] for index in indexes
    ]
    differences, exact = [], 0
    for key in sorted(set(left) & set(right), key=repr):
        if len(left[key]) != 1 or len(right[key]) != 1:
            continue
        values = {}
        for name, expected, actual in zip(metric_names, left[key][0], right[key][0]):
            if expected != actual:
                values[name] = {"source": expected, "reporting": actual,
                                "reporting_minus_source": subtract(actual, expected)}
        if values:
            differences.append({"business_key": key, "metrics": values})
        else:
            exact += 1
    result = dict(source_groups=len(left), reporting_groups=len(right), exact_groups=exact,
                  different_groups=len(differences), missing_groups=len(missing),
                  extra_groups=len(extra), source_duplicate_groups=len(duplicates[0]),
                  reporting_duplicate_groups=len(duplicates[1]),
                  metric_differences=differences,
                  missing_business_keys=sorted(missing, key=repr),
                  extra_business_keys=sorted(extra, key=repr),
                  source_duplicates=duplicates[0], reporting_duplicates=duplicates[1])
    result["status"] = "FAIL" if any((differences, missing, extra, *duplicates)) else "PASS"
    return result


def original_key(report, row):
    if report == REPORTS[0]:
        return (row["encounter_month"], row["specialty_id"], row["visit_type"])
    if report == REPORTS[1]:
        return (row["icd10_code"], row["cpt_code"])
    if report == REPORTS[2]:
        return (row["specialty_id"],)
    return (row["billing_month"], row["specialty_id"])


def merge_source_readmissions(rows, valid_specialties):
    groups = defaultdict(list)
    for row in rows:
        groups[(normalize_specialty(row["specialty_id"], valid_specialties),)].append(row)
    result = []
    for key, members in groups.items():
        eligible = sql_sum(row["eligible_discharges"] for row in members)
        readmitted = sql_sum(row["readmitted_discharges"] for row in members)
        result.append((key, (eligible, readmitted, percentage(readmitted, eligible))))
    return result


def revenue_metrics(count, charges, paid):
    if any(value is not None and not isinstance(value, Decimal) for value in (charges, paid)):
        raise ValidationError("monetary_values_must_be_decimal")
    return (count, charges, paid, subtract(charges, paid))


def merge_source_revenue(rows, valid_specialties):
    groups = defaultdict(list)
    for row in rows:
        key = (row["billing_month"], normalize_specialty(row["specialty_id"], valid_specialties))
        groups[key].append(row)
    return [(key, revenue_metrics(
        sql_sum(row["billing_record_count"] for row in members),
        sql_sum(row["total_charges"] for row in members),
        sql_sum(row["total_paid"] for row in members))) for key, members in groups.items()]


def normalize_reporting(report, rows):
    result = []
    for row in rows:
        if report == REPORTS[0]:
            key = (row["encounter_month"], row["specialty_id"], normalize_visit_type(row["visit_type"]))
        elif report == REPORTS[1]:
            key = (row["icd10_code"], row["cpt_code"])
        elif report == REPORTS[2]:
            key = (row["specialty_id"],)
        else:
            key = (row["billing_month"], row["specialty_id"])
        metrics = (revenue_metrics(row["billing_record_count"], row["total_charges"], row["total_paid"])
                   if report == REPORTS[3] else tuple(row[name] for name in METRICS[report]))
        result.append((key, metrics))
    return result


def compare_reports(source, reporting, valid_specialties, companion, blank_codes):
    comparisons, diagnostics = {}, {}
    for report in REPORTS:
        raw = source[report]
        # Detect duplicates before legitimate unknown-member merges.
        raw_index = compare_groups([(original_key(report, row), ()) for row in raw], [], ())
        raw_duplicates = raw_index["source_duplicates"]
        formula_errors = []
        if report == REPORTS[0]:
            expected = [((row["encounter_month"], row["specialty_id"], row["visit_type"]),
                         (row["encounter_count"], row["distinct_patient_count"])) for row in companion]
            baseline_counts = defaultdict(int)
            baseline_members = defaultdict(list)
            for row in raw:
                key = (row["encounter_month"], normalize_specialty(row["specialty_id"], valid_specialties),
                       normalize_visit_type(row["visit_type"]))
                baseline_counts[key] += row["encounter_count"]
                baseline_members[key].append(row)
            encounter_check = compare_groups(
                [(key, (count,)) for key, count in baseline_counts.items()],
                [(key, (values[0],)) for key, values in expected], ("encounter_count",))
            patient_differences = [
                {"business_key": (row["encounter_month"], row["specialty_id"], row["visit_type"]),
                 "raw_patients": row["raw_distinct_patient_count"],
                 "valid_patients": row["distinct_patient_count"],
                 "valid_minus_raw": row["distinct_patient_count"] - row["raw_distinct_patient_count"]}
                for row in companion if row["raw_distinct_patient_count"] != row["distinct_patient_count"]
            ]
            unmerged_raw_errors = [
                {"business_key": (row["encounter_month"], row["specialty_id"], row["visit_type"]),
                 "baseline_raw_patients": members[0]["distinct_patient_count"],
                 "independent_raw_patients": row["raw_distinct_patient_count"]}
                for row in companion
                if len(members := baseline_members[(row["encounter_month"], row["specialty_id"], row["visit_type"])]) == 1
                and members[0]["distinct_patient_count"] != row["raw_distinct_patient_count"]
            ]
            diagnostics["activity"] = {
                "baseline_encounter_reconciliation": encounter_check,
                "original_baseline_raw_patient_cell_sum": sum(row["distinct_patient_count"] for row in raw),
                "normalized_groups_merging_original_groups": sum(len(rows) > 1 for rows in baseline_members.values()),
                "unmerged_baseline_raw_patient_mismatches": unmerged_raw_errors,
                "raw_vs_valid_different_groups": len(patient_differences),
                "raw_vs_valid_differences": patient_differences,
                "raw_patient_report_cell_sum": sum(row["raw_distinct_patient_count"] for row in companion),
                "valid_patient_report_cell_sum": sum(row["distinct_patient_count"] for row in companion),
                "unresolved_patient_encounters": sum(row["unresolved_patient_encounters"] for row in companion),
                "note": "Cell sums are not network-wide distinct patients; no distinct counts were summed to merge groups.",
            }
        elif report == REPORTS[1]:
            excluded = [row for row in raw if sql_blank(row["icd10_code"]) or sql_blank(row["cpt_code"])]
            expected = [(original_key(report, row), (row["encounter_count"],)) for row in raw
                        if not sql_blank(row["icd10_code"]) and not sql_blank(row["cpt_code"])]
            diagnostics["code_exclusions"] = {
                "source_blank_code_rows": blank_codes, "excluded_baseline_groups": len(excluded),
                "excluded_groups": [{"business_key": original_key(report, row), "encounter_count": row["encounter_count"]}
                                    for row in excluded],
                "note": "Blank-code exclusions match Phase 6 btrim rules; original usable code formatting is preserved.",
            }
        elif report == REPORTS[2]:
            expected = merge_source_readmissions(raw, valid_specialties)
            for row in raw:
                calculated = percentage(row["readmitted_discharges"], row["eligible_discharges"])
                if calculated != row["readmission_rate_pct"]:
                    formula_errors.append({"business_key": original_key(report, row),
                                           "source": row["readmission_rate_pct"], "calculated": calculated})
        else:
            expected = merge_source_revenue(raw, valid_specialties)
            for row in raw:
                calculated = subtract(row["total_charges"], row["total_paid"])
                if calculated != row["charge_payment_difference"]:
                    formula_errors.append({"business_key": original_key(report, row),
                                           "source": row["charge_payment_difference"], "calculated": calculated})
        result = compare_groups(expected, normalize_reporting(report, reporting[report]), METRICS[report])
        result.update(source_original_duplicate_groups=len(raw_duplicates), source_original_duplicates=raw_duplicates,
                      source_formula_errors=formula_errors, metrics=METRICS[report])
        if (raw_duplicates or formula_errors or (report == REPORTS[0]
                and (encounter_check["status"] != "PASS" or unmerged_raw_errors))):
            result["status"] = "FAIL"
        comparisons[report] = result
    return comparisons, diagnostics


def fetch_rows(connection, statement, parameters=None):
    with connection.cursor() as cursor:
        cursor.execute(statement, parameters)
        names = [column.name for column in cursor.description]
        return [dict(zip(names, row)) for row in cursor.fetchall()]


def session_metadata(connection, expected):
    metadata = fetch_rows(connection, SESSION_SQL)[0]
    if (metadata["database"] != expected or metadata["transaction_read_only"] != "on"
            or metadata["default_transaction_read_only"] != "on"
            or metadata["isolation"] != "repeatable read"
            or metadata["assigned_transaction_id"] is not None):
        raise ValidationError("database_identity_or_readonly_guard")
    return metadata


def load_queries():
    queries, hashes = {}, {}
    for layer, directory in (("source", "02_baseline_queries"), ("reporting", "07_reporting_queries")):
        queries[layer] = {}
        for report in REPORTS:
            path = ROOT / "sql" / directory / f"{report}.sql"
            content = path.read_bytes()
            hashes[path.relative_to(ROOT).as_posix()] = hashlib.sha256(content).hexdigest()
            queries[layer][report] = extract_statement(content.decode("utf-8-sig"), wrapped=layer == "source")
    return queries, hashes


def json_value(value):
    if isinstance(value, Decimal):
        return str(value)
    if isinstance(value, (date, datetime)):
        return value.isoformat()
    raise TypeError("unsupported_evidence_type")


def markdown_summary(evidence):
    lines = [
        f"# Phase 7: {evidence['factor']}x reporting correctness comparison",
        "", f"Final result: **{evidence['status']}**. Execution: {evidence['execution_status']}.",
        "", "## Objective and scope", "",
        "Independent aggregate comparison using the existing four baseline and four reporting SELECTs. "
        "This is correctness validation, not a performance benchmark. No Phase 6 suites or refresh ran.",
        "", f"Started UTC: {evidence['started_at_utc']}. Completed UTC: {evidence['completed_at_utc']}.",
        f"Endpoint: {evidence['endpoint']}. Factor: {evidence['factor']}.",
        "", "## Database identities and snapshots", "",
        "| Role | Database | PostgreSQL | Read only / default read only | Isolation | Snapshot | Assigned XID |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for role, metadata in evidence.get("sessions", {}).items():
        start = metadata["start"]
        lines.append(f"| {role} | {start['database']} | {start['server_version']} | "
                     f"{start['transaction_read_only']} / {start['default_transaction_read_only']} | "
                     f"{start['isolation']} | {start['snapshot']} | {start['assigned_transaction_id']} |")
    lines += ["", "One consistent REPEATABLE READ snapshot per database covers all four reports and supplementary "
              "SELECTs. Statements ran sequentially. Separate database transactions cannot share an atomic "
              "cross-database snapshot; matching snapshot identifiers do not establish atomicity or freshness "
              "relative to publication.",
              "", "Publication metadata: " + json.dumps(evidence.get("publication_metadata"), default=json_value) + ".",
              "", "## Methodology", "",
              "- Compare the union of normalized business keys; ignore ordering, surrogate keys and descriptions.",
              "- Missing/unmatched source specialties map to NULL (the reporting unknown member). Unknown months remain NULL.",
              "- NULL/space-only visit types map to unknown using Phase 6 btrim semantics. Preserve every usable value exactly.",
              "- Activity: calculate distinct valid patients directly with a source patients LEFT JOIN at normalized grain. "
              "Compare original baseline encounter counts separately. Never add distinct counts across merged groups.",
              "- Combinations: compare original ICD-10/CPT values and distinct encounter counts; exclude blank codes under the adopted rules.",
              "- Readmission: reuse the original valid-patient/date, complete-observation and day-1–30 return calculation. "
              "Merge source numerators/denominators by original specialty and recalculate percentages with two-place Decimal rounding.",
              "- Revenue: use billing month, retain orphan bills and negatives, merge charges/payments separately using SQL SUM NULL semantics, "
              "then derive charge-payment difference. NULL never becomes zero.",
              "- Detect duplicate raw source and normalized business keys separately. Counts and Decimal metrics compare exactly.",
              "", "## Report results", "",
              "| Report | Source groups | Reporting groups | Exact groups | Different groups | Missing groups | Extra groups | Result |",
              "| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |"]
    for report, result in evidence.get("comparisons", {}).items():
        cells = [result[key] for key in ("source_groups", "reporting_groups", "exact_groups",
                                        "different_groups", "missing_groups", "extra_groups", "status")]
        lines.append("| " + " | ".join(map(str, [report, *cells])) + " |")
    lines += ["", "Duplicate and formula checks, exact metric differences, missing/extra keys, all eight query hashes, "
              "and per-query fetched row counts are recorded in the companion JSON. No complete result sets are exported.",
              "", "## Expected business-rule differences", ""]
    diagnostic = evidence.get("diagnostics", {})
    if "activity" in diagnostic:
        activity = diagnostic["activity"]
        lines.append(f"Raw-versus-valid patients differ in {activity['raw_vs_valid_different_groups']} normalized groups. "
                     f"Raw report-cell sum: {activity['raw_patient_report_cell_sum']}; valid report-cell sum: "
                     f"{activity['valid_patient_report_cell_sum']}. Unresolved patient encounter references: "
                     f"{activity['unresolved_patient_encounters']}. These cell sums are not network-wide distinct totals.")
    if "code_exclusions" in diagnostic:
        codes = diagnostic["code_exclusions"]
        lines.append("Non-NULL blank-code source rows: " + json.dumps(codes["source_blank_code_rows"]) +
                     f". Excluded baseline code-pair groups: {codes['excluded_baseline_groups']}.")
    lines += ["", "## Unexpected discrepancies and safety", "",
              "Unexpected discrepancies: " + ("none." if evidence["status"] == "PASS" else
                                              "validation failed; inspect the JSON differences/errors. No remediation attempted."),
              f"Query hashes unchanged: {evidence.get('query_hashes_unchanged', False)}.",
              "Write protection: " + evidence["write_safety"],
              "The validator issued SELECT statements only and rolled back/closed both read-only transactions. "
              "Snapshot/transaction checks verify this validator's behavior; they cannot rule out unrelated external writers.",
              "", "## Diagnostic durations (not benchmark measurements)", "",
              f"Total validation duration: {evidence['diagnostic_duration_seconds']:.6f} seconds. "
              "Per-query diagnostic durations and UTC timestamps are in JSON. No cold/warm procedure, EXPLAIN, "
              "ANALYZE, container restart, optimization or measurement runner was executed.",
              "", "Error: " + json.dumps(evidence.get("error")) + ".", ""]
    return "\n".join(lines)


def validate(factor):
    pair = database_pair(factor)
    output = ROOT / "results/validation" / f"phase7_scale{factor}_correctness"
    paths = [output / f"scale{factor}_comparison.json", output / f"scale{factor}_comparison_summary.md"]
    if any(path.exists() for path in paths):
        raise ValidationError("existing_evidence_refusing_overwrite")
    evidence = dict(factor=factor, source_database=pair[0], reporting_database=pair[1],
                    endpoint="127.0.0.1:5434", status="FAIL", execution_status="ERROR",
                    started_at_utc=utc_now(), sessions={}, query_executions=[],
                    write_safety="Not yet verified.", validator_sha256=sha256(Path(__file__)))
    started = time.monotonic()
    connections, hashes = [], {}
    try:
        queries, hashes = load_queries()
        evidence["query_sha256"] = hashes
        evidence["supplementary_sql_sha256"] = {
            "valid_patients": hashlib.sha256(VALID_PATIENT_SQL.encode()).hexdigest(),
            "blank_codes": hashlib.sha256(BLANK_CODES_SQL.encode()).hexdigest(),
        }
        credentials = refresh.read_credentials()
        # Start and verify both snapshots before business queries, without
        # concurrent statements. No transaction wrapper from a file is executed.
        for role, database in zip(("source", "reporting"), pair):
            connection = refresh.connect(database, credentials, source=True)
            connections.append(connection)
            evidence["sessions"][role] = {"start": session_metadata(connection, database)}
            if role == "source":
                existing = fetch_rows(connection,
                    "SELECT datname FROM pg_catalog.pg_database WHERE datname IN (%s, %s)", pair)
                if {row["datname"] for row in existing} != set(pair):
                    raise ValidationError("approved_database_pair_missing")
        source_connection, reporting_connection = connections
        source, reporting = {}, {}
        for role, connection, results in (("source", source_connection, source),
                                          ("reporting", reporting_connection, reporting)):
            for report in REPORTS:
                entry = dict(role=role, report=report, started_at_utc=utc_now())
                query_started = time.monotonic()
                results[report] = fetch_rows(connection, queries[role][report])
                entry.update(result_rows=len(results[report]), completed_at_utc=utc_now(),
                             diagnostic_duration_seconds=time.monotonic() - query_started)
                evidence["query_executions"].append(entry)
                print(f"Fetched {role} / {report}: {len(results[report])} aggregate rows.", flush=True)
            if role == "source":
                valid_specialties = {row["specialty_id"] for row in fetch_rows(
                    connection, "SELECT specialty_id FROM clinical.specialties;")}
                companion = fetch_rows(connection, VALID_PATIENT_SQL)
                blank_codes = fetch_rows(connection, BLANK_CODES_SQL)
                evidence["supplementary_result_rows"] = dict(valid_patient_aggregation=len(companion),
                                                            blank_code_inspection=len(blank_codes))
            else:
                available = fetch_rows(connection,
                    "SELECT to_regclass('reporting.publication_metadata') IS NOT NULL AS available;")[0]["available"]
                evidence["publication_metadata"] = (fetch_rows(connection,
                    "SELECT metadata_id,last_successful_refresh_at,source_snapshot_at FROM reporting.publication_metadata;")
                    if available else None)
        evidence["comparisons"], evidence["diagnostics"] = compare_reports(
            source, reporting, valid_specialties, companion, blank_codes)
        for role, database, connection in zip(("source", "reporting"), pair, connections):
            end = session_metadata(connection, database)
            evidence["sessions"][role]["end"] = end
            if end["snapshot"] != evidence["sessions"][role]["start"]["snapshot"]:
                raise ValidationError("snapshot_changed")
        evidence["write_safety"] = ("Verified default/transaction read-only=on, REPEATABLE READ, unchanged per-database "
                                    "snapshots and no assigned transaction IDs at start/end. SELECT-only execution; rollback cleanup.")
        evidence["execution_status"] = "SUCCESS"
        evidence["status"] = ("PASS" if all(result["status"] == "PASS" for result in
                                           evidence["comparisons"].values()) else "FAIL")
    except Exception as error:
        # Driver diagnostics may contain connection details or SQL values.
        evidence["error"] = dict(type=type(error).__name__, sqlstate=getattr(error, "pgcode", None),
                                 check=str(error) if isinstance(error, ValidationError) else None)
    finally:
        cleanup_ok = True
        for connection in connections:
            try:
                connection.rollback()
                connection.close()
            except Exception:
                cleanup_ok = False
                try:
                    connection.close()
                except Exception:
                    pass
        evidence["transactions_rolled_back_and_closed"] = cleanup_ok and len(connections) == 2
        evidence["query_hashes_unchanged"] = bool(hashes) and all(
            (ROOT / path).exists() and sha256(ROOT / path) == digest for path, digest in hashes.items())
        if not evidence["query_hashes_unchanged"] or not evidence["transactions_rolled_back_and_closed"]:
            evidence["status"] = "FAIL"
        evidence["completed_at_utc"] = utc_now()
        evidence["diagnostic_duration_seconds"] = time.monotonic() - started
    output.mkdir(parents=True, exist_ok=True)
    with paths[0].open("x", encoding="utf-8") as stream:
        json.dump(evidence, stream, indent=2, default=json_value, allow_nan=False)
        stream.write("\n")
    with paths[1].open("x", encoding="utf-8") as stream:
        stream.write(markdown_summary(evidence))
    print(f"Correctness validation: {evidence['status']}. Evidence: {output.relative_to(ROOT)}")
    return 0 if evidence["status"] == "PASS" else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--factor", required=True, type=int, choices=tuple(PAIRS))
    args = parser.parse_args()
    try:
        return validate(args.factor)
    except ValidationError as error:
        print(f"Validation stopped: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
