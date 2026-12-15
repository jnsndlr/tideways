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

Inspect the Bramble Bay uphill CONTACT rows around frame 5200.
The windows only cover selected frames. A passing traffic check can
still report contacts.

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
first position rounded to metres. The short segment on seed 777 at Bramble Bay
uses street edge 34. These are existing candidates for investigation, including
centreline samples over sidewalks and unpaved ground. The moving vehicle check
uses its own contact records and runs separately.

Missing coverage and new findings fail even if other sites improve. When a
reviewed fix removes a finding, remove the corresponding fixture entry in the
same change so a recurrence fails. Review route renumbering and cell boundary
changes against the raw log before accepting a fixture change. Do not regenerate
the fixture just to turn a failing check green.
