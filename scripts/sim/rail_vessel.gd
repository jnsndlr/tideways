class_name RailVessel
extends MarineVessel
## Follows a fixed path and can sidestep when traffic clearance requests it.

const DODGE_SLOPE := 0.3  # metres across per metre run while sidestepping
const DODGE_CRAB := 0.7  # m/s across when barely moving (thrusters)

# Sidestep off a fixed path (m, + to starboard), for vessels on rails that can't
# otherwise steer round anything: MarineClearance sets dodge_want to keep a CPA
# open or to work free of a hull it is jammed against; it eases back once clear.
var contact_t := 0.0  # how long it has sat pressed against another hull
var dodge := 0.0
var dodge_want := 0.0
var dodge_hold := 0.0  # seconds dodge_want stays before easing back to the path


## Whether it can sidestep off its path (see dodge).
func can_dodge() -> bool:
	return false


## Whether open water lies along its path sidestepped `off` metres.
func dodge_room(_off: float) -> bool:
	return false


## Starboard of a heading.
static func starboard(t: Vector2) -> Vector2:
	return Vector2(-t.y, t.x)


func step_dodge(delta: float) -> void:
	dodge_hold -= delta
	if dodge_hold <= 0.0:
		dodge_want = 0.0
	dodge = move_toward(dodge, dodge_want, _dodge_rate() * delta)


func _dodge_rate() -> float:
	return maxf(speed * DODGE_SLOPE, DODGE_CRAB)


## Its sidestep after `d` further along the path.
func dodge_at(d: float) -> float:
	if d <= 0.0:
		return dodge
	return move_toward(dodge, dodge_want, d * DODGE_SLOPE + 0.5)


## A centreline prediction needs no tangent. Only a lateral offset
## depends on the orientation of the rail at the predicted position.
func rail_ahead(track: NavPath, at: float, distance: float, span: float) -> Vector2:
	var center := track.sample(at + distance)
	var offset := dodge_at(distance)
	if offset == 0.0:
		return center
	return center + starboard(track.tangent(at + distance, span)) * offset


## Pose on a rail path with the sidestep: [centre, heading].
func rail_pose(path: NavPath, at: float, span: float) -> Array:
	var t := path.tangent(at, span)
	var p := path.sample(at) + starboard(t) * dodge
	var lat := signf(dodge_want - dodge) * _dodge_rate() if absf(dodge_want - dodge) > 0.05 else 0.0
	var h := t * maxf(speed, 0.5) + starboard(t) * lat
	return [p, h.normalized()]


## The sidestepped path ahead, checked for depth every 30 m over `run`.
func rail_room(path: NavPath, at: float, off: float, run: float, terrain, deep: float) -> bool:
	var d := 0.0
	while d <= run:
		var a := at + d
		var q := (
			path.sample(a)
			+ starboard(path.tangent(a, 4.5)) * move_toward(dodge, off, d * DODGE_SLOPE + 0.5)
		)
		if terrain.height_at(q.x, q.y) > -deep:
			return false
		d += 30.0
	return true
