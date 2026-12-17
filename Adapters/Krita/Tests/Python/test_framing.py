from pathlib import Path
import sys
import types
import unittest


PLUGIN_ROOT = Path(__file__).parents[2] / "Bridge" / "pykrita"
if "dial_krita" not in sys.modules:
    package = types.ModuleType("dial_krita")
    package.__path__ = [str(PLUGIN_ROOT / "dial_krita")]
    sys.modules["dial_krita"] = package

from dial_krita.framing import FramingError, RequestBuffer


class RequestBufferTests(unittest.TestCase):
    def test_fragmented_utf8_line_completes_once(self):
        request = RequestBuffer(maximum=32)
        self.assertIsNone(request.feed(b'{"name":"\xe9'))
        self.assertEqual(request.feed(b'\x9b\xaa"}\n'), '{"name":"雪"}')
        with self.assertRaisesRegex(FramingError, "only one"):
            request.feed(b"{}\n")

    def test_rejects_empty_invalid_utf8_and_oversized_requests(self):
        with self.assertRaisesRegex(FramingError, "empty"):
            RequestBuffer().feed(b"\n")
        with self.assertRaisesRegex(FramingError, "UTF-8"):
            RequestBuffer().feed(b"\xff\n")

        request = RequestBuffer(maximum=4)
        self.assertIsNone(request.feed(b"1234"))
        with self.assertRaisesRegex(FramingError, "too large"):
            request.feed(b"5")

        with self.assertRaisesRegex(FramingError, "too large"):
            RequestBuffer(maximum=4).feed(b"12345\n")

    def test_returns_only_the_first_line_for_one_request_per_connection(self):
        request = RequestBuffer()
        self.assertEqual(request.feed(b"{}\n{\"second\":true}\n"), "{}")


if __name__ == "__main__":
    unittest.main()
