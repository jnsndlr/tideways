import unittest

from tools.check_junction_sweeps import check


class JunctionSweepTests(unittest.TestCase):
    row = ("SWEEP|123|508-509|Northpoint square|(-2014.9, 3.6, 302.49)|"
           "sedan,in,offset=0.00,remaining=10|truck,in,offset=0.00,remaining=1|"
           "-0.157|--cam=-2014.92,302.49,58,0,65")
    summary = "Swept intervals 526, pairs 5058, candidates 1"

    def test_same_count_regressions(self):
        check([self.row, self.summary], [self.row])
        for old, new in [("sedan", "van"), ("-2014.9", "-2017.9"), ("0.157", "0.19"),
                         ("508-509", "509-510"), ("offset=0", "offset=5")]:
            with self.subTest(change=new), self.assertRaises(ValueError):
                check([self.row.replace(old, new), self.summary], [self.row])

    def test_missing_or_duplicate_evidence(self):
        for lines in [[], [self.summary], [self.row, self.summary, self.summary],
                      [self.row, self.row, self.summary[:-1] + "2"],
                      [self.row, self.summary.replace("526", "525")],
                      [self.row, self.summary.replace("5058", "0")]]:
            with self.assertRaises(ValueError):
                check(lines, [self.row])
