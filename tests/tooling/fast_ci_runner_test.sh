#!/usr/bin/env bash
# Exercise the gate itself without importing the game.
set -euo pipefail
cd "$(dirname "$0")/../.."
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cat > "$fixture/engine" <<'ENGINE'
#!/usr/bin/env bash
case " $* " in
  *" --script "*) ;;
  *)
    if [[ "$OUTCOME" == import-marker-only ]]; then echo 'TEST PASSED'; fi
    if [[ "$OUTCOME" == import-error ]]; then echo 'ERROR: Import failed.'; fi
    exit 0 ;;
esac
pilot_roads=(
  seed=123 old-right-of-way terminal-pair uphill-roads northpoint-merge exit-bends northpoint-turns
  bramble-turns sunset-merge driftwood-merge lumber-merge tern-merge tern-exit freight-approach
)
if [[ " $* " == *" tests/session/uphill_continue_test.gd "* ]]; then
  if [[ " $* " == *" --seed=123 "* ]]; then
    for option in lumber-gravel "${pilot_roads[@]}"; do
      [[ " $* " == *" --$option "* ]] || exit 1
    done
    echo "Bramble Bay Continue fixture"
  elif [[ " $* " == *" --uphill-roads "* ]]; then
    echo "Orca Point Continue fixture"
  fi
fi
for arg in "$@"; do
  case "$arg" in
    tests/*_test.gd) echo "$arg" >> "$TEST_INVENTORY" ;;
    --records=*)
      echo "booking 1" > "${arg#--records=}"
      if [[ $arg == */combined-roads-8x-*.jsonl ]]; then
        for option in busy-harbor speed=8 "${pilot_roads[@]}"; do
          [[ " $* " == *" --$option "* ]] || exit 1
        done
        if [[ $OUTCOME == pilot-fare && " $* " == *" --fixed-fps 60 "* ]]; then
          echo "different pilot fare" >> "${arg#--records=}"
        fi
      fi
      if [[ "$OUTCOME" == different-booking && " $* " == *" --fixed-fps 60 "* ]]; then
        echo "extra fare" >> "${arg#--records=}"
      fi
      if [[ "$OUTCOME" == different-closing-cost && " $* " == *" --day-end "* && " $* " == *" --fixed-fps 60 "* ]]; then
        echo "different fuel charge" >> "${arg#--records=}"
      fi ;;
  esac
done
case "$OUTCOME" in
  hang) sleep 30 & wait ;;
  unrelated-load-error)
    if [[ " $* " == *" tests/session/region_load_recovery_test.gd "* ]]; then
      echo 'ERROR: Failed loading resource: res://scenes/main_map.tscn.'
    fi ;;
  recovery-error-other-phase) echo "ERROR: Cannot open file 'user://region_part_17.tscn'." ;;
  early-exit|import-marker-only) exit 0 ;;
  script-error) printf '\033[31mSCRIPT ERROR: Assertion failed.\033[0m\n' ;;
  one-leak) echo 'WARNING: 1 ObjectDB instance was leaked at exit (run with `--verbose` for details).' ;;
  multiple-leaks) echo 'WARNING: 2 ObjectDB instances were leaked at exit (run with `--verbose` for details).' ;;
  pass)
    echo 'WARNING: Cannot schedule Test ferry: no suitable slip for this leg'
    if [[ " $* " == *" tests/session/region_load_recovery_test.gd "* ]]; then
      echo "ERROR: Cannot open file 'user://region_part_17.tscn'."
      echo 'ERROR: Failed loading resource: user://region_part_17.tscn.'
      echo 'ERROR: user://region_retry_17.tscn:3 - Parse Error: [ext_resource] referenced non-existent resource at: user://region_part_17.tscn.'
      echo 'ERROR: Failed loading resource: user://region_retry_17.tscn.'
    fi ;;
  budget-exceeded|budget-crash)
    if [[ " $* " == *" tests/world/frame_budget_test.gd "* ]]; then
      if [[ $OUTCOME == budget-exceeded ]]; then
        echo 'ERROR: Game code per frame is 2.58 times the yardstick, over the budget of 2.30.'
      fi
      exit 1
    fi ;;
  shard-failure)
    if [[ " $* " == *" $FAIL_SCRIPT "* ]]; then exit 5; fi ;;
  process-failure) echo 'TEST PASSED'; exit 5 ;;
