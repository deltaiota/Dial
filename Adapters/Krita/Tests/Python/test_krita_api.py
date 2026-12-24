from pathlib import Path
import sys
import types
import unittest


PLUGIN_ROOT = Path(__file__).parents[2] / "Bridge" / "pykrita"
if "dial_krita" not in sys.modules:
    package = types.ModuleType("dial_krita")
    package.__path__ = [str(PLUGIN_ROOT / "dial_krita")]
    sys.modules["dial_krita"] = package

from dial_krita.krita_api import KritaFacade, KritaOperationError


def context_mappings():
    return {
        "brush": {"normal": "size", "held": "fine"},
        "dynamicBrush": {"normal": "size", "held": "fine"},
        "multibrush": {"normal": "size", "held": "fine"},
        "fill": {"normal": "opacity", "held": "fine"},
        "gradient": {"normal": "opacity", "held": "fine"},
        "zoom": {"normal": "zoom", "held": "fine"},
    }


class FakeQColor:
    def __init__(self, red, green, blue, alpha):
        self.values = (red, green, blue, alpha)

    @classmethod
    def fromRgbF(cls, red, green, blue, alpha):
        return cls(red, green, blue, alpha)

    def redF(self):
        return self.values[0]

    def greenF(self):
        return self.values[1]

    def blueF(self):
        return self.values[2]

    def alphaF(self):
        return self.values[3]


class FakeManagedColor:
    converted = None

    def __init__(
        self,
        rendered,
        model="LABA",
        depth="F16",
        profile="Custom Lab Profile",
    ):
        self.rendered = rendered
        self.model = model
        self.depth = depth
        self.profile = profile
        self.space_change = None

    @classmethod
    def fromQColor(cls, qcolor, canvas):
        cls.converted = cls(qcolor, model="RGBA", depth="U8", profile="sRGB")
        cls.converted.source_canvas = canvas
        return cls.converted

    def colorForCanvas(self, canvas):
        return self.rendered

    def colorModel(self):
        return self.model

    def colorDepth(self):
        return self.depth

    def colorProfile(self):
        return self.profile

    def setColorSpace(self, model, depth, profile):
        self.space_change = (model, depth, profile)
        self.model, self.depth, self.profile = self.space_change
        return True


class FakeAction:
    def __init__(self, enabled=True):
        self.enabled = enabled
        self.trigger_count = 0

    def isEnabled(self):
        return self.enabled

    def trigger(self):
        self.trigger_count += 1


class FakeSignal:
    def __init__(self):
        self.callbacks = []

    def connect(self, callback):
        self.callbacks.append(callback)

    def emit(self):
        for callback in self.callbacks:
            callback()


class FakeToolButton:
    def __init__(self, name):
        self.name = name
        self.checked = True

    def objectName(self):
        return self.name

    def isEnabled(self):
        return True

    def isChecked(self):
        return self.checked


class FakeCanvas:
    def __init__(self):
        self.angle = 0.0
        self.set_values = []
        self.reset_count = 0
        self.zoom = 1.0

    def zoomLevel(self):
        return self.zoom

    def setZoomLevel(self, value):
        self.zoom = min(4.0, value)

    def rotation(self):
        return self.angle

    def setRotation(self, value):
        self.set_values.append(value)
        self.angle = round(value, 2)

    def resetRotation(self):
        self.reset_count += 1
        self.angle = 0.0


class FakeView:
    def __init__(self):
        self.canvas_object = FakeCanvas()
        self.currentToolChanged = FakeSignal()
        self.currentBrushPresetChanged = FakeSignal()
        self.foreground = FakeManagedColor(FakeQColor(0.1, 0.2, 0.3, 0.4))
        self.brush_size = 10.0
        self.opacity = 0.6
        self.flow = 0.4
        self.size_writes = []
        self.opacity_writes = []
        self.flow_writes = []

    def visible(self):
        return True

    def canvas(self):
        return self.canvas_object

    def foregroundColor(self):
        return self.foreground

    def setForeGroundColor(self, color):
        self.foreground = color

    def brushSize(self):
        return self.brush_size

    def setBrushSize(self, value):
        self.size_writes.append(value)
        self.brush_size = round(value, 2)

    def paintingOpacity(self):
        return self.opacity

    def setPaintingOpacity(self, value):
        self.opacity_writes.append(value)
        self.opacity = round(value, 2)

    def paintingFlow(self):
        return self.flow

    def setPaintingFlow(self, value):
        self.flow_writes.append(value)
        self.flow = round(value, 3)


