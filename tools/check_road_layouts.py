"""Compare the seven opening road layouts by town, movement and first flagged site."""

import argparse
from collections import defaultdict
import json
import math
from pathlib import Path

from road_audit_sites import point

FIXTURE = Path(__file__).resolve().parents[1] / "tests/fixtures/road_layouts.txt"
MODES = ("default", "pilot", "service")
FAULTS = {"NO_PLAN", "EMPTY_EDGE", "SHORT", "DUP", "GAP", "GRADE", "EMPTY"}


def cell(value):
    position = point(value)
    if not all(map(math.isfinite, position)):
        raise ValueError(f"Invalid position {value}")
    # Retain site identity without turning sub-metre print noise into findings.
    return ",".join(str(round(v)) for v in position)


def sample_counts(pairs):
    counts = dict(pairs)
    if len(counts) != len(pairs) or any(type(n) is not int or n < 0 for n in counts.values()):
        raise ValueError(f"Invalid surface sample counts {pairs}")
    return counts


def read(lines):
    towns, readers, paths, samples, flags = set(), set(), set(), set(), set()
    driveways = set()
    complete = False
    reported, sampled = set(), set()
    for line in lines:
        tag, *fields = line.strip().split("|")
        if tag == "AUDIT COMPLETE":
            if complete:
                raise ValueError("Duplicate audit completion")
            complete = True
        elif tag == "DRIVEWAY":
            seed, town, model, edge = fields
            site = (seed, town, model, int(edge))
            if site in driveways:
                raise ValueError(f"Duplicate driveway {site}")
            driveways.add(site)
        elif tag in FAULTS:
            if tag == "EMPTY":
                raise ValueError(f"Empty movement {line}")
            if tag in {"NO_PLAN", "EMPTY_EDGE"}:
                flags.add((tag, *fields[:3], "-", "-"))
            else:
                seed, town, edge, location, *other = fields
                if len(other) != int(tag == "GAP"):
                    raise ValueError(f"Unexpected topology detail {line}")
                flags.add((tag, seed, town, edge, cell(location), cell(other[0]) if other else "-"))
        elif tag in {"SQUARE", "READERS"}:
            seen = towns if tag == "SQUARE" else readers
            site = tuple(fields[:2])
            if site in seen:
                raise ValueError(f"Duplicate {tag} {site}")
            seen.add(site)
            if tag == "READERS":
                _, _, mode, raw = fields
                gates = json.loads(raw)
                if (mode != "service" or not isinstance(gates, list) or not gates
                        or any(type(v) not in (int, float) or not math.isfinite(v) for v in gates)
                        or len(set(gates)) != len(gates)):
                    raise ValueError(f"Invalid READERS {site}")
            else:
                _, _, position = fields
                cell(position)
        elif tag in {"PATH", "REVERSE", "SAMPLES", "SURFACE"}:
            seed, town, mode, direction, index, *detail = fields
            route = (seed, town, mode, direction, int(index))
            if tag in {"PATH", "SAMPLES"}:
                seen = paths if tag == "PATH" else samples
                if route in seen:
                    raise ValueError(f"Duplicate {tag} {route}")
                seen.add(route)
            if tag == "SAMPLES":
                totals = json.loads(detail[1], object_pairs_hook=sample_counts)
                if (not isinstance(totals, dict) or int(detail[0]) <= 0
                        or sum(totals.values()) != int(detail[0])):
                    raise ValueError(f"Empty surface sample {route}")
                sampled.update((*route, k) for k, n in totals.items() if k != "road" and n)
                continue
            if tag == "SURFACE":
                reported.add((*route, detail[0]))
            if tag == "PATH" and detail[0] == "(inf, inf, inf)":
                continue
            location = cell(detail[1] if tag == "SURFACE" else detail[0])
            kind = detail[0] if tag == "SURFACE" else tag
            flags.add((kind, seed, town, mode, direction, location, int(index)))
    if sampled != reported:
        raise ValueError("Surface sample counts and first locations disagree")
    if not complete or not towns or readers != towns:
        raise ValueError("Incomplete audit or missing live terminal")
    counts = {}
    for town in towns:
        counts[town] = tuple(sum(p[:4] == (*town, "default", d) for p in paths)
                             for d in ("in", "out"))
    expected = {(*town, mode, d, i) for town, sizes in counts.items()
                for mode in MODES for d, count in zip(("in", "out"), sizes)
                for i in range(count)}
    if paths != expected or any(min(sizes) < 1 for sizes in counts.values()):
        raise ValueError("Missing or inconsistent route coverage")
    if samples != {p for p in paths if p[2] != "pilot"}:
        raise ValueError("Missing or unexpected surface coverage")
    return counts, flags, driveways


def render(counts, flags, driveways):
    for site in sorted(driveways):
        yield "DRIVEWAY|" + "|".join(map(str, site))
    for (seed, town), (arrivals, exits) in sorted(counts.items()):
        yield f"TOWN|{seed}|{town}|{arrivals}|{exits}"
    groups = defaultdict(list)
    for flag in sorted(flags):
        if len(flag) == 7:
            groups[flag[:-1]].append(str(flag[-1]))
        else:
            yield "|".join(flag)
    for key, indices in groups.items():
        yield "|".join((*key, ",".join(indices)))


def compare(counts, flags, driveways, baseline):
    expected_sites = set()
    expected, known = {}, set()
    for line in baseline:
        fields = line.strip().split("|")
        if fields[0] == "TOWN":
            expected[tuple(fields[1:3])] = tuple(map(int, fields[3:]))
        elif fields[0] == "DRIVEWAY":
            expected_sites.add((*fields[1:4], int(fields[4])))
        elif fields[0] in FAULTS:
            known.add(tuple(fields))
        else:
            for index in fields[-1].split(","):
                known.add((*fields[:-1], int(index)))
    if driveways != expected_sites:
        raise ValueError(f"Driveway coverage changed: {driveways ^ expected_sites}")
    if counts != expected:
        raise ValueError(f"Coverage changed: {counts.items() ^ expected.items()}")

    if flags - known:
        raise ValueError("New road findings:\n" + "\n".join(
            "|".join(map(str, f)) for f in sorted(flags - known)[:30]))

    return f"{len(counts)} towns, {len(flags)} geometry flags, {len(known - flags)} cleared"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--report", action="store_true")
    args = parser.parse_args()
    with args.log.open() as log:
        result = read(log)
    if args.report:
        print(*render(*result), sep="\n")
    else:
        with FIXTURE.open() as baseline:
            print(compare(*result, baseline))
