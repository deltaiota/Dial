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


class FakeView:
    def __init__(self):
        self.canvas_object = object()
        self.foreground = FakeManagedColor(FakeQColor(0.1, 0.2, 0.3, 0.4))
        self.brush_size = 10.0

    def canvas(self):
        return self.canvas_object

    def foregroundColor(self):
        return self.foreground

    def setForeGroundColor(self, color):
        self.foreground = color

    def brushSize(self):
        return self.brush_size

    def setBrushSize(self, value):
        self.brush_size = round(value, 2)


class FakeWindow:
    def __init__(self, view):
        self.view = view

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
        return KritaFacade(self.application, FakeManagedColor, FakeQColor)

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
        self.assertEqual(facade.adjust_brush_size(3, False), 13.0)
        self.assertEqual(facade.adjust_brush_size(-7, True), 12.3)
        self.assertEqual(facade.adjust_brush_size(-1000, False), 0.01)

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
            facade.step_current_tool(1)


if __name__ == "__main__":
    unittest.main()
