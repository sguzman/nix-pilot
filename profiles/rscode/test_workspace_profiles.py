"""Validate the copied workspace configurations without launching RSCode."""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).parent / "workspaces"


class WorkspaceProfilesTest(unittest.TestCase):
    def test_profiles(self):
        for language in ("python", "ruby", "v", "rust", "blood"):
            with self.subTest(language=language):
                directory = ROOT / language / ".vscode"

                def read(name):
                    return json.loads((directory / f"{name}.json").read_text())

                settings = read("settings")
                tasks = read("tasks")
                launch = read("launch")
                extensions = read("extensions")["recommendations"]
                self.assertIsInstance(settings, dict)
                self.assertEqual(tasks["version"], "2.0.0")
                self.assertEqual(launch["version"], "0.2.0")
                self.assertTrue(extensions)
                self.assertEqual(len(extensions), len({e.lower() for e in extensions}))
                labels = {task["label"] for task in tasks["tasks"]}
                self.assertEqual(len(labels), len(tasks["tasks"]))
                self.assertTrue(any(
                    task.get("group", {}).get("isDefault")
                    for task in tasks["tasks"]
                    if isinstance(task.get("group"), dict)
                ))
                for task in tasks["tasks"]:
                    self.assertEqual(task["type"], "process")
                    dependencies = task.get("dependsOn", [])
                    if isinstance(dependencies, str):
                        dependencies = [dependencies]
                    self.assertTrue(set(dependencies) <= labels)
                for config in launch["configurations"]:
                    self.assertEqual(config["request"], "launch")
                    if "preLaunchTask" in config:
                        self.assertIn(config["preLaunchTask"], labels)


if __name__ == "__main__":
    unittest.main()
