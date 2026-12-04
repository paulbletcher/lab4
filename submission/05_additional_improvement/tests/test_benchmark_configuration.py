"""Phase 7 configuration tests. All connections, credentials and logging are mocked.

Run: python -B -m unittest discover -s tests -p test_benchmark_configuration.py -v
"""

from argparse import Namespace
from contextlib import ExitStack, redirect_stderr, redirect_stdout
from datetime import datetime, timezone
import io
from pathlib import Path
import re
import unittest
from unittest.mock import MagicMock, Mock, call, patch

from scripts import refresh_reporting as refresh


PAIRS = {
    "healthtech": "healthtech_reporting",
    "healthtech_bench_4": "healthtech_reporting_4",
    "healthtech_bench_12": "healthtech_reporting_12",
}


class BenchmarkConfigurationTests(unittest.TestCase):
    def test_exact_approved_pairs_only(self):
        sources = [*PAIRS, *PAIRS.values(), "other", "", "healthtech_bench_4; DROP DATABASE x"]
        destinations = [*PAIRS.values(), *PAIRS, "other", ""]
        for source in sources:
            for destination in destinations:
                with self.subTest(source=source, destination=destination):
                    if PAIRS.get(source) == destination and source in PAIRS:
                        refresh.validate_database_pair(source, destination)
                    else:
                        with self.assertRaisesRegex(refresh.RefreshError, "unapproved_database_pair"):
                            refresh.validate_database_pair(source, destination)

    def test_invalid_pair_stops_before_credentials_or_connections(self):
        args = Namespace(source_db="healthtech_bench_4", destination_db="healthtech_reporting_12")
        with patch.object(refresh, "read_credentials") as credentials, \
                patch.object(refresh, "connect") as connect, redirect_stderr(io.StringIO()):
            self.assertEqual(refresh.run(args, Mock()), 1)
        credentials.assert_not_called()
        connect.assert_not_called()

    def test_cli_defaults_and_benchmark_options(self):
        for source, destination in PAIRS.items():
            argv = ["refresh_reporting.py"]
            if source != "healthtech":
                argv += ["--source-db", source, "--destination-db", destination]
            with self.subTest(source=source), patch("sys.argv", argv), \
                    patch.object(Path, "mkdir"), patch.object(refresh.logging, "FileHandler"), \
                    patch.object(refresh.logging, "getLogger"), patch.object(refresh, "run", return_value=0) as run:
                self.assertEqual(refresh.main(), 0)
                args = run.call_args.args[0]
                self.assertEqual((args.source_db, args.destination_db), (source, destination))

    def test_invalid_cli_stops_before_log_file_or_run(self):
        with patch("sys.argv", ["refresh_reporting.py", "--destination-db", "healthtech"]), \
                patch.object(Path, "mkdir") as mkdir, patch.object(refresh.logging, "FileHandler") as handler, \
                patch.object(refresh, "run") as run, redirect_stderr(io.StringIO()):
            with self.assertRaises(SystemExit) as error:
                refresh.main()
        self.assertEqual(error.exception.code, 2)
        mkdir.assert_not_called()
        handler.assert_not_called()
        run.assert_not_called()

    def mock_refresh(self, source_db, destination_db, *, target_ok=True, source_ok=True):
        """Exercise production orchestration with in-memory fake connections only."""
        args = Namespace(source_db=source_db, destination_db=destination_db,
                         batch_size=5000, verify_idempotency=False)
        target, source = MagicMock(), MagicMock()
        target_cur = target.cursor.return_value.__enter__.return_value
        target_cur.fetchone.return_value = (target_ok,)
        target_cur.fetchall.return_value = []
        source_cur = source.cursor.return_value.__enter__.return_value
        source_cur.fetchone.return_value = (source_ok, datetime(2026, 12, 4, tzinfo=timezone.utc), "snapshot")
        with ExitStack() as stack:
            stack.enter_context(redirect_stdout(io.StringIO()))
            stack.enter_context(redirect_stderr(io.StringIO()))
            stack.enter_context(patch.object(refresh, "read_credentials", return_value={}))
            monitoring = MagicMock()
            monitoring.cursor.return_value.__enter__.return_value.rowcount = 1
            stack.enter_context(patch.object(refresh, "open_monitoring", return_value=monitoring))
            connect = stack.enter_context(patch.object(refresh, "connect", side_effect=[target, source]))
            for name in ("validate_provider", "save_existing_dimensions", "validate"):
                stack.enter_context(patch.object(refresh, name))
            extract = stack.enter_context(patch.object(refresh, "extract"))
            result = refresh.run(args, Mock())
        return result, connect, target, target_cur, source_cur, extract

    def test_selected_names_and_parameterized_identity_checks(self):
        for source_db, destination_db in PAIRS.items():
            with self.subTest(source=source_db):
                result, connect, target, cur, source_cur, extract = self.mock_refresh(source_db, destination_db)
                self.assertEqual(result, 0)
                self.assertEqual(connect.call_args_list,
                                 [call(destination_db, {}), call(source_db, {}, source=True)])
                self.assertEqual(cur.execute.call_args_list[0],
                                 call("SELECT current_database() = %s", (destination_db,)))
                snapshot_call = source_cur.execute.call_args
                self.assertIn("current_database() = %s", snapshot_call.args[0])
                self.assertIn("transaction_read_only", snapshot_call.args[0])
                self.assertIn("repeatable read", snapshot_call.args[0])
                self.assertEqual(snapshot_call.args[1], (source_db,))
                target.commit.assert_called_once()
                extract.assert_called_once()

    def test_identity_mismatch_rolls_back_before_extraction(self):
        for flags in ({"target_ok": False}, {"source_ok": False}):
            with self.subTest(flags=flags):
                result, connect, target, _, _, extract = self.mock_refresh(
                    "healthtech_bench_4", "healthtech_reporting_4", **flags)
                self.assertEqual(result, 1)
                target.rollback.assert_called_once()
                target.commit.assert_not_called()
                extract.assert_not_called()
                if flags.get("target_ok") is False:
                    self.assertEqual(connect.call_count, 1)

    def test_connection_snapshot_settings_preserved(self):
        with patch.object(refresh.psycopg2, "connect") as connect:
            refresh.connect("healthtech_bench_4", {}, source=True)
            options = connect.call_args.kwargs
            self.assertEqual((options["host"], options["port"]), ("127.0.0.1", 5434))
            self.assertIn("default_transaction_read_only=on", options["options"])
            connect.return_value.set_session.assert_called_once_with(
                isolation_level="REPEATABLE READ", readonly=True, autocommit=False)

    def test_sql_destination_guards_and_bootstrap_wiring(self):
        # Static checks only: no psql session, DDL or previous validation suite.
        ddl = refresh.ROOT / "sql/04_reporting_ddl"
        for path in sorted(ddl.glob("*.sql")) + [refresh.SQL_DIR / "transform_and_load.sql"]:
            with self.subTest(path=path.name):
                text = path.read_text(encoding="utf-8")
                expression = (r"SELECT :'destination_db' IN\s*\(([^)]+)\)"
                              if path.name.startswith("01_") else
                              r"current_database\(\) (?:NOT )?IN\s*\(([^)]+)\)")
                match = re.search(expression, text)
                self.assertIsNotNone(match)
                self.assertEqual(set(re.findall(r"'([^']+)'", match[1])), set(PAIRS.values()))
        bootstrap = (ddl / "01_create_reporting_database.sql").read_text(encoding="utf-8")
        for fragment in ("\\set destination_db healthtech_reporting",
                         "current_database() IN ('postgres', :'destination_db')",
                         "format('CREATE DATABASE %I', :'destination_db')",
                         "\\connect :destination_db", "current_database() = :'destination_db'"):
            self.assertIn(fragment, bootstrap)
        self.assertLess(bootstrap.index("\\if :target_ok"), bootstrap.index("\\gexec"))
        self.assertLess(bootstrap.index("\\if :connected_target_ok"), bootstrap.index("CREATE SCHEMA"))


if __name__ == "__main__":
    unittest.main()
