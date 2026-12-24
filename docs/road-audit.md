# Locate repeated road crossings

From an imported checkout, run the diagnostic with the project's pinned Godot.

```sh
godot --headless --audio-driver Dummy --script tools/road_audit.gd > road.log
python3 tools/road_audit_sites.py road.log > sites.txt
python3 -B tests/tooling/test_road_audit_sites.py
```

The report groups the first same-grade self-crossing on each rounded rigid
route by seed, town, mode and exact printed position. Each row lists the
nearest rendered-plan node by 3D distance and all contributing route indices.
Use the matching PATH rows in road.log for endpoints. A nearest node may
be on a different street. Nearby points remain separate, and a later
crossing on the same path can be hidden by the first.

At `40acce7` the seven layouts produced 2,180 routes per mode. The 1,363
default flags grouped into 222 positions and the 896 pilot flags into 136.
These are geometry candidates. An individual vehicle can round a turn
differently, and a crossing in one path alone cannot establish a collision.

## Locate tight turns on rounded routes

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_audit.gd -- --service --turns > turns.log
python3 -B tools/road_audit_sites.py --turns turns.log
```

The original REVERSE row identifies the first raw waypoint over 120 degrees.
TURN rows cover the whole rounded rigid route. Look for a heading change
over 120 degrees in one direction within 6 horizontal metres, the standard
turn radius. The report groups overlapping windows and uses the point
where the sharpest window passes half its heading change. A point can
fall between street nodes. Use the printed position to set the camera.

On seed 123, inspect Tern Island default exits 0, 1, 2, 3 and 10 near
(370, 9, -1374). A trailer can sweep into following traffic well behind
the apex. Confirm contact with a live mesh replay before changing a route.
The report does not model trailer articulation or change the CI baseline.

## Terminal connections

The scheduled traffic suite checks every dock in the nine authored configurations
and seven seeds in `tests/support/plaza_layouts.gd`. To reproduce locally after import, run

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tests/traffic/plaza_inventory_test.gd
```

A disconnected movement reports the layout, town, branch and booth (−1 for
the exit). Compare the street route with the entire planned turn. A matching
endpoint alone can hide a skipped bend. This checks connections to the standard
gates. The inventory checks the dock count and unique keys per layout, the
72, 90 and 150 m lots, and the opening's turn paths and growth lots before
and after loading a newly written town cache. If a layout changes, account
for the affected dock sites before updating the expected counts.

For canopy clearance on every layout, including docks opened during the
test, run the full tractor and trailer sweep. Without `--all-sites` the
scheduled check runs a smaller sample. The separate pavement check follows
the tyres around the oblique Northpoint exit on seed 32395.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tests/traffic/plaza_trailer_sweep_test.gd -- --all-sites
godot --headless --audio-driver Dummy --fixed-fps 30 --script tests/traffic/plaza_exit_pavement_test.gd
```

## First investigation

On seed 123 the same 18 inbound indices in both modes share a first
crossing at (-371.827, 19.21403, -297.0701), 3.61 metres from Bramble Bay
node 13. This is about 102 metres from the ferry square. Inspect the common
street approach before changing individual booth turns. Reproduce the
separate contact observations with the following command, then repeat with
`--terminal-pair` appended for the two pilot towns.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 \
  --script tests/traffic/vehicle_overlap_test.gd -- \
  --verify --seed=123 --frames=6000 --junction-windows
```

The paired replay also checks Lumber Bay separately on frames 5240–5500.
It requires arriving and unloading vehicles near one another, complete
frame coverage and no moving mesh contacts. Inspect the pickup approaching
the straightening tractor at frame 5312 with the camera at
`--cam=-644.205,1501.938,57,0,71`. Repeat with `--freight-approach` for
the step truck. This extra window does not change the three-site sweep.

Inspect the Bramble Bay uphill CONTACT rows around frame 5200.
The windows only cover selected frames. A passing traffic check can
still report contacts.

For every frame at these three sites, replace `--junction-windows` with
`--junction-all`. Both vehicles must be moving-list members within the
site radii. This checks mesh intersections at frame boundaries, not
swept motion between frames. The ordinary run reports observations for
comparison. The paired run fails on any hit. Keep the scheduled windows
and their existing checks until the full paired replay is clear.

