import io
import unittest
from contextlib import redirect_stdout, redirect_stderr

from tools.check_junction_contacts import check


class JunctionContactsTest(unittest.TestCase):
    a = "pickup,in,offset=0.00,remaining=38"
    b = "sedan,out,offset=8.70,remaining=24"
    row = f"CONTACT|123|5200|Bramble Bay uphill|(-374, 19, -297)|{a}|{b}"

    def replay(self, rows, count=None):
        if count is None:
            count = len(rows)
        with redirect_stderr(io.StringIO()), redirect_stdout(io.StringIO()):
            return check([*rows, f"Junction frames 530, contacts {count}"], [self.row])

    def test_order_and_remaining_waypoints_do_not_define_a_pair(self):
        swapped = self.row.replace(f"{self.a}|{self.b}", f"{self.b}|{self.a}")
        self.assertTrue(self.replay([swapped.replace("remaining=38", "remaining=36")]))
        self.assertTrue(self.replay([]))

    def test_replaced_and_duplicate_contacts_fail(self):
        for before, after in [("uphill", "canopy"), ("sedan", "truck"), ("5200", "5201"),
                              ("out,", "in,"), ("8.70", "2.80")]:
            with self.subTest(change=after):
                self.assertFalse(self.replay([self.row.replace(before, after)]))
        self.assertFalse(self.replay([self.row, self.row]))

    def test_same_pair_elsewhere_in_the_junction_is_new(self):
        self.assertTrue(self.replay([self.row.replace("-374", "-374.001")]))
        for axis, other in [("-374", "-370"), ("19", "22"), ("-297", "-294")]:
            with self.subTest(axis=axis):
                self.assertFalse(self.replay([self.row.replace(axis, other)]))

    def test_incomplete_and_malformed_records_fail(self):
        with self.assertRaises(ValueError):
            self.replay([], count=1)
        with self.assertRaises(ValueError):
            self.replay([self.row.replace("123", "7")])
        with self.assertRaises(ValueError):
            self.replay([self.row.replace("-374", "nan")])
        with self.assertRaises(ValueError):
            check([], [])
        with self.assertRaises(ValueError):
            check(["Junction frames 529, contacts 0"], [])
