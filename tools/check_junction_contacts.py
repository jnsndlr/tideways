"""Check seed 123 default traffic against the reviewed moving-mesh contact frames."""

from collections import Counter
from pathlib import Path
import math
import sys


def contact(line):
    tag, seed, frame, site, position, a, b = line.strip().split("|")
    if tag != "CONTACT" or seed != "123" or not site or not position:
        raise ValueError(f"Invalid contact: {line}")
    x, y, z = map(float, position.strip("()").split(","))
    if not all(map(math.isfinite, (x, y, z))):
        raise ValueError(f"Non-finite contact: {position}")
    # Mesh iteration order is immaterial. Keep the direction and lane with the model.
    pair = []
    for state in (a, b):
        model, phase, offset, remaining = state.split(",")
        if not model or phase not in {"in", "out", "other"} or not offset.startswith("offset="):
            raise ValueError(f"Invalid vehicle: {state}")
        if not remaining.startswith("remaining=") or not remaining[10:].isdigit():
            raise ValueError(f"Invalid waypoint count: {remaining}")
        pair.append((model, phase, offset))
    # Share the same metre grid for moving mesh and swept box observations.
    position_key = tuple(round(v) for v in (x, y, z))
    return int(frame), site, tuple(sorted(pair)), position_key


def check(lines, baseline):
    known = Counter(contact(line) for line in baseline)
    observed = Counter()
    summary = []
    for line in lines:
        if line.startswith("CONTACT|"):
            observed[contact(line)] += 1
        elif line.startswith("Junction frames "):
            summary.append(line.strip())
    count = sum(observed.values())
    if summary != [f"Junction frames 530, contacts {count}"]:
        raise ValueError("Missing, truncated or duplicate seed 123 junction coverage")
    for key, number in (known - observed).items():
        print(f"Absent from this replay ({number}): {key}")
    for key, number in (observed - known).items():
        print(f"New contact ({number}): {key}", file=sys.stderr)
    print(f"Seed 123: {count} moving mesh observations in 530 junction frames")
    return not (observed - known)


if __name__ == "__main__":
    fixture = Path(__file__).resolve().parents[1] / "tests/fixtures/junction_contacts_123.txt"
    with fixture.open() as baseline:
        sys.exit(0 if check(sys.stdin, baseline) else 1)