At `02e77bdc` the 6,000-frame run reported 93 ordinary and 18 paired
pair-frame observations. These are reproductions, not allowances.
In the paired run, inspect Bramble Bay uphill at 809–812 and 1144–1145
(inbound merge), then the canopy at 1100–1104, 1250 and 2378 (inbound
versus outbound) and 2832–2834 (two inbound trucks). Northpoint has an
inbound box truck and tractor at 4332. A site label identifies proximity,
not the object struck.

## Find contacts away from the known junctions

Run the wider diagnostic before accepting a relocated entrance. Compare the
same seed and flags with the proposed fix. For example, repeat this run
with `--tern-exit --tern-merge --freight-approach` appended. Add `--old-right-of-way`
to compare with the traffic rules used before TID-573.

```sh
python3 tools/check_road_traffic.py -- --seed=123 --frames=6000 \
  --terminal-pair --uphill-roads --road-scan --junction-all \
  --boarding-contacts --booth-contacts
```

`--road-scan` checks every frame for visible vehicles under Traffic. At least
one vehicle in each pair must be entering or leaving a terminal. The other
can be parked. Each vehicle occupies every 32 m grid cell touched by its
world-space mesh bounds, including its trailer. Only overlapping bounds
reach the triangle test. Use `--deck-contacts` separately for ferry decks.

Each `ROAD_HIT` gives the frame, both models, trailers, travel phases and
lane offsets, the centre of the overlapping bounds, the consecutive frame
count for the pair and the nearest terminal. An offset of zero can also
mean unassigned. A mesh intersection indicates zero clearance. The test
does not measure penetration depth.
Use that centre to place a camera. It approximates the location of the hit.
A run must cover both directions and test actual candidates. The diagnostic
reports contacts even when the existing checks pass. Inspect the reported
turns in motion before deciding whether to change priority or geometry.
This check cannot establish clearance between frames.

For a separate, strict diagnostic, substitute `--road-sweep` for `--road-scan`.
For example, run
`python3 tools/check_road_traffic.py -- --seed=777 --frames=6000 --road-sweep`.
Expect a nonzero exit on known between-frame contacts. This also emits the
ordinary frame observations, without adding interior hits to that baseline.

For pairs clear at both ends, the sweep follows each continuously visible
mesh part using linear translation and shortest rotation at constant scale.
It checks up to 63 interior poses per candidate part pair. Each
`ROAD_BETWEEN` row reports one witness per vehicle pair and interval, with
the seed, frame range, fraction, nearest terminal, vehicles, lower bound
on box clearance in metres, travel of each part origin and a camera flag.
The bound is not penetration depth. Inspect large displacements for pose
resets or placement jumps before treating them as driving conflicts.
A sampled intersection does not prove a rendered crash, and even 63 samples
can miss shorter contacts. The nightly inventory records these separately.

After import, run `bash tools/check_live_contacts.sh /tmp/live-roads` or
dispatch the roads suite. The nightly job scans the opening and six seeds
at 30 FPS for 6,000 frames each, switching to 4× at frame 5. Allow about
25 minutes on the development Mac including controlled approaches. Inspect
each layout log in the road-contacts artifact for the full frame history. Compare against `tests/fixtures/live_contacts.txt` by layout,
nearest terminal, rounded metre cell, unordered vehicle details and frame.
The last field lists frame numbers in order. A repeated number represents
multiple matching pairs in that frame. Any new pair at a given frame fails
even if the total falls. Review the affected clips before manually updating
the fixture. Keep default and opt-in observations separate.

Use `--road-inventory` only with these default replay settings. Run all three
comparators via the shell script. The sweep comparison reads
`tests/fixtures/road_sweeps.txt` and fails on a new interval, interior
fraction, terminal, vehicle pair, rounded XZ metre cell or extra occurrence.
The fixture retains the camera, travel and clearance estimate for diagnosis.
Strict `--road-sweep` and combined pilots still fail on **any** hit.

To isolate terrain, run
`python3 tools/check_road_traffic.py --script tools/road_approaches.gd -- --seed=777`.
Each `approach-<layout>.log` covers every default inbound path flagged
as buried in `road_layouts.txt`, including quiet terminals. The probe drives
a compact sedan and tractor with van trailer separately at 4× from spawn
through the reader. It compares tyre patches every step with rendered
terrain and road triangles, excluding painted dividers. A missing road,
terrain cover above 5 cm or overlapping road layers more than 5 cm apart
is recorded by six-metre cell. Tyres over 20 cm above or below pavement
are recorded per model and drive. Review these as leads, since a tyre
can be on a lot or verge. The probe does not test live yielding.

