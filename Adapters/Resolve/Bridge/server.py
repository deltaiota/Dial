"""Local timeline commands for the bundled ResolvePython interpreter."""

import json
from pathlib import Path
import select
import socket
import sys

# ResolvePython runs in isolated mode and omits the script directory.
if sys.flags.isolated:
    sys.path.insert(0, str(Path(__file__).resolve().parent))

from timeline import TimelineError, execute, validate_request


def dispatch(data, connect):
    try:
        request = json.loads(data)
    except (ValueError, RecursionError):
        return {"ok": False, "error": "invalidRequest"}
    if not isinstance(request, dict) or type(request.get("version")) is not int or request["version"] != 1:
        return {"ok": False, "error": "invalidRequest"}
    op = request.get("op")
    delta = request.get("delta", 0)
    expected = {"version", "op"} if op in ("status", "addMarker") else {"version", "op", "delta"}
    if set(request) != expected:
        return {"ok": False, "error": "invalidRequest"}
    try:
        validate_request(op, delta)
        resolve = connect()
        if resolve is None:
            return {"ok": False, "error": "offline"}
        return execute(resolve, op, delta)
    except TimelineError as error:
        return {"ok": False, "error": str(error)}
    except (AttributeError, TypeError, ValueError, RuntimeError, OSError):
        # Resolve's remote objects can disappear mid-call. Never retry a seek.
        return {"ok": False, "error": "unavailable"}


def exchange(client, connect):
    client.settimeout(0.3)
    with client.makefile("rb") as reader:
        line = reader.readline(512)
        if not line.endswith(b"\n"):
            return
        reply = dispatch(line, connect)
        client.sendall(json.dumps(reply, ensure_ascii=False, allow_nan=False).encode() + b"\n")


def serve(connect):
    with socket.socket() as listener:
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(("127.0.0.1", 49383))
        listener.listen(4)
        print("dial:ready", flush=True)
        while True:
            readable, _, _ = select.select([sys.stdin, listener], [], [])
            # The containing app owns the other end of this pipe, even if it crashes.
            if sys.stdin in readable:
                return
            client, _ = listener.accept()
            with client:
                try:
                    exchange(client, connect)
                except (TimeoutError, ConnectionError):
                    continue


if __name__ == "__main__":
    import DaVinciResolveScript

    serve(lambda: DaVinciResolveScript.scriptapp("Resolve"))
