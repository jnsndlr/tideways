"""Compare every-frame road mesh contacts by layout, location and vehicle pair."""

from collections import Counter
from pathlib import Path
import math
import re
import sys

LAYOUTS = ("opening", "7", "42", "123", "777", "4242", "32395")
FIXTURE = Path(__file__).resolve().parents[1] / "tests/fixtures/live_contacts.txt"
SUMMARY = re.compile(
    r"Road frames 6000, inbound/outbound vehicle-frames "
    r"\[[1-9]\d*, [1-9]\d*\], candidates ([1-9]\d*), contacts (\d+), longest (\d+)"
)


def vehicle(value):
    model, trailer, phase, lane = value.split(",")
    if not model or phase not in {"in", "out", "lot"} or not math.isfinite(float(lane)):
        raise ValueError(f"Invalid vehicle {value}")
    return model, trailer, phase, lane


def read(layout, lines):
    observed = Counter()
    headers, summaries, stalls = [], [], []
    entries = []
    longest = episodes = passes = 0
    for line in lines:
        line = line.strip()
        if line.startswith("ROAD_LAYOUT"):
            headers.append(line)
        elif line.startswith("Road frames"):
            summaries.append(line)
        elif line.startswith("Entry frames"):
            entries.append(line)
        elif line.startswith("ENTRY_STALL|"):
            raise ValueError(f"{layout}: {line}")
        elif line.startswith("stalls "):
            stalls.append(line)
        elif line == "TEST PASSED":
            passes += 1
        elif line.startswith("ROAD_HIT"):
            tag, frame, a, b, pos, length, town = line.split("|")
            frame, length = int(frame), int(length)
            if tag != "ROAD_HIT" or not town or not 1 <= length <= frame <= 6000:
                raise ValueError(f"Invalid road observation {line}")
            x, y, z = map(float, pos.strip("()").split(","))
            if not all(map(math.isfinite, (x, y, z))):
                raise ValueError(f"Invalid coordinates {pos}")
            pair = sorted((vehicle(a), vehicle(b)))
            cell = f"{round(x)},{round(y)},{round(z)}"
            # Keep repeated identical pairs. A change of direction, lane or trailer matters.
            site = "|".join((layout, town, *(",".join(v) for v in pair), cell))
            observed[site, frame] += 1
            longest = max(longest, length)
            episodes += length == 1

    expected = "6839|opening" if layout == "opening" else layout + "|sandbox"
    summary = SUMMARY.fullmatch(summaries[0]) if len(summaries) == 1 else None
    if (layout not in LAYOUTS or headers != ["ROAD_LAYOUT|" + expected]
            or len(entries) != 1 or not re.fullmatch(r"Entry frames 6000, terminals [1-9]\d*, stalls 0", entries[0])
            or stalls != ["stalls 0"] or passes != 1 or not summary):
        raise ValueError(f"{layout}: wrong map, stalls or incomplete replay")
    candidates, count, peak = map(int, summary.groups())
    if count != sum(observed.values()) or peak != longest or count > candidates or (count and not episodes):
        raise ValueError(f"{layout}: inconsistent contact evidence")
    print(f"{layout}: {count} pair-frames, {episodes} episodes, longest {peak} frames")
    return observed


def collect(directory):
    observations = Counter()
    for layout in LAYOUTS:
        with (directory / f"{layout}.log").open() as log:
            observations.update(read(layout, log))
    return observations


def compare(observed, known):
    added = observed - known
    for (site, frame), count in added.most_common(20):
        print(f"New contact x{count} at frame {frame}: {site}", file=sys.stderr)
    print(f"New pair-frames {sum(added.values())}, absent {sum((known - observed).values())}")
    return not added


def reference(rows):
    """One row per site, repeating frames for simultaneous identical pairs."""
    baseline = Counter()
    sites = set()
    for row in rows:
        key, numbers = row.rsplit("|", 1)
        frames = [int(number) for number in numbers.split(",")]
        if (key in sites or key.split("|")[0] not in LAYOUTS
                or not all(1 <= frame <= 6000 for frame in frames)):
            raise ValueError(f"Invalid reference row {row}")
        sites.add(key)
        baseline.update((key, frame) for frame in frames)
    return baseline


if __name__ == "__main__":
    current = collect(Path(sys.argv[1]))
    baseline = reference(FIXTURE.read_text().splitlines())
    sys.exit(0 if compare(current, baseline) else 1)