`TYRE` details give first and last tick, sample count, peak metres,
peak tick and XZ. The comparator checks drive duration and sample coverage
against `tests/fixtures/road_approaches.txt`. New findings, increased sample
counts or higher peaks rounded to centimetres fail. Inspect missing terrain
or changed coverage before accepting any new reference.

The overlap replay checks reserved arrivals every frame, including vehicles
waiting offscreen. Each `ENTRY` row lists terminal key, pending episodes,
peak pending drivers, longest blocked wait in frames, drivers still blocked,
and drivers still on a timed approach. Scheduled travel does not count toward
blocked time. A driver blocked for 750 consecutive frames triggers
`ENTRY_STALL` and fails verification even if the queue later clears.
This matches the moving traffic check's 150 samples every five frames.

### Combined pilot and service replay

Run `python3 tools/check_road_traffic.py --combined-pilot` to fail on a road
contact anywhere in the 6,000-frame seed 123 scan. The pilot also checks moving road pairs between frames outside the
junction windows. Missing pair coverage or a ROAD_BETWEEN hit fails the run.
At the monitored Northpoint
and Bramble Bay junctions the combined run also checks 5,999 consecutive
intervals. If moving boxes could overlap, it samples mesh triangles at 63
evenly spaced interior times using interpolated part transforms. A SWEEP
line identifies a candidate. An INTERPOLATED line identifies a sampled
contact and fails the run. Shorter contacts can still fall between samples.
The scheduled traffic
suite also runs the same pilot roads at 8× through noon. It compares each
booking, departure and fare at 30 and 60 FPS. To reproduce just that pair
in Bash from the repository root, use the shared selection including Tern
Island and the Northpoint freight entrance.

```bash
set -e
logs=$(mktemp -d)
pilot_flags=$(python3 -c 'from tools.check_road_traffic import PILOT_ROADS; print(*PILOT_ROADS)')
read -r -a roads <<< "$pilot_flags"
for fps in 30 60; do
  "${GODOT_BIN:-godot}" --headless --audio-driver Dummy --fixed-fps "$fps" \
    --script tests/traffic/service_cadence_test.gd -- --busy-harbor --speed=8 \
    "${roads[@]}" --records="$logs/$fps.jsonl" >"$logs/$fps.log" 2>&1
  awk -v phase=cadence -v expected=test -f tools/godot_result.awk "$logs/$fps.log"
done
cmp "$logs/30.jsonl" "$logs/60.jsonl"
tail -1 "$logs/30.jsonl"
```

The last row reports completed trips by ferry, vehicles, walk-ons and fare
cents. Compare with ordinary roads separately before considering rollout.
The paired-only check covers fewer changes and remains a separate control.

## Compare the readers assigned by the opening schedules

Append `-- --service` to the Godot command above. Run the same Python
report on the resulting log. This third mode installs the pilot plan in
the diagnostic region only, starts the simulation and opens remaining
dock sites. READERS records the resulting offsets. Each service route
must match the terminal's stored points in order, both inbound and
outbound. A missing terminal or mismatch prevents AUDIT COMPLETE.

For example, on seed 123 Bramble Bay's third reader moves from −2.85 m
to +8.70 m. On 733014c all 2,180 service routes matched across 55 sites.
The service and generic pilot modes each reported 896 first crossings at
136 positions. That count alone cannot tell whether the routes match.
The audit checks the opening configuration. It does not measure which
routes are used later or establish that streets or sidewalks are clear.

## Check truck access while buying lanes

Run `tests/traffic/plaza_assignment_test.gd` with the pinned Godot at fixed
30 FPS. It exercises the terminal's actual grouping and reader selection
on 72, 90 and 150 metre lots. Destinations are distinct service IDs for
this test, independent of the number of slips. It checks approach choices
for a four-space rig, not the swept footprint of a particular model.

* With individually paved lanes, check every count from two to capacity
  and one through as many destinations as lanes. Reassignment distributes
  leftover lanes. At capacity, 19 layouts can close lanes for a crew.
