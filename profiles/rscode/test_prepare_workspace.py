import json
from pathlib import Path
import tempfile
import unittest

from prepare_workspace import prepare_workspace


class PrepareWorkspaceTests(unittest.TestCase):
    def test_generates_workspace_without_touching_project(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project with spaces"
            project.mkdir()
            template = root / "template"
            template.mkdir()
            (template / "tasks.json").write_text('{"version":"2.0.0","tasks":[]}')
            (template / "launch.json").write_text('{"version":"0.2.0","configurations":[]}')
            state = root / "state"
            workspace = prepare_workspace(state, template, project)
            data = json.loads(workspace.read_text())
            self.assertEqual(data["folders"], [{"path": str(project.resolve())}])
            self.assertIn("tasks", data)
            self.assertIn("launch", data)
            self.assertEqual(prepare_workspace(state, template, project), workspace)
            self.assertEqual(list(project.iterdir()), [])
            workspace.write_text("user edit")
            with self.assertRaisesRegex(ValueError, "modified"):
                prepare_workspace(state, template, project)
            self.assertEqual(workspace.read_text(), "user edit")

    def test_preserves_existing_folder_configurations(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project"
            vscode = project / ".vscode"
            vscode.mkdir(parents=True)
            template = root / "template"
            template.mkdir()
            (template / "tasks.json").write_text('{"tasks":[]}')
            (template / "launch.json").write_text('{"configurations":[]}')
            (vscode / "tasks.json").write_text("// JSONC owned by the project")
            workspace = prepare_workspace(root / "state", template, project)
            data = json.loads(workspace.read_text())
            self.assertNotIn("tasks", data)
            self.assertIn("launch", data)
            (vscode / "launch.json").write_text("// project launch")
            self.assertEqual(prepare_workspace(root / "state", template, project), project.resolve())

    def test_rust_tasks_use_explicit_cargo(self):
        template = Path(__file__).parent / "workspaces/rust/.vscode"
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project"
            project.mkdir()
            cargo = "/nix/store/example/bin/cargo"
            workspace = prepare_workspace(root / "state", template, project, cargo=cargo)
            tasks = json.loads(workspace.read_text())["tasks"]["tasks"]
            self.assertTrue(tasks)
            self.assertTrue(all(task["command"] == cargo for task in tasks))
            self.assertFalse((project / ".vscode").exists())

    def test_python_uses_project_venv_or_nix_tools(self):
        template = Path(__file__).parent / "workspaces/python/.vscode"
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            project = root / "project"
            project.mkdir()
            state = root / "state"
            workspace = prepare_workspace(state, template, project, "/nix/store/python", "/nix/store/ruff")
            data = json.loads(workspace.read_text())
            self.assertEqual(data["tasks"]["tasks"][0]["command"], "/nix/store/python")
            self.assertEqual(data["launch"]["configurations"][0]["python"], "/nix/store/python")
            (project / ".venv/bin").mkdir(parents=True)
            (project / ".venv/bin/python").touch()
            (project / ".venv/bin/ruff").touch()
            workspace = prepare_workspace(state, template, project, "/nix/store/python", "/nix/store/ruff")
            data = json.loads(workspace.read_text())
            self.assertEqual(data["settings"]["python.defaultInterpreterPath"], str(project / ".venv/bin/python"))
            self.assertEqual(data["settings"]["ruff.path"], [str(project / ".venv/bin/ruff")])


if __name__ == "__main__":
    unittest.main()