class FakeWindow:
    def __init__(self, view):
        self.view = view
        self.activeViewChanged = FakeSignal()
        self.active = True
        self.buttons = [FakeToolButton("KritaShape/KisToolBrush")]

    def qwindow(self):
        return self

    def isActiveWindow(self):
        return self.active

    def findChildren(self, button_type):
        return self.buttons

    def activeView(self):
        return self.view


class FakeApplication:
    def __init__(self, view=None):
        self.window = FakeWindow(view) if view is not None else None
        self.actions = {
            "increase_brush_size": FakeAction(),
            "decrease_brush_size": FakeAction(),
        }
        self.requested_actions = []

    def activeWindow(self):
        return self.window

    def action(self, name):
        self.requested_actions.append(name)
        return self.actions.get(name)


class KritaFacadeTests(unittest.TestCase):
    def make_facade(self, view=None):
        self.application = FakeApplication(view)
        return KritaFacade(self.application, FakeManagedColor, FakeQColor, FakeToolButton)

    def test_context_does_not_retarget_on_tool_view_preset_or_focus_changes(self):
        for change in ("tool", "view", "preset", "focus", "roundtrip"):
            with self.subTest(change=change):
                view = FakeView()
                facade = self.make_facade(view)
                window = self.application.window
                token, tool, parameter, value, previous = facade.contextual_tool(
                    None, context_mappings(), 3, False
                )
                self.assertEqual((tool, parameter, value, previous),
                                 ("brush", "size", 10.3, None))
                if change == "tool":
                    window.buttons[0].checked = False
                    window.buttons.append(FakeToolButton("KritaFill/KisToolFill"))
                elif change == "view":
                    window.view = FakeView()
                elif change == "preset":
                    view.currentBrushPresetChanged.emit()
                elif change == "focus":
                    window.active = False
                else:
                    view.currentToolChanged.emit()
                with self.assertRaises(KritaOperationError):
                    facade.contextual_tool(token, context_mappings(), 7, False)
                self.assertEqual(len(view.size_writes), 1)
                self.assertEqual(window.view.opacity_writes, [])
                if change == "view":
                    self.assertEqual(window.view.size_writes, [])

    def test_context_zoom_and_opacity_use_actual_values_and_fine_adjustment(self):
        view = FakeView()
        facade = self.make_facade(view)
        window = self.application.window
        window.buttons = [FakeToolButton("KritaFill/KisToolGradient")]
        mappings = context_mappings()
        token, tool, parameter, value, previous = facade.contextual_tool(
            None, mappings, 10, True
        )
        self.assertEqual((tool, parameter, value, previous),
                         ("gradient", "opacity", 0.61, None))
        self.assertEqual(
            facade.contextual_tool(token, mappings, -10, False),
            (token, "gradient", "opacity", 0.51, None),
        )
        window.buttons = [FakeToolButton("ZoomTool")]
        new_token, tool, parameter, value, previous = facade.contextual_tool(
            None, mappings, 100, False
        )
        self.assertNotEqual(token, new_token)
        self.assertEqual((tool, parameter, value, previous),
                         ("zoom", "zoom", 2.0, None))
        self.assertEqual(
            facade.contextual_tool(new_token, mappings, 400, False)[3], 4.0
        )
        self.assertEqual(view.size_writes, [])

    def test_context_supports_mapped_parameters_for_all_six_tools(self):
        mappings = {
            "brush": {"normal": "size", "held": "opacity"},
            "dynamicBrush": {"normal": "opacity", "held": "flow"},
            "multibrush": {"normal": "flow", "held": "size"},
            "fill": {"normal": "opacity", "held": "zoom"},
            "gradient": {"normal": "zoom", "held": "rotation"},
            "zoom": {"normal": "zoom", "held": "rotation"},
        }
        tool_objects = (
            ("KritaShape/KisToolBrush", "brush", "size", "opacity"),
            ("KritaShape/KisToolDyna", "dynamicBrush", "opacity", "flow"),
            ("KritaShape/KisToolMultiBrush", "multibrush", "flow", "size"),
            ("KritaFill/KisToolFill", "fill", "opacity", "zoom"),
            ("KritaFill/KisToolGradient", "gradient", "zoom", "rotation"),
            ("ZoomTool", "zoom", "zoom", "rotation"),
        )
        for object_name, expected_tool, expected_parameter, expected_held in tool_objects:
            with self.subTest(tool=expected_tool):
                view = FakeView()
                facade = self.make_facade(view)
                self.application.window.buttons = [FakeToolButton(object_name)]
                token, tool, parameter, _, _ = facade.contextual_tool(
                    None, mappings, 2, False
                )
                self.assertEqual((tool, parameter),
                                 (expected_tool, expected_parameter))
                held = facade.contextual_tool(token, mappings, 2, True)
                self.assertEqual(held[1:3], (expected_tool, expected_held))

        view = FakeView()
        facade = self.make_facade(view)
        self.application.window.buttons = [FakeToolButton("ZoomTool")]
        token, _, _, _, _ = facade.contextual_tool(None, mappings, 10, False)
        result = facade.contextual_tool(token, mappings, 10, True)
        self.assertEqual(result[1:3], ("zoom", "rotation"))
        self.assertEqual(result[3:], (10.0, 0.0))

    def test_no_document_unsupported_and_ambiguous_tools_do_not_edit(self):
        view = FakeView()
        facade = self.make_facade(view)
        window = self.application.window
        for buttons in ([], [FakeToolButton("KisToolTransform")], window.buttons + [FakeToolButton("ZoomTool")]):
            window.buttons = buttons
            with self.assertRaises(KritaOperationError):
                facade.contextual_tool(None, context_mappings(), 10, False)
        window.view = None
        with self.assertRaises(KritaOperationError):
            facade.contextual_tool(None, context_mappings(), 10, False)
        self.assertEqual(view.size_writes, [])
        self.assertEqual(view.canvas().zoomLevel(), 1.0)

    def test_reads_unpremultiplied_rgba_including_alpha(self):
        facade = self.make_facade(FakeView())
        self.assertEqual(facade.foreground_rgba(), [0.1, 0.2, 0.3, 0.4])

    def test_setting_srgb_rgba_retains_existing_managed_color_space(self):
        view = FakeView()
        facade = self.make_facade(view)
        self.assertEqual(
            facade.set_foreground_rgba([0.6, 0.5, 0.4, 0.3]),
            [0.6, 0.5, 0.4, 0.3],
        )
        converted = FakeManagedColor.converted
        self.assertIs(view.foreground, converted)
        self.assertIs(converted.source_canvas, view.canvas_object)
        self.assertEqual(
            converted.space_change,
            ("LABA", "F16", "Custom Lab Profile"),
        )

    def test_adjusts_native_brush_size_and_returns_actual_read_back(self):
        view = FakeView()
        facade = self.make_facade(view)
        self.assertEqual(facade.adjust_brush_size(3, False), 10.3)
        self.assertEqual(facade.adjust_brush_size(-7, True), 10.23)
        self.assertEqual(facade.adjust_brush_size(-1000, False), 0.01)

    def test_brush_size_scales_proportionally_across_sizes_and_speeds(self):
        for initial, fine, scale in (
            (1.0, False, 1.01),
            (100.0, False, 1.01),
            (100.0, True, 1.001),
        ):
            with self.subTest(initial=initial, fine=fine):
                view = FakeView()
                view.brush_size = initial
                facade = self.make_facade(view)

                facade.adjust_brush_size(10, fine)

                self.assertAlmostEqual(
                    view.size_writes[-1], initial * scale**10
                )

    def test_brush_size_reverses_and_clamps_at_minimum(self):
        view = FakeView()
        facade = self.make_facade(view)

        self.assertEqual(facade.adjust_brush_size(25, False), 12.82)
        self.assertEqual(facade.adjust_brush_size(-25, False), 10.0)
        view.brush_size = 0.02
        self.assertEqual(facade.adjust_brush_size(-1000, False), 0.01)
        self.assertEqual(view.size_writes[-1], facade.MINIMUM_BRUSH_SIZE)

    def test_brush_parameters_use_native_units_limits_and_actual_readback(self):
        view = FakeView()
        facade = self.make_facade(view)

        self.assertEqual(facade.brush_parameter("size", 3, False), 10.3)
        self.assertEqual(facade.brush_parameter("opacity", 7, True), 0.61)
        self.assertEqual(view.flow, 0.4)
        self.assertEqual(facade.brush_parameter("flow", 80, False), 1.0)
        self.assertEqual(facade.brush_parameter("flow", -200, False), 0.0)
        self.assertEqual(view.opacity, 0.61)
        self.assertEqual(view.brush_size, 10.3)
        self.assertEqual(view.size_writes, [10 * 1.01**3])
        self.assertEqual(view.opacity_writes, [0.607])

    def test_zero_delta_reads_brush_parameter_without_writing(self):
        view = FakeView()
        facade = self.make_facade(view)

        self.assertEqual(facade.brush_parameter("size", 0, False), 10.0)
        self.assertEqual(facade.brush_parameter("opacity", 0, False), 0.6)
        self.assertEqual(facade.brush_parameter("flow", 0, True), 0.4)
        self.assertEqual(view.size_writes, [])
        self.assertEqual(view.opacity_writes, [])
        self.assertEqual(view.flow_writes, [])

    def test_canvas_rotation_uses_actual_readback_and_signed_angles(self):
        view = FakeView()
        view.canvas_object.angle = 179.0
        facade = self.make_facade(view)

        self.assertEqual(facade.canvas_rotation(3, False), (-178.0, 179.0))
        self.assertEqual(view.canvas_object.set_values, [182.0])
        self.assertEqual(facade.canvas_rotation(-5, True), (-178.5, -178.0))

        self.assertEqual(facade.canvas_rotation(0, False), (0.0, -178.5))
        self.assertEqual(view.canvas_object.reset_count, 1)

    def test_parameter_operations_reject_unavailable_values(self):
        view = FakeView()
        facade = self.make_facade(view)
        with self.assertRaisesRegex(KritaOperationError, "unsupported"):
            facade.brush_parameter("spacing", 1, False)

        view.opacity = float("nan")
        with self.assertRaisesRegex(KritaOperationError, "opacity"):
            facade.brush_parameter("opacity", 0, False)

        view.canvas_object.angle = float("inf")
        with self.assertRaisesRegex(KritaOperationError, "rotation"):
            facade.canvas_rotation(1, False)

    def test_steps_only_fixed_native_size_actions(self):
        view = FakeView()
        facade = self.make_facade(view)
        self.assertIsNone(facade.step_current_tool(3))
        self.assertIsNone(facade.step_current_tool(-2))
        self.assertEqual(
            self.application.requested_actions,
            ["increase_brush_size", "decrease_brush_size"],
        )
        self.assertEqual(
            self.application.actions["increase_brush_size"].trigger_count,
            3,
        )
        self.assertEqual(
            self.application.actions["decrease_brush_size"].trigger_count,
            2,
        )

    def test_steps_read_the_final_brush_size_instead_of_guessing_the_scale(self):
        view = FakeView()
        facade = self.make_facade(view)
        action = self.application.actions["increase_brush_size"]
        action.trigger = lambda: view.setBrushSize(view.brushSize() * 1.5)
        self.assertEqual(facade.step_current_tool(2), 22.5)

    def test_rejects_disabled_action_and_missing_view(self):
        view = FakeView()
        facade = self.make_facade(view)
        self.application.actions["increase_brush_size"].enabled = False
        with self.assertRaisesRegex(KritaOperationError, "does not support"):
            facade.step_current_tool(1)

        facade = self.make_facade()
        self.assertFalse(facade.has_view())
        with self.assertRaisesRegex(KritaOperationError, "no active view"):
            facade.foreground_rgba()
        with self.assertRaisesRegex(KritaOperationError, "no active view"):
            facade.adjust_brush_size(1, False)
        with self.assertRaisesRegex(KritaOperationError, "no active view"):
            facade.brush_parameter("opacity", 1, False)
        with self.assertRaisesRegex(KritaOperationError, "no active view"):
            facade.canvas_rotation(1, False)
        with self.assertRaisesRegex(KritaOperationError, "no active view"):
            facade.step_current_tool(1)


if __name__ == "__main__":
    unittest.main()