* Initially full lots split evenly at startup. The first group must keep
  a lane after staging. With 8, 10 and 18 lanes and crews occupying 1, 2
  and 2 lanes, respectively, 4 + 3 + 6 group counts allow a purchase.
  Check access during the closure, after opening and across service changes.
* More destinations than lanes require checking which stops the same boat
  serves before returning. They cannot be classified from lane counts
  alone. See TID-523 and the shared service cases in
  `tests/session/plaza_schedule_test.gd`.

## Scheduled layout comparison

After a clean import, run the nightly check locally with the pinned engine.

```sh
bash tools/check_road_layouts.sh road-layouts.log
python3 -B tools/check_road_layouts.py road-layouts.log --report > candidate.txt
diff -u tests/fixtures/road_layouts.txt candidate.txt
```

The traffic workflow keeps the raw log for seven days. The fixture records
default, pilot and service-aligned movements for six seeds and the authored
opening. Each TOWN row gives the inbound and outbound route counts per mode.
A finding groups route indices by category, layout, town, mode, direction and
first position rounded to metres. Topology findings retain the edge and the
reported position, including both ends of a gap. The short segment on seed
777 at Bramble Bay starts on edge 34 near (−387, 17, 1386).

The scan walks from the ferry square through each town's source graph and
again after nearby junctions are joined. A disconnected street fails the
audit with the layout, town, graph, edge index and first point. Removed
arms carry no traffic and cannot connect two streets. A cul-de-sac only
needs its entrance connected. These checks do not establish that a
particular vehicle fits or that a street has opened for service.

The scheduled scan also checks the terrain height above the highest road
triangle. A `buried` candidate means the ground is more than 5 cm above
an otherwise clear road sample. This margin excludes small seams. Gaps,
grade differences and shoulder findings keep their original classification.
Use the SURFACE coordinates in the raw log to inspect the site in motion.
Several routes may share a site. The scan samples route centres and does
not measure tyre clearance or prove a visible defect.

The first scan on f3d28446 found 1,059 route flags at 112 distinct rounded
locations across 43 layout and town pairs. The moving vehicle check uses
its own contact records and runs separately.

Missing coverage and new findings fail even if other sites improve. When a
reviewed fix removes a finding, remove the corresponding fixture entry in the
same change so a recurrence fails. Review route renumbering and cell boundary
changes against the raw log before accepting a fixture change. Do not regenerate
the fixture just to turn a failing check green.

## Northpoint exit 7 at street node 9

On 44e7b17, seed 123, the default and service-aligned routes both report
a sidewalk at (-1730.987, 13.492, 202.769) and a gap at
(-1728.375, 13.340, 201.075). Neither rounded path reports a self-crossing
here. Node 9 joins two edges, about 290 m away from the terminal square.

To reproduce with a clean imported checkout, run:

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_exit_probe.gd -- --seed=123 --terminal-pair
```

The probe follows the same clock as vehicle_overlap_test.gd. It matches the
unique Northpoint exit endpoint at (-1722.005, 12.725, 159.197), then records
the nearest sampled vehicle centre to the flagged location. It does not
infer wheel positions from those distances.

| Vehicle | First observed on route | Closest frame | Distance (m) |
| --- | ---: | ---: | ---: |
| Compact sedan | 3809 | 3959 | 0.68 |
| Midsize pickup | 3889 | 4046 | 1.49 |
| Luxury sedan | 3893 | 4049 | 0.46 |

For a rendered replay, use a noon view aimed at the gap, pitch 78 degrees
and distance 36, then pitch 12 degrees, yaw 1.8 radians and distance 28.
Matching Metal captures at frames 3959 and 4045 show the compact sedan and
pickup riding onto the outside sidewalk. The road itself remains continuous.
The gap sample alone does not prove missing pavement or a collision.

Trace the branch from StreetPlan.drives_from_square through TerminalDrives
and StreetTurn.keep_right, then Vehicle corner rounding. Both the default
and pilot share this street beyond the terminal setback. Compare the driven
line with the rendered street join before changing booth placement or
widening the terminal. Check both directions and other two-edge bends.

## Which approaches reached a reader assignment?

Run each mode on an imported Godot 4.7.2 checkout. Use a fixed 30 FPS so
the observer sees the start of each drive before its first waypoint is consumed.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/live_road_audit.gd -- --seed=123
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/live_road_audit.gd -- --seed=123 --terminal-pair
```

