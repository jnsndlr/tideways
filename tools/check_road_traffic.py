"""Run the vehicle-overlap probe with bounded Godot console and engine logs."""

import argparse
import os
from pathlib import Path
import re
import resource
import shutil
import subprocess
import sys
import tempfile


# Keep the combined pilot separate from default roads and the paired-only baseline.
PILOT_ROADS = (
    "--seed=123", "--old-right-of-way", "--terminal-pair", "--uphill-roads", "--northpoint-merge",
    "--exit-bends", "--northpoint-turns", "--bramble-turns", "--sunset-merge",
    "--driftwood-merge", "--lumber-merge", "--tern-merge", "--tern-exit", "--freight-approach",
)
PILOT = (
    "--frames=6000", "--road-scan", "--road-sweep", "--junction-all", "--boarding-contacts", "--booth-contacts",
    "--junction-sweep", "--interpolated-contacts", *PILOT_ROADS,
)


def check_pilot(console):
    """Reject missing coverage as well as a contact hidden by a successful engine exit."""
    expected = {
        "Road frames ": r"Road frames 6000, inbound/outbound vehicle-frames "
                        r"\[[1-9]\d*, [1-9]\d*\], candidates [1-9]\d*, contacts 0, longest 0",
        "Road pair intervals ": r"Road pair intervals [1-9]\d*, between-frame contacts 0",
        "Swept intervals ": r"Swept intervals 5999, pairs [1-9]\d*, candidates \d+",
        "Interpolated part contacts ": r"Interpolated part contacts 0",
        "Junction frames ": r"Junction frames 6000, contacts 0",
        "Rigid booth contact frames ": r"Rigid booth contact frames 0",
        "Boarding vehicle-frames ": r"Boarding vehicle-frames [1-9]\d*, contacts 0",
        "Entry frames ": r"Entry frames 6000, terminals [1-9]\d*, stalls 0",
        "stalls ": r"stalls 0",
    }
    seen = set()
    for raw in console:
        line = raw.decode(errors="replace").strip()
        if line.startswith(("ROAD_HIT|", "ROAD_BETWEEN|", "CONTACT|", "INTERPOLATED|", "ENTRY_STALL|")):
            raise ValueError(f"Combined pilot contact: {line}")
        for label, pattern in expected.items():
            if line.startswith(label):
                if label in seen or not re.fullmatch(pattern, line):
                    raise ValueError(f"Unexpected combined pilot result: {line}")
                seen.add(label)
    missing = expected.keys() - seen
    if missing:
        raise ValueError(f"Missing combined pilot reports: {sorted(missing)}")


def run_probe(engine, script, arguments, *, timeout=600, log_limit=8 * 1024 * 1024):
    # Enforce the limit in Godot itself, including its independent engine log.
    inherited, _ = resource.getrlimit(resource.RLIMIT_FSIZE)
    if inherited != resource.RLIM_INFINITY:
        log_limit = min(log_limit, inherited)

    def limit_files():
        resource.setrlimit(resource.RLIMIT_FSIZE, (log_limit, log_limit))

    with tempfile.TemporaryDirectory(prefix="tideways-road-") as directory:
        engine_log = Path(directory) / "engine.log"
        command = [
            engine, "--headless", "--path", ".", "--log-file", str(engine_log),
            "--fixed-fps", "30", "--script", script, "--", "--verify", *arguments,
        ]
        with tempfile.TemporaryFile() as console:
            try:
                result = subprocess.run(
                    command, stdout=console, stderr=subprocess.STDOUT,
                    timeout=timeout, preexec_fn=limit_files,
                )
            except subprocess.TimeoutExpired:
                print(f"Road traffic timed out after {timeout} seconds.", file=sys.stderr)
                result = None
            capped = console.seek(0, os.SEEK_END) >= log_limit or (
                engine_log.exists() and engine_log.stat().st_size >= log_limit
            )
            console.seek(0)
            if capped:
                # Keep the first errors without copying a full log into CI or the terminal.
                sys.stdout.buffer.write(console.read(4096))
                print(f"Road traffic reached its {log_limit}-byte log limit.", file=sys.stderr)
                return 1
            shutil.copyfileobj(console, sys.stdout.buffer)
            sys.stdout.buffer.flush()
            if result is None or result.returncode != 0:
                return 1
            console.seek(0)
            if tuple(arguments) == PILOT:
                try:
                    check_pilot(console)
                except ValueError as error:
                    print(error, file=sys.stderr)
                    return 1
                console.seek(0)
            checker = Path(__file__).with_name("godot_result.awk")
            return subprocess.run(
                ["awk", "-v", "phase=road-traffic", "-v", "expected=test", "-f", checker],
                stdin=console,
            ).returncode


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--combined-pilot", action="store_true",
                        help="Require a clear 6,000-frame seed 123 pilot replay")
    parser.add_argument("--script", default="tests/traffic/vehicle_overlap_test.gd")
    parser.add_argument("arguments", nargs=argparse.REMAINDER, help="Probe arguments after --")
    options = parser.parse_args()
    arguments = options.arguments
    if arguments[:1] == ["--"]:
        arguments = arguments[1:]
    if options.combined_pilot:
        if arguments or options.script != "tests/traffic/vehicle_overlap_test.gd":
            parser.error("--combined-pilot uses a fixed script and arguments")
        arguments = PILOT
    sys.exit(run_probe(os.environ.get("GODOT_BIN", "godot"), options.script, arguments))
