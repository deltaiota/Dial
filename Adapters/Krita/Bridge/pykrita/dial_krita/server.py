# SPDX-License-Identifier: MIT

import json

try:
    from PyQt6.QtCore import QObject, QTimer
    from PyQt6.QtNetwork import QHostAddress, QTcpServer
except ImportError:
    from PyQt5.QtCore import QObject, QTimer
    from PyQt5.QtNetwork import QHostAddress, QTcpServer

from .framing import FramingError, MAX_REQUEST_BYTES, RequestBuffer


class BridgeServer(QObject):
    HOST = "127.0.0.1"
    PORT = 49382
    IDLE_TIMEOUT_MS = 2000
    MAX_PENDING_CONNECTIONS = 8

    def __init__(self, handler, parent=None):
        super().__init__(parent)
        self._handler = handler
        self._server = QTcpServer(self)
        self._server.setMaxPendingConnections(self.MAX_PENDING_CONNECTIONS)
        self._server.newConnection.connect(self._accept_connections)
        self._connections = {}

    def start(self):
        return self._server.listen(QHostAddress(self.HOST), self.PORT)

    def stop(self):
        self._server.close()
        for socket in tuple(self._connections):
            socket.abort()
        self._connections.clear()

    def _accept_connections(self):
        while self._server.hasPendingConnections():
            socket = self._server.nextPendingConnection()
            if socket is None:
                continue
            if not socket.peerAddress().isLoopback():
                socket.disconnected.connect(socket.deleteLater)
                self._send_and_close(socket, self._error("non-local peer rejected"))
                continue

            socket.setReadBufferSize(MAX_REQUEST_BYTES + 1)
            timer = QTimer(socket)
            timer.setSingleShot(True)
            timer.timeout.connect(lambda current=socket: self._expire(current))
            socket.readyRead.connect(lambda current=socket: self._read(current))
            socket.disconnected.connect(
                lambda current=socket: self._discard(current)
            )
            self._connections[socket] = (RequestBuffer(), timer)
            timer.start(self.IDLE_TIMEOUT_MS)
            if socket.bytesAvailable():
                self._read(socket)

    def _read(self, socket):
        state = self._connections.get(socket)
        if state is None:
            return
        request_buffer, timer = state
        timer.start(self.IDLE_TIMEOUT_MS)
        try:
            line = request_buffer.feed(bytes(socket.readAll()))
        except FramingError as error:
            self._finish(socket, self._error(str(error)))
            return
        if line is not None:
            self._finish(socket, self._handler.handle_line(line))

    def _expire(self, socket):
        if socket in self._connections:
            self._finish(socket, self._error("request timed out"))

    def _finish(self, socket, response):
        state = self._connections.pop(socket, None)
        if state is None:
            return
        state[1].stop()
        self._send_and_close(socket, response)

    def _discard(self, socket):
        state = self._connections.pop(socket, None)
        if state is not None:
            state[1].stop()
        socket.deleteLater()

    @staticmethod
    def _send_and_close(socket, response):
        payload = json.dumps(
            response,
            ensure_ascii=False,
            allow_nan=False,
            separators=(",", ":"),
        ).encode("utf-8") + b"\n"
        socket.write(payload)
        socket.disconnectFromHost()

    def _error(self, message):
        return {
            "ok": False,
            "pid": self._handler.process_id,
            "error": message,
        }
