import io
import unittest

from tools.check_road_traffic import check_pilot


CLEAR = b"""Rigid booth contact frames 0
Road frames 6000, inbound/outbound vehicle-frames [83334, 76774], candidates 6833, contacts 0, longest 0
Road pair intervals 30913, between-frame contacts 0
Junction frames 6000, contacts 0
Swept intervals 5999, pairs 56198, candidates 9
Interpolated part contacts 0
Boarding vehicle-frames 27261, contacts 0
Entry frames 6000, terminals 6, stalls 0
stalls 0
TEST PASSED
"""


class CombinedPilotTest(unittest.TestCase):
    def test_complete(self):
        check_pilot(io.BytesIO(CLEAR))

    def test_empty_partial_or_duplicate_coverage(self):
        for row in CLEAR.splitlines(keepends=True)[:-1]:
            for replacement in (b"", row + row):
                with self.subTest(row=row, replacement=replacement), self.assertRaises(ValueError):
                    check_pilot(io.BytesIO(CLEAR.replace(row, replacement)))

    def test_reject_inactive_or_failing_runs(self):
        for old, new in [
            (b"6000", b"5999"),
            (b"5999", b"5998"),
            (b"30913", b"0"),
            (b"between-frame contacts 0", b"between-frame contacts 1"),
            (b"TEST PASSED", b"ROAD_BETWEEN|123|4107-4108|1/64|Northpoint\nTEST PASSED"),
            (b"56198", b"0"),
            (b"part contacts 0", b"part contacts 1"),
            (b"TEST PASSED", b"INTERPOLATED|2246|4/64|suv_coupe|truck_box\nTEST PASSED"),
            (b"83334", b"0"),
            (b"76774", b"0"),
            (b"6833", b"0"),
            (b"27261", b"0"),
            (b"contacts 0, longest 0", b"contacts 5471, longest 241"),
            (b"longest 0", b"longest 1"),
            (b"6000, contacts 0", b"6000, contacts 1"),
            (b"booth contact frames 0", b"booth contact frames 1"),
            (b"27261, contacts 0", b"27261, contacts 1"),
            (b"terminals 6", b"terminals 0"),
            (b"TEST PASSED", b"ENTRY_STALL|Port|sedan|1\nTEST PASSED"),
            (b"stalls 0", b"stalls 1"),
            (b"TEST PASSED", b"CONTACT|123|5351|Lumber Bay\nTEST PASSED"),
        ]:
            with self.subTest(old=old, new=new), self.assertRaises(ValueError):
                check_pilot(io.BytesIO(CLEAR.replace(old, new)))
