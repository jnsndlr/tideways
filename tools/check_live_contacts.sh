#!/usr/bin/env bash
# Keep every replay log even when one layout fails.
set -euo pipefail
cd "$(dirname "$0")/.."
logs=${1:?Provide an output directory}
mkdir -p "$logs"
result=0
for layout in opening 7 42 123 777 4242 32395; do
  start=$SECONDS
  flag="--seed=$layout"
  if [[ $layout == opening ]]; then flag=--opening; fi
  log="$logs/$layout.log"
  if ! python3 -B tools/check_road_traffic.py -- "$flag" --frames=6000 --road-inventory >"$log" 2>&1; then
    tail -30 "$log"
    result=1
  fi
  echo "Layout $layout took $((SECONDS-start))s"
  start=$SECONDS
  log="$logs/approach-$layout.log"
  if ! python3 -B tools/check_road_traffic.py --script tools/road_approaches.gd -- "$flag" >"$log" 2>&1; then
    tail -30 "$log"
    result=1
  fi
  echo "Approaches $layout took $((SECONDS-start))s"
done
for check in live_contacts road_sweeps road_approaches; do
  python3 -B "tools/check_$check.py" "$logs" || result=1
done
exit "$result"
