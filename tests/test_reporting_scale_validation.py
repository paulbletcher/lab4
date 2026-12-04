"""Offline Phase 7 tests. No database connection or existing validation suite.

python -B -m unittest discover -s tests -p test_reporting_scale_validation.py -v
"""

from contextlib import redirect_stderr
from copy import deepcopy
from datetime import date
from decimal import Decimal
import io
import json
import re
import unittest
from unittest.mock import patch

from scripts import validate_reporting_scale as validator


D = Decimal


class ComparisonTests(unittest.TestCase):
    def compare(self, source, reporting):
        return validator.compare_groups(source, reporting, ("count",))

    def test_exact_groups_and_order_independence(self):
        rows = [((None,), (0,)), (("x",), (2,))]
        result = self.compare(rows, list(reversed(rows)))
        self.assertEqual(result["status"], "PASS")
        self.assertEqual(result["exact_groups"], 2)

    def test_missing_group_even_when_metric_is_zero(self):
        result = self.compare([(("missing",), (0,))], [])
        self.assertEqual(result["missing_groups"], 1)
        self.assertEqual(result["status"], "FAIL")

    def test_extra_group(self):
        result = self.compare([], [((None,), (0,))])
        self.assertEqual(result["extra_groups"], 1)
        self.assertEqual(result["status"], "FAIL")

    def test_metric_mismatch_preserves_exact_difference(self):
        result = self.compare([(("x",), (3,))], [(("x",), (5,))])
        self.assertEqual(result["different_groups"], 1)
        self.assertEqual(result["metric_differences"][0]["metrics"]["count"],
                         {"source": 3, "reporting": 5, "reporting_minus_source": 2})

    def test_duplicate_business_keys_fail_on_either_side(self):
        row = (("x",), (1,))
        for source, reporting in (([row, row], [row]), ([row], [row, row])):
            with self.subTest(source_rows=len(source)):
                result = self.compare(source, reporting)
                self.assertEqual(result["status"], "FAIL")
                self.assertEqual(result["source_duplicate_groups"] + result["reporting_duplicate_groups"], 1)
                self.assertEqual(result["exact_groups"], 0)

    def test_null_is_distinct_from_zero(self):
        result = self.compare([(("x",), (None,))], [(("x",), (D("0.00"),))])
        values = result["metric_differences"][0]["metrics"]["count"]
        self.assertEqual(result["status"], "FAIL")
        self.assertIsNone(values["source"])
        self.assertIsNone(values["reporting_minus_source"])
        self.assertEqual(self.compare([(("x",), (None,))], [(("x",), (None,))])["status"], "PASS")

    def test_decimal_equality_and_fractional_difference(self):
        self.assertEqual(self.compare([(("x",), (D("1.00"),))], [(("x",), (D("1.0"),))])["status"], "PASS")
        result = self.compare([(("x",), (D("0.30"),))], [(("x",), (D("0.31"),))])
        self.assertEqual(result["metric_differences"][0]["metrics"]["count"]["reporting_minus_source"], D("0.01"))

    def test_decimal_and_null_json_encoding(self):
        data = {"amount": D("1234567890.01"), "missing": None}
        self.assertEqual(json.loads(json.dumps(data, default=validator.json_value)),
                         {"amount": "1234567890.01", "missing": None})


