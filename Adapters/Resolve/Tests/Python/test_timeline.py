from pathlib import Path
import sys
import unittest


BRIDGE_ROOT = Path(__file__).parents[2] / "Bridge"
if str(BRIDGE_ROOT) not in sys.path:
    sys.path.insert(0, str(BRIDGE_ROOT))

from timeline import TimelineError, execute


class FakeTimeline:
    def __init__(
        self,
        *,
        rate="24",
        drop="0",
        start_frame=86_400,
        end_frame=86_500,
        start_timecode="01:00:00:00",
        current_timecode="01:00:00:00",
        markers=None,
    ):
        self.settings = {
            "timelineFrameRate": rate,
            "timelineDropFrameTimecode": drop,
        }
        self.start_frame = start_frame
        self.end_frame = end_frame
        self.start_timecode = start_timecode
        self.current_timecode = current_timecode
        self.markers = {} if markers is None else markers
        self.set_calls = []
        self.set_result = True
        self.add_marker_calls = []
        self.add_marker_result = True
        self.readback_override = None

    def GetSettings(self):
        return self.settings

    def GetStartFrame(self):
        return self.start_frame

    def GetEndFrame(self):
        return self.end_frame

    def GetStartTimecode(self):
        return self.start_timecode

    def GetCurrentTimecode(self):
        if self.set_calls and self.readback_override is not None:
            return self.readback_override
        return self.current_timecode

    def SetCurrentTimecode(self, timecode):
        self.set_calls.append(timecode)
        if self.set_result:
            self.current_timecode = timecode
        return self.set_result

    def GetMarkers(self):
        return self.markers

    def AddMarker(self, frame, color, name, note, duration, custom_data):
        self.add_marker_calls.append((frame, color, name, note, duration, custom_data))
        if self.add_marker_result:
            self.markers[frame] = {"name": name}
        return self.add_marker_result


class FakeProject:
    def __init__(self, timeline):
        self.timeline = timeline
        self.timeline_requests = 0

    def GetCurrentTimeline(self):
        self.timeline_requests += 1
        return self.timeline


class FakeProjectManager:
    def __init__(self, project):
        self.project = project
        self.project_requests = 0

    def GetCurrentProject(self):
        self.project_requests += 1
        return self.project


class FakeResolve:
    def __init__(self, timeline):
        self.project = FakeProject(timeline) if timeline is not None else FakeProject(None)
        self.manager = FakeProjectManager(self.project)
        self.manager_requests = 0

    def GetProjectManager(self):
        self.manager_requests += 1
        return self.manager


