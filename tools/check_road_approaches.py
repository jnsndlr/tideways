"""Fail on new terrain cells, increased counts or worse vertical errors on flagged approaches."""

from collections import defaultdict
import json
import math
from pathlib import Path
import sys

if __package__:
    from .check_live_contacts import LAYOUTS
else:
    from check_live_contacts import LAYOUTS

FIXTURES = Path(__file__).resolve().parents[1] / "tests/fixtures"
MODELS = ("sedan_compact", "tractor_aero", "trailer_van")
LIMITS = {"missing": 0, "buried": .05, "layered": .05, "high": .20, "low": .20}


def expected_drives(layout, rows):
    drives = set()
    for line in rows:
        if not line.startswith(f"buried|{layout}|") or "|default|in|" not in line:
            continue
        _, _, town, _, _, _, indices = line.split("|")
        for index in indices.split(","):
            for model in MODELS:
                key = (layout, town, index, model)
                if key in drives:
                    raise ValueError(f"Repeated approach {key}")
                drives.add(key)
    return drives


def read(layout, lines, expected):
    summaries = []
    drives, findings = {}, {}
    passes = 0
    for line in lines:
        line = line.strip()
        if line.startswith("APPROACHES"):
            summaries.append(line)
        elif line == "TEST PASSED":
            passes += 1
        elif line.startswith("DRIVE|"):
            _, seed, town, index, model, ticks, count = line.split("|")
            key = (seed, town, index, model)
            ticks, count = int(ticks), int(count)
            if key in drives or not 1 <= ticks < 4000 or count <= 0 or count % (ticks + 1):
                raise ValueError(f"Invalid drive {line}")
            drives[key] = ticks, count
        elif line.startswith("TYRE|"):
            _, seed, town, index, model, kind, cell, detail = line.split("|")
            drive = (seed, town, index, model)
            start, end, count, peak, tick, x, z = json.loads(detail)
            key = (*drive, kind, cell)
            location = str((math.floor(x / 6), math.floor(z / 6)))
            if (key in findings or drive not in drives or kind not in LIMITS
                    or not all(type(n) is int for n in (start, end, count, tick))
                    or not all(map(math.isfinite, (peak, x, z)))
                    or not 0 <= start <= tick <= end <= drives[drive][0]
                    or not 1 <= count <= drives[drive][1]
                    or cell != ("-" if kind in {"high", "low"} else location)
                    or (peak != 0 if kind == "missing" else peak <= LIMITS[kind])):
                raise ValueError(f"Invalid tyre observation {line}")
            findings[key] = count, round(peak * 100)
    seed = "6839" if layout == "opening" else layout
    total = len(expected) // 3 * 2
    if (not expected or drives.keys() != expected or passes != 1
            or summaries != [f"APPROACHES|{layout}|{seed}|{total}|{len(findings)}"]):
        raise ValueError(f"Incomplete approach coverage on {layout}: {expected ^ drives.keys()}")
    print(f"{layout}: {total} drives, {sum(c for _, c in drives.values())} tyre samples, "
          f"{len(findings)} observations")
    return drives, findings


def collect(directory):
    routes = (FIXTURES / "road_layouts.txt").read_text().splitlines()
    drives, findings = {}, {}
    for layout in LAYOUTS:
        with (directory / f"approach-{layout}.log").open() as log:
            d, f = read(layout, log, expected_drives(layout, routes))
        drives.update(d)
        findings.update(f)
    return drives, findings


def render(drives, findings):
    """One row per driven model. Each cell records the sample count and peak centimetres."""
    groups = defaultdict(list)
    for (*key, kind, cell), (count, peak) in sorted(findings.items()):
        groups[tuple(key)].append(f"{kind}:{cell.replace(' ', '')}:{count}:{peak}")
    for key, (ticks, samples) in sorted(drives.items()):
        yield "|".join((*key, str(ticks), str(samples), *groups[key]))


def compare(drives, findings, rows):
    expected, limits = {}, {}
    for row in rows:
        layout, town, index, model, ticks, samples, *events = row.split("|")
        drive = (layout, town, index, model)
        if drive in expected:
            raise ValueError(f"Duplicate drive {drive}")
        expected[drive] = int(ticks), int(samples)
        for event in events:
            kind, cell, count, peak = event.split(":")
            key = (*drive, kind, cell.replace(",", ", "))
            if key in limits:
                raise ValueError(f"Duplicate finding {key}")
            limits[key] = int(count), int(peak)
    if drives != expected:
        raise ValueError(f"Drive coverage changed: {sorted(drives.items() ^ expected.items())[:10]}")
    worse = []
    for key, (count, peak) in findings.items():
        known, maximum = limits.get(key, (0, 0))
        if count > known or peak > maximum:
            worse.append((key, count, peak, known, maximum))
    if worse:
        raise ValueError(f"New or worse tyre results (samples, peak cm vs known): {worse[:10]}")
    print(f"{len(findings)} tyre observations, {len(limits) - len(findings)} absent")


if __name__ == "__main__":
    current = collect(Path(sys.argv[1]))
    compare(*current, (FIXTURES / "road_approaches.txt").read_text().splitlines())