class NormalizationTests(unittest.TestCase):
    def test_unknown_specialty_uses_membership_not_labels(self):
        self.assertEqual(validator.normalize_specialty(101, {101}), 101)
        self.assertIsNone(validator.normalize_specialty(999, {101}))
        self.assertIsNone(validator.normalize_specialty(None, {101}))

    def test_blank_visits_and_usable_values(self):
        for value in (None, "", "   "):
            self.assertIsNone(validator.normalize_visit_type(value))
        for value in ("Unknown", " outpatient ", "\t"):
            self.assertEqual(validator.normalize_visit_type(value), value)

    def test_sql_null_aggregation(self):
        self.assertIsNone(validator.sql_sum([]))
        self.assertIsNone(validator.sql_sum([None, None]))
        self.assertEqual(validator.sql_sum([None, D("-1.25"), D("2.00")]), D("0.75"))
        self.assertEqual(validator.sql_sum([None, D("0.00")]), D("0.00"))
        self.assertIsNone(validator.subtract(D("1"), None))

    def test_merge_readmissions_recalculates_percentage(self):
        rows = [
            dict(specialty_id=999, eligible_discharges=10, readmitted_discharges=1),
            dict(specialty_id=None, eligible_discharges=30, readmitted_discharges=15),
        ]
        self.assertEqual(validator.merge_source_readmissions(rows, {101}),
                         [((None,), (40, 16, D("40.00")))])
        self.assertEqual(validator.percentage(1, 32), D("3.13"))
        self.assertIsNone(validator.percentage(0, 0))

    def test_revenue_merge_recomputes_difference_with_null_semantics(self):
        rows = [
            dict(billing_month=None, specialty_id=999, billing_record_count=1,
                 total_charges=D("10.00"), total_paid=None),
            dict(billing_month=None, specialty_id=None, billing_record_count=1,
                 total_charges=None, total_paid=D("4.00")),
        ]
        self.assertEqual(validator.merge_source_revenue(rows, {101}),
                         [((None, None), (2, D("10.00"), D("4.00"), D("6.00")))])
        rows[0]["total_charges"] = None
        self.assertEqual(validator.merge_source_revenue(rows, {101})[0][1],
                         (2, None, D("4.00"), None))

    def test_money_rejects_floating_point(self):
        with self.assertRaises(validator.ValidationError):
            validator.revenue_metrics(1, 0.1, D("0.1"))

    def fixture(self):
        month = date(2026, 1, 1)
        source = {
            validator.REPORTS[0]: [dict(encounter_month=month, specialty_id=999, visit_type=" ",
                                       encounter_count=2, distinct_patient_count=2)],
            validator.REPORTS[1]: [dict(icd10_code=" A ", cpt_code="B", encounter_count=2),
                                  dict(icd10_code=" ", cpt_code="B", encounter_count=1)],
            validator.REPORTS[2]: [dict(specialty_id=999, eligible_discharges=4,
                                       readmitted_discharges=1, readmission_rate_pct=D("25.00"))],
            validator.REPORTS[3]: [dict(billing_month=month, specialty_id=999, billing_record_count=2,
                                       total_charges=D("-1.00"), total_paid=D("3.00"),
                                       charge_payment_difference=D("-4.00"))],
        }
        reporting = {
            validator.REPORTS[0]: [dict(encounter_month=month, specialty_id=None, visit_type=None,
                                       encounter_count=2, distinct_patient_count=1)],
            validator.REPORTS[1]: [dict(icd10_code=" A ", cpt_code="B", encounter_count=2)],
            validator.REPORTS[2]: [dict(specialty_id=None, eligible_discharges=4,
                                       readmitted_discharges=1, readmission_rate_pct=D("25.00"))],
            validator.REPORTS[3]: [dict(billing_month=month, specialty_id=None, billing_record_count=2,
                                       total_charges=D("-1.00"), total_paid=D("3.00"))],
        }
        companion = [dict(encounter_month=month, specialty_id=None, visit_type=None, encounter_count=2,
                          raw_distinct_patient_count=2, distinct_patient_count=1, unresolved_patient_encounters=1)]
        return source, reporting, {101}, companion, [dict(record_type="diagnoses", blank_code_rows=1)]

    def test_four_reports_and_expected_rule_differences(self):
        comparisons, diagnostics = validator.compare_reports(*self.fixture())
        self.assertTrue(all(result["status"] == "PASS" for result in comparisons.values()))
        self.assertEqual(diagnostics["activity"]["raw_vs_valid_different_groups"], 1)
        self.assertEqual(diagnostics["code_exclusions"]["excluded_baseline_groups"], 1)

    def test_original_source_duplicate_not_hidden_by_normalization_merge(self):
        source, *rest = self.fixture()
        source[validator.REPORTS[2]].append(deepcopy(source[validator.REPORTS[2]][0]))
        comparisons, _ = validator.compare_reports(source, *rest)
        self.assertEqual(comparisons[validator.REPORTS[2]]["source_original_duplicate_groups"], 1)
        self.assertEqual(comparisons[validator.REPORTS[2]]["status"], "FAIL")

    def test_wrong_reporting_percentage_is_not_recalculated_away(self):
        source, reporting, *rest = self.fixture()
        reporting[validator.REPORTS[2]][0]["readmission_rate_pct"] = D("24.99")
        comparisons, _ = validator.compare_reports(source, reporting, *rest)
        self.assertEqual(comparisons[validator.REPORTS[2]]["different_groups"], 1)

    def test_distinct_patient_counts_not_added_when_raw_groups_merge(self):
        source, reporting, valid, companion, blank = self.fixture()
        source[validator.REPORTS[0]] = [
            dict(encounter_month=None, specialty_id=998, visit_type=None, encounter_count=1, distinct_patient_count=1),
            dict(encounter_month=None, specialty_id=999, visit_type=" ", encounter_count=1, distinct_patient_count=1),
        ]
        companion[0].update(encounter_month=None, raw_distinct_patient_count=1, distinct_patient_count=1)
        reporting[validator.REPORTS[0]][0].update(encounter_month=None)
        comparisons, _ = validator.compare_reports(source, reporting, valid, companion, blank)
        self.assertEqual(comparisons[validator.REPORTS[0]]["status"], "PASS")


