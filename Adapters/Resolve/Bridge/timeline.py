"""Native DaVinci Resolve timeline navigation.

The bridge intentionally uses only Timeline playhead and marker APIs. Timeline
marker frame IDs are offsets from the timeline start, while Resolve timecodes are
labels based on the timeline's start timecode.
"""

from bisect import bisect_left, bisect_right
from operator import itemgetter
from decimal import Decimal, InvalidOperation
import re


_MAX_DELTA = 1_000_000
_MAX_MARKERS = 96
_TIMECODE_RE = re.compile(r"^(\d{2}):([0-5]\d):([0-5]\d)([:;])(\d{2,})$")


class TimelineError(Exception):
    """An error whose message is a wire-protocol machine code."""


class _Rate:
    __slots__ = ("nominal", "drop", "text")

    def __init__(self, nominal, drop, text):
        self.nominal = nominal
        self.drop = drop
        self.text = text

    @property
    def drop_frames(self):
        return self.nominal // 15 if self.drop else 0

    @property
    def frames_per_day(self):
        frames = self.nominal * 24 * 60 * 60
        if self.drop:
            frames -= self.drop_frames * (24 * 60 - 24 * 6)
        return frames


def _sdk_call(instance, method_name, *args, error="unavailable"):
    try:
        method = getattr(instance, method_name)
        return method(*args)
    except (AttributeError, TypeError, RuntimeError, OSError) as exc:
        raise TimelineError(error) from exc


def validate_request(op, delta):
    if op not in ("status", "move", "marker", "addMarker"):
        raise TimelineError("invalidRequest")
    if isinstance(delta, bool) or not isinstance(delta, int):
        raise TimelineError("invalidRequest")
    if op in ("status", "addMarker"):
        if delta != 0:
            raise TimelineError("invalidRequest")
    elif delta == 0 or abs(delta) > _MAX_DELTA:
        raise TimelineError("invalidRequest")


def _current_timeline(resolve):
    if resolve is None:
        raise TimelineError("offline")
    project_manager = _sdk_call(resolve, "GetProjectManager", error="offline")
    if project_manager is None:
        raise TimelineError("offline")
    project = _sdk_call(project_manager, "GetCurrentProject")
    if project is None:
        raise TimelineError("noTimeline")
    timeline = _sdk_call(project, "GetCurrentTimeline")
    if timeline is None:
        raise TimelineError("noTimeline")
    return timeline


def _truthy_setting(value):
    if isinstance(value, bool):
        return value
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return value != 0
    if isinstance(value, str):
        return value.strip().lower() in ("1", "true", "yes", "on", "df", "drop")
    return False


def _parse_rate(settings):
    if not isinstance(settings, dict):
        raise TimelineError("unsupportedRate")

    value = settings.get("timelineFrameRate")
    if isinstance(value, bool) or value is None:
        raise TimelineError("unsupportedRate")

    if isinstance(value, str):
        parts = value.strip().split()
        if not parts:
            raise TimelineError("unsupportedRate")
        number_text = parts[0]
        suffixes = {part.upper() for part in parts[1:]}
        if suffixes - {"DF", "NDF"} or ("DF" in suffixes and "NDF" in suffixes):
            raise TimelineError("unsupportedRate")
        explicit_mode = "DF" if "DF" in suffixes else "NDF" if "NDF" in suffixes else None
    elif isinstance(value, (int, float, Decimal)):
        number_text = str(value)
        explicit_mode = None
    else:
        raise TimelineError("unsupportedRate")

    try:
        actual = Decimal(number_text)
    except (InvalidOperation, ValueError):
        raise TimelineError("unsupportedRate")
    if not actual.is_finite() or not 1 <= actual <= 240:
        raise TimelineError("unsupportedRate")

    nearest_integer = int(actual.to_integral_value(rounding="ROUND_HALF_UP"))
    if abs(actual - Decimal(nearest_integer)) <= Decimal("0.0001"):
        nominal = nearest_integer
        fractional_1001 = False
    else:
        nominal = int((actual * Decimal("1.001")).to_integral_value(rounding="ROUND_HALF_UP"))
        expected = Decimal(nominal) * Decimal(1000) / Decimal(1001)
        if nominal < 1 or abs(actual - expected) > Decimal("0.001"):
            raise TimelineError("unsupportedRate")
        fractional_1001 = True

    if nominal < 1:
        raise TimelineError("unsupportedRate")

    drop = (
        explicit_mode == "DF"
        if explicit_mode is not None
        else _truthy_setting(settings.get("timelineDropFrameTimecode"))
    )
    if drop and (not fractional_1001 or nominal % 30 != 0):
        raise TimelineError("unsupportedRate")

    return _Rate(nominal, drop, format(actual.normalize(), "f"))


