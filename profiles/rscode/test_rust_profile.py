"""Check Rust workspace defaults and generated workspace behavior."""
import json
from pathlib import Path
import tempfile
import unittest

from prepare_workspace import prepare_workspace

ROOT = Path(__file__).parent / "workspaces/rust/.vscode"


class RustProfileTests(unittest.TestCase):
    def test_feature_toggler_preserves_saved_selection(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project"
            project.mkdir()
            generated = prepare_workspace(root / "state", ROOT, project)
            data = json.loads(generated.read_text())
            data["settings"] = {
                "rust-analyzer.cargo.features": ["example"],
                "rust-analyzer.cargo.noDefaultFeatures": True,
            }
            generated.write_text(json.dumps(data))
            self.assertEqual(prepare_workspace(root / "state", ROOT, project), generated)
            self.assertEqual(json.loads(generated.read_text()), data)
            data["tasks"]["tasks"][0]["command"] = "unexpected"
            generated.write_text(json.dumps(data))
            with self.assertRaisesRegex(ValueError, "Generated workspace was modified"):
                prepare_workspace(root / "state", ROOT, project)

    def test_rust_settings_and_tasks(self):
        settings = json.loads((ROOT / "settings.json").read_text())
        self.assertEqual(settings["[rust]"]["editor.defaultFormatter"], "rust-lang.rust-analyzer")
        self.assertEqual(settings["rust-analyzer.check.command"], "clippy")
        for hint in ("typeHints", "parameterHints", "chainingHints"):
            self.assertIs(settings[f"rust-analyzer.inlayHints.{hint}.enable"], True)
        for hint in ("closureReturnTypeHints", "lifetimeElisionHints"):
            self.assertEqual(settings[f"rust-analyzer.inlayHints.{hint}.enable"], "always")
        self.assertEqual(settings["editor.inlayHints.enabled"], "on")
        self.assertEqual(settings["coverage-gutters.coverageFileNames"], ["lcov.info"])
        tasks = json.loads((ROOT / "tasks.json").read_text())["tasks"]
        by_name = {task["label"]: task for task in tasks}
        self.assertEqual(by_name["Rust: check workspace"]["args"], ["check", "--workspace", "--all-targets"])
        self.assertIn("--lcov", by_name["Rust: coverage (LCOV)"]["args"])
        launches = json.loads((ROOT / "launch.json").read_text())["configurations"]
        self.assertEqual(launches[0]["terminal"], "console")
        self.assertEqual(launches[0]["sourceLanguages"], ["rust"])
        self.assertTrue(any(config.get("terminal") == "integrated" for config in launches))
        for task in tasks:
            self.assertEqual(task["command"], "cargo")
            self.assertNotIn("--all-features", task["args"])

    def test_generated_workspace_and_existing_config(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project"
            project.mkdir()
            generated = prepare_workspace(root / "state", ROOT, project)
            data = json.loads(generated.read_text())
            self.assertEqual(data["folders"], [{"path": str(project)}])
            self.assertEqual(data["launch"]["configurations"][0]["type"], "lldb")
            self.assertEqual(data["tasks"]["version"], "2.0.0")
            self.assertFalse((project / ".vscode").exists())
            vscode = project / ".vscode"
            vscode.mkdir()
            (vscode / "tasks.json").write_text('{"custom": true}')
            generated = prepare_workspace(root / "state", ROOT, project)
            data = json.loads(generated.read_text())
            self.assertNotIn("tasks", data)
            self.assertIn("launch", data)
            self.assertEqual((vscode / "tasks.json").read_text(), '{"custom": true}')


if __name__ == "__main__":
    unittest.main()
