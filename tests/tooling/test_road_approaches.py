import contextlib
import io
import unittest

from tools.check_road_approaches import compare, expected_drives, read, render

ROUTES = ["buried|7|Harbor|default|in|11,8,17|4"]
EXPECTED = expected_drives("7", ROUTES)
ROWS = [
    "DRIVE|7|Harbor|4|sedan_compact|9|80",
    "DRIVE|7|Harbor|4|tractor_aero|12|260",
    "DRIVE|7|Harbor|4|trailer_van|12|208",
    "TYRE|7|Harbor|4|trailer_van|buried|(-1, 1)|[0, 2, 4, 0.31, 1, -2, 7]",
    "APPROACHES|7|7|2|1",
    "TEST PASSED",
]


class ApproachTerrain(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        self.baseline = list(render(*read("7", ROWS, EXPECTED)))

    def test_new_worse_or_moved_observation(self):
        for old, new in [("buried", "layered"), ("trailer_van|buried", "tractor_aero|buried"),
                         ("0.31", "0.33"), ("2, 4", "2, 5"), ("|9|80", "|9|90")]:
            changed = [line.replace(old, new) for line in ROWS]
            with self.subTest(change=new), self.assertRaisesRegex(ValueError, "worse|coverage"):
                compare(*read("7", changed, EXPECTED), self.baseline)
        moved = [line.replace("-1, 1", "-2, 1").replace("-2, 7", "-7, 7") for line in ROWS]
        with self.assertRaisesRegex(ValueError, "worse"):
            compare(*read("7", moved, EXPECTED), self.baseline)

    def test_reject_incomplete_probe(self):
        for i in range(len(ROWS)):
            for replacement in [[], [ROWS[i], ROWS[i]]]:
                with self.subTest(row=i), self.assertRaises(ValueError):
                    read("7", ROWS[:i] + replacement + ROWS[i+1:], EXPECTED)
        for old, new in [("9|80", "9|0"), ("9|80", "9|79"), ("0.31", "NaN"),
                         ("0.31", "0.01"), ("0, 2", "0, 13"), ("-1, 1", "1, 1"),
                         ("4|trailer", "5|trailer"), ("7|7|", "7|42|")]:
            with self.subTest(change=new), self.assertRaises(ValueError):
                read("7", [line.replace(old, new) for line in ROWS], EXPECTED)

    def test_reject_duplicate_route(self):
        with self.assertRaises(ValueError):
            expected_drives("7", ROUTES + ROUTES)

    def test_missing_pavement_at_spawn(self):
        changed = [line.replace("buried", "missing").replace("0.31", "0.0") for line in ROWS]
        with self.assertRaisesRegex(ValueError, "worse"):
            compare(*read("7", changed, EXPECTED), self.baseline)

    def test_absent_findings_are_reported_without_preventing_fixes(self):
        repaired = [line.replace("7|2|1", "7|2|0") for line in ROWS if not line.startswith("TYRE")]
        compare(*read("7", repaired, EXPECTED), self.baseline)