esac
if [[ " $* " == *" --road-scan "* ]]; then
  for option in frames=6000 road-sweep junction-all junction-sweep interpolated-contacts boarding-contacts booth-contacts "${pilot_roads[@]}"; do
    [[ " $* " == *" --$option "* ]] || exit 1
  done
  echo 'Rigid booth contact frames 0'
  echo 'Road frames 6000, inbound/outbound vehicle-frames [101, 90], candidates 15, contacts 0, longest 0'
  echo 'Road pair intervals 35, between-frame contacts 0'
  echo 'Junction frames 6000, contacts 0'
  echo 'Swept intervals 5999, pairs 50, candidates 2'
  echo 'Interpolated part contacts 0'
  echo 'Boarding vehicle-frames 10, contacts 0'
  echo 'Entry frames 6000, terminals 6, stalls 0'
  echo 'stalls 0'
  if [[ $OUTCOME == pilot-hit ]]; then
    echo 'ROAD_HIT|2119|sedan_nineties|in|suv_threerow|in|(-510, 14, 1732)|1'
  fi
fi
if [[ " $* " == *" --junction-windows "* ]]; then
  if [[ " $* " == *" --junction-sweep "* ]]; then
    echo 'Swept intervals 526, pairs 3, candidates 0'
  fi
  if [[ " $* " == *" --terminal-pair "* ]]; then
    echo 'Rigid booth contact frames 0'
    echo 'Boarding vehicle-frames 100, contacts 0'
    if [[ $OUTCOME == paired-contact ]]; then
      echo 'Junction frames 530, contacts 2'
      echo 'TEST PASSED'
      exit 0
    fi
  fi
  echo 'Junction frames 530, contacts 0'
fi
echo 'TEST PASSED'
ENGINE
chmod +x "$fixture/engine"
export GITHUB_OUTPUT="$fixture/step-output"
touch "$GITHUB_OUTPUT"
export TEST_INVENTORY="$fixture/invoked"
if OUTCOME=pilot-fare GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh traffic > "$fixture/result" 2>&1; then
  echo "Scheduled runner accepted different pilot bookings" >&2
  exit 1
fi
grep -Fq '+different pilot fare' "$fixture/result"
if OUTCOME=paired-contact GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh traffic > "$fixture/result" 2>&1; then
  echo "Scheduled runner accepted a paired junction contact" >&2
  exit 1
fi
grep -Fxq 'Junction frames 530, contacts 2' "$fixture/result"
if OUTCOME=pilot-hit GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh traffic > "$fixture/result" 2>&1; then
  echo "Scheduled runner accepted a road contact despite a clean summary" >&2
  exit 1
fi
grep -Fq 'Combined pilot contact: ROAD_HIT|2119|' "$fixture/result"
for suite in fast traffic; do
  OUTCOME=pass GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh "$suite" > "$fixture/control"
  if [[ $suite == fast ]]; then
    sed -n 's/^Running //p' "$fixture/control" | LC_ALL=C sort > "$fixture/all-fast"
  fi
  if [[ $suite == traffic ]]; then
    grep -Fxq 'Bramble Bay Continue fixture' "$fixture/control"
    grep -Fxq 'Orca Point Continue fixture' "$fixture/control"
    grep -Fq 'Passed combined road pilot in ' "$fixture/control"
    grep -Fxq 'Running plaza-inventory' "$fixture/control"
    grep -Fxq 'Seed 123: 0 moving mesh observations in 530 junction frames' "$fixture/control"
  elif grep -Fxq 'Running plaza-inventory' "$fixture/control"; then
    echo "Unexpected scheduled terminal inventory in fast checks" >&2
    exit 1
  fi
  for fps in 30 60; do
    grep -Fxq "Running service-cadence-midnight-8x-$fps" "$fixture/control"
    if [[ $suite == traffic ]]; then
      grep -Fxq "Running service-cadence-combined-roads-8x-$fps" "$fixture/control"
      grep -Fxq "Running service-cadence-midnight-1x-$fps" "$fixture/control"
      grep -Fxq "Running service-cadence-busy-harbor-8x-$fps" "$fixture/control"
    elif grep -Exq "Running service-cadence-(midnight-1x|busy-harbor-8x|combined-roads-8x)-$fps" "$fixture/control"; then
      echo "Unexpected scheduled replay in fast checks" >&2
      exit 1
    fi
  done
