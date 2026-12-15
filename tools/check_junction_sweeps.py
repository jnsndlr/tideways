"""Compare conservative moving-box warnings separately from rendered mesh contacts."""

from collections import defaultdict
import math
from pathlib import Path
import re
import sys

if __package__:
    from .check_junction_contacts import contact
else:
    from check_junction_contacts import contact


def read(rows):
    seen = defaultdict(list)
    for row in rows:
        tag, seed, frames, site, pos, a, b, gap, camera = row.strip().split("|")
        start, end = map(int, frames.split("-"))
        if tag != "SWEEP" or end != start + 1 or not camera.startswith("--cam="):
            raise ValueError(f"Malformed sweep: {row}")
        key = contact(f"CONTACT|{seed}|{end}|{site}|{pos}|{a}|{b}")
        key += (tuple(round(float(v)) for v in pos.strip('()').split(',')),)
        depth = -float(gap)
        if not math.isfinite(depth) or depth < 0:
            raise ValueError(f"Invalid overlap: {gap}")
        seen[key].append(depth)
    return seen


def check(lines, baseline):
    known = read(baseline)
    observed = read(line for line in lines if line.startswith("SWEEP|"))
    count = sum(map(len, observed.values()))
    summaries = [line.strip() for line in lines if line.startswith("Swept intervals ")]
    if len(summaries) != 1 or not re.fullmatch(
        rf"Swept intervals 526, pairs [1-9][0-9]*, candidates {count}", summaries[0]
    ):
        raise ValueError("Missing or inconsistent sweep coverage")
    for key, depths in observed.items():
        limits = sorted(known.get(key, []), reverse=True)
        if len(depths) > len(limits) or any(
            value > limit + .02 for value, limit in zip(sorted(depths, reverse=True), limits)
        ):
            raise ValueError(f"New or deeper swept overlap: {key} {depths}")
    print(f"Seed 123: {count} swept box candidates in 526 intervals")


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode not in ("default", "paired"):
        raise ValueError("Expected default or paired")
    fixture = Path(__file__).resolve().parents[1] / "tests/fixtures" / f"sweeps_123_{mode}.txt"
    with fixture.open() as baseline:
        check(list(sys.stdin), baseline)
