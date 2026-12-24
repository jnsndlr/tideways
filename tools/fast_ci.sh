#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
engine=${GODOT_BIN:-godot}
logs=$(mktemp -d)
log="$logs/godot.log"
trap 'rm -rf "$logs"' EXIT

# Both fast jobs import their own clean checkout. A test script belongs to one job.
owns_script() {
  case "$shard:$1" in
    all:*) return 0 ;;
    session-ui:tests/session/*|session-ui:tests/ui/*|session-ui:res://scenes/menu.tscn) return 0 ;;
    session-ui:*|simulation-world:tests/session/*|simulation-world:tests/ui/*|simulation-world:res://scenes/menu.tscn) return 1 ;;
    simulation-world:*) return 0 ;;
  esac
}

check() {
  local phase=$1 expected=$2 start=$SECONDS
  shift 2
  if [[ $phase != import ]]; then
    local entry="${!#}" previous='' argument
    for argument in "$@"; do
      if [[ $previous == --script ]]; then entry=$argument; break; fi
      previous=$argument
    done
    owns_script "$entry" || return 0
  fi
  echo "Running $phase"
  if python3 tools/run_ci_phase.py "$phase" "$engine" --headless --path . "$@" 2>&1 | tee "$log"; then
    awk -v phase="$phase" -v expected="$expected" -f tools/godot_result.awk "$log"
  else
    local status=$?
    if [[ $phase == frame-budget && -n ${GITHUB_OUTPUT:-} ]] && grep -Fq 'times the yardstick, over the budget of' "$log"; then
      echo 'frame_budget_exceeded=true' >> "$GITHUB_OUTPUT"
    fi
    return "$status"
  fi
  echo "Passed $phase in $((SECONDS - start))s"
}

compare_service() {
  owns_script tests/traffic/service_cadence_test.gd || return 0
  local scenario=$1 fps
  shift
  for fps in 30 60; do
    check "service-cadence-$scenario-$fps" test --fixed-fps "$fps" --script tests/traffic/service_cadence_test.gd -- \
      "$@" "--records=$logs/$scenario-$fps.jsonl"
  done
  diff -u "$logs/$scenario-30.jsonl" "$logs/$scenario-60.jsonl"
}

suite=${1:-fast}
shard=${2:-all}
case "$suite:$shard" in
  parity:all|fast:all|fast:session-ui|fast:simulation-world|traffic:all) ;;
  *) echo "Usage: bash tools/fast_ci.sh fast [all|session-ui|simulation-world] or traffic or parity" >&2; exit 2 ;;
esac
check import smoke --editor --import
if [[ $suite == parity ]]; then
  output=${PARITY_DIR:?Set PARITY_DIR to a directory for the replay and layout records}
  mkdir -p "$output"
  check town-layouts test --script tests/traffic/town_layout_records.gd -- "$logs/towns.jsonl"
  check town-plans test --script tests/traffic/town_layout_records.gd -- "$logs/plans.jsonl" --without-scenery
  diff -u "$logs/towns.jsonl" "$logs/plans.jsonl"
  compare_service busy-harbor-8x --busy-harbor --speed=8
  for record in towns busy-harbor-8x-30; do
    test -s "$logs/$record.jsonl"
    cp "$logs/$record.jsonl" "$output/"
  done
  exit 0
fi
check daily-cost test --fixed-fps 30 --script tests/traffic/daily_cost_test.gd
check fleet-purchase test --fixed-fps 30 --script tests/traffic/fleet_purchase_test.gd
check slip-refit test --fixed-fps 30 --script tests/traffic/slip_refit_test.gd -- --scenario=opening
check slip-purchase test --fixed-fps 30 --script tests/traffic/slip_purchase_test.gd -- --scenario=shared_slip
compare_service midnight-8x --day-end --speed=8
if [[ $suite == traffic ]]; then
  compare_service busy-harbor-8x --busy-harbor --speed=8
  compare_service paired-terminals-8x --busy-harbor --terminal-pair --speed=8
  # Use the same roads as the contact scan, without its probe-only switches.
  pilot_flags=$(python3 -c 'from tools.check_road_traffic import PILOT_ROADS; print(*PILOT_ROADS)')
  read -r -a pilot_roads <<< "$pilot_flags"
  compare_service combined-roads-8x --busy-harbor --speed=8 "${pilot_roads[@]}"
  compare_service midnight-1x --day-end --speed=1
  check timetable-forecast-continue test --fixed-fps 30 --script tests/ui/timetable_forecast_continue_test.gd
  check town-build-continue test --fixed-fps 30 --script tests/ui/town_build_continue_test.gd
  check house-build-continue test --fixed-fps 30 --script tests/ui/house_build_continue_test.gd
  check legacy-shop-continue test --fixed-fps 30 --script tests/ui/legacy_shop_continue_test.gd
  check captain-crossings test --fixed-fps 30 --script tests/traffic/captain_crossing_test.gd -- --seed=123 --ferry=1 --rounds=1
  GODOT_BIN="$engine" python3 tools/check_road_traffic.py -- --seed=123 --frames=6000 --deck-contacts --junction-windows --junction-sweep |
    tee "$logs/road-traffic.log"
  python3 tools/check_junction_sweeps.py default < "$logs/road-traffic.log"
  python3 tools/check_junction_contacts.py < "$logs/road-traffic.log"
  GODOT_BIN="$engine" python3 tools/check_road_traffic.py -- --seed=123 --frames=6000 --deck-contacts --terminal-pair \
    --junction-windows --junction-sweep --boarding-contacts --booth-contacts | tee "$logs/paired-traffic.log"
  python3 tools/check_junction_sweeps.py paired < "$logs/paired-traffic.log"
  grep -Fxq 'Junction frames 530, contacts 0' "$logs/paired-traffic.log"
  grep -Fxq 'Rigid booth contact frames 0' "$logs/paired-traffic.log"
  grep -Eq '^Boarding vehicle-frames [1-9][0-9]*, contacts 0$' "$logs/paired-traffic.log"
  start=$SECONDS
  GODOT_BIN="$engine" python3 tools/check_road_traffic.py --combined-pilot | tee "$logs/combined-pilot.log"
  echo "Passed combined road pilot in $((SECONDS - start))s"
  check shared-slip test --fixed-fps 30 --script tests/traffic/shared_slip_test.gd -- --scenario=shared_slip
  for exit_mode in menu quit; do
    for phase in "$exit_mode" reopen; do
      TIDEWAYS_CONTINUE_PHASE="$phase" TIDEWAYS_TEST_COMPANY_SLOT="$logs/continue-$exit_mode.json" \
        check "continue-$exit_mode-$phase" test \
        --fixed-fps 30 --script tests/session/interrupted_continue_test.gd
    done
  done
  check shared-slip-continue test --fixed-fps 30 --script tests/ui/shared_slip_continue_test.gd
  check same-route-pass test --fixed-fps 30 --script tests/traffic/same_route_pass_test.gd -- --scenario=shared_slip
  check manual-move test --fixed-fps 30 --script tests/traffic/manual_move_test.gd -- --scenario=tie_up_pier
  check tie-up-reposition test --fixed-fps 30 --script tests/traffic/tie_up_reposition_test.gd -- --scenario=tie_up_pier
  check tie-up test --fixed-fps 30 --script tests/traffic/tie_up_test.gd -- --scenario=shared_slip
  check gap-tie-up test --fixed-fps 30 --script tests/traffic/gap_tie_up_test.gd -- --scenario=shared_slip
  check compact-crossing test --fixed-fps 30 --script tests/traffic/compact_crossing_test.gd
  check northpoint-clearance test --fixed-fps 30 --script tests/traffic/northpoint_clearance_test.gd
  check northpoint-crossing test --fixed-fps 30 --script tests/traffic/northpoint_crossing_test.gd
  check plaza-inventory test --fixed-fps 30 --script tests/traffic/plaza_inventory_test.gd
  check plaza-trailer-sweep test --fixed-fps 30 --script tests/traffic/plaza_trailer_sweep_test.gd
  check rigid-apron test --fixed-fps 30 --script tests/traffic/rigid_apron_test.gd
  check uphill-road test --script tests/traffic/uphill_road_test.gd
  check uphill-continue test --fixed-fps 30 --script tests/session/uphill_continue_test.gd -- --uphill-roads
  check bramble-continue test --fixed-fps 30 --script tests/session/uphill_continue_test.gd -- "${pilot_roads[@]}" --lumber-gravel
  check street-priority test --fixed-fps 30 --script tests/traffic/street_priority_test.gd
  check gull-exit test --fixed-fps 30 --script tests/traffic/gull_exit_test.gd
  check gull-gate-continue test --fixed-fps 30 --script tests/session/gull_gate_continue_test.gd
  check gull-bend-continue test --fixed-fps 30 --script tests/session/gull_bend_continue_test.gd
  check inbound-merge-continue test --script tests/session/inbound_merge_continue_test.gd
  check plaza-exit-pavement test --fixed-fps 30 --script tests/traffic/plaza_exit_pavement_test.gd
  check tern-lots test --script tests/traffic/tern_lots_test.gd
  check tern-exit-continue test --fixed-fps 30 --script tests/session/tern_exit_continue_test.gd -- --seed=123 --tern-exit --tern-merge
  check street-bend test --fixed-fps 30 --script tests/traffic/street_bend_test.gd
  check tanker-pavement test --fixed-fps 30 --script tests/traffic/tanker_pavement_test.gd -- --seed=123 --terminal-pair
  check plaza-purchase test --fixed-fps 30 --script tests/traffic/plaza_purchase_test.gd
  check reader-priority test --fixed-fps 30 --script tests/traffic/reader_priority_test.gd
  check lot-lanes test --fixed-fps 30 --script tests/traffic/lot_lanes_test.gd
  check lane-sharing test --fixed-fps 30 --script tests/traffic/lane_sharing_test.gd -- --scenario=lane_sharing
  check schedule-edit test --fixed-fps 30 --script tests/traffic/schedule_edit_test.gd
  check timetable test --fixed-fps 30 --script tests/traffic/timetable_test.gd
  check dock-sites test --fixed-fps 30 --script tests/traffic/dock_site_test.gd
  check lane-continue test --fixed-fps 30 --script tests/ui/lane_continue_test.gd
  check two-day-company-save test --fixed-fps 30 --script tests/session/two_day_company_save_test.gd
  check slip-conflict test --fixed-fps 30 --script tests/traffic/slip_conflict_test.gd -- --scenario=two_boats
  check tie-up-refit test --fixed-fps 30 --script tests/traffic/tie_up_refit_test.gd -- --scenario=shared_slip
  check flex-slip test --fixed-fps 30 --script tests/traffic/flex_slip_test.gd -- --scenario=shared_slip
  check dredge-slip test --fixed-fps 30 --script tests/traffic/dredge_slip_test.gd -- --scenario=opening
  MIXED_REGIONS=1 check mixed-region-returns test --fixed-fps 30 --script tests/session/scene_cycle_test.gd
  check marine-traffic test --fixed-fps 30 --script tests/traffic/vessel_soak_test.gd -- --verify --seed=123 --frames=20000
  exit 0
fi
check script-warnings test --script tests/tooling/script_warnings_test.gd
check wildlife-residents test --script tests/simulation/wildlife_residents_test.gd
check vehicle-contact-samples test --script tests/traffic/vehicle_contact_samples_test.gd
check launch-art-flag test --fixed-fps 30 --script tests/session/launch_menu_return_test.gd -- --classic-ferry
check launch-seed-return test --fixed-fps 30 --script tests/session/launch_menu_return_test.gd -- --seed=123 --bench=1
check session-launch-options test --script tests/session/session_launch_options_test.gd
check persistence test --script tests/session/persistence_test.gd
check ferry-assignment test --script tests/simulation/fast_ferry_test.gd
check ferry-corridor-run test --script tests/traffic/ferry_corridor_run_test.gd
check region-voyage test --script tests/world/art_free_region_test.gd
check silent-render-exit test --audio-driver Dummy --script tests/world/silent_render_exit_test.gd
check opening-scenery test --script tests/world/opening_scenery_test.gd
check terminal-refit test --script tests/rules/terminal_refit_test.gd
check dock-site-restore test --script tests/session/dock_site_snapshot_test.gd
check refit-restore test --script tests/session/terminal_refit_snapshot_test.gd
check purchased-berth-restore test --script tests/session/terminal_berth_purchase_snapshot_test.gd
check slip-completion test --script tests/simulation/slip_completion_test.gd
check ferry-lay-up test --script tests/rules/ferry_lay_up_test.gd
check ferry-voyage test --script tests/rules/ferry_voyage_test.gd
check ferry-waterline test --script tests/world/ferry_waterline_test.gd
check authored-ferry-nets test --script tests/world/ferry_net_model_test.gd
check classic-ferry-nets test --script tests/world/ferry_net_model_test.gd -- --classic-net
check authored-slip-model test --script tests/world/slip_model_test.gd
check classic-slip-model test --script tests/world/slip_model_test.gd -- --classic-slip
check baked-hiyu test --script tools/bake_hiyu.gd -- --check
check authored-ferry-hull test --script tests/world/ferry_hull_model_test.gd
check classic-ferry-hull test --script tests/world/ferry_hull_model_test.gd -- --classic-ferry
check ferry-view test --script tests/world/ferry_view_test.gd
check service-interpolation test --fixed-fps 60 --script tests/world/service_interpolation_test.gd
check ferry-walk-on-restore test --script tests/session/ferry_walk_on_snapshot_test.gd
check fare-and-deck test --script tests/simulation/fare_deck_test.gd
check company-ledger-snapshot test --script tests/rules/company_ledger_snapshot_test.gd
check terminal-arrival-clock test --script tests/simulation/terminal_arrival_clock_test.gd
compare_service opening --opening
compare_service triangle --triangle
check deck-clearance test --script tests/traffic/deck_clearance_test.gd
check vehicle-spawn test --script tests/simulation/vehicle_spawn_test.gd
check terminal-apron test --script tests/simulation/terminal_apron_test.gd
check northpoint-attendant test --fixed-fps 30 --script tests/traffic/northpoint_attendant_test.gd
check return-turn test --fixed-fps 30 --script tests/traffic/return_turn_test.gd
check store-origin test --script tests/traffic/store_origin_test.gd
check plaza-priority test --fixed-fps 30 --script tests/traffic/plaza_priority_test.gd
check plaza-growth test --fixed-fps 30 --script tests/traffic/plaza_growth_test.gd
check plaza-assignment test --fixed-fps 30 --script tests/traffic/plaza_assignment_test.gd
check booth-aisle test --script tests/simulation/booth_aisle_test.gd
check entrance-signal test --script tests/traffic/entrance_signal_test.gd
check entrance-signal-continue test --script tests/session/entrance_signal_continue_test.gd
check lumber-assignment test --script tests/traffic/lumber_assignment_test.gd
check signal-merge test --script tests/traffic/signal_merge_test.gd
check reader-clearance test --script tests/traffic/reader_clearance_test.gd
check simulation-rules test --script tests/simulation/simulation_rules_test.gd
check airfield-access-road test --script tests/world/airfield_access_road_test.gd
check navigation-aid-models test --script tests/world/navigation_aid_models_test.gd
check marina-depth test --script tests/world/marina_depth_test.gd
check marina-dock-layout test --script tests/world/marina_dock_layout_test.gd
check marina-dock-construction test --script tests/world/marina_dock_construction_test.gd
check marina-ferry-yield test --script tests/traffic/marina_ferry_yield_test.gd
check helm-hull-gap test --script tests/traffic/helm_hull_gap_test.gd
check helm-role test --script tests/traffic/helm_role_test.gd
check helm-course-parity test --script tests/traffic/helm_course_parity_test.gd -- --require-native
check vessel-stall-limit test --script tests/traffic/vessel_stall_limit_test.gd
check vessel-neighborhood test --script tests/traffic/vessel_neighborhood_test.gd
check motor-yacht-anchor test --script tests/world/motor_yacht_anchor_test.gd
check vessel-hull test --script tests/world/vessel_hull_view_test.gd
check classic-vessel-hull test --script tests/world/vessel_hull_view_test.gd -- --classic-cargo
check authored-pilot test --script tests/world/pilot_boat_model_test.gd
check classic-pilot test --script tests/world/pilot_boat_model_test.gd -- --classic-pilot
check authored-tug test --script tests/world/tug_model_test.gd
check classic-tug test --script tests/world/tug_model_test.gd -- --classic-tug
check day-cycle-lifetime test --script tests/world/day_cycle_lifetime_test.gd
check vessel-night-lights test --script tests/world/vessel_night_lights_test.gd
check trawler-gear test --script tests/world/trawler_gear_test.gd
check classic-trawler-gear test --script tests/world/trawler_gear_test.gd -- --classic-trawler
check sailboat-rig test --script tests/world/sailboat_rig_test.gd
check classic-sailboat-rig test --script tests/world/sailboat_rig_test.gd -- --classic-sailboat
check ferry-itinerary test --script tests/rules/ferry_itinerary_test.gd
check timetable-round test --script tests/rules/timetable_round_test.gd
check mission-goals test --script tests/simulation/mission_goals_test.gd
check land-distance-field test --script tests/world/land_distance_field_test.gd
check route-sample-grid test --script tests/world/route_sample_grid_test.gd
check town-lot-cache test --script tests/world/town_lot_cache_test.gd
check route-memo test --script tests/world/route_memo_test.gd
check region-contract test --script tests/world/region_contract_test.gd
check junction-plan test --fixed-fps 30 --script tests/world/junction_plan_test.gd
check madrona-apron test --fixed-fps 30 --script tests/traffic/madrona_apron_test.gd
check street-grade-growth test --fixed-fps 30 --script tests/world/street_grade_growth_test.gd
check road-turn-audit test --script tests/tooling/road_turn_audit_test.gd
check road-connectivity test --script tests/tooling/road_connectivity_test.gd
check road-audit-surface test --script tests/tooling/road_audit_surface_test.gd
check live-road-audit test --script tests/tooling/live_road_audit_test.gd
check world-terminal-apron test --fixed-fps 30 --script tests/world/terminal_apron_test.gd
check vehicle-grounding test --fixed-fps 30 --script tests/world/vehicle_grounding_test.gd
check store-frontage test --script tests/world/store_frontage_test.gd
check road-grade test --script tests/world/road_grade_test.gd
check harbor-terrain-survey test --script tests/world/harbor_terrain_survey_test.gd
check plaza-site-growth test --script tests/session/plaza_site_growth_test.gd
check plaza-wait test --script tests/session/plaza_wait_test.gd
check freight-entry test --script tests/session/freight_entry_test.gd
check plaza-drain test --script tests/session/plaza_drain_test.gd
check plaza-continue test --script tests/session/plaza_continue_test.gd
check plaza-landmark test --script tests/session/plaza_landmark_test.gd
check plaza-schedule test --script tests/session/plaza_schedule_test.gd
check terminal-holding-restore test --script tests/session/terminal_holding_snapshot_test.gd
check terminal-walking-queue-restore test --script tests/session/terminal_walking_queue_snapshot_test.gd
check unloading-restore test --script tests/session/ferry_unloading_snapshot_test.gd
check ramp-order test --fixed-fps 30 --script tests/session/ramp_order_test.gd
check jumbo-clearance test --fixed-fps 30 --script tests/session/jumbo_clearance_test.gd
check landing-restore test --script tests/session/ferry_landing_snapshot_test.gd
check crossing-restore test --script tests/session/ferry_crossing_snapshot_test.gd
check company-network test --script tests/session/company_network_test.gd
check town-growth-restore test --script tests/session/town_growth_snapshot_test.gd
check radio-tower-sites test --script tests/session/radio_tower_sites_test.gd
check company-restore test --script tests/session/company_snapshot_test.gd
check company-map-revision test --script tests/session/company_map_revision_test.gd
check changed-service-restore test --script tests/session/changed_service_snapshot_test.gd
check free-sailing-restore test --script tests/session/free_sailing_snapshot_test.gd
check purchased-fleet-restore test --script tests/session/purchased_fleet_snapshot_test.gd
check inbound-delivery-restore test --script tests/session/inbound_delivery_snapshot_test.gd
check sale-tow-restore test --script tests/session/sale_tow_snapshot_test.gd
check lay-up-restore test --script tests/session/ferry_lay_up_snapshot_test.gd
check working-slip-restore test --script tests/session/working_slip_history_test.gd
check terminal-exit-sequence test --script tests/session/terminal_exit_sequence_test.gd
check outbound-traffic-restore test --script tests/session/outbound_traffic_snapshot_test.gd
check tiny-region test --fixed-fps 30 --script tests/world/tiny_region_test.gd
check convoy-clearance test --script tests/traffic/convoy_clearance_test.gd
check marine-clearance test --script tests/traffic/marine_clearance_test.gd
check coast-guard-patrol test --script tests/traffic/coast_guard_patrol_test.gd
check vessel-presentation test --script tests/world/vessel_presentation_test.gd
check ferry-cargo-clearance test --script tests/traffic/ferry_cargo_clearance_test.gd
check head-on-sidestep test --script tests/traffic/head_on_sidestep_test.gd
check town-street-surface test --script tests/rules/town_street_surface_test.gd
check town-growth test --fixed-fps 30 --script tests/simulation/town_growth_test.gd
check town-survey-cancel test --script tests/world/town_survey_cancellation_test.gd
check town-frontage test --script tests/rules/town_frontage_test.gd
check town-lot-fit test --script tests/rules/town_lot_fit_test.gd
check commercial-placement test --script tests/rules/town_commercial_placement_test.gd
check house-placement test --script tests/rules/town_house_placement_test.gd
check town-footprints test --script tests/world/town_footprints_test.gd
check coastal-town test --script tests/world/coastal_town_test.gd
check multimesh-tile test --script tests/world/multimesh_tile_test.gd
check authored-tree-model test --script tests/world/tree_model_test.gd
check classic-tree-model test --script tests/world/tree_model_test.gd -- --classic-trees
check forest-proximity test --script tests/world/forest_proximity_test.gd
check schedule-slip-size test --script tests/simulation/schedule_slip_size_test.gd
check eagle-departure test --script tests/world/eagle_departure_test.gd
check shared-forecourt test --script tests/simulation/shared_forecourt_test.gd
check refit-crane test --script tests/world/refit_crane_test.gd
check model-parts test --script tests/world/model_parts_test.gd
check authored-whales test --script tests/world/whale_model_test.gd
check classic-whales test --script tests/world/whale_model_test.gd -- --classic-whales
check porpoise-models test --script tests/world/porpoise_model_test.gd
check authored-pinnipeds test --script tests/world/pinniped_model_test.gd
check classic-pinnipeds test --script tests/world/pinniped_model_test.gd -- --classic-seals
check authored-orca test --script tests/world/orca_model_test.gd
check classic-orca test --script tests/world/orca_model_test.gd -- --classic-orca
check capture-gull test --fixed-fps 30 --script tools/gull_shots.gd -- --smoke
check authored-gull test --script tests/world/seagull_model_test.gd
check classic-gull test --script tests/world/seagull_model_test.gd -- --classic-gull
check trailer-paint test --script tests/world/trailer_paint_test.gd
check tie-up-pier test --script tests/world/tie_up_pier_test.gd
check trestle-profile test --script tests/world/trestle_profile_test.gd
check slip-guide-mesh test --script tests/world/slip_guide_mesh_test.gd
check lane-redistribution test --script tests/simulation/lane_redistribution_test.gd -- --scenario=lane_sharing
check timetable-lanes test --script tests/simulation/timetable_lanes_test.gd -- --scenario=lane_sharing
check terminal-inspector test --script tests/ui/terminal_inspector_test.gd
check opening-scenario test --script tests/session/opening_scenario_test.gd
check full-network-opening test --script tests/session/opening_scenario_test.gd -- --full-network
check region-load-recovery test --fixed-fps 30 --script tests/session/region_load_recovery_test.gd
check region-start-failure test --fixed-fps 30 --script tests/session/region_start_failure_test.gd
check fleet-purchase-ui test --fixed-fps 30 --script tests/ui/fleet_purchase_ui_test.gd
check company-name-dialog test --fixed-fps 30 --script tests/ui/company_name_dialog_test.gd
check harbor-window test --fixed-fps 30 --script tests/ui/harbor_window_test.gd
check company-slot-recovery test --script tests/session/company_slot_recovery_test.gd
check historical-company test --fixed-fps 30 --script tests/ui/historical_company_test.gd
check quick-save-ui test --fixed-fps 30 --script tests/ui/quick_save_ui_test.gd
check opening-economy-ui test --fixed-fps 30 --script tests/ui/opening_economy_ui_test.gd
check menu smoke --fixed-fps 30 --quit-after 30 res://scenes/menu.tscn
check vessel-inspector test --fixed-fps 30 --script tests/ui/vessel_inspector_test.gd
check hud test --fixed-fps 30 --script tests/ui/ferry_ui_test.gd
check touch-edit test --fixed-fps 30 --script tests/ui/touch_edit_test.gd
check sandbox test --fixed-fps 30 --script tests/traffic/vessel_soak_test.gd -- --seed=123 --frames=120 --verify-opening
check holding-lane test --fixed-fps 30 --script tests/simulation/holding_lane_test.gd -- --seed=123
check wind-wave-fallback test --script tests/world/wind_wave_cache_test.gd -- --check-fallback
check fish-quay-wait test --script tests/traffic/fish_quay_wait_test.gd
check finger-berth-clearance test --script tests/traffic/finger_berth_clearance_test.gd
check vessel-activity test --script tests/traffic/vessel_activity_test.gd
check ship-tender-status test --script tests/traffic/ship_tender_status_test.gd
check pilot-transfer test --fixed-fps 30 --script tests/traffic/pilot_transfer_test.gd
check berth-group test --script tests/traffic/berth_group_test.gd
check harbor-depth-cache test --script tests/world/harbor_depth_cache_test.gd
check ipad-render-scale test --script tests/world/ipad_render_scale_test.gd
check wake-bounds test --script tests/world/wake_bounds_test.gd
check frame-budget test --fixed-fps 30 --script tests/world/frame_budget_test.gd -- --seed=123
check vehicle-journey test --fixed-fps 30 --script tests/simulation/vehicle_journey_test.gd -- --seed=123
check simulation-shutdown test --fixed-fps 30 --script tests/session/simulation_shutdown_test.gd
check marine-shutdown test --fixed-fps 30 --script tests/session/marine_shutdown_test.gd
check scenery-attachment test --script tests/session/scenery_attachment_test.gd
check scenery-reveal-shutdown test --fixed-fps 30 --script tests/session/scenery_reveal_shutdown_test.gd
check backdrop-shutdown test --fixed-fps 30 --script tests/session/backdrop_shutdown_test.gd
check world-build-shutdown test --fixed-fps 30 --script tests/session/world_build_shutdown_test.gd
check generation-shutdown test --fixed-fps 30 --script tests/session/generation_shutdown_test.gd
check leaving-sandbox test --fixed-fps 30 --script tests/session/scene_cycle_test.gd
