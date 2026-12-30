#!/usr/bin/env python3
"""Run the pinned Blood CLI in the package containing an active file."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys


def package_for(path: Path) -> Path:
    path = path.resolve()
    if path.is_file() or not path.is_dir():
        path = path.parent
    for directory in (path, *path.parents):
        if (directory / "package.blood").is_file():
            return directory
    raise ValueError(f"No package.blood found above {path}")


def entry_for(package: Path) -> str:
    manifest = (package / "package.blood").read_text()
    match = re.search(r'\bentry\s*:\s*"([A-Za-z_][\w.]*)"', manifest)
    if not match:
        raise ValueError(f"No simple entry found in {package / 'package.blood'}")
    return match.group(1)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "test", "lint", "build", "run"))
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--file", type=Path, help="File or directory inside a package")
    selection.add_argument("--all", action="store_true", help="All packages in examples/")
    args = parser.parse_args()
    try:
        if args.all:
            root = Path.cwd()
            packages = sorted(p.parent for p in (root / "examples").glob("*/package.blood"))
            if not packages:
                raise ValueError("No example packages found")
        else:
            packages = [package_for(args.file or Path.cwd())]
        env = dict(os.environ)
        env.setdefault("BLOOD_CPU", "generic")
        for package in packages:
            command = ["blood", args.action]
            if args.action == "build":
                output = package / "build" / "main"
                output.parent.mkdir(exist_ok=True)
                command += [entry_for(package), "--dev", "--symbols", "-o", str(output)]
            print(f"{package.name}: {' '.join(command)}", flush=True)
            subprocess.run(command, cwd=package, env=env, check=True)
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
