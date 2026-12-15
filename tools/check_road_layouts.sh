#!/usr/bin/env bash
# Run after the clean import. Preserve the diagnostic even if the comparison fails.
set -euo pipefail
cd "$(dirname "$0")/.."
log=${1:?Provide a log path}
python3 tools/run_ci_phase.py road-layouts "${GODOT_BIN:-godot}" --headless --audio-driver Dummy \
  --fixed-fps 30 --script tools/road_audit.gd -- --surfaces >"$log" 2>&1 || {
  tail -30 "$log"
  exit 1
}
awk -v phase=road-layouts -v expected=smoke -f tools/godot_result.awk "$log"
python3 -B tools/check_road_layouts.py "$log"
echo "Road layout audit took ${SECONDS}s"
