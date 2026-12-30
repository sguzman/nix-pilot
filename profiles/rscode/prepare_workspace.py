"""Create an RSCode workspace in profile state without modifying the project."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile

RUST_FEATURE_SETTINGS = {
    "rust-analyzer.cargo.features",
    "rust-analyzer.cargo.noDefaultFeatures",
    "rust-analyzer.cargo.target",
}


def is_saved_rust_feature_selection(target: Path, config: dict) -> bool:
    """Accept only feature toggler settings added to an otherwise unchanged workspace."""
    try:
        saved = json.loads(target.read_text())
        if not isinstance(saved, dict):
            return False
        settings = saved.pop("settings", {})
        return (isinstance(settings, dict) and set(settings) <= RUST_FEATURE_SETTINGS
                and saved == config)
    except (OSError, ValueError, TypeError):
        return False


def prepare_workspace(state: Path, template: Path, project: Path,
                      python: str | None = None, ruff: str | None = None,
                      cargo: str | None = None) -> Path:
    project = project.resolve(strict=True)
    if not project.is_dir():
        raise ValueError(f"Not a project directory: {project}")

    # Existing folder configurations take precedence and may contain JSONC.
    config = {"folders": [{"path": str(project)}]}
    replacements = {}
    if python and ruff:
        venv_python = project / ".venv/bin/python"
        venv_ruff = project / ".venv/bin/ruff"
        python_path = str(venv_python) if venv_python.is_file() else python
        ruff_path = str(venv_ruff) if venv_ruff.is_file() else ruff
        replacements = {
            "${workspaceFolder}/.venv/bin/python": python_path,
            "${workspaceFolder}/.venv/bin/ruff": ruff_path,
        }
        if venv_python.is_file() and not (project / ".vscode/settings.json").is_file():
            config["settings"] = {"python.defaultInterpreterPath": python_path, "ruff.path": [ruff_path]}

    def replace_paths(value):
        if isinstance(value, str):
            return replacements.get(value, value)
        if isinstance(value, list):
            return [replace_paths(item) for item in value]
        if isinstance(value, dict):
            return {key: replace_paths(item) for key, item in value.items()}
        return value

    for key, filename in (("tasks", "tasks.json"), ("launch", "launch.json")):
        if not (project / ".vscode" / filename).is_file():
            config[key] = replace_paths(json.loads((template / filename).read_text()))
            if cargo and key == "tasks":
                for task in config[key].get("tasks", []):
                    if task.get("type") == "process" and task.get("command") == "cargo":
                        task["command"] = cargo
    if len(config) == 1:
        return project

    payload = (json.dumps(config, ensure_ascii=False, indent=2) + "\n").encode()
    digest = hashlib.sha256(payload).hexdigest()
    directory = state / "generated-workspaces"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = directory / f"{digest}.code-workspace"
    # Publish atomically and preserve any existing file, including user edits.
    with tempfile.NamedTemporaryFile(dir=directory, delete=False) as temporary:
        temporary.write(payload)
        temporary_path = Path(temporary.name)
    try:
        try:
            os.link(temporary_path, target)
        except FileExistsError:
            if target.is_symlink():
                raise ValueError(f"Generated workspace was modified: {target}")
            if target.read_bytes() != payload:
                if template.parent.name != "rust" or not is_saved_rust_feature_selection(target, config):
                    raise ValueError(f"Generated workspace was modified: {target}")
    finally:
        temporary_path.unlink(missing_ok=True)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--python")
    parser.add_argument("--ruff")
    parser.add_argument("--cargo")
    parser.add_argument("state", type=Path)
    parser.add_argument("template", type=Path)
    parser.add_argument("project", type=Path)
    args = parser.parse_args()
    try:
        print(prepare_workspace(args.state, args.template, args.project, args.python, args.ruff, args.cargo))
    except (OSError, ValueError, TypeError) as error:
        sys.exit(f"Could not prepare RSCode workspace: {error}")
