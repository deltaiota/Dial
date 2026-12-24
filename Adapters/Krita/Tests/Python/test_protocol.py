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

from dial_krita.krita_api import KritaOperationError
from dial_krita.protocol import RequestHandler


def context_mappings():
    return {
        "brush": {"normal": "size", "held": "opacity"},
        "dynamicBrush": {"normal": "size", "held": "fine"},
        "multibrush": {"normal": "flow", "held": "fine"},
        "fill": {"normal": "opacity", "held": "size"},
        "gradient": {"normal": "opacity", "held": "fine"},
        "zoom": {"normal": "zoom", "held": "rotation"},
    }


class FakeFacade:
    def __init__(self):
        self.calls = []
        self.view = True
        self.rgba = [0.1, 0.2, 0.3, 0.4]

    def has_view(self):
        self.calls.append(("status",))
        return self.view

    def foreground_rgba(self):
        self.calls.append(("color",))
        return self.rgba

    def set_foreground_rgba(self, rgba):
        self.calls.append(("setColor", rgba))
        return [0.11, 0.22, 0.33, 0.44]

    def adjust_brush_size(self, delta, fine):
        self.calls.append(("adjustTool", delta, fine))
        return 12.25

    def step_current_tool(self, delta):
        self.calls.append(("stepTool", delta))

    def brush_parameter(self, parameter, delta, fine):
        self.calls.append(("brushParameter", parameter, delta, fine))
        return {"size": 12.25, "opacity": 0.75, "flow": 0.5}[parameter]

    def contextual_tool(self, token, mappings, delta, held):
        self.calls.append(("contextTool", token, mappings, delta, held))
        parameter = mappings["zoom"]["held" if held else "normal"]
        if parameter == "rotation":
            return "a" * 32, "zoom", parameter, -12.0, -15.0
        return "a" * 32, "zoom", parameter, 1.5, None

    def canvas_rotation(self, delta, fine):
        self.calls.append(("canvasRotation", delta, fine))
        return -175.5, 179.5