done
# The two hosted jobs must execute exactly the local fast phases except for a second clean import.
for shard in session-ui simulation-world; do
  OUTCOME=pass GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh fast "$shard" > "$fixture/$shard"
  fail_script=tests/session/session_launch_options_test.gd
  if [[ $shard == simulation-world ]]; then fail_script=tests/traffic/daily_cost_test.gd; fi
  if FAIL_SCRIPT="$fail_script" OUTCOME=shard-failure GODOT_BIN="$fixture/engine" \
      bash tools/fast_ci.sh fast "$shard" > "$fixture/result" 2>&1; then
    echo "$shard accepted a failed test" >&2
    exit 1
  fi
done
sed -n 's/^Running //p' "$fixture/session-ui" "$fixture/simulation-world" | LC_ALL=C sort > "$fixture/hosted-fast"
{ cat "$fixture/all-fast"; echo import; } | LC_ALL=C sort | diff -u - "$fixture/hosted-fast"
if ! diff -u <(find tests tools -type f -name '*_test.gd' | LC_ALL=C sort) <(LC_ALL=C sort -u "$TEST_INVENTORY"); then
  echo "Every *_test.gd should be under tests/ and run in the fast or traffic suite." >&2
  exit 1
fi
if OUTCOME=hang TIDEWAYS_CI_PHASE_SECONDS=1 GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh > "$fixture/result" 2>&1; then
  echo "Runner accepted a hung test" >&2
  exit 1
else
  status=$?
fi
test "$status" -eq 124
grep -F 'daily-cost timed out after 1s' "$fixture/result" >/dev/null
if OUTCOME=different-closing-cost GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh fast > "$fixture/result" 2>&1; then
  echo "Fast runner accepted a different closing cost" >&2
  exit 1
fi
grep -q '^+different fuel charge' "$fixture/result"
for outcome in different-booking unrelated-load-error recovery-error-other-phase early-exit script-error one-leak multiple-leaks process-failure; do
  if OUTCOME="$outcome" GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh > "$fixture/result" 2>&1; then
    echo "Runner accepted $outcome" >&2
    exit 1
  fi
done
if OUTCOME=budget-crash GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh > "$fixture/result" 2>&1; then
  echo "Runner accepted a crashing frame-budget test" >&2
  exit 1
fi
test ! -s "$GITHUB_OUTPUT"
if OUTCOME=budget-exceeded GODOT_BIN="$fixture/engine" bash tools/fast_ci.sh > "$fixture/result" 2>&1; then
  echo "CPU comparison suppressed the original budget failure" >&2
  exit 1
fi
test "$(cat "$GITHUB_OUTPUT")" = frame_budget_exceeded=true
OUTCOME=pass GODOT_BIN="$fixture/engine" bash tests/tooling/art_free_region_test.sh > "$fixture/control"
for outcome in import-marker-only import-error script-error one-leak process-failure; do
  if OUTCOME="$outcome" GODOT_BIN="$fixture/engine" bash tests/tooling/art_free_region_test.sh > "$fixture/result" 2>&1; then
    echo "Asset-free runner accepted $outcome" >&2
    exit 1
  fi
done
echo "Runner detects incomplete tests, script errors, leaks and process failures."
