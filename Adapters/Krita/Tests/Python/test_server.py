import json
from pathlib import Path
import sys
import types
import unittest


PLUGIN_ROOT = Path(__file__).parents[2] / "Bridge" / "pykrita"
if "dial_krita" not in sys.modules:
    package = types.ModuleType("dial_krita")
    package.__path__ = [str(PLUGIN_ROOT / "dial_krita")]
    sys.modules["dial_krita"] = package


class FakeSignal:
    def __init__(self):
        self.callbacks = []

    def connect(self, callback):
        self.callbacks.append(callback)


class FakeQObject:
    def __init__(self, parent=None):
        self.parent = parent


class FakeTimer(FakeQObject):
    pass


class FakeHostAddress:
    def __init__(self, address, loopback=None):
        self.address = address
        self._loopback = address == "127.0.0.1" if loopback is None else loopback

    def isLoopback(self):
        return self._loopback


class FakeTcpServer(FakeQObject):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.newConnection = FakeSignal()
        self.maximum = None
        self.listened = None
        self.pending = []

    def setMaxPendingConnections(self, maximum):
        self.maximum = maximum

    def listen(self, address, port):
        self.listened = (address.address, port)
        return True

    def hasPendingConnections(self):
        return bool(self.pending)

    def nextPendingConnection(self):
        return self.pending.pop(0)

    def close(self):
        pass


class FakeSocket:
    def __init__(self, loopback):
        self._address = FakeHostAddress("peer", loopback=loopback)
        self.disconnected = FakeSignal()
        self.written = bytearray()
        self.closed = False
        self.deleted = False

    def peerAddress(self):
        return self._address

    def write(self, data):
        self.written.extend(data)

    def disconnectFromHost(self):
        self.closed = True

    def deleteLater(self):
        self.deleted = True


qt6 = types.ModuleType("PyQt6")
qtcore = types.ModuleType("PyQt6.QtCore")
qtnetwork = types.ModuleType("PyQt6.QtNetwork")
qtcore.QObject = FakeQObject
qtcore.QTimer = FakeTimer
qtnetwork.QHostAddress = FakeHostAddress
qtnetwork.QTcpServer = FakeTcpServer
sys.modules.setdefault("PyQt6", qt6)
sys.modules.setdefault("PyQt6.QtCore", qtcore)
sys.modules.setdefault("PyQt6.QtNetwork", qtnetwork)

from dial_krita.server import BridgeServer


class FakeHandler:
    process_id = 123


class BridgeServerTests(unittest.TestCase):
    def test_binds_only_ipv4_loopback_on_fixed_port(self):
        server = BridgeServer(FakeHandler())
        self.assertTrue(server.start())
        self.assertEqual(server._server.listened, ("127.0.0.1", 49382))
        self.assertEqual(server._server.maximum, 8)

    def test_rejects_non_local_peer_with_one_json_line(self):
        server = BridgeServer(FakeHandler())
        socket = FakeSocket(loopback=False)
        server._server.pending.append(socket)
        server._accept_connections()

        self.assertTrue(socket.closed)
        self.assertEqual(len(socket.disconnected.callbacks), 1)
        payload = bytes(socket.written)
        self.assertTrue(payload.endswith(b"\n"))
        self.assertEqual(
            json.loads(payload),
            {"ok": False, "pid": 123, "error": "non-local peer rejected"},
        )

    def test_serializes_exactly_one_utf8_response_line(self):
        socket = FakeSocket(loopback=True)
        BridgeServer._send_and_close(
            socket,
            {"ok": False, "pid": 123, "error": "颜色"},
        )
        self.assertEqual(socket.written.count(b"\n"), 1)
        self.assertEqual(json.loads(bytes(socket.written)), {
            "ok": False,
            "pid": 123,
            "error": "颜色",
        })
        self.assertTrue(socket.closed)


if __name__ == "__main__":
    unittest.main()
