# SPDX-License-Identifier: MIT

import math
import uuid


class KritaOperationError(RuntimeError):
    pass


class ContextTarget:
    TOOLS = {
        "KritaShape/KisToolBrush": "brush",
        "KritaShape/KisToolDyna": "dynamicBrush",
        "KritaShape/KisToolMultiBrush": "multibrush",
        "KritaFill/KisToolFill": "fill",
        "KritaFill/KisToolGradient": "gradient",
        "ZoomTool": "zoom",
    }

    def __init__(self, window, view, button_type):
        # Krita's tool actions aren't checkable. The toolbox buttons are.
        buttons = [
            button for button in window.qwindow().findChildren(button_type)
            if button.objectName() in self.TOOLS and button.isChecked()
        ]
        if len(buttons) != 1 or not buttons[0].isEnabled():
            raise KritaOperationError("Unsupported tool")
        self.button = buttons[0]
        self.tool = self.TOOLS[self.button.objectName()]
        self.token = uuid.uuid4().hex
        self.window = window
        self.view = view
        # libkis wraps the underlying view anew on each query. Also catch A → B → A.
        window.activeViewChanged.connect(self.invalidate)
        view.currentToolChanged.connect(self.invalidate)
        if self.tool in ("brush", "dynamicBrush", "multibrush"):
            view.currentBrushPresetChanged.connect(self.invalidate)

    def invalidate(self, *_):
        self.token = None

    def matches(self, token, view):
        return (self.token == token and self.view == view and
                self.button.isChecked() and self.button.isEnabled())


