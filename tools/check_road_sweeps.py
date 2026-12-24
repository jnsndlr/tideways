"""Compare sampled interior poses independently of ordinary road frame contacts."""

from collections import Counter
import math
from pathlib import Path
import re
import sys

if __package__:
    from .check_live_contacts import LAYOUTS, vehicle
else:
    from check_live_contacts import LAYOUTS, vehicle


FIXTURE = Path(__file__).resolve().parents[1] / "tests/fixtures/road_sweeps.txt"


def observation(line):
    tag, seed, interval, pose, town, left, right, gap, travel, camera = line.strip().split("|")
    layout = "opening" if seed == "6839" else seed
    start, end = map(int, interval.split("-"))
    step, denominator = map(int, pose.split("/"))
    bound = float(gap.removeprefix("box_lower_bound="))
    a, b = map(float, travel.removeprefix("travel=").split(","))
    x, z, height, yaw, tilt = map(float, camera.removeprefix("--cam=").split(","))
    if (tag != "ROAD_BETWEEN" or layout not in LAYOUTS or seed == "opening" or not town
            or not 1 <= start < end <= 6000 or end != start + 1
            or denominator != 64 or not 1 <= step < denominator
            or not gap.startswith("box_lower_bound=") or not travel.startswith("travel=")
            or not camera.startswith("--cam=") or (height, yaw, tilt) != (58, 0, 65)
            or not all(map(math.isfinite, (bound, a, b, x, z))) or bound > 0 or min(a, b) < 0):
        raise ValueError(f"Invalid between-frame observation: {line}")
    pair = tuple(sorted((vehicle(left), vehicle(right))))
    return layout, town, pair, round(x), round(z), start, step


def read(layout, lines):
    summaries = []
    observed = Counter()
    for line in lines:
        if line.startswith("ROAD_BETWEEN"):
            key = observation(line)
            if key[0] != layout:
                raise ValueError(f"Unexpected sweep layout: {line}")
            observed[key] += 1
        elif line.startswith("Road pair intervals"):
            summaries.append(line.strip())
    count = sum(observed.values())
    pattern = rf"Road pair intervals ([1-9]\d*), between-frame contacts {count}"
    result = re.fullmatch(pattern, summaries[0]) if len(summaries) == 1 else None
    if not result or int(result.group(1)) < count:
        raise ValueError(f"{layout}: incomplete or inconsistent between-frame evidence")
    print(f"{layout}: {count} between-frame hits across {result.group(1)} candidate intervals")
    return observed


def check(directory):
    known = Counter(observation(row) for row in FIXTURE.read_text().splitlines())
    observed = Counter()
    for layout in LAYOUTS:
        with (directory / f"{layout}.log").open() as log:
            observed.update(read(layout, log))
    added = observed - known
    for key, count in added.most_common(20):
        layout, town, pair, x, z, start, step = key
        print(f"New sweep x{count}: {layout} {town} {pair}, frames {start}-{start+1}, "
              f"{step}/64, --cam={x},{z},58,0,65", file=sys.stderr)
    print(f"New between-frame hits {sum(added.values())}, absent {sum((known - observed).values())}")
    return not added


if __name__ == "__main__":
    sys.exit(0 if check(Path(sys.argv[1])) else 1)
