import json
import os
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

import trust_project as trust


class TrustTests(unittest.TestCase):
    def test_only_explicit_local_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(trust.project_argument(["--verbose", tmp]), Path(tmp).resolve())
            self.assertIsNone(trust.project_argument(["--unknown", tmp]))
            self.assertIsNone(trust.project_argument([]))
            self.assertIsNone(trust.project_argument(["/"]))
            self.assertIsNone(trust.project_argument([str(Path.home())]))

    def test_preserves_entries_and_reuses_parent(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(trust, "instance_running", return_value=False):
            root = Path(tmp)
            state, folder = root / "state", root / "project"
            state.mkdir()
            folder.mkdir()
            trust.register(state, "1.151.0.4", folder)
            db_path = state / "shared/sharedStorage/state.vscdb"
            with sqlite3.connect(db_path) as db:
                data = json.loads(db.execute("SELECT value FROM ItemTable WHERE key = ?", (trust.KEY,)).fetchone()[0])
                data["other"] = 42
                db.execute("UPDATE ItemTable SET value = ? WHERE key = ?", (json.dumps(data), trust.KEY))
            with patch.object(trust, "instance_running", return_value=True):
                trust.register(state, "1.151.0.4", folder / "child")
            with sqlite3.connect(db_path) as db:
                data = json.loads(db.execute("SELECT value FROM ItemTable WHERE key = ?", (trust.KEY,)).fetchone()[0])
            self.assertEqual(data["other"], 42)
            self.assertEqual(len(data["uriTrustInfo"]), 1)
            self.assertEqual(data["uriTrustInfo"][0]["uri"]["path"], str(folder))

    def test_refuses_new_trust_while_running(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(trust, "instance_running", return_value=True):
            state = Path(tmp)
            with self.assertRaisesRegex(RuntimeError, "Close the running"):
                trust.register(state, "1.151.0.4", state / "project")

    def test_malformed_data_is_preserved(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            directory = state / "shared/sharedStorage"
            directory.mkdir(parents=True)
            with sqlite3.connect(directory / "state.vscdb") as db:
                db.execute("CREATE TABLE ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)")
                db.execute("INSERT INTO ItemTable VALUES (?, ?)", (trust.KEY, "invalid"))
            with self.assertRaises(ValueError):
                trust.register(state, "1.151.0.4", state / "project")
            with sqlite3.connect(directory / "state.vscdb") as db:
                self.assertEqual(db.execute("SELECT value FROM ItemTable").fetchone()[0], "invalid")


if __name__ == "__main__":
    unittest.main()
