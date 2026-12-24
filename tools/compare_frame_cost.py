"""Fail when a change makes the game's own frame work more than 10% slower than its base.

Usage: python3 tools/compare_frame_cost.py BASE_TREE CHANGED_TREE

Both trees need an imported project. Each runs tests/world/frame_budget_test.gd on
seed 123 in turn on this machine, so the speed of the machine cancels out. Other work
on the machine can only add time, so each tree is judged by its fastest run. A result
over the limit is measured again before it counts.
"""

import os
from pathlib import Path
import re
import subprocess
import sys

# Raise this in the pull request that adds the work, and say why.
LIMIT = 1.10
PAIRS = 3
SECONDS = 180
RESULT = re.compile(r"^Game code per frame: median ([\d.]+) ms", re.MULTILINE)


def measure(engine, tree):
    """Return the median frame in milliseconds from one fresh process."""
    command = [
        engine, "--headless", "--fixed-fps", "30", "--path", str(tree),
        "--script", "res://tests/world/frame_budget_test.gd", "--", "--seed=123",
    ]
    done = subprocess.run(
        command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=SECONDS
    )
    found = RESULT.findall(done.stdout)
    # An older base exits with a failure when it passes its fixed budget. Its reading is still good.
    if len(found) != 1 or float(found[0]) <= 0 or "SCRIPT ERROR" in done.stdout:
        raise ValueError(f"No frame time from {tree} (exit {done.returncode}):\n{done.stdout[-4000:]}")
    return float(found[0])


def compare(read, base, changed, limit=LIMIT, pairs=PAIRS):
    """Alternate which tree goes first so a machine that slows down cannot favour one."""
    times = {base: [], changed: []}
    for attempt in range(2):
        for pair in range(pairs):
            for tree in (base, changed) if pair % 2 == 0 else (changed, base):
                times[tree].append(read(tree))
        ratio = min(times[changed]) / min(times[base])
        if ratio <= limit:
            break
        if attempt == 0:
            print(f"{ratio:.2f} times the base is over {limit:.2f}. Measuring again.", flush=True)
    return ratio, times[base], times[changed]


def main(arguments):
    if len(arguments) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    base, changed = (Path(argument).resolve() for argument in arguments)
    if base == changed:
        print("Give two different trees.", file=sys.stderr)
        return 2
    engine = os.environ.get("GODOT_BIN", "godot")
    ratio, before, after = compare(lambda tree: measure(engine, tree), base, changed)
    for label, times in (("Base", before), ("Change", after)):
        print(f"{label}: fastest {min(times):.2f} ms; runs {', '.join(f'{t:.2f}' for t in times)}")
    print(f"The change takes {ratio:.2f} times the base (limit {LIMIT:.2f}).")
    if ratio > LIMIT:
        print("Frame cost grew. Run tools/frame_cost.gd in both trees to see which system grew.")
        return 1
    print("FRAME COST PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
