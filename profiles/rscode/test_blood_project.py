"""Check Blood task command construction without requiring the compiler."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

SCRIPT = Path(__file__).with_name("blood-project.py")
spec = importlib.util.spec_from_file_location("blood_project", SCRIPT)
blood_project = importlib.util.module_from_spec(spec)
spec.loader.exec_module(blood_project)


class BloodProjectTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "package.blood").write_text('Package { entry: "demo.main" }')
        (self.root / "src").mkdir()
        self.source = self.root / "src/main.blood"
        self.source.write_text("namespace demo\n")

    def test_builds_have_separate_outputs(self):
        debug = blood_project.command_for("build", self.root)
        release = blood_project.command_for("build-release", self.root)
        self.assertEqual(debug[2], "demo.main")
        self.assertIn("--symbols", debug)
        self.assertIn("--release", release)
        self.assertNotEqual(debug[-1], release[-1])

    def test_run_file_outside_package(self):
        with tempfile.TemporaryDirectory() as temporary:
            outside = Path(temporary) / "scratch.blood"
            outside.write_text("namespace scratch\n")
            with patch.object(blood_project.subprocess, "run") as run:
                self.assertEqual(blood_project.main(["run-file", "--file", str(outside), "--", "a b"]), 0)
            self.assertEqual(run.call_args.args[0], ["blood", "run", str(outside), "--", "a b"])
            self.assertEqual(run.call_args.kwargs["cwd"], outside.parent)

    def test_standalone_file_and_package_resolution(self):
        standalone = Path(self.temp.name).parent / "missing.blood"
        self.assertEqual(blood_project.package_for(self.source), self.root)
        with self.assertRaises(ValueError):
            blood_project.command_for("run-file", self.root, standalone)

    def test_test_modes_and_filters(self):
        self.assertEqual(blood_project.command_for("test-vm", self.root, pattern="sum"),
                         ["blood", "test", "--engine", "vm", "-k", "sum"])
        self.assertEqual(blood_project.command_for("test-list", self.root), ["blood", "test", "--list"])
        with self.assertRaises(ValueError):
            blood_project.command_for("check", self.root, pattern="sum")

    def test_rejects_invalid_run_file(self):
        self.assertEqual(blood_project.main(["run-file"]), 1)


if __name__ == "__main__":
    unittest.main()