Each ARRIVAL row gives frame, town, route mode, compatible inbound PATH indices,
tractor or car model, trailer, reserved lane offset and initial position. USED
counts each observed assignment once. The diagnostic requires the same origin
and complete rounded path, including the turn into the reserved lane. It exits
with an error if no vehicles were seen or any approach was unmatched. Check
the log for engine errors too. A group of equal drives cannot identify the
randomly chosen source street. An assignment does not prove a vehicle reached
the gate or boarded.

The seed 123 replay on 02e77bdc ran 6,000 frames at 4× from frame 5. All
596 default and 587 paired arrivals matched. Every group agreed on the reader
(index modulo three for these sites). The holding lane can differ from the
reader. The following counts are ordered by reader index, starting at zero.

| Site | Default | Paired pilot |
| --- | --- | --- |
| Northpoint | 26 / 45 / 39 | 29 / 34 / 33 |
| Bramble Bay | 35 / 44 / 40 | 38 / 48 / 38 |

At Northpoint in the pilot, the dump trailer at frame 4062 and container
trailer at 4339 both used reader 1 and the −8.7 m lane. Their identical
approaches match indices 1, 4, 7, 10 and 13, all in the flagged downhill
group near (−1806, 27, 61). The van trailers at frames 218 and 1478 instead
started farther along the street on indices 25 and 24. Matching just the
last section of a drive would incorrectly count these vans on the downhill turn.

### Live coverage across layouts

Use the same imported checkout for the replay and report. For the authored
opening use the main scene with its opening schedule. Its world seed alone
would generate a different sandbox.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/live_road_audit.gd -- --opening > opening.log
python3 -B tools/live_road_report.py opening opening.log
for seed in 123 7 42 32395 4242 777; do
  godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/live_road_audit.gd -- --seed="$seed" > "$seed.log" || exit 1
  python3 -B tools/live_road_report.py "$seed" "$seed.log" || exit 1