def _timecode_to_frames(timecode, rate):
    if not isinstance(timecode, str):
        raise TimelineError("invalidTimecode")
    match = _TIMECODE_RE.fullmatch(timecode.strip())
    if match is None:
        raise TimelineError("invalidTimecode")

    hour, minute, second, _, frame = match.groups()
    hour = int(hour)
    minute = int(minute)
    second = int(second)
    frame = int(frame)
    if hour >= 24 or frame >= rate.nominal:
        raise TimelineError("invalidTimecode")

    if rate.drop:
        dropped = rate.drop_frames
        if minute % 10 != 0 and second == 0 and frame < dropped:
            raise TimelineError("invalidTimecode")
        total_minutes = hour * 60 + minute
        return (
            (hour * 3600 + minute * 60 + second) * rate.nominal
            + frame
            - dropped * (total_minutes - total_minutes // 10)
        )

    return (hour * 3600 + minute * 60 + second) * rate.nominal + frame


def _frames_to_timecode(frame_number, rate):
    frame_number %= rate.frames_per_day
    label_frame = frame_number

    if rate.drop:
        dropped = rate.drop_frames
        frames_per_ten_minutes = rate.nominal * 600 - dropped * 9
        frames_per_minute = rate.nominal * 60 - dropped
        ten_minute_blocks, remainder = divmod(frame_number, frames_per_ten_minutes)
        label_frame += dropped * 9 * ten_minute_blocks
        if remainder > dropped:
            label_frame += dropped * ((remainder - dropped) // frames_per_minute)

    frames_per_hour = rate.nominal * 3600
    frames_per_minute = rate.nominal * 60
    hour, remainder = divmod(label_frame, frames_per_hour)
    minute, remainder = divmod(remainder, frames_per_minute)
    second, frame = divmod(remainder, rate.nominal)
    separator = ";" if rate.drop else ":"
    frame_width = max(2, len(str(rate.nominal - 1)))
    return "%02d:%02d:%02d%s%0*d" % (
        hour,
        minute,
        second,
        separator,
        frame_width,
        frame,
    )


def _relative_frame(timecode, start_timecode, rate, duration):
    current_label = _timecode_to_frames(timecode, rate)
    start_label = _timecode_to_frames(start_timecode, rate)
    relative = current_label - start_label
    if relative < 0:
        relative += rate.frames_per_day
    if relative < 0 or relative >= duration:
        raise TimelineError("invalidTimecode")
    return relative, start_label


def _marker_entries(raw_markers, duration):
    if not isinstance(raw_markers, dict):
        raise TimelineError("unavailable")

    entries = []
    for frame, info in raw_markers.items():
        if isinstance(frame, bool):
            continue
        try:
            marker_frame = int(frame)
        except (TypeError, ValueError, OverflowError):
            continue
        if marker_frame != frame or not 0 <= marker_frame < duration:
            continue
        name = info.get("name") if isinstance(info, dict) else None
        entries.append((marker_frame, name if isinstance(name, str) else None))
    entries.sort(key=lambda entry: entry[0])
    return entries


def _marker_target(entries, current, delta):
    if delta > 0:
        start = bisect_right(entries, current, key=itemgetter(0))
        if start == len(entries):
            return current
        return entries[min(start + delta - 1, len(entries) - 1)][0]
    end = bisect_left(entries, current, key=itemgetter(0))
    return entries[max(end + delta, 0)][0] if end else current


def _normalized_markers(entries, last_frame, index, exact):
    count = len(entries)
    if count <= _MAX_MARKERS:
        return [frame / max(1, last_frame) for frame, _ in entries]

    # Keep both jump destinations even if a dense cluster falls between samples.
    required = {0, count - 1}
    if index:
        required.add(index - 1)
    following = index + int(exact)
    if following < count:
        required.add(following)
    samples = _MAX_MARKERS - len(required)
    # Sample the remaining indices, skipping the already reserved positions.
    reserved = sorted(required)
    for n in range(samples):
        position = n * (count - len(reserved) - 1) // (samples - 1)
        for slot in reserved:
            if slot <= position:
                position += 1
        required.add(position)
    return [entries[i][0] / last_frame for i in sorted(required)]


def _result(rate, timecode, relative, duration, entries, moved):
    last_frame = duration - 1
    index = bisect_left(entries, relative, key=itemgetter(0))
    exact = index < len(entries) and entries[index][0] == relative
    result = {
        "ok": True,
        "timecode": timecode,
        "progress": 0.0 if last_frame == 0 else relative / last_frame,
        "markers": _normalized_markers(entries, last_frame, index, exact),
        "fps": rate.text,
        "moved": moved,
    }
    if exact and entries[index][1]:
        result["markerName"] = entries[index][1][:128]
    return result


def execute(resolve, op, delta=0):
    """Execute a status, frame move, marker move, or marker insertion.

    Returns a protocol success dictionary.  All failures are raised as
    ``TimelineError`` with one of the protocol's machine-readable error codes.
    """

    validate_request(op, delta)
    timeline = _current_timeline(resolve)

    settings = _sdk_call(timeline, "GetSettings")
    rate = _parse_rate(settings)
    start_frame = _sdk_call(timeline, "GetStartFrame")
    end_frame = _sdk_call(timeline, "GetEndFrame")
    if (
        isinstance(start_frame, bool)
        or isinstance(end_frame, bool)
        or not isinstance(start_frame, int)
        or not isinstance(end_frame, int)
        or end_frame <= start_frame
    ):
        raise TimelineError("unavailable")
    duration = end_frame - start_frame

    start_timecode = _sdk_call(timeline, "GetStartTimecode")
    current_timecode = _sdk_call(timeline, "GetCurrentTimecode")
    relative, start_label = _relative_frame(
        current_timecode, start_timecode, rate, duration
    )
    entries = _marker_entries(_sdk_call(timeline, "GetMarkers"), duration)

    if op == "status":
        return _result(rate, current_timecode, relative, duration, entries, False)

    if op == "addMarker":
        if _sdk_call(
            timeline, "AddMarker", relative, "Blue", "Dial", "", 1, "",
            error="markerFailed"
        ) is not True:
            raise TimelineError("markerFailed")
        entries = _marker_entries(_sdk_call(timeline, "GetMarkers"), duration)
        return _result(rate, current_timecode, relative, duration, entries, True)

    if op == "move":
        target = max(0, min(duration - 1, relative + delta))
    else:
        target = _marker_target(entries, relative, delta)

    if target == relative:
        return _result(rate, current_timecode, relative, duration, entries, False)

    target_timecode = _frames_to_timecode(start_label + target, rate)
    if _sdk_call(timeline, "SetCurrentTimecode", target_timecode, error="seekFailed") is not True:
        raise TimelineError("seekFailed")

    readback_timecode = _sdk_call(
        timeline, "GetCurrentTimecode", error="seekFailed"
    )
    try:
        readback, _ = _relative_frame(
            readback_timecode, start_timecode, rate, duration
        )
    except TimelineError as exc:
        raise TimelineError("seekFailed") from exc
    if readback != target:
        raise TimelineError("seekFailed")

    return _result(rate, readback_timecode, readback, duration, entries, True)
