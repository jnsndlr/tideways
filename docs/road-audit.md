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
