"""Check that route counts do not inflate the number of crossing sites."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from road_audit_sites import sites
sys.path.pop(0)


class RoadSitesTest(unittest.TestCase):
    def test_shared_location_separate_modes_and_seeds(self):
        rows = [
            "NODE|7|Bay|2|(2, 4, 6)|3",
            "NODE|7|Bay|3|(2, 14, 6)|2",
            "PATH|7|Bay|default|in|1|(2, 5, 6)|end",
            "PATH|7|Bay|default|out|0|(2, 5, 6)|end",
            "PATH|7|Bay|default|in|2|(inf, inf, inf)|end",
            "PATH|7|Bay|pilot|in|1|(2, 5, 6)|end",
            "PATH|7|Bay|service|in|1|(2, 5, 6)|end",
            "PATH|123|Bay|pilot|in|1|(2, 5, 6)|end",
            "AUDIT COMPLETE",
        ]
        self.assertEqual(list(sites(rows)), [
            "7|Bay|default|(2, 5, 6)|2|1.00|in:1,out:0",
            "7|Bay|pilot|(2, 5, 6)|2|1.00|in:1",
            "7|Bay|service|(2, 5, 6)|2|1.00|in:1",
            "123|Bay|pilot|(2, 5, 6)|none|inf|in:1",
        ])

    def test_turns_include_later_sites_and_require_measured_routes(self):
        rows = [
            "NODE|123|Tern|3|(1, 2, 3)|2",
            "PATH|123|Tern|default|out|1|(9, 2, 3)|end",
            "TURN|123|Tern|default|out|1|(1, 2, 3)",
            "TURN|123|Tern|default|out|1|(2, 2, 3)",
            "TURN|123|Tern|default|out|2|(1, 2, 3)",
            "AUDIT COMPLETE",
        ]
        with self.assertRaises(ValueError):
            list(sites(rows, turns=True))
        rows.insert(0, "TURN AUDIT")
        self.assertEqual(list(sites(rows, turns=True)), [
            "123|Tern|default|(1, 2, 3)|3|0.00|out:1,out:2",
            "123|Tern|default|(2, 2, 3)|3|1.00|out:1",
        ])
        self.assertEqual(list(sites(rows)), ["123|Tern|default|(9, 2, 3)|3|8.00|out:1"])

    def test_reject_truncated_log(self):
        with self.assertRaises(ValueError):
            list(sites(["NODE|7|Bay|2|(2, 4, 6)|3"]))


if __name__ == "__main__":
    unittest.main()
