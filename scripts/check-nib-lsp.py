"""Exercise the Nib language server's initialization and shutdown over stdio."""
import json
import os
import select
import subprocess
import sys
import time


def main():
    process = subprocess.Popen([sys.argv[1], "lsp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    buffer = b""

    def send(message):
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        process.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
        process.stdin.flush()

    def response(request_id):
        nonlocal buffer
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if b"\r\n\r\n" in buffer:
                header, body = buffer.split(b"\r\n\r\n", 1)
                headers = dict(line.split(b":", 1) for line in header.split(b"\r\n"))
                length = int(next(v for k, v in headers.items() if k.lower() == b"content-length"))
                if len(body) >= length:
                    message = json.loads(body[:length])
                    buffer = body[length:]
                    if message.get("id") == request_id:
                        if "error" in message:
                            raise RuntimeError(message["error"])
                        return message["result"]
                    continue
            ready, _, _ = select.select([process.stdout], [], [], max(0, deadline - time.monotonic()))
            if not ready:
                break
            chunk = os.read(process.stdout.fileno(), 65536)
            if not chunk:
                raise RuntimeError("Nib closed its output before responding")
            buffer += chunk
        raise TimeoutError(f"Timed out waiting for response {request_id}")

    try:
        send({"id": 1, "method": "initialize", "params": {
            "processId": None, "rootUri": None, "capabilities": {}
        }})
        assert isinstance(response(1)["capabilities"], dict)
        send({"method": "initialized", "params": {}})
        send({"id": 2, "method": "shutdown"})
        response(2)
        send({"method": "exit"})
        assert process.wait(timeout=10) == 0
    finally:
        if process.poll() is None:
            process.kill()
            process.wait()


if __name__ == "__main__":
    main()
