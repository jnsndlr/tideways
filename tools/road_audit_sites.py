"""Group repeated first crossings or rounded turn reversals from tools/road_audit.gd by printed location."""

import argparse
import collections
import math
from pathlib import Path


def point(value):
    x, y, z = map(float, value.strip("()").split(","))
    return x, y, z


def sites(lines, *, turns=False):
    nodes = collections.defaultdict(dict)
    groups = collections.defaultdict(list)
    complete = False
    measured = False
    for line in lines:
        fields = line.strip().split("|")
        if fields[0] == "NODE":
            _, seed, town, node, position, _ = fields
            nodes[seed, town][node] = point(position)
        elif turns and fields[0] == "TURN":
            _, seed, town, mode, direction, index, hit = fields
            groups[seed, town, mode, hit].append(f"{direction}:{index}")
        elif not turns and fields[0] == "PATH":
            _, seed, town, mode, direction, index, hit, _ = fields
            if math.isfinite(point(hit)[0]):
                groups[seed, town, mode, hit].append(f"{direction}:{index}")
        elif fields[0] == "TURN AUDIT":
            measured = True
        elif fields[0] == "AUDIT COMPLETE":
            complete = True
    if turns and not measured:
        raise ValueError("Rerun the Godot road audit with --turns")
    if not complete or not nodes:
        raise ValueError("Missing or incomplete road audit")
    for (seed, town, mode, hit), approaches in groups.items():
        location = point(hit)
        nearest = min(
            ((math.dist(location, pos), node) for node, pos in nodes[seed, town].items()),
            default=(math.inf, "none"),
        )
        distance, node = nearest
        yield "|".join((seed, town, mode, hit, node, f"{distance:.2f}", ",".join(approaches)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("audit", type=Path)
    parser.add_argument("--turns", action="store_true", help="Group rounded route reversals")
    args = parser.parse_args()
    column = "turn apex" if args.turns else "first crossing"
    with args.audit.open(encoding="utf-8") as log:
        print(f"seed|town|mode|{column}|nearest node|metres|routes")
        for row in sites(log, turns=args.turns):
            print(row)
