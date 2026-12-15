import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from live_road_report import coverage, inventory_for, site_usage
sys.path.pop(0)


class LiveRoadReportTest(unittest.TestCase):
    def setUp(self):
        self.inventory = inventory_for(["TOWN|7|Bay|6|2", "TOWN|77|Bay|9|3"], "7")
        self.rows = [
            "Map 7 built in 123 ms: 37 islands, 7 routes",
            "ARRIVAL|31|Bay|default|[1, 4]|truck||8|(0, 0, 0)",
            "USED|Bay|default|[1, 4]|1",
            "Approaches 1 unmatched 0",
        ]

    def test_count_one_assignment_with_two_possible_origins(self):
        self.assertEqual(self.inventory, {"Bay": 6})
        counts, paths, _ = coverage(self.rows, self.inventory, 7)
        self.assertEqual(counts, {("Bay", 1): 1})
        self.assertEqual(paths, {("Bay", 1), ("Bay", 4)})

    def test_incomplete_or_failed_replay(self):
        for rows in (self.rows[:-1], self.rows[::2], self.rows + ["SCRIPT ERROR: broken"]):
            with self.assertRaises(ValueError):
                coverage(rows, self.inventory, 7)

    def test_ambiguous_reader_or_invalid_path(self):
        for indices in ("[1, 2]", "[]", "[1, 7]", "[-1]"):
            with self.assertRaises(ValueError):
                coverage([row.replace("[1, 4]", indices) for row in self.rows], self.inventory, 7)

    def test_sites_match_the_observed_mode_and_direction_once(self):
        fixture = [
            "buried|7|Bay|default|in|1,2,3|1,4",
            "walk|7|Bay|default|in|4,5,6|4",
            "gap|7|Bay|default|in|7,8,9|0",
            "grade|7|Bay|service|in|1,2,3|1,4",
            "grade|7|Bay|default|out|1,2,3|1",
            "grade|77|Bay|default|in|1,2,3|1",
        ]
        rows = self.rows[:-1] + [line.replace("default", "service") for line in self.rows[1:3]]
        rows.append("Approaches 2 unmatched 0")
        _, _, drives = coverage(rows, self.inventory, 7)
        self.assertEqual(list(site_usage(fixture, "7", drives)), [
            ("Bay", "default", "buried", "1,2,3", 1, 0, 31, "truck", ""),
            ("Bay", "default", "walk", "4,5,6", 0, 1, 31, "truck", ""),
            ("Bay", "service", "grade", "1,2,3", 1, 0, 31, "truck", ""),
        ])

    def test_earliest_assignment_includes_the_trailer(self):
        fixture = ["gap|7|Bay|default|in|1,2,3|1,4"]
        rows = self.rows[:2] + [
            "ARRIVAL|12|Bay|default|[1, 4]|tractor_day|trailer_van|8|(0, 0, 0)",
            "USED|Bay|default|[1, 4]|2",
            "Approaches 2 unmatched 0",
        ]
        _, _, drives = coverage(rows, self.inventory, 7)
        self.assertEqual(list(site_usage(fixture, "7", drives)), [
            ("Bay", "default", "gap", "1,2,3", 2, 0, 12, "tractor_day", "trailer_van")
        ])

    def test_reject_wrong_mode_or_invalid_frame(self):
        for rows in ([row.replace("default", "pilot") for row in self.rows],
                     [row.replace("|31|", "|0|") for row in self.rows]):
            with self.assertRaises(ValueError):
                coverage(rows, self.inventory, 7)

    def test_wrong_seed(self):
        with self.assertRaises(ValueError):
            coverage(self.rows, self.inventory, 42)

    def test_unsupported_reader_count(self):
        with self.assertRaises(ValueError):
            inventory_for(["TOWN|7|Bay|8|2"], "7")


if __name__ == "__main__":
    unittest.main()