class QueryAndSafetyTests(unittest.TestCase):
    def test_all_eight_existing_queries_preserved(self):
        queries, hashes = validator.load_queries()
        self.assertEqual(len(hashes), 8)
        for layer, directory in (("source", "02_baseline_queries"), ("reporting", "07_reporting_queries")):
            for report in validator.REPORTS:
                text = (validator.ROOT / "sql" / directory / f"{report}.sql").read_bytes().decode("utf-8-sig")
                expected = (re.search(r"\bBEGIN\s+TRANSACTION\s+READ\s+ONLY\s*;(.*?)\bCOMMIT\s*;\s*$",
                                      text, re.I | re.S)[1] if layer == "source" else text)
                self.assertEqual(queries[layer][report], expected)

    def test_safe_literal_delimiters_and_comments(self):
        statement = "-- SELECT DELETE;\nSELECT ';', 'it''s safe'; -- last comment"
        self.assertEqual(validator.extract_statement(statement), statement)
        self.assertEqual(validator.extract_statement("BEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT;", wrapped=True),
                         " SELECT 1; ")

    def test_unsafe_sql_and_multiple_statements_rejected(self):
        statements = [
            "SELECT 1; SELECT 2;", "SELECT 1;;", "SELECT 1",
            "SELECT 1 INTO reporting.x;", "DELETE FROM reporting.x;",
            "WITH x AS (DELETE FROM reporting.x RETURNING *) SELECT * FROM x;",
            "SELECT * FROM reporting.x FOR UPDATE;", "SELECT * FROM reporting.x FOR SHARE;",
            "CREATE TABLE x(n int);", "DROP TABLE x;", "ANALYZE reporting.x;",
            "SELECT pg_read_file('x');", "SELECT set_config('transaction_read_only','off',false);",
            "SELECT public.count(1);", r"SELECT 1 \gexec", r"SELECT :value;",
            "SELECT $tag$bad$tag$;", "SELECT 'unclosed;", 'SELECT "quoted" FROM x;',
            "SELECT 1 /* unsupported */;", "BEGIN; SELECT 1; COMMIT;",
            "BEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT; SELECT 2;",
            "'hidden' BEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT;",
            "BEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT; 'hidden'",
        ]
        for statement in statements:
            with self.subTest(statement=statement), self.assertRaises(validator.ValidationError):
                validator.extract_statement(statement)
        with self.assertRaises(validator.ValidationError):
            validator.extract_statement("SELECT 1;", wrapped=True)

    def test_factor_required_and_only_fixed_pairs(self):
        self.assertEqual(validator.database_pair(4), ("healthtech_bench_4", "healthtech_reporting_4"))
        self.assertEqual(validator.database_pair(12), ("healthtech_bench_12", "healthtech_reporting_12"))
        for factor in (0, 1, 5, "healthtech", None):
            with self.subTest(factor=factor), self.assertRaises(validator.ValidationError):
                validator.database_pair(factor)
        with patch("sys.argv", ["validate_reporting_scale.py"]), redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as error:
                validator.main()
            self.assertEqual(error.exception.code, 2)

    def test_identity_readonly_and_snapshot_guards(self):
        metadata = dict(database="healthtech_bench_4", transaction_read_only="on",
                        default_transaction_read_only="on", isolation="repeatable read",
                        assigned_transaction_id=None)
        for field, bad_value in (("database", "healthtech"), ("transaction_read_only", "off"),
                                 ("default_transaction_read_only", "off"), ("isolation", "read committed"),
                                 ("assigned_transaction_id", "123")):
            bad = dict(metadata, **{field: bad_value})
            with self.subTest(field=field), patch.object(validator, "fetch_rows", return_value=[bad]):
                with self.assertRaises(validator.ValidationError):
                    validator.session_metadata(None, "healthtech_bench_4")
        with patch.object(validator, "fetch_rows", return_value=[metadata]):
            self.assertEqual(validator.session_metadata(None, "healthtech_bench_4"), metadata)


if __name__ == "__main__":
    unittest.main()
