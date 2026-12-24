# SPDX-License-Identifier: MIT

import json
import math
import os

from .krita_api import KritaOperationError


class ProtocolError(ValueError):
    pass


class RequestHandler:
    VERSION = 1
    CONTEXT_TOOLS = {
        "brush", "dynamicBrush", "multibrush", "fill", "gradient", "zoom"
    }
    CONTEXT_PARAMETERS = {"size", "opacity", "flow", "zoom", "rotation"}
    OPERATIONS = {
        "status",
        "color",
        "setColor",
        "adjustTool",
        "stepTool",
        "brushParameter",
        "canvasRotation",
        "contextTool",
    }
    FIELDS = {
        "status": {"version", "pid", "op"},
        "color": {"version", "pid", "op"},
        "setColor": {"version", "pid", "op", "rgba", "expected"},
        "adjustTool": {"version", "pid", "op", "delta", "fine"},
        "stepTool": {"version", "pid", "op", "delta"},
        "brushParameter": {
            "version", "pid", "op", "parameter", "delta", "fine"
        },
        "canvasRotation": {"version", "pid", "op", "delta", "fine"},
        "contextTool": {
            "version", "pid", "op", "delta", "fine", "token", "mappings"
        },
    }

    def __init__(self, facade, process_id=None):
        self._facade = facade
        self.process_id = os.getpid() if process_id is None else process_id

    def handle_line(self, line):
        try:
            request = json.loads(line, parse_constant=self._reject_constant)
            response = self._dispatch(request)
        except (ProtocolError, json.JSONDecodeError, RecursionError) as error:
            response = self._error(str(error) or "invalid request")
        except KritaOperationError as error:
            response = self._error(str(error))
        except Exception:
            # Do not expose host paths, objects or tracebacks to a socket peer.
            response = self._error("Krita operation failed")
        return response

    def _dispatch(self, request):
        if not isinstance(request, dict):
            raise ProtocolError("request must be an object")
        if not self._is_integer(request.get("version")):
            raise ProtocolError("version must be an integer")
        if request["version"] != self.VERSION:
            raise ProtocolError("unsupported version")

        operation = request.get("op")
        if operation not in self.OPERATIONS:
            raise ProtocolError("unsupported operation")
        unexpected = set(request) - self.FIELDS[operation]
        if unexpected:
            raise ProtocolError("unexpected field")

        if operation == "status":
            if "pid" in request:
                self._validate_pid_type(request["pid"])
            return self._success(hasView=bool(self._facade.has_view()))

        self._require_matching_pid(request)
        if operation == "color":
            return self._success(rgba=self._facade.foreground_rgba(), conditional=True)
        if operation == "setColor":
            rgba = self._validate_rgba(request.get("rgba"))
            if "expected" in request:
                expected = self._validate_rgba(request["expected"])
                current = self._facade.foreground_rgba()
                if current != expected:
                    return self._success(rgba=current, applied=False)
            return self._success(rgba=self._facade.set_foreground_rgba(rgba), applied=True)
        if operation == "contextTool":
            delta = self._require_integer(request, "delta")
            held = self._require_boolean(request, "fine")
            if not delta or abs(delta) > 36000:
                raise ProtocolError("invalid rotation")
            token = request.get("token")
            if "token" in request and (not isinstance(token, str) or len(token) != 32):
                raise ProtocolError("invalid target")
            mappings = self._validate_mappings(request.get("mappings"))
            token, tool, parameter, value, previous = self._facade.contextual_tool(
                token, mappings, delta, held
            )
            unit = {
                "size": "px",
                "opacity": "fraction",
                "flow": "fraction",
                "zoom": "scale",
                "rotation": "degrees",
            }[parameter]
            fields = dict(
                token=token, tool=tool, parameter=parameter,
                value=float(value), unit=unit
            )
            if previous is not None:
                fields["previous"] = float(previous)
            return self._success(**fields)
        if operation == "adjustTool":
            delta = self._require_integer(request, "delta")
            fine = self._require_boolean(request, "fine")
            value = self._facade.adjust_brush_size(delta, fine)
            return self._success(value=float(value), unit="px")
        if operation == "brushParameter":
            parameter = request.get("parameter")
            if parameter not in ("size", "opacity", "flow"):
                raise ProtocolError("unsupported brush parameter")
            delta = self._require_integer(request, "delta")
            fine = self._require_boolean(request, "fine")
            value = self._facade.brush_parameter(parameter, delta, fine)
            unit = "px" if parameter == "size" else "fraction"
            return self._success(value=float(value), unit=unit)
        if operation == "canvasRotation":
            delta = self._require_integer(request, "delta")
            fine = self._require_boolean(request, "fine")
            value, previous = self._facade.canvas_rotation(delta, fine)
            return self._success(
                value=float(value), previous=float(previous), unit="degrees"
            )
        if operation == "stepTool":
            delta = self._require_integer(request, "delta")
            if delta == 0 or not -32 <= delta <= 32:
                raise ProtocolError("delta must be between -32 and 32 and nonzero")
            size = self._facade.step_current_tool(delta)
            if size is None:
                return self._success()
            return self._success(value=float(size), unit="px")
        raise ProtocolError("unsupported operation")

    def _require_matching_pid(self, request):
        if "pid" not in request:
            raise ProtocolError("pid is required")
        pid = request["pid"]
        self._validate_pid_type(pid)
        if pid != self.process_id:
            raise ProtocolError("pid does not match Krita")

    @classmethod
    def _validate_pid_type(cls, pid):
        if not cls._is_integer(pid) or pid <= 0:
            raise ProtocolError("pid must be a positive integer")

    @classmethod
    def _require_integer(cls, request, field):
        value = request.get(field)
        if not cls._is_integer(value):
            raise ProtocolError("%s must be an integer" % field)
        return value

    @staticmethod
    def _require_boolean(request, field):
        value = request.get(field)
        if not isinstance(value, bool):
            raise ProtocolError("%s must be a boolean" % field)
        return value

    @classmethod
    def _validate_mappings(cls, value):
        if not isinstance(value, dict) or set(value) != cls.CONTEXT_TOOLS:
            raise ProtocolError("invalid mappings")
        result = {}
        for tool, mapping in value.items():
            if not isinstance(mapping, dict) or set(mapping) != {"normal", "held"}:
                raise ProtocolError("invalid mapping")
            normal = mapping["normal"]
            held = mapping["held"]
            if not isinstance(normal, str) or normal not in cls.CONTEXT_PARAMETERS:
                raise ProtocolError("invalid normal parameter")
            if not isinstance(held, str) or (held != "fine" and held not in cls.CONTEXT_PARAMETERS):
                raise ProtocolError("invalid held parameter")
            result[tool] = {"normal": normal, "held": held}
        return result

    @staticmethod
    def _validate_rgba(value):
        if not isinstance(value, list) or len(value) != 4:
            raise ProtocolError("rgba must contain four components")
        result = []
        for component in value:
            if isinstance(component, bool) or not isinstance(component, (int, float)):
                raise ProtocolError("rgba components must be numbers")
            converted = float(component)
            if not math.isfinite(converted) or not 0.0 <= converted <= 1.0:
                raise ProtocolError("rgba components must be between 0 and 1")
            result.append(converted)
        return result

    @staticmethod
    def _is_integer(value):
        return isinstance(value, int) and not isinstance(value, bool)

    @staticmethod
    def _reject_constant(_value):
        raise ProtocolError("non-finite numbers are not allowed")

    def _success(self, **fields):
        return {"ok": True, "pid": self.process_id, **fields}

    def _error(self, message):
        return {"ok": False, "pid": self.process_id, "error": message}
