#!/usr/bin/env python3
"""Run Blood tools for the package containing a source file."""
import argparse
import os
import re
from pathlib import Path
import shlex
import subprocess
import sys

ACTIONS = (
    "check", "test", "test-vm", "test-release", "test-list", "lint",
    "lint-fix", "build", "build-release", "run", "run-file", "bench",
    "profile", "outline", "signatures",
)


def package_for(path: Path) -> Path:
    path = path.resolve()
    if not path.is_dir():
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


def command_for(action, package, source=None, pattern=None, program_args=()):
    if action == "run-file":
        if not source or not source.is_file() or source.suffix != ".blood":
            raise ValueError("run-file requires an existing .blood source file")
        command = ["blood", "run", str(source)]
    elif action == "run":
        command = ["blood", "run"]
    elif action in ("build", "build-release"):
        output = package / "build" / ("release/main" if action == "build-release" else "main")
        flags = ["--release"] if action == "build-release" else ["--dev", "--symbols"]
        command = ["blood", "build", entry_for(package), *flags, "-o", str(output)]
    elif action in ("test", "test-vm", "test-release", "test-list"):
        flags = {
            "test": [], "test-vm": ["--engine", "vm"],
            "test-release": ["--release"], "test-list": ["--list"],
        }[action]
        command = ["blood", "test", *flags]
    elif action == "lint-fix":
        command = ["blood", "lint", "--fix"]
    elif action == "profile":
        command = ["blood", "profile", entry_for(package), "--lines"]
    elif action in ("outline", "signatures"):
        command = ["blood", "map", "--outline" if action == "outline" else "--sig",
                   str(source or ".")]
    else:
        command = ["blood", action]
    if pattern:
        if action not in ("test", "test-vm", "test-release", "test-list", "bench"):
            raise ValueError("--filter is only available for tests and benchmarks")
        command += ["-k", pattern]
    if program_args:
        if action not in ("run", "run-file"):
            raise ValueError("Program arguments require run or run-file")
        command += ["--", *program_args]
    return command


def main(argv=None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    separator = argv.index("--") if "--" in argv else len(argv)
    program_args = argv[separator + 1:] if separator < len(argv) else []
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=ACTIONS)
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--file", type=Path, help="Source file or package directory")
    selection.add_argument("--all", action="store_true", help="All packages in examples/")
    parser.add_argument("--filter", dest="pattern", help="Test or benchmark name filter")
    args = parser.parse_args(argv[:separator])
    try:
        source = args.file.resolve() if args.file else None
        if args.all:
            if args.action == "run-file":
                raise ValueError("run-file requires --file")
            packages = sorted(p.parent for p in (Path.cwd() / "examples").glob("*/package.blood"))
            if not packages:
                raise ValueError("No example packages found")
        elif args.action == "run-file":
            if source is None or not source.is_file() or source.suffix != ".blood":
                raise ValueError("run-file requires an existing .blood source file")
            try:
                packages = [package_for(source)]
            except ValueError:
                packages = [source.parent]
        else:
            packages = [package_for(source or Path.cwd())]
        env = dict(os.environ)
        env.setdefault("BLOOD_CPU", "generic")
        for package in packages:
            command = command_for(args.action, package, source, args.pattern, program_args)
            if args.action in ("build", "build-release"):
                (package / "build" / ("release" if args.action == "build-release" else "")).mkdir(
                    parents=True, exist_ok=True)
            print(f"{package.name}: {shlex.join(command)}", file=sys.stderr, flush=True)
            subprocess.run(command, cwd=package, env=env, check=True)
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
