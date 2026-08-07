import json
import os
import sys

SCRIPT_API = os.environ.get(
    "RESOLVE_SCRIPT_API",
    "/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting",
)
MODULES = os.path.join(SCRIPT_API, "Modules")
if MODULES not in sys.path:
    sys.path.append(MODULES)

try:
    import DaVinciResolveScript as dvr_script
except Exception as error:
    dvr_script = None
    import_error = str(error)
else:
    import_error = None


def resolve_app():
    if dvr_script is None:
        raise RuntimeError(import_error or "Resolve scripting module is unavailable")
    app = dvr_script.scriptapp("Resolve")
    if app is None:
        raise RuntimeError("DaVinci Resolve is not running or external scripting is disabled")
    return app


def timeline_state():
    app = resolve_app()
    manager = app.GetProjectManager()
    project = manager.GetCurrentProject() if manager else None
    timeline = project.GetCurrentTimeline() if project else None
    if timeline is None:
        raise RuntimeError("No Resolve timeline is open")

    return {
        "resolveVersion": app.GetVersionString(),
        "page": app.GetCurrentPage(),
        "timecode": timeline.GetCurrentTimecode(),
        "startTimecode": timeline.GetStartTimecode(),
        "frameRate": float(timeline.GetSetting("timelineFrameRate")),
        "startFrame": int(timeline.GetStartFrame()),
        "endFrame": int(timeline.GetEndFrame()),
    }


def set_timecode(value):
    app = resolve_app()
    manager = app.GetProjectManager()
    project = manager.GetCurrentProject() if manager else None
    timeline = project.GetCurrentTimeline() if project else None
    if timeline is None:
        raise RuntimeError("No Resolve timeline is open")
    if not timeline.SetCurrentTimecode(value):
        raise RuntimeError("Resolve rejected the requested timecode")
    return {"timecode": timeline.GetCurrentTimecode()}


def dispatch(message):
    command = message.get("command")
    if command == "probe" or command == "state":
        return timeline_state()
    if command == "setTimecode":
        return set_timecode(message["timecode"])
    raise RuntimeError("Unknown command: {}".format(command))


for line in sys.stdin:
    try:
        request = json.loads(line)
        result = dispatch(request)
        response = {"id": request.get("id"), "ok": True, "result": result}
    except Exception as error:
        response = {
            "id": request.get("id") if "request" in locals() else None,
            "ok": False,
            "error": str(error),
        }
    sys.stdout.write(json.dumps(response, separators=(",", ":")) + "\n")
    sys.stdout.flush()
