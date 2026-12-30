#!/usr/bin/env python3
"""Exercise the pinned Blood language server over its stdio protocol."""
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time


class Client:
    def __init__(self, process):
        self.process = process
        self.buffer = b""
        self.next_id = 0
        self.notifications = []

    def send(self, message):
        data = json.dumps({"jsonrpc": "2.0", **message}, ensure_ascii=False).encode()
        self.process.stdin.write(f"Content-Length: {len(data)}\r\n\r\n".encode() + data)
        self.process.stdin.flush()

    def receive(self, deadline):
        while True:
            end = self.buffer.find(b"\r\n\r\n")
            if end >= 0:
                headers = self.buffer[:end].decode("ascii").split("\r\n")
                length = next((int(h.split(":", 1)[1].strip()) for h in headers
                               if h.lower().startswith("content-length:")), None)
                if length is None or not 0 <= length <= 16 * 1024 * 1024:
                    raise ValueError("Invalid LSP frame length")
                if len(self.buffer) >= end + 4 + length:
                    body = self.buffer[end + 4:end + 4 + length]
                    self.buffer = self.buffer[end + 4 + length:]
                    return json.loads(body)
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([self.process.stdout], [], [], remaining)[0]:
                raise TimeoutError("Blood LSP did not respond")
            chunk = os.read(self.process.stdout.fileno(), 65536)
            if not chunk:
                raise EOFError("Blood LSP closed stdout")
            self.buffer += chunk

    def handle(self, message):
        if "method" in message and "id" in message:
            self.send({"id": message["id"], "error": {"code": -32601, "message": "Unsupported"}})
        elif "method" in message:
            self.notifications.append(message)

    def request(self, method, params):
        self.next_id += 1
        request_id = self.next_id
        self.send({"id": request_id, "method": method, "params": params})
        deadline = time.monotonic() + 90
        while True:
            message = self.receive(deadline)
            if "method" not in message and message.get("id") == request_id:
                if "error" in message:
                    raise RuntimeError(f"{method}: {message['error']}")
                return message.get("result")
            self.handle(message)

    def notify(self, method, params):
        self.send({"method": method, "params": params})

    def wait_for_diagnostics(self, uri):
        deadline = time.monotonic() + 90
        while True:
            for message in self.notifications:
                params = message.get("params", {})
                if (message.get("method") == "textDocument/publishDiagnostics"
                        and params.get("uri") == uri and params.get("diagnostics")):
                    return params["diagnostics"]
            self.notifications.clear()
            self.handle(self.receive(deadline))


def names(symbols):
    for symbol in symbols:
        yield symbol["name"]
        yield from names(symbol.get("children", []))


def main():
    source = Path(sys.argv[1]).resolve()
    uri = source.as_uri()
    text = source.read_text()
    with tempfile.TemporaryFile() as errors:
        process = subprocess.Popen(["blood", "lsp"], stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=errors)
        client = Client(process)
        try:
            result = client.request("initialize", {
                "processId": os.getpid(), "rootUri": Path.cwd().as_uri(), "capabilities": {}
            })
            caps = result["capabilities"]
            for name in ("hoverProvider", "definitionProvider", "documentSymbolProvider",
                         "workspaceSymbolProvider", "foldingRangeProvider"):
                assert caps.get(name), f"Missing LSP capability {name}: {caps}"
            client.notify("initialized", {})
            client.notify("textDocument/didOpen", {"textDocument": {
                "uri": uri, "languageId": "blood", "version": 1, "text": text
            }})
            doc = {"textDocument": {"uri": uri}}
            symbols = client.request("textDocument/documentSymbol", doc)
            assert any("twice" in name for name in names(symbols)), symbols
            position = {**doc, "position": {"line": 5, "character": 19}}
            hover = client.request("textDocument/hover", position)
            assert hover and "twice" in json.dumps(hover), hover
            definition = client.request("textDocument/definition", position)
            assert definition, "No definition returned"
            folds = client.request("textDocument/foldingRange", doc)
            assert isinstance(folds, list), folds
            workspace = client.request("workspace/symbol", {"query": "twice"})
            assert any("twice" in x["name"] for x in workspace), workspace
            client.notifications.clear()
            client.notify("textDocument/didChange", {
                "textDocument": {"uri": uri, "version": 2},
                "contentChanges": [{"text": text + "\npub fn broken() -> u64 { true }\n"}]
            })
            diagnostics = client.wait_for_diagnostics(uri)
            assert diagnostics, "No diagnostics for invalid source"
            client.notify("textDocument/didClose", doc)
            client.request("shutdown", None)
            client.notify("exit", None)
            process.wait(timeout=10)
            print("Blood LSP passed initialization, symbols, hover, definition, folding and diagnostics")
        except Exception:
            errors.seek(0)
            print(errors.read().decode(errors="replace"), file=sys.stderr)
            raise
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()


if __name__ == "__main__":
    main()
