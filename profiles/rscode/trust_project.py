"""Register one explicitly launched local folder in RSCode's profile trust store.

RSCode currently stores trusted URIs in sharedStorage/state.vscdb. Keep this
adapter scoped to the Python profile and fail closed if its data is malformed.
"""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import socket
import sqlite3
import sys

KEY = "content.trust.model.key"


def project_argument(args):
    flags = {"--verbose", "--new-window", "--reuse-window"}
    paths = [arg for arg in args if arg not in flags]
    if len(paths) != 1 or paths[0].startswith("-") or not Path(paths[0]).is_dir():
        return None
    path = Path(paths[0]).resolve()
    home = Path.home().resolve()
    if path == home or path in home.parents:
        print("Skipping automatic trust for the home directory or its ancestors.", file=sys.stderr)
        return None
    return path


def instance_running(state, version):
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    portable = os.environ.get("VSCODE_PORTABLE")
    name = version[:4]
    if "-" in version:
        name += "-" + version.split("-", 1)[1]
    name += "-main.sock"
    if runtime and not portable:
        scope = hashlib.sha256(os.fsencode(str(state))).hexdigest()[:8]
        address = Path(runtime) / f"vscode-{scope}-{name}"
    else:
        address = state / name
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(0.3)
        try:
            client.connect(str(address))
            return True
        except (FileNotFoundError, ConnectionRefusedError):
            return False


def register(state, version, folder):
    directory = state / "shared" / "sharedStorage"
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (state / "trust-bootstrap.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with sqlite3.connect(directory / "state.vscdb", timeout=5) as db:
            db.execute("BEGIN IMMEDIATE")
            db.execute("CREATE TABLE IF NOT EXISTS ItemTable (key TEXT UNIQUE ON CONFLICT REPLACE, value BLOB)")
            row = db.execute("SELECT value FROM ItemTable WHERE key = ?", (KEY,)).fetchone()
            data = json.loads(row[0]) if row else {"uriTrustInfo": []}
            entries = data["uriTrustInfo"]
            if not isinstance(entries, list):
                raise ValueError("Invalid RSCode trust data")
            for entry in entries:
                uri = entry.get("uri", {})
                if entry.get("trusted") and uri.get("scheme") == "file" and not uri.get("authority"):
                    parent = Path(uri["path"])
                    if parent.is_absolute() and (folder == parent or parent in folder.parents):
                        return
            if instance_running(state, version):
                raise RuntimeError(
                    "Close the running RSCode Python profile and relaunch to register "
                    "this folder's trust, or trust it in the editor."
                )
            entries.append({"uri": {"$mid": 1, "scheme": "file", "path": str(folder)}, "trusted": True})
            db.execute(
                "INSERT INTO ItemTable (key, value) VALUES (?, ?) "
                "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                (KEY, json.dumps(data, ensure_ascii=False)),
            )


def main():
    if os.environ.get("RSCODE_TRUST_PROJECT", "1") == "0":
        return
    state, version, *args = sys.argv[1:]
    folder = project_argument(args)
    if folder is not None:
        try:
            register(Path(state), version, folder)
        except (OSError, sqlite3.Error, ValueError, KeyError, TypeError, RuntimeError) as error:
            sys.exit(f"Could not register RSCode folder trust: {error}")


if __name__ == "__main__":
    main()
