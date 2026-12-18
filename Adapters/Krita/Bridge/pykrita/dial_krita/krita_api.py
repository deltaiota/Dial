# SPDX-License-Identifier: MIT

import math


class KritaOperationError(RuntimeError):
    pass


class KritaFacade:
    """The small, fixed subset of libkis that the bridge is allowed to use."""

    COARSE_PIXELS_PER_DEGREE = 1.0
    FINE_PIXELS_PER_DEGREE = 0.1
    COARSE_FRACTION_PER_DEGREE = 0.01
    FINE_FRACTION_PER_DEGREE = 0.001
    COARSE_ROTATION_DEGREES_PER_DEGREE = 1.0
    FINE_ROTATION_DEGREES_PER_DEGREE = 0.1
    MINIMUM_BRUSH_SIZE = 0.01

    def __init__(self, application, managed_color_type, qcolor_type):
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

    def adjust_brush_size(self, delta, fine):
        return self.brush_parameter("size", delta, fine)

    def brush_parameter(self, parameter, delta, fine):
        view = self._require_view()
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
                scale = self.FINE_PIXELS_PER_DEGREE if fine else self.COARSE_PIXELS_PER_DEGREE
                setter(max(self.MINIMUM_BRUSH_SIZE, value + delta * scale))
            else:
                scale = self.FINE_FRACTION_PER_DEGREE if fine else self.COARSE_FRACTION_PER_DEGREE
                setter(min(1.0, max(0.0, value + delta * scale)))
            value = float(getter())
        if not math.isfinite(value) or not (value > 0 if size else 0 <= value <= 1):
            raise KritaOperationError(f"brush {parameter} is unavailable")
        return value

    def canvas_rotation(self, delta, fine):
        canvas = self._require_view().canvas()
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
