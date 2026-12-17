# SPDX-License-Identifier: MIT

MAX_REQUEST_BYTES = 16 * 1024


class FramingError(ValueError):
    pass


class RequestBuffer:
    """Collect one UTF-8 JSON line while enforcing the wire-size limit."""

    def __init__(self, maximum=MAX_REQUEST_BYTES):
        self._maximum = maximum
        self._data = bytearray()
        self._complete = False

    def feed(self, chunk):
        if self._complete:
            raise FramingError("only one request is allowed")
        self._data.extend(chunk)
        newline = self._data.find(b"\n")
        if newline < 0:
            if len(self._data) > self._maximum:
                raise FramingError("request is too large")
            return None
        if newline > self._maximum:
            raise FramingError("request is too large")
        self._complete = True
        line = bytes(self._data[:newline])
        if not line:
            raise FramingError("request is empty")
        try:
            return line.decode("utf-8", errors="strict")
        except UnicodeDecodeError as error:
            raise FramingError("request is not valid UTF-8") from error
