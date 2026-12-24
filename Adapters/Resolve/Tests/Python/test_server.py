import json
from pathlib import Path
import socket
import subprocess
import sys
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Bridge"))
import server


class ServerTests(unittest.TestCase):
    def test_entry_point_loads_in_resolve_isolation_mode(self):
        process = subprocess.run(
            [sys.executable, "-I", "-B", "-c",
             "import json, runpy, sys; "
             "dispatch = runpy.run_path(sys.argv[1])['dispatch']; "
             "print(json.dumps(dispatch(sys.stdin.buffer.readline(), lambda: None)))", server.__file__],
            input=b'{"version":1,"op":"status"}\n', capture_output=True, timeout=5, check=True,
        )
        self.assertEqual(json.loads(process.stdout), {"ok": False, "error": "offline"})

    def test_malformed_commands_do_not_touch_resolve(self):
        connect = Mock()
        for raw in [b"[]", b"invalid", b'{"version":true,"op":"status"}',
                    b'{"version":1,"op":"status","delta":1}', b'{"version":1,"op":"move"}',
                    b'{"version":1,"op":"marker","delta":false}', b'{"version":1,"op":"move","delta":1000001}',
                    b'{"version":1,"op":"addMarker","delta":0}', b'{"version":1,"op":"move","delta":0}',
                    b'{"version":1,"op":"unknown","delta":1}']:
            with self.subTest(raw=raw):
                self.assertEqual(server.dispatch(raw, connect), {"ok": False, "error": "invalidRequest"})
        connect.assert_not_called()

    def test_valid_command_reports_disconnected_resolve(self):
        result = server.dispatch(b'{"version":1,"op":"status"}', lambda: None)
        self.assertEqual(result, {"ok": False, "error": "offline"})

    def test_add_marker_is_forwarded_without_a_delta(self):
        with patch.object(server, "execute", return_value={"ok": True}) as execute:
            result = server.dispatch(b'{"version":1,"op":"addMarker"}', lambda: 42)
            self.assertEqual(result, {"ok": True})
            execute.assert_called_once_with(42, "addMarker", 0)

    def test_disconnect_during_marker_seek_never_replays_it(self):
        with patch.object(server, "execute", side_effect=RuntimeError("closed")) as execute:
            result = server.dispatch(b'{"version":1,"op":"marker","delta":-3}', lambda: 42)
            self.assertEqual(result, {"ok": False, "error": "unavailable"})
            execute.assert_called_once_with(42, "marker", -3)

    def test_only_one_complete_command_per_connection(self):
        for line, expected in [(b'{"version":1,"op":"status"}\n', True), (b"x" * 512 + b"\n", False)]:
            with self.subTest(line=line):
                client, worker = socket.socketpair()
                with client, worker:
                    client.sendall(line)
                    connect = Mock(return_value=None)
                    server.exchange(worker, connect)
                    if expected:
                        self.assertEqual(json.loads(client.recv(256)), {"ok": False, "error": "offline"})
                    else:
                        connect.assert_not_called()
