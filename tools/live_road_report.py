"""Summarize reader coverage without assigning duplicate paths to a single street."""

import argparse
import json
from collections import Counter, defaultdict
from pathlib import Path


def route_indices(town, raw, inventory):
    indices = json.loads(raw)
    if not isinstance(indices, list) or town not in inventory or any(
        type(i) is not int or not 0 <= i < inventory[town] for i in indices
    ):
        raise ValueError(f"Outside opening inventory: {town} {raw}")
    # TerminalDrives emits consecutive reader paths for each street arm.
    readers = {i % 3 for i in indices}
    if len(readers) != 1:
        raise ValueError(f"Cannot identify one reader: {town} {raw}")
    return frozenset(indices), readers.pop()


def coverage(lines, inventory, seed):
    counts = Counter()
    compatible = set()
    drives = defaultdict(list)
    arrivals, used = Counter(), Counter()
    complete = False
    maps = []
    for line in lines:
        line = line.strip()
        if "ERROR:" in line or "leaked at exit" in line or line.startswith("UNMATCHED|"):
            raise ValueError(line)
        if line.startswith("Map ") and " built in " in line:
            maps.append(line.split()[1])
        elif line.startswith("ARRIVAL|"):
            _, frame, town, mode, indices, model, trailer, _, _ = line.split("|")
            if mode not in {"default", "service"} or int(frame) < 1:
                raise ValueError(f"Invalid arrival: {line}")
            paths, reader = route_indices(town, indices, inventory)
            counts[town, reader] += 1
            compatible.update((town, i) for i in paths)
            drives[town, mode].append((int(frame), paths, model, trailer))
            arrivals[town, mode, indices] += 1
        elif line.startswith("USED|"):
            _, town, mode, indices, count = line.split("|")
            used[town, mode, indices] += int(count)
        elif line.startswith("Approaches "):
            complete = line == f"Approaches {sum(arrivals.values())} unmatched 0"
    if maps != [str(seed)]:
        raise ValueError(f"Expected map {seed}, saw {maps}")
    if not complete or not arrivals or arrivals != used:
        raise ValueError("Incomplete or inconsistent live road audit")

    return counts, compatible, drives


def site_usage(fixture, layout, drives):
    """Join validated arrivals to first flagged sites without guessing the origin."""
    for row in fixture:
        fields = row.split("|")
        if fields[0] not in {"buried", "gap", "grade", "verge", "walk"}:
            continue
        kind, seed, town, mode, direction, location, raw = fields
        if seed != layout or direction != "in":
            continue
        flagged = set(map(int, raw.split(",")))
        certain = possible = 0
        first = None
        for frame, indices, model, trailer in drives.get((town, mode), []):
            if indices.isdisjoint(flagged):
                continue
            if indices <= flagged:
                certain += 1
            else:
                possible += 1
            if first is None or frame < first[0]:
                first = frame, model, trailer
        if first is not None:
            yield (town, mode, kind, location, certain, possible, *first)


def inventory_for(lines, layout):
    result = {}
    for line in lines:
        if line.startswith(f"TOWN|{layout}|"):
            _, _, town, inbound, outbound = line.split("|")
            if int(inbound) != 3 * int(outbound):
                raise ValueError(f"Expected three readers per arm at {town}")
            result[town] = int(inbound)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layout")
    parser.add_argument("log", type=Path)
    parser.add_argument("--sites", action="store_true", help="Report inbound surface flags with live matches")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    fixture = root / "tests/fixtures/road_layouts.txt"
    seed = args.layout
    if seed == "opening":
        seed = json.loads((root / "maps/main_story.json").read_text())["world_seed"]
    rows = fixture.read_text().splitlines()
    inventory = inventory_for(rows, args.layout)
    with args.log.open() as log:
        counts, compatible, drives = coverage(log, inventory, seed)
    if args.sites:
        print("town|mode|flag|xyz|all origins|some origins|first matching frame|model|trailer")
        for site in site_usage(rows, args.layout, drives):
            print(*site, sep="|")
        raise SystemExit
    print("town|reader 0|reader 1|reader 2|indices without a match")
    for town, size in inventory.items():
        missing = [i for i in range(size) if (town, i) not in compatible]
        print(town, *(counts[town, i] for i in range(3)), missing, sep="|")
    print(f"{sum(counts.values())} arrivals, {len(counts)} readers, "
          f"{len(compatible)}/{sum(inventory.values())} compatible indices")
