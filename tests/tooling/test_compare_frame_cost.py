"""The CPU check judges a change against its base on the same machine."""

import contextlib
import importlib.util
import io
import os
from pathlib import Path
import tempfile
import unittest

TOOL = Path(__file__).parents[2] / "tools" / "compare_frame_cost.py"
spec = importlib.util.spec_from_file_location("compare_frame_cost", TOOL)
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)


class CompareFrameCost(unittest.TestCase):
    def compare(self, base, changed):
        readings = {"base": iter(base), "changed": iter(changed)}
        order = []

        def read(tree):
            order.append(tree)
            return next(readings[tree])

        with contextlib.redirect_stdout(io.StringIO()):
            ratio, *_ = tool.compare(read, "base", "changed")
        return ratio, order

    def test_equal_code_passes_after_three_alternating_pairs(self):
        ratio, order = self.compare([5.0, 5.1, 5.2], [5.1, 5.0, 5.3])
        self.assertAlmostEqual(ratio, 1.0)
        self.assertEqual(order, ["base", "changed", "changed", "base", "base", "changed"])

    def test_one_slow_run_does_not_fail_the_change(self):
        ratio, _ = self.compare([5.0, 5.0, 5.0], [9.0, 5.1, 8.0])
        self.assertLess(ratio, tool.LIMIT)

    def test_busy_first_attempt_is_measured_again(self):
        ratio, order = self.compare([5.0] * 6, [6.0, 6.0, 6.0, 5.0, 6.0, 6.0])
        self.assertAlmostEqual(ratio, 1.0)
        self.assertEqual(len(order), 12)

    def test_slower_code_fails_both_attempts(self):
        ratio, order = self.compare([5.0] * 6, [5.6] * 6)
        self.assertGreater(ratio, tool.LIMIT)
        self.assertEqual(len(order), 12)

    def run_tool(self, base_body, changed_body):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name, body in (("base", base_body), ("changed", changed_body)):
                (root / name).mkdir()
                (root / name / "body").write_text(body)
            engine = root / "engine"
            engine.write_text(
                "#!/usr/bin/env bash\n"
                'while [[ $1 != --path ]]; do shift; done\nsource "$2/body"\n'
            )
            engine.chmod(0o755)
            old = os.environ.get("GODOT_BIN")
            os.environ["GODOT_BIN"] = str(engine)
            try:
                with contextlib.redirect_stdout(io.StringIO()):
                    return tool.main([str(root / "base"), str(root / "changed")])
            finally:
                if old is None:
                    del os.environ["GODOT_BIN"]
                else:
                    os.environ["GODOT_BIN"] = old

    def test_reads_the_engine_and_sets_the_exit_status(self):
        def line(ms):
            return f"echo 'Game code per frame: median {ms} ms, p95 9.00 ms'\n"

        # A base from before this check still exits 1 over its fixed budget.
        self.assertEqual(self.run_tool(line("5.00") + "exit 1\n", line("5.10")), 0)
        self.assertEqual(self.run_tool(line("5.00"), line("6.00")), 1)

    def test_missing_or_broken_measurements_are_errors(self):
        good = "echo 'Game code per frame: median 5.00 ms'\n"
        for bad in ("exit 0\n", good + "echo 'SCRIPT ERROR: Broken'\n", good * 2):
            with self.assertRaises(ValueError):
                self.run_tool(good, bad)


if __name__ == "__main__":
    unittest.main()
