"""Negative fixtures for the scheduled terminal layout check."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from check_road_layouts import compare, read, render
sys.path.pop(0)


def audit():
    rows = ["SQUARE|123|Port|(0, 0, 0)", "READERS|123|Port|service|[0]"]
    for mode in ("default", "pilot", "service"):
        for direction in ("in", "out"):
            route = f"123|Port|{mode}|{direction}|0"
            rows.append(f"PATH|{route}|(inf, inf, inf)|(5, 0, 2)")
            if mode != "pilot":
                rows.append(f'SAMPLES|{route}|4|{{ "road": 4 }}')
    rows.append("AUDIT COMPLETE")
    return rows


class RoadLayouts(unittest.TestCase):
    def test_duplicate_coverage(self):
        rows = audit()
        for row in (rows[0], rows[1], rows[-1]):
            with self.subTest(row=row), self.assertRaisesRegex(ValueError, "Duplicate"):
                read([row, *rows])

    def test_invalid_reader_inventory(self):
        for readers in ("[]", "[0, 0]", "[NaN]", "[false]", '"none"'):
            with self.subTest(readers=readers), self.assertRaisesRegex(ValueError, "READERS"):
                read([row.replace("[0]", readers) for row in audit()])

    def test_invalid_surface_counts(self):
        for counts in ('"road": 5, "gap": -1', '"road": 4.0', '"road": 4, "gap": false',
                       '"road": 3, "road": 4'):
            with self.subTest(counts=counts), self.assertRaisesRegex(ValueError, "sample"):
                read([row.replace('"road": 4', counts) for row in audit()])

    def test_missing_coverage(self):
        for row in audit():
            with self.subTest(row=row), self.assertRaises(ValueError):
                read([line for line in audit() if line != row])

    def test_changed_location_with_equal_counts(self):
        prefix = "SURFACE|123|Port|service|out|0|walk|"
        rows = audit()
        marked = [line.replace('"road": 4', '"road": 3, "walk": 1')
                  if line.startswith("SAMPLES|123|Port|service|out") else line for line in rows]
        with self.assertRaisesRegex(ValueError, "Surface sample"):
            read(marked)
        baseline = list(render(*read([prefix + "(4, 0, 9)", *marked])))
        compare(*read(rows), baseline)
        with self.assertRaisesRegex(ValueError, "New road findings"):
            compare(*read([prefix + "(9, 0, 4)", *marked]), baseline)

    def test_new_topology_and_turn_findings(self):
        rows = audit()
        baseline = list(render(*read(rows)))
        for kind in ("GAP", "GRADE", "SHORT", "DUP", "EMPTY_EDGE", "NO_PLAN"):
            with self.subTest(kind=kind), self.assertRaisesRegex(ValueError, kind):
                extra = "|(1, 0, 0)" if kind == "GAP" else ""
                compare(*read([f"{kind}|123|Port|2|(0, 0, 0){extra}", *rows]), baseline)
        with self.assertRaisesRegex(ValueError, "REVERSE"):
            compare(*read(["REVERSE|123|Port|default|in|0|(9, 0, 4)", *rows]), baseline)
        rows[2] = rows[2].replace("(inf, inf, inf)", "(7, 0, 9)")
        with self.assertRaisesRegex(ValueError, "PATH"):
            compare(*read(rows), baseline)

    def test_same_edge_different_location(self):
        for kind in ("SHORT", "DUP", "GRADE", "GAP"):
            with self.subTest(kind=kind):
                prefix = f"{kind}|123|Port|2|"
                suffix = "|(0, 0, 0)" if kind == "GAP" else ""
                baseline = list(render(*read([prefix + "(4, 0, 9)" + suffix, *audit()])))
                compare(*read([prefix + "(4.01, 0, 9)" + suffix, *audit()]), baseline)
                with self.assertRaisesRegex(ValueError, "New road findings"):
                    compare(*read([prefix + "(9, 0, 4)" + suffix, *audit()]), baseline)
                if kind == "GAP":
                    with self.assertRaisesRegex(ValueError, "New road findings"):
                        compare(*read([prefix + "(4, 0, 9)|(2, 0, 0)", *audit()]), baseline)

    def test_terrain_cover_is_a_finding(self):
        rows = audit()
        baseline = list(render(*read(rows)))
        marked = [line.replace('"road": 4', '"road": 3, "buried": 1')
                  if line.startswith("SAMPLES|123|Port|default|out") else line for line in rows]
        with self.assertRaisesRegex(ValueError, "buried"):
            compare(*read(["SURFACE|123|Port|default|out|0|buried|(9, 0, 4)", *marked]), baseline)

    def test_driveway_coverage(self):
        site = "DRIVEWAY|123|Port|mega_mart|5"
        rows = [site, *audit()]
        baseline = list(render(*read(rows)))
        compare(*read(rows), baseline)
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            read([site, *rows])
        for changed in [audit(), [site[:-1] + "6", *audit()]]:
            with self.assertRaisesRegex(ValueError, "Driveway"):
                compare(*read(changed), baseline)
