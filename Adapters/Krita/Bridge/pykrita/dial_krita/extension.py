# SPDX-License-Identifier: MIT

try:
    from PyQt6.QtGui import QColor
    from PyQt6.QtWidgets import QToolButton
except ImportError:
    from PyQt5.QtGui import QColor
    from PyQt5.QtWidgets import QToolButton

from krita import Extension, Krita, ManagedColor

from .krita_api import KritaFacade
from .protocol import RequestHandler
from .server import BridgeServer


class DialKritaExtension(Extension):
    def __init__(self, parent):
        super().__init__(parent)
        self._bridge = None

    def setup(self):
        facade = KritaFacade(Krita.instance(), ManagedColor, QColor, QToolButton)
        self._bridge = BridgeServer(RequestHandler(facade), self)
        if not self._bridge.start():
            print("Dial Bridge could not listen on 127.0.0.1:49382")

    def createActions(self, window):
        pass
