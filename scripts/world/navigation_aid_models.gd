class_name NavigationAidModels
extends RefCounted
## Loads navigation marks and places their models and lanterns in a parent frame.

# The modelled channel buoys (art/buoys.py) are life-size; the world is drawn a bit larger.
const BUOY_PORT_GLB := "res://assets/models/buoys/buoy_port_can.glb"
const BUOY_STARBOARD_GLB := "res://assets/models/buoys/buoy_starboard_nun.glb"
const BUOY_SCALE := 1.7
const SPAR_GLB := "res://assets/models/buoys/buoy_hazard_spar.glb"
const BELL_GLB := "res://assets/models/buoys/buoy_bell_tower.glb"
const MARKER_PORT_GLB := "res://assets/models/buoys/marker_channel_port.glb"
const MARKER_STARBOARD_GLB := "res://assets/models/buoys/marker_channel_starboard.glb"


## Load the opening's six navigation models while the generation worker is active.
## Instances are created on the main thread during world construction.
static func prepare(scenes: Dictionary[String, PackedScene], cancelled: Callable) -> void:
	for path: String in [
		BUOY_PORT_GLB, BUOY_STARBOARD_GLB, SPAR_GLB, BELL_GLB, MARKER_PORT_GLB, MARKER_STARBOARD_GLB
	]:
		if cancelled.call():
			return
		_scene(path, scenes)


static func _scene(path: String, scenes: Dictionary[String, PackedScene]) -> PackedScene:
	if not scenes.has(path) and ResourceLoader.exists(path):
		scenes[path] = load(path) as PackedScene
	return scenes.get(path)


## Instances the nav-aid model at `path` at `base` (turned by `yaw`) in the frame
## of `pose`; returns its lantern's glow point in that frame, or Vector3.INF if missing.
static func place(
	root: Node3D,
	scenes: Dictionary[String, PackedScene],
	path: String,
	pose: Transform3D,
	base: Vector3,
	yaw: float,
	node_name: String
) -> Vector3:
	if root == null:
		return Vector3.INF
	var scene := _scene(path, scenes)
	if not scene:
		return Vector3.INF
	var aid := scene.instantiate() as Node3D
	aid.name = node_name
	root.add_child(aid)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * BUOY_SCALE)
	aid.transform = pose * Transform3D(b, base)
	var beacon := aid.find_child("BeaconLight", true, false) as Node3D
	var lamp := beacon.position if beacon else Vector3(0, 2.9, 0)
	return base + b * (lamp + Vector3(0, 0.35, 0))
