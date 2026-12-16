import contextlib
import io
import unittest

from tools.check_live_contacts import compare, read, reference

HIT = "ROAD_HIT|100|truck,,in,0.00|tractor,van,out,-4.50|(12, 4, 10)|1|Oak"
SUMMARY = "Road frames 6000, inbound/outbound vehicle-frames [2, 3], candidates 7, contacts 1, longest 1"
ROWS = ["ROAD_LAYOUT|7|sandbox", HIT, SUMMARY, "Entry frames 6000, terminals 6, stalls 0", "stalls 0", "TEST PASSED"]


class LiveContactsTest(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        stack.enter_context(contextlib.redirect_stderr(io.StringIO()))

    def test_identity_and_multiplicity(self):
        known = read("7", ROWS)
        swapped = HIT.replace("truck,,in,0.00|tractor,van,out,-4.50",
                              "tractor,van,out,-4.50|truck,,in,0.00")
        self.assertTrue(compare(read("7", [ROWS[0], swapped, *ROWS[2:]]), known))
        self.assertTrue(compare(known, known + known))
        self.assertFalse(compare(known + known, known))
        for old, new in [("Oak", "Elm"), ("12,", "15,"), ("truck", "sedan"),
                         ("van", "flatbed"), ("out", "in"), ("-4.50", "5.00")]:
            with self.subTest(change=new):
                changed = [line.replace(old, new) if line == HIT else line for line in ROWS]
                self.assertFalse(compare(read("7", changed), known))

    def test_same_contact_moved_to_a_different_frame(self):
        moved = [line.replace("|100|", "|101|") for line in ROWS]
        self.assertFalse(compare(read("7", moved), read("7", ROWS)))

    def test_repeated_frames_do_not_cover_a_later_collision(self):
        site = "7|Oak|tractor,van,out,-4.50|truck,,in,0.00|12,4,10"
        known = reference([site + "|100,100,102"])
        same = read("7", ROWS)
        self.assertTrue(compare(same + same, known))
        self.assertFalse(compare(same + same + same, known))
        moved = read("7", [line.replace("|100|", "|101|") for line in ROWS])
        self.assertFalse(compare(same + moved, known))

    def test_bad_reference(self):
        for rows in [["7|Oak|0"], ["7|Oak|6001"], ["7|Oak|"], ["7|Oak|1", "7|Oak|2"]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                reference(rows)

    def test_entry_stall_overrides_clean_summary(self):
        with self.assertRaises(ValueError):
            read("7", [*ROWS, "ENTRY_STALL|Port|sedan|1"])

    def test_incomplete_or_wrong_run(self):
        for i in range(len(ROWS)):
            for replacement in [[], [ROWS[i], ROWS[i]]]:
                with self.assertRaises(ValueError):
                    read("7", ROWS[:i] + replacement + ROWS[i+1:])
        for old, new in [("terminals 6", "terminals 0"), ("6000", "5999"), ("[2,", "[0,"), ("stalls 0", "stalls 1"),
                         ("|100|", "|6001|"), ("(12,", "(nan,"), ("longest 1", "longest 3"),
                         ("7|sandbox", "42|sandbox"), ("truck,,in", "truck,,bad")]:
            with self.subTest(change=new), self.assertRaises(ValueError):
                read("7", [line.replace(old, new) for line in ROWS])

    def test_opening_is_not_a_generated_region(self):
        quiet = ["ROAD_LAYOUT|6839|opening", SUMMARY.replace("1", "0"), *ROWS[3:]]
        self.assertFalse(read("opening", quiet))
        with self.assertRaises(ValueError):
            read("opening", ["ROAD_LAYOUT|6839|sandbox", *quiet[1:]])