done
```

Append `--terminal-pair` after the layout argument to compare the pilot.
Only seed 123 activates it. The report checks the map seed and reconciles
ARRIVAL with USED and the final total. For each TOWN in the scheduled
fixture it lists counts by reader and the inbound indices with no match.
TerminalDrives builds three paths per street arm in reader order. Several
indices can describe the same drive. Count that arrival once and retain
all compatible indices. A missing index means no matching observation in
this window. It can reflect a closed terminal or limited demand.

Two default inbound grade candidates in the fixture are in active use on
cf7733f2. Heron Key on 32395 at (1608, 12, 666) had 5, 3 and 7 assignments
on paths 33, 34 and 35 respectively, starting at frame 34. Lumber Bay on
4242 at (1159, 17, 2003) had 3, 4 and 6, starting at frame 218. A grade
flag means the highest sampled surface differs from the reference path by
over a metre. Check wheel support on the actual moving model before changing
a road. The assignment alone does not prove loss of contact.

Godot 4.7.2 at cf7733f2, 6,000 frames per run, 4× starting at frame 5.
All 8,227 assignments matched. Outside seed 123 the pilot flag left every
ARRIVAL, USED and service total unchanged. Twelve authored sites had no
arrival in this opening. Only Port Rosario and Thursday Cove served traffic.

| Layout | Arrivals | Readers used | Compatible inbound indices |
| --- | ---: | ---: | ---: |
| 123 default | 596 | 18 | 187/195 |
| 123 pair | 587 | 18 | 187/195 |
| 7 | 750 | 24 | 218/222 |
| 42 | 538 | 18 | 160/162 |
| 32395 | 797 | 21 | 190/195 |
| 4242 | 651 | 21 | 223/228 |
| 777 | 715 | 21 | 188/195 |
| Authored opening | 71 | 6 | 51/438 |

## Between-frame clearance

Append `--junction-sweep` to either junction command. Scheduled traffic checks
526 consecutive intervals inside the four windows. For each moving mesh part
present at both ends within the monitored sites, the probe interpolates its
position and shortest rotation at constant scale. A separating projection can
exclude the whole interval when it exceeds both parts' maximum travel from the
midpoint. Otherwise the probe subdivides to at most 2 cm of remaining travel.

SWEEP rows record seed, frame range, site, midpoint of the two vehicle roots
at the end, model and trailer, phase, lane offset, remaining path length,
signed lower bound in metres and a camera argument. A negative bound means
inspect the boxes. Only a separate triangle check can establish mesh contact.
The scheduled comparison checks the pair, frame, lane, metre cell and depth
against separate default and paired fixtures. These observations are a
regression baseline, not acceptance of the underlying road behaviour.

On 8ca21fb9 the paired windows had three candidates. A separate triangle probe
at 101 equally spaced poses per interval found hits for the two pickups at
Northpoint from 29% to 35% through 1505–1506 (TID-507). It found none at
508–509 or 1676–1677. Use `--cam=-2010.85,302.90,26,0,70` at 4× and three
rendered frames per physics tick to see the pickups at one third of the turn.

## Check a flagged approach against moving traffic

Use the live logs above with the fixture from the same checkout. For example,

```sh
python3 -B tools/live_road_report.py 123 123.log --sites
python3 -B tools/live_road_report.py 42 42.log --sites
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --seed=123 --buried-in=-1713,15,37
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --seed=42 --buried-in=-1754,16,1529
```

The site report lists inbound surface flags for the observed town and route
mode. Each arrival counts once per flag at a location. All origins means
every compatible path index has that flag there. Some origins means only a
subset does. One trip can match several flags. The frame and model identify
the first matching assignment, which can occur before the vehicle reaches
the location. The fixture records the first flag of each kind along a
reference path. Wheel positions can differ from that path.

For a default inbound terrain flag, pass its rounded XYZ from the report
to `--buried-in`. The probe samples all inbound tyre patches within seven
metres, including vehicles from adjacent routes. BURIED_IN reports the
layout, town, site, vehicles seen, supported samples, missing samples and
signed tyre height with greatest magnitude. Negative means below the top
road triangle. LAYERS reports overlapping roads and terrain cover separately.
Use the normal layout without pilot flags. A missing or ambiguous site
fails the probe.

On c5a4d21d the seven default runs matched 4,118 assignments to routes.
167 inbound surface flag rows had traffic, including 18 terrain flags.
Two examples show why the fixed route and moving tyre checks both matter.

| Site | Matching assignments | Vehicles sampled | Patches over road | Terrain above road by more than 5 cm | Largest signed tyre error |
| --- | ---: | ---: | ---: | ---: | ---: |
| Northpoint 123 | 11 | 11 | 338 | 0 | −0.699 m, refrigerated truck, frame 4334 |
| Bramble Bay 42 | 87 | 84 | 3,897 | 2,176 | +0.530 m, box truck, frame 3187 |

Neither sample had missing pavement or overlapping layers. At Bramble Bay
the maximum terrain cover was 0.127 m. Compare the rendered terrain and
vehicle pose before deciding which surface to change.

## Verify the street grade pilot with other roads present

Run the two live inbound checks on an imported project. Use the default
terminal layout for these independent checks. The first run
also enables the Lumber Bay gravel turn so a second town already has
a tyre surface when Northpoint registers its crossing.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --seed=123 --street-grades --lumber-gravel --buried-in=-1713,15,37
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --seed=42 --street-grades --buried-in=-1754,16,1529
```

With `--street-grades`, the probe requires a matched junction within its
grade transition, sampled tyres, complete ground and road coverage, no
buried or overlapping samples and a peak absolute tyre error at most 20 cm.
The seven-metre sampling radius around the flagged point stays the same.
Without this flag, the default inbound probe still reports existing defects.

### Check the Northpoint crossing with both terminal plans

The ordinary paired launch still excludes street grading. For this probe
only, request both together on seed 123. Run from the repository root in
Bash. The uphill flag builds the Bramble Bay approach, while the probe
measures inbound tyres at the Northpoint crossing.

```bash
pilot_flags=$(python3 -B -c 'from tools.check_road_traffic import PILOT_ROADS; print(*PILOT_ROADS)')
read -r -a pilot_roads <<< "$pilot_flags"
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- \
  "${pilot_roads[@]}" --lumber-gravel --street-grades --probe-paired-grade --buried-in=-1713,15,37
```

Require both active terminal plans, the matched street grade, and the same
coverage and height limits as above. Expect a final `BURIED_IN|123|Northpoint`
record and a successful exit. This local check covers one crossing. Run
the separate uphill exit and traffic checks for the rest of the pilot.

