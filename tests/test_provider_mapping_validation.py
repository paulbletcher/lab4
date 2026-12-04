"""Focused PostgreSQL tests using SELECT/VALUES fixtures only: no refresh or DDL.

Requires the existing local PostgreSQL instance and .env credentials. Run:
python -m unittest discover -s tests -p test_provider_mapping_validation.py -v
"""

import unittest
from unittest.mock import Mock

from psycopg2 import sql

from scripts import refresh_reporting as refresh


class FixtureCursor:
    """Execute the production validation SELECTs against synthetic CTE relations."""

    def __init__(self, connection, fixtures):
        self.cursor = connection.cursor()
        self.connection = connection
        self.fixtures = fixtures

    def execute(self, query, parameters=None):
        if isinstance(query, sql.Composable):
            query = query.as_string(self.connection)
        if parameters is not None or not query.lstrip().startswith(("SELECT", "WITH")):
            raise AssertionError("Only validation SELECTs are allowed")
        if "encounter_provider_mapping" in query:
            raise AssertionError("Validation must not consult the loading view")
        ctes, values = [], []
        for index, (relation, (columns, types, rows)) in enumerate(self.fixtures.items()):
            alias = f"fixture_{index}"
            query = query.replace(relation, alias)
            row_template = "(" + ", ".join("%s::" + kind for kind in types) + ")"
            if rows:
                body = "VALUES " + ", ".join([row_template] * len(rows))
                values.extend(value for row in rows for value in row)
            else:
                body = "SELECT " + ", ".join("NULL::" + kind for kind in types) + " WHERE false"
            ctes.append(f"{alias} ({columns}) AS ({body})")
        if "reporting." in query or "pg_temp." in query:
            raise AssertionError("All relations must be synthetic fixtures")
        query = query.strip()
        if query.startswith("WITH"):
            query = ", " + query[4:]
        self.cursor.execute("WITH " + ", ".join(ctes) + " " + query, values)

    def fetchone(self):
        return self.cursor.fetchone()

    def close(self):
        self.cursor.close()


class ProviderMappingValidationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.connection = refresh.connect("healthtech_reporting", refresh.read_credentials(), source=True)
        with cls.connection.cursor() as cursor:
            cursor.execute("SHOW transaction_read_only")
            if cursor.fetchone()[0] != "on":
                cls.connection.close()
                raise AssertionError("Tests require a read-only transaction")

    @classmethod
    def tearDownClass(cls):
        cls.connection.close()

    def tearDown(self):
        self.connection.rollback()

    def check(self, *, key=10, provider=1, source_providers=((1,),),
              admission="2026-12-05", department=100, recorded=100, history=None,
              fact_source_provider=1, snapshot="2026-12-10 12:00+00", reason=None, error=None):
        if history is None:
            history = [(10, 1, 100, "2026-12-04 12:00+00", None)]
        fixtures = {
            "reporting.fact_encounter": (
                "encounter_id, source_provider_id, recorded_department_id, provider_key",
                ("integer", "integer", "integer", "bigint"), [(1, fact_source_provider, recorded, key)]),
            "pg_temp.stg_encounters": (
                "encounter_id, provider_id, department_id, admission_date",
                ("integer", "integer", "integer", "date"), [(1, provider, department, admission)]),
            "pg_temp.stg_providers": ("provider_id", ("integer",), source_providers),
            "reporting.dim_provider": (
                "provider_key, provider_id, department_id, valid_from, valid_to",
                ("bigint", "integer", "integer", "timestamptz", "timestamptz"), history),
            "pg_temp.refresh_context": ("snapshot_at", ("timestamptz",), [(snapshot,)]),
        }
        cursor = FixtureCursor(self.connection, fixtures)
        logger = Mock()
        try:
            if error:
                with self.assertRaisesRegex(refresh.RefreshError, "^" + error + "$"):
                    refresh.validate_provider_mappings(cursor, logger)
                logger.info.assert_not_called()
            else:
                refresh.validate_provider_mappings(cursor, logger)
                counts = {call.args[1]: call.args[2] for call in logger.info.call_args_list}
                self.assertEqual(len(counts), 4)
                self.assertEqual(sum(counts.values()), int(key is None))
                if reason:
                    self.assertEqual(counts[reason], 1)
        finally:
            cursor.close()

    def test_unique_full_day_mapping(self):
        self.check()
        self.check(department=None, recorded=None)

    def test_wrong_provider_and_nonexistent_key_rejected(self):
        for history in ([(10, 2, 100, "2026-12-04", None)], []):
            with self.subTest(history=history):
                self.check(history=history, error="provider_encounter_mapping")

    def test_source_identifier_must_be_preserved(self):
        self.check(fact_source_provider=2, error="provider_source_and_department_preserved")

    def test_recorded_department_preserved_with_or_without_key(self):
        for key, admission in ((10, "2026-12-05"), (None, "2026-08-31")):
            for recorded in (None, 200):
                with self.subTest(key=key, recorded=recorded):
                    self.check(key=key, admission=admission, recorded=recorded,
                               error="provider_source_and_department_preserved")

    def test_unjustified_and_omitted_mappings_rejected(self):
        self.check(key=None, error="provider_encounter_mapping")
        self.check(admission="2026-08-31", error="provider_encounter_mapping")
        self.check(department=200, recorded=200, error="provider_encounter_mapping")

    def test_ambiguous_versions_rejected_even_with_different_departments(self):
        self.check(history=[(10, 1, 100, "2026-12-04", None),
                            (11, 1, 200, "2026-12-05 12:00+00", None)],
                   error="provider_encounter_mapping")

    def test_half_open_boundaries_and_change_day(self):
        history = [(10, 1, 100, "2026-12-04", "2026-12-06"),
                   (11, 1, 200, "2026-12-06", None)]
        self.check(history=history)
        self.check(key=11, admission="2026-12-06", department=200, recorded=200, history=history)
        self.check(admission="2026-12-06", history=history, error="provider_encounter_mapping")
        history[0] = (10, 1, 100, "2026-12-04", "2026-12-05 12:00+00")
        history[1] = (11, 1, 200, "2026-12-05 12:00+00", None)
        self.check(key=None, history=history, reason="no_valid_version_covers_encounter_date")
        self.check(history=history, error="provider_encounter_mapping")

    def test_missing_source_provider_category(self):
        self.check(key=None, provider=None, fact_source_provider=None,
                   reason="missing_source_provider_id")
        self.check(key=None, provider=999, fact_source_provider=999,
                   reason="missing_source_provider_id")
        self.check(key=None, source_providers=[], reason="missing_source_provider_id")

    def test_no_history_category(self):
        self.check(key=None, history=[], reason="no_provider_history_record")

    def test_predates_first_observation_category(self):
        self.check(key=None, admission="2026-08-31",
                   reason="encounter_predates_first_observed_version")

    def test_no_covering_version_category(self):
        cases = [
            {"admission": None},
            {"admission": "2026-12-04"},
            {"admission": "2026-12-10"},
            {"department": 200, "recorded": 200},
            {"history": [(10, 1, None, "2026-12-04", None)]},
            {"history": [(10, 1, 100, "2026-12-04", "2026-12-05"),
                         (11, 1, 100, "2026-12-06", None)]},
        ]
        for case in cases:
            with self.subTest(case=case):
                self.check(key=None, reason="no_valid_version_covers_encounter_date", **case)


if __name__ == "__main__":
    unittest.main()
