class_name FerryServiceClock
extends Node
## Publish one company-time interval before the service actors' physics callbacks.
## Read the selected speed on each fixed tick: the engine may have batched
## multiple physics callbacks for a render frame before a pause or speed change.

const HZ := 30

## The ferry consumes the previous clearance. Then refresh the marine picture
## and move vessels in fleet order. A locked tender follows its ship.
const CLEARANCE_PRIORITY := 10
const WILDLIFE_PRIORITY := CLEARANCE_PRIORITY + 1
const MARINE_PRIORITY := WILDLIFE_PRIORITY + 1

static var step_seconds := 0.0
var _phase := 0
var _pending_seconds := 0.0


func _init() -> void:
	process_physics_priority = -100


## Scenery and the map camera update at render cadence.
## Service actors opt into interpolation where their physics transforms are shown.
func _enter_tree() -> void:
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _physics_process(_delta: float) -> void:
	step_seconds = 0.0
	if Engine.time_scale <= 0.0:
		return
	var physics_hz := Engine.physics_ticks_per_second
	_pending_seconds += Engine.time_scale / physics_hz
	_phase += mini(HZ, physics_hz)
	if _phase >= physics_hz:
		_phase -= physics_hz
		step_seconds = _pending_seconds
		_pending_seconds = 0.0