## Storefront clearance trial

Use `--store-access` after the argument separator to fit the starting point
of trucks and leave room at the store end of a shared exit. Add
`--street-approaches` to show the connecting streets. Both flags are optional.
Keep both settings the same when checking Continue.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tests/traffic/store_origin_test.gd
godot --headless --audio-driver Dummy --script tests/traffic/store_frontage_sweep.gd
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/live_road_audit.gd -- --seed=32395 --store-access --street-approaches
```

Repeat the last command without the two trial flags. Compare ARRIVAL fields
through the lane reservation, then trip counts, boardings and fares. The
last ARRIVAL field is the position and can change for trucks. On seed 32395
follow the Heron Key container truck from frame 4853. On 777 follow the
Tern Island reefer from 3784. The sweep checks the store building at 30
and 60 FPS, including the trailer. Review parking fixtures, wheel support
and the later street bends separately in motion.

## Raised store tyre sweep

On an imported checkout run both pilot seeds. Use the same switches when
reopening a company. The default game does not enable this trial.

```sh
for seed in 4242 32395; do
  godot --headless --audio-driver Dummy --fixed-fps 30 --script tests/traffic/store_tyre_sweep.gd -- --seed="$seed" --store-access --street-approaches --store-grades || exit 1
done
```

The sweep drives 40 tractor and trailer pairs at two service step sizes
through the three completed raised driveways. It checks the drawn wheels
against visible road and pad triangles within 32 metres of each turn.
The 14 cm bound guards the measured peak on the short Northpoint bend.
Review the wheels and exposed junction walls from street level before
rollout. Compare the 6,000-frame live audit with and without
`--store-grades` on each seed, including every ARRIVAL field.

## Outbound grade sites

Run on an imported checkout using Godot 4.7.2. These commands sample the
default roads, without a terminal pilot or any changes to company demand.

```sh
for seed in 123 42; do
  godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --seed="$seed" || exit 1
done
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/road_grade_probe.gd -- --opening --controlled
```

The probe reads the first outbound grade location from the fixture for a
layout with exactly one such default site. GRADE_EXIT reports layout, town,
location, distinct vehicles, tyre samples over roads, samples without road
triangles, and the signed difference in metres with the largest magnitude.
Positive values are above the highest road at that point. Overlapping roads
can put a tyre below the upper surface even when it touches the lower one.
Check the PEAK frames in motion. A successful exit means coverage only.

On 5c7826ba at 4× from frame 5, fixed 30 FPS through frame 6000:

| Site | Vehicles | Samples | Largest difference | Motion evidence |
| --- | ---: | ---: | ---: | --- |
| Bramble Bay, 123 | 143 | 9,206 | +4.806 m | SUV sinks under another street at 1074, roof visible through pavement at 1089 |
| Orca Point, 42 | 212 | 14,562 | +1.922 m | Van trailer wheels above the road at 866 |

Neither live run missed a road triangle in the 7 m radius. Cattle Head
Point had no live exits in the authored opening. The live invocation
without --controlled exits nonzero for absent coverage. CONTROL_EXIT adds
the number of available routes before the vehicle count and drives a
detached compact sedan down each route. All 10 passed the site, with 340
samples, zero misses and a worst difference of −1.596 m at step 12.
This is a geometry check only.

The nearby plan edges are 10 and 1 at Bramble Bay, 30 and 9 at Orca Point,
and 46 and 2 at Cattle Head Point. Each pair shares a distant endpoint
and returns toward the square. Inspect the connector chosen in StreetPlan
and its join in StreetJunctionPlan before adjusting individual wheel poses.
The first two locations were checked on Metal at noon, pitch 26 degrees,
yaw 1.45 radians and distance 36. Follow the geometry fix in TID-513.

### Distinguish overlapping pavement from buried streets

Run the same probe with `--controlled --both` for each of `--seed=123`,
`--seed=42` and `--opening`. CONTROL_ENTRY uses the CONTROL_EXIT fields.
Each direction must finish every drive and reach the flagged area on every
route. The two directions have independent counts. The controlled runs
use one compact sedan at a time and do not measure traffic priority.

LAYERS reports layout, town, location, direction, number of tyre samples
with overlapping triangles more than 5 cm apart, largest such separation
in metres, number with terrain more than 5 cm above the highest triangle,
and greatest such cover in metres. A zero maximum means no sample passed
that threshold. Gaps are counted separately. A folded junction can overlap
itself, so inspect the owning meshes before inferring two distinct roads.

Controlled measurements on a4d799fe with the probe enabled

| Site | Out / in routes | Worst tyre offset out / in | Largest layer separation out / in | Deepest cover out / in |
| --- | ---: | ---: | ---: | ---: |
| Bramble Bay | 11 / 33 | −2.139 / −0.358 m | 0 / 0.235 m | 0 / 0 m |
| Orca Point | 10 / 30 | −1.524 / −0.092 m | 1.512 / 0 m | 0.504 / 0 m |
| Cattle Head Point | 10 / 30 | −1.596 / +0.083 m | 1.608 / 0 m | 0.097 / 0 m |

A large tyre offset can occur on a single surface. Check both the street
profile and the driven path even where the two layer counts are zero.

### Uphill service comparison (TID-513)

Use the isolated trial branch. Compare the paired terminals with and without
the new Bramble Bay approach on seed 123. On seed 42 compare ordinary roads
with the Orca Point approach. The test checks the expected uphill site and
the ordered Sandbox fleet before recording bookings, departure minutes and
the noon totals. The two frame rates must produce identical files within
each configuration. Review any service differences between configurations.

```bash
set -e
logs=$(mktemp -d)
for seed in 42 123; do
  for mode in control uphill; do
    flags=()
    if [[ $seed == 123 ]]; then flags+=(--terminal-pair); fi
    if [[ $mode == uphill ]]; then flags+=(--uphill-roads); fi
    for fps in 30 60; do
      prefix="$logs/$seed-$mode-$fps"
      "${GODOT_BIN:-godot}" --headless --audio-driver Dummy --fixed-fps "$fps" \
        --script tests/traffic/service_cadence_test.gd -- --busy-harbor \
        --seed="$seed" --speed=8 "${flags[@]}" --records="$prefix.jsonl" >"$prefix.log" 2>&1
      awk -v phase=cadence -v expected=test -f tools/godot_result.awk "$prefix.log"
    done
    cmp "$logs/$seed-$mode-30.jsonl" "$logs/$seed-$mode-60.jsonl"
    tail -1 "$logs/$seed-$mode-30.jsonl"
  done