class RequestHandlerTests(unittest.TestCase):
    def setUp(self):
        self.facade = FakeFacade()
        self.handler = RequestHandler(self.facade, process_id=123)

    def send(self, value):
        return self.handler.handle_line(json.dumps(value))

    def test_status_is_the_only_operation_that_may_omit_pid(self):
        self.assertEqual(
            self.send({"version": 1, "op": "status"}),
            {"ok": True, "pid": 123, "hasView": True},
        )
        for operation in (
            "color", "setColor", "adjustTool", "stepTool",
            "brushParameter", "canvasRotation",
        ):
            request = {"version": 1, "op": operation}
            if operation == "setColor":
                request["rgba"] = [0, 0, 0, 1]
            elif operation in ("adjustTool", "canvasRotation"):
                request.update(delta=1, fine=False)
            elif operation == "brushParameter":
                request.update(parameter="opacity", delta=0, fine=False)
            elif operation == "stepTool":
                request["delta"] = 1
            response = self.send(request)
            self.assertFalse(response["ok"])
            self.assertEqual(response["error"], "pid is required")

    def test_context_requires_valid_mappings_before_resolving_a_tool(self):
        mappings = context_mappings()
        request = dict(
            version=1, op="contextTool", pid=123, delta=3,
            fine=False, mappings=mappings,
        )
        invalid_mappings = [
            None,
            {},
            {**mappings, "brush": {"normal": "fine", "held": "size"}},
            {**mappings, "zoom": {"normal": "zoom", "held": "spacing"}},
            {**mappings, "fill": {"normal": "opacity"}},
        ]
        invalid_requests = [
            dict(pid=999), dict(token=None), dict(token=""), dict(delta=0),
            dict(delta=True), dict(fine=1), dict(parameter="size"),
            *(dict(mappings=value) for value in invalid_mappings),
        ]
        for invalid in invalid_requests:
            self.assertFalse(self.send({**request, **invalid})["ok"])
        self.assertEqual(self.facade.calls, [])

        reply = self.send(request)
        self.assertEqual(reply, dict(
            ok=True, pid=123, tool="zoom", parameter="zoom",
            token="a" * 32, value=1.5, unit="scale",
        ))
        held_reply = self.send({**request, "token": reply["token"], "fine": True})
        self.assertEqual(held_reply, dict(
            ok=True, pid=123, tool="zoom", parameter="rotation",
            token="a" * 32, value=-12.0, previous=-15.0, unit="degrees",
        ))
        self.assertEqual(self.facade.calls, [
            ("contextTool", None, mappings, 3, False),
            ("contextTool", "a" * 32, mappings, 3, True),
        ])

    def test_wrong_pid_cannot_read_or_write(self):
        requests = [
            {"version": 1, "pid": 999, "op": "color"},
            {
                "version": 1,
                "pid": 999,
                "op": "setColor",
                "rgba": [0, 0, 0, 1],
            },
            {
                "version": 1,
                "pid": 999,
                "op": "adjustTool",
                "delta": 1,
                "fine": False,
            },
            {"version": 1, "pid": 999, "op": "stepTool", "delta": 1},
            {
                "version": 1, "pid": 999, "op": "brushParameter",
                "parameter": "flow", "delta": 0, "fine": False,
            },
            {
                "version": 1, "pid": 999, "op": "canvasRotation",
                "delta": 0, "fine": False,
            },
        ]
        for request in requests:
            self.assertEqual(
                self.send(request),
                {"ok": False, "pid": 123, "error": "pid does not match Krita"},
            )
        self.assertEqual(self.facade.calls, [])

    def test_color_operations_return_read_back_values(self):
        self.assertEqual(
            self.send({"version": 1, "pid": 123, "op": "color"}),
            {"ok": True, "pid": 123, "rgba": [0.1, 0.2, 0.3, 0.4], "conditional": True},
        )
        self.assertEqual(
            self.send(
                {
                    "version": 1,
                    "pid": 123,
                    "op": "setColor",
                    "rgba": [0.5, 0.6, 0.7, 0.8],
                }
            ),
            {"ok": True, "pid": 123, "rgba": [0.11, 0.22, 0.33, 0.44], "applied": True},
        )
        self.assertEqual(
            self.facade.calls[-1],
            ("setColor", [0.5, 0.6, 0.7, 0.8]),
        )

    def test_conditional_edit_never_overwrites_an_eyedropper_pick(self):
        edit = {"version": 1, "pid": 123, "op": "setColor",
                "rgba": [0, 1, 0, 1], "expected": [1, 0, 0, 1]}
        conflict = self.send(edit)
        self.assertFalse(conflict["applied"])
        self.assertEqual(conflict["rgba"], self.facade.rgba)
        self.assertEqual(self.facade.calls, [("color",)])
        edit["expected"] = conflict["rgba"]
        self.assertTrue(self.send(edit)["applied"])
        self.assertEqual(self.facade.calls[-1], ("setColor", edit["rgba"]))
        edit["expected"] = None
        self.assertFalse(self.send(edit)["ok"])

    def test_step_reports_a_measured_brush_change(self):
        self.facade.step_current_tool = lambda delta: 23.5
        self.assertEqual(
            self.send({"version": 1, "pid": 123, "op": "stepTool", "delta": 1}),
            {"ok": True, "pid": 123, "value": 23.5, "unit": "px"},
        )

    def test_adjust_tool_returns_native_read_back(self):
        self.assertEqual(
            self.send(
                {
                    "version": 1,
                    "pid": 123,
                    "op": "adjustTool",
                    "delta": -3,
                    "fine": True,
                }
            ),
            {"ok": True, "pid": 123, "value": 12.25, "unit": "px"},
        )
        self.assertEqual(self.facade.calls, [("adjustTool", -3, True)])

    def test_brush_parameter_returns_typed_units_and_forwards_read_click(self):
        requests = (
            ("size", 0, False, 12.25, "px"),
            ("opacity", 4, False, 0.75, "fraction"),
            ("flow", -3, True, 0.5, "fraction"),
        )
        for parameter, delta, fine, value, unit in requests:
            self.assertEqual(
                self.send({
                    "version": 1, "pid": 123, "op": "brushParameter",
                    "parameter": parameter, "delta": delta, "fine": fine,
                }),
                {"ok": True, "pid": 123, "value": value, "unit": unit},
            )
        self.assertEqual(self.facade.calls[0],
                         ("brushParameter", "size", 0, False))

    def test_canvas_rotation_returns_actual_and_previous_angles(self):
        self.assertEqual(
            self.send({
                "version": 1, "pid": 123, "op": "canvasRotation",
                "delta": 5, "fine": True,
            }),
            {
                "ok": True, "pid": 123, "value": -175.5,
                "previous": 179.5, "unit": "degrees",
            },
        )
        self.assertEqual(self.facade.calls,
                         [("canvasRotation", 5, True)])

    def test_parameter_operations_reject_invalid_fields_without_host_calls(self):
        invalid = (
            {
                "version": 1, "pid": 123, "op": "brushParameter",
                "parameter": "spacing", "delta": 1, "fine": False,
            },
            {
                "version": 1, "pid": 123, "op": "brushParameter",
                "parameter": "opacity", "delta": 1.0, "fine": False,
            },
            {
                "version": 1, "pid": 123, "op": "brushParameter",
                "parameter": "flow", "delta": 1, "fine": 0,
            },
            {
                "version": 1, "pid": 123, "op": "canvasRotation",
                "delta": True, "fine": False,
            },
            {
                "version": 1, "pid": 123, "op": "canvasRotation",
                "delta": 0, "fine": "false",
            },
        )
        for request in invalid:
            self.assertFalse(self.send(request)["ok"])
        self.assertEqual(self.facade.calls, [])

    def test_step_tool_uses_signed_bounded_steps_without_a_fake_value(self):
        self.assertEqual(
            self.send(
                {"version": 1, "pid": 123, "op": "stepTool", "delta": -2}
            ),
            {"ok": True, "pid": 123},
        )
        self.assertEqual(self.facade.calls, [("stepTool", -2)])
        for invalid in (-33, 0, 33, 1.0, True):
            response = self.send(
                {"version": 1, "pid": 123, "op": "stepTool", "delta": invalid}
            )
            self.assertFalse(response["ok"])

    def test_rejects_non_finite_out_of_range_and_extra_input(self):
        invalid_rgba = (
            [0, 0, 0],
            [0, 0, 0, 1.1],
            [0, 0, 0, True],
            [0, 0, 0, float("nan")],
        )
        for rgba in invalid_rgba:
            response = self.send(
                {"version": 1, "pid": 123, "op": "setColor", "rgba": rgba}
            )
            self.assertFalse(response["ok"])
        self.assertFalse(
            self.send({"version": 1, "op": "status", "script": "anything"})[
                "ok"
            ]
        )
        self.assertFalse(self.handler.handle_line('{"version":1,"op":"status","x":NaN}')["ok"])

    def test_host_errors_are_protocol_errors_and_unexpected_details_are_hidden(self):
        def unavailable():
            raise KritaOperationError("no active view")

        self.facade.foreground_rgba = unavailable
        self.assertEqual(
            self.send({"version": 1, "pid": 123, "op": "color"}),
            {"ok": False, "pid": 123, "error": "no active view"},
        )

        def unexpected():
            raise RuntimeError("/private/secret")

        self.facade.foreground_rgba = unexpected
        self.assertEqual(
            self.send({"version": 1, "pid": 123, "op": "color"}),
            {"ok": False, "pid": 123, "error": "Krita operation failed"},
        )


if __name__ == "__main__":
    unittest.main()