class KritaFacade:
    """The small, fixed subset of libkis that the bridge is allowed to use."""

    COARSE_BRUSH_SCALE_PER_DEGREE = 1.01
    FINE_BRUSH_SCALE_PER_DEGREE = 1.001
    COARSE_FRACTION_PER_DEGREE = 0.01
    FINE_FRACTION_PER_DEGREE = 0.001
    COARSE_ROTATION_DEGREES_PER_DEGREE = 1.0
    FINE_ROTATION_DEGREES_PER_DEGREE = 0.1
    MINIMUM_BRUSH_SIZE = 0.01

    def __init__(self, application, managed_color_type, qcolor_type, button_type):
        self._button_type = button_type
        self._target = None
        self._application = application
        self._managed_color_type = managed_color_type
        self._qcolor_type = qcolor_type

    def _active_view(self):
        window = self._application.activeWindow()
        return window.activeView() if window is not None else None

    def has_view(self):
        return self._active_view() is not None

    def foreground_rgba(self):
        view = self._require_view()
        managed = view.foregroundColor()
        if managed is None:
            raise KritaOperationError("foreground color is unavailable")
        rendered = managed.colorForCanvas(view.canvas())
        rgba = [
            float(rendered.redF()),
            float(rendered.greenF()),
            float(rendered.blueF()),
            float(rendered.alphaF()),
        ]
        if not all(math.isfinite(component) for component in rgba):
            raise KritaOperationError("foreground color is unavailable")
        return rgba

    def set_foreground_rgba(self, rgba):
        view = self._require_view()
        current = view.foregroundColor()
        if current is None:
            raise KritaOperationError("foreground color is unavailable")

        qcolor = self._qcolor_type.fromRgbF(*rgba)
        converted = self._managed_color_type.fromQColor(qcolor, view.canvas())
        if converted is None:
            raise KritaOperationError("foreground color conversion failed")

        # fromQColor performs the display/canvas conversion. Convert that result
        # back to the existing foreground color space so its model, depth and ICC
        # profile are retained instead of replacing them with an implicit sRGB one.
        retained = converted.setColorSpace(
            current.colorModel(),
            current.colorDepth(),
            current.colorProfile(),
        )
        if not retained:
            raise KritaOperationError("foreground color profile is unavailable")

        view.setForeGroundColor(converted)
        return self.foreground_rgba()

    def contextual_tool(self, token, mappings, delta, held):
        target = self._target
        self._target = None
        window = self._application.activeWindow()
        if window is None or not window.qwindow().isActiveWindow():
            raise KritaOperationError("Activate Krita")
        view = window.activeView()
        if view is None or not view.visible():
            raise KritaOperationError("Open a document")
        if token is None:
            target = ContextTarget(window, view, self._button_type)
        elif target is None or not target.matches(token, view):
            raise KritaOperationError("Target changed")

        mapping = mappings[target.tool]
        selection = mapping["held"] if held else mapping["normal"]
        fine = selection == "fine"
        parameter = mapping["normal"] if fine else selection
        previous = None
        if parameter == "zoom":
            value = self._canvas_zoom(view, delta, fine)
        elif parameter == "rotation":
            value, previous = self._canvas_rotation(view, delta, fine)
        else:
            value = self._brush_parameter(view, parameter, delta, fine)
        if target.token is None:
            raise KritaOperationError("Target changed")
        self._target = target
        return target.token, target.tool, parameter, value, previous

    def _canvas_zoom(self, view, delta, fine):
        canvas = view.canvas()
        level = float(canvas.zoomLevel())
        if not math.isfinite(level) or level <= 0:
            raise KritaOperationError("Zoom unavailable")
        scale = 0.001 if fine else 0.01
        canvas.setZoomLevel(level * 2 ** (scale * max(-1024, min(delta, 1024))))
        value = float(canvas.zoomLevel())
        if not math.isfinite(value) or value <= 0:
            raise KritaOperationError("Zoom unavailable")
        return value

    def adjust_brush_size(self, delta, fine):
        return self.brush_parameter("size", delta, fine)

    def brush_parameter(self, parameter, delta, fine):
        return self._brush_parameter(self._require_view(), parameter, delta, fine)

    def _brush_parameter(self, view, parameter, delta, fine):
        if parameter == "size":
            getter, setter = view.brushSize, view.setBrushSize
        elif parameter == "opacity":
            getter, setter = view.paintingOpacity, view.setPaintingOpacity
        elif parameter == "flow":
            getter, setter = view.paintingFlow, view.setPaintingFlow
        else:
            raise KritaOperationError("unsupported brush parameter")

        size = parameter == "size"
        value = float(getter())
        if delta and math.isfinite(value):
            if size:
                scale = (
                    self.FINE_BRUSH_SCALE_PER_DEGREE
                    if fine
                    else self.COARSE_BRUSH_SCALE_PER_DEGREE
                )
                setter(max(self.MINIMUM_BRUSH_SIZE, value * scale**delta))
            else:
                scale = self.FINE_FRACTION_PER_DEGREE if fine else self.COARSE_FRACTION_PER_DEGREE
                setter(min(1.0, max(0.0, value + delta * scale)))
            value = float(getter())
        if not math.isfinite(value) or not (value > 0 if size else 0 <= value <= 1):
            raise KritaOperationError(f"brush {parameter} is unavailable")
        return value

    def canvas_rotation(self, delta, fine):
        return self._canvas_rotation(self._require_view(), delta, fine)

    def _canvas_rotation(self, view, delta, fine):
        canvas = view.canvas()
        current = float(canvas.rotation())
        if not math.isfinite(current):
            raise KritaOperationError("canvas rotation is unavailable")
        previous = self._signed_angle(current)
        if delta == 0:
            canvas.resetRotation()
        else:
            scale = (
                self.FINE_ROTATION_DEGREES_PER_DEGREE
                if fine
                else self.COARSE_ROTATION_DEGREES_PER_DEGREE
            )
            canvas.setRotation(current + delta * scale)
        actual = float(canvas.rotation())
        if not math.isfinite(actual):
            raise KritaOperationError("canvas rotation is unavailable")
        return self._signed_angle(actual), previous

    @staticmethod
    def _signed_angle(angle):
        return (angle + 180.0) % 360.0 - 180.0

    def step_current_tool(self, delta):
        view = self._require_view()
        action_name = (
            "increase_brush_size" if delta > 0 else "decrease_brush_size"
        )
        action = self._application.action(action_name)
        if action is None or not action.isEnabled():
            raise KritaOperationError("current tool does not support size steps")
        before = view.brushSize()
        for _ in range(abs(delta)):
            if not action.isEnabled():
                raise KritaOperationError("current tool size step became unavailable")
            action.trigger()
        # Other tools can consume the same actions without changing the brush.
        after = view.brushSize()
        if after != before and math.isfinite(after) and after > 0:
            return after

    def _require_view(self):
        view = self._active_view()
        if view is None:
            raise KritaOperationError("no active view")
        return view