done
echo "$logs"
```

For a changed passenger count, compare the queues and track unmatched
walk-ons by origin, destination, appearance and arrival time into the next
boarding cycle. A noon snapshot alone cannot distinguish delays from losses.

## Check quiet authored approaches

When no live vehicles reach a flagged site, run a controlled pass on the
imported project. This drives one compact sedan per flagged inbound route
without opening a terminal or creating company demand.

```sh
godot --headless --audio-driver Dummy --fixed-fps 30 --script tools/opening_grade_probe.gd -- --opening
```

The probe selects only default inbound terrain rows from the opening
fixture. Nearby rows can have distinct route IDs. Each CONTROL_ENTRY reports
layout, town, coordinates, paths requested, vehicles sampled, patches over
road, missing road samples and the largest signed tyre error in metres.
The run requires every selected drive to finish, visit the seven-metre
sample area and have terrain coverage. Success describes coverage only.
Check LAYERS for overlapping pavement and soil above the top road.

Baseline on a78c7242, Godot 4.7.2, 48 drives. Counts are tyre samples,
so repeated observations of the same turn are included.

| Site (X, Z) | Drives | Over road | Missing road | Soil over 5 cm | Peak soil (cm) | Peak tyre error (cm) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Driftwood (−1053, 979) | 9 | 336 | 0 | 180 | 86 | −8 |
| Port Two Tree (1331, −1322) | 3 | 120 | 0 | 30 | 22 | −44 |
| Port Two Tree (1332, −1322) | 9 | 288 | 0 | 66 | 25 | −66 |
| Squak Harbor (−1580, −938) | 18 | 576 | 0 | 108 | 8 | +58 |
| Squak Harbor (−1738, −1010) | 6 | 102 | 90 | 36 | 9 | +41 |
| Wingtip Point (−2387, −184) | 3 | 120 | 0 | 12 | 30 | −42 |

Only the second Squak Harbor site had layered samples (60, up to 25 cm
apart). Check the turn against the street edges before cutting terrain.
Removing soil alone cannot support tyres beyond the pavement.