class TimelineTests(unittest.TestCase):
    def run_execute(self, timeline, op="status", delta=0):
        resolve = FakeResolve(timeline)
        result = execute(resolve, op, delta)
        self.assertEqual(resolve.manager_requests, 1)
        self.assertEqual(resolve.manager.project_requests, 1)
        self.assertEqual(resolve.project.timeline_requests, 1)
        return result

    def assert_error(self, code, resolve, op="status", delta=0):
        with self.assertRaises(TimelineError) as caught:
            execute(resolve, op, delta)
        self.assertEqual(str(caught.exception), code)

    def test_status_reads_position_without_writing(self):
        timeline = FakeTimeline(
            rate=23.976,
            end_frame=86_411,
            current_timecode="01:00:00:05",
            markers={0: {"name": "In"}, 5: {"name": "Beat"}, 10: {"name": "Out"}},
        )

        result = self.run_execute(timeline)

        self.assertEqual(
            result,
            {
                "ok": True,
                "timecode": "01:00:00:05",
                "progress": 0.5,
                "markers": [0.0, 0.5, 1.0],
                "fps": "23.976",
                "moved": False,
                "markerName": "Beat",
            },
        )
        self.assertEqual(timeline.set_calls, [])

    def test_add_marker_writes_current_relative_frame_and_returns_updated_snapshot(self):
        timeline = FakeTimeline(
            current_timecode="01:00:00:05",
            markers={0: {"name": "In"}},
        )

        result = self.run_execute(timeline, "addMarker")

        self.assertEqual(timeline.add_marker_calls, [(5, "Blue", "Dial", "", 1, "")])
        self.assertEqual(result["timecode"], "01:00:00:05")
        self.assertEqual(result["markerName"], "Dial")
        self.assertEqual(result["markers"], [0.0, 5 / 99])
        self.assertTrue(result["moved"])
        self.assertEqual(timeline.set_calls, [])

    def test_add_marker_failure_is_reported_without_retry(self):
        timeline = FakeTimeline(current_timecode="01:00:00:05")
        timeline.add_marker_result = False

        with self.assertRaises(TimelineError) as caught:
            self.run_execute(timeline, "addMarker")

        self.assertEqual(str(caught.exception), "markerFailed")
        self.assertEqual(timeline.add_marker_calls, [(5, "Blue", "Dial", "", 1, "")])

    def test_frame_move_writes_native_timecode_and_reads_it_back(self):
        timeline = FakeTimeline(
            rate="23.976",
            current_timecode="01:00:00:05",
            markers={7: {"name": "Landing"}},
        )

        result = self.run_execute(timeline, "move", 2)

        self.assertEqual(timeline.set_calls, ["01:00:00:07"])
        self.assertEqual(result["timecode"], "01:00:00:07")
        self.assertTrue(result["moved"])
        self.assertEqual(result["markerName"], "Landing")

    def test_end_frame_is_exclusive_and_moves_clamp_without_redundant_write(self):
        timeline = FakeTimeline(
            start_frame=100,
            end_frame=110,
            start_timecode="00:00:00:00",
            current_timecode="00:00:00:08",
        )

        moved = self.run_execute(timeline, "move", 50)
        self.assertEqual(timeline.set_calls, ["00:00:00:09"])
        self.assertEqual(moved["progress"], 1.0)

        stopped = self.run_execute(timeline, "move", 1)
        self.assertEqual(timeline.set_calls, ["00:00:00:09"])
        self.assertFalse(stopped["moved"])
        self.assertEqual(stopped["timecode"], "00:00:00:09")

    def test_move_at_start_does_not_write(self):
        timeline = FakeTimeline(current_timecode="01:00:00:00")

        result = self.run_execute(timeline, "move", -1_000_000)

        self.assertFalse(result["moved"])
        self.assertEqual(timeline.set_calls, [])

    def test_marker_move_skips_by_count_and_clamps_to_last_marker(self):
        timeline = FakeTimeline(
            current_timecode="01:00:00:10",
            markers={5: {"name": "A"}, 10: {"name": "B"}, 20: {"name": "C"}, 30: {"name": "D"}},
        )

        forward = self.run_execute(timeline, "marker", 10)
        self.assertEqual(timeline.set_calls, ["01:00:01:06"])
        self.assertEqual(forward["markerName"], "D")

        at_end = self.run_execute(timeline, "marker", 1)
        self.assertFalse(at_end["moved"])
        self.assertEqual(timeline.set_calls, ["01:00:01:06"])

        backward = self.run_execute(timeline, "marker", -2)
        self.assertEqual(timeline.set_calls[-1], "01:00:00:10")
        self.assertEqual(backward["markerName"], "B")

    def test_marker_move_with_no_marker_in_direction_does_not_wrap(self):
        timeline = FakeTimeline(
            current_timecode="01:00:00:05",
            markers={5: {"name": "Only"}},
        )

        forward = self.run_execute(timeline, "marker", 1)
        backward = self.run_execute(timeline, "marker", -1)

        self.assertFalse(forward["moved"])
        self.assertFalse(backward["moved"])
        self.assertEqual(timeline.set_calls, [])

    def test_2997_drop_frame_move_crosses_dropped_labels(self):
        timeline = FakeTimeline(
            rate="29.97 DF",
            drop="1",
            start_frame=0,
            end_frame=2_000,
            start_timecode="00:00:00;00",
            current_timecode="00:00:59;29",
        )

        result = self.run_execute(timeline, "move", 1)

        self.assertEqual(timeline.set_calls, ["00:01:00;02"])
        self.assertEqual(result["timecode"], "00:01:00;02")
        self.assertEqual(result["fps"], "29.97")

    def test_2997_non_drop_uses_every_timecode_label(self):
        timeline = FakeTimeline(
            rate="29.97 NDF",
            drop="1",
            start_frame=0,
            end_frame=2_000,
            start_timecode="00:00:00:00",
            current_timecode="00:00:59:29",
        )

        self.run_execute(timeline, "move", 1)

        self.assertEqual(timeline.set_calls, ["00:01:00:00"])

    def test_5994_drop_frame_uses_four_dropped_labels(self):
        timeline = FakeTimeline(
            rate="59.94",
            drop="1",
            start_frame=0,
            end_frame=4_000,
            start_timecode="00:00:00;00",
            current_timecode="00:00:59;59",
        )

        self.run_execute(timeline, "move", 1)

        self.assertEqual(timeline.set_calls, ["00:01:00;04"])

    def test_regular_rate_above_60_uses_a_wide_frame_field(self):
        timeline = FakeTimeline(
            rate="120",
            start_frame=0,
            end_frame=300,
            start_timecode="00:00:00:000",
            current_timecode="00:00:00:119",
        )

        result = self.run_execute(timeline, "move", 1)

        self.assertEqual(timeline.set_calls, ["00:00:01:000"])
        self.assertEqual(result["fps"], "120")

    def test_timecode_wraps_at_midnight_relative_to_timeline_start(self):
        timeline = FakeTimeline(
            start_frame=0,
            end_frame=100,
            start_timecode="23:59:59:20",
            current_timecode="23:59:59:23",
        )

        result = self.run_execute(timeline, "move", 1)

        self.assertEqual(timeline.set_calls, ["00:00:00:00"])
        self.assertEqual(result["timecode"], "00:00:00:00")

    def test_dense_timeline_keeps_both_jump_destinations(self):
        for current in (500, 501):
            with self.subTest(current=current):
                timeline = FakeTimeline(
                    start_frame=0, end_frame=1001, start_timecode="00:00:00:00",
                    current_timecode=f"00:00:20:{current - 480:02d}",
                    markers={frame: {"name": str(frame)} for frame in range(0, 1001, 2)},
                )
                result = self.run_execute(timeline)
                self.assertEqual(len(set(result["markers"])), 96)
                self.assertIn((498 if current == 500 else 500) / 1000, result["markers"])
                self.assertIn(502 / 1000, result["markers"])
                self.assertEqual(result.get("markerName"), "500" if current == 500 else None)

    def test_marker_payload_is_sorted_normalized_and_capped(self):
        timeline = FakeTimeline(
            start_frame=0,
            end_frame=101,
            start_timecode="00:00:00:00",
            current_timecode="00:00:00:00",
            markers={frame: {"name": str(frame)} for frame in reversed(range(101))},
        )

        result = self.run_execute(timeline)

        self.assertEqual(len(result["markers"]), 96)
        self.assertEqual(result["markers"][0], 0.0)
        self.assertEqual(result["markers"][-1], 1.0)
        self.assertEqual(result["markers"], sorted(result["markers"]))
        self.assertEqual(timeline.set_calls, [])

    def test_invalid_request_is_rejected_before_resolve_is_touched(self):
        class UntouchedResolve:
            def GetProjectManager(self):
                raise AssertionError("must not be called")

        for op, delta in (("unknown", 0), ("status", 1), ("move", 0), ("marker", 1_000_001)):
            with self.subTest(op=op, delta=delta):
                self.assert_error("invalidRequest", UntouchedResolve(), op, delta)

    def test_offline_and_missing_timeline_have_machine_errors(self):
        self.assert_error("offline", None)
        self.assert_error("noTimeline", FakeResolve(None))

    def test_unsupported_rate_and_invalid_timecode_do_not_write(self):
        unsupported = FakeTimeline(rate="27.5")
        self.assert_error("unsupportedRate", FakeResolve(unsupported))
        self.assertEqual(unsupported.set_calls, [])

        malformed = FakeTimeline(current_timecode="not-a-timecode")
        self.assert_error("invalidTimecode", FakeResolve(malformed), "move", 1)
        self.assertEqual(malformed.set_calls, [])

        dropped_label = FakeTimeline(
            rate="29.97",
            drop="1",
            start_frame=0,
            end_frame=2_000,
            start_timecode="00:00:00;00",
            current_timecode="00:01:00;00",
        )
        self.assert_error("invalidTimecode", FakeResolve(dropped_label), "move", 1)
        self.assertEqual(dropped_label.set_calls, [])

    def test_failed_or_inaccurate_seek_raises_seek_failed(self):
        rejected = FakeTimeline(current_timecode="01:00:00:01")
        rejected.set_result = False
        self.assert_error("seekFailed", FakeResolve(rejected), "move", 1)
        self.assertEqual(rejected.set_calls, ["01:00:00:02"])

        inaccurate = FakeTimeline(current_timecode="01:00:00:01")
        inaccurate.readback_override = "01:00:00:03"
        self.assert_error("seekFailed", FakeResolve(inaccurate), "move", 1)
        self.assertEqual(inaccurate.set_calls, ["01:00:00:02"])


if __name__ == "__main__":
    unittest.main()
