"""Summarize reader coverage without assigning duplicate paths to a single street."""

import argparse
import json
from collections import Counter
from pathlib import Path


def coverage(lines, inventory, seed):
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
            _, _, town, mode, indices, _, _, _, _ = line.split("|")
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

    counts = Counter()
    compatible = set()
    for (town, _, raw), count in arrivals.items():
        indices = json.loads(raw)
        if town not in inventory or any(
            type(i) is not int or not 0 <= i < inventory[town] for i in indices
        ):
            raise ValueError(f"Outside opening inventory: {town} {raw}")
        # TerminalDrives emits consecutive reader paths for each street arm.
        readers = {i % 3 for i in indices}
        if len(readers) != 1:
            raise ValueError(f"Cannot identify one reader: {town} {raw}")
        counts[town, readers.pop()] += count
        compatible.update((town, i) for i in indices)
    return counts, compatible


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
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    fixture = root / "tests/fixtures/road_layouts.txt"
    seed = args.layout
    if seed == "opening":
        seed = json.loads((root / "maps/main_story.json").read_text())["world_seed"]
    inventory = inventory_for(fixture.read_text().splitlines(), args.layout)
    with args.log.open() as log:
        counts, compatible = coverage(log, inventory, seed)
    print("town|reader 0|reader 1|reader 2|indices without a match")
    for town, size in inventory.items():
        missing = [i for i in range(size) if (town, i) not in compatible]
        print(town, *(counts[town, i] for i in range(3)), missing, sep="|")
    print(f"{sum(counts.values())} arrivals, {len(counts)} readers, "
          f"{len(compatible)}/{sum(inventory.values())} compatible indices")
