import contextlib
import io
import unittest

from tools.check_road_sweeps import read

HIT = ("ROAD_BETWEEN|6839|437-438|9/64|Port Rosario|tractor_day,trailer_tank,in,0.00|"
       "tractor_day,trailer_reefer,in,0.00|box_lower_bound=-0.293|travel=0.00,1.96|"
       "--cam=2356.79,-151.14,58,0,65")
SUMMARY = "Road pair intervals 3341, between-frame contacts 1"


class RoadSweeps(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))

    def test_reordered_identical_repeated_pair(self):
        ref = read("opening", [HIT, SUMMARY])
        swapped = HIT.replace("tank", "foo").replace("reefer", "tank").replace("foo", "reefer")
        self.assertEqual(read("opening", [swapped, SUMMARY]), ref)
        self.assertEqual(read("opening", [HIT, swapped, SUMMARY[:-1] + "2"]), ref + ref)

    def test_substitution_with_identical_totals(self):
        ref = read("opening", [HIT, SUMMARY])
        for old, new in [("437-438", "438-439"), ("9/64", "10/64"), ("Rosario", "Other"),
                         ("2356", "2357"), ("tank", "van"), ("in", "out"), ("in,0", "in,1")]:
            with self.subTest(new=new):
                self.assertTrue(read("opening", [HIT.replace(old, new), SUMMARY]) - ref)

    def test_corrupt_or_incomplete_sweep(self):
        for rows in [[HIT], [SUMMARY], [HIT, HIT, SUMMARY], [HIT, SUMMARY, SUMMARY]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                read("opening", rows)
        for old, new in [("6839", "7"), ("437", "436"), ("9/64", "0/64"), ("9/64", "9/9"),
                         ("9/64", "1/32"), ("2356.79", "NaN"), ("-0.293", "inf"),
                         ("1.96", "-1"), ("--cam=", ""), ("in,0", "x,0")]:
            with self.subTest(new=new), self.assertRaises(ValueError):
                read("opening", [HIT.replace(old, new), SUMMARY])

    def test_allow_cleared_hits_but_require_coverage(self):
        self.assertFalse(read("opening", [SUMMARY[:-1] + "0"]))
        with self.assertRaises(ValueError):
            read("opening", [SUMMARY[:-1].replace("3341", "0") + "0"])
