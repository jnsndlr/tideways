class_name RailVessel
extends MarineVessel
## Follows a fixed path and can sidestep when traffic clearance requests it.

const DODGE_SLOPE := 0.3  # metres across per metre run while sidestepping
const DODGE_CRAB := 0.7  # m/s across when barely moving (thrusters)
const HULL_KEEP := 0.9  # never moves or swings nearer another hull than this
const END_SWING := 4.0  # m/s its ends sweep across the water as the hull turns off its track

var traffic: MarineTraffic
var path: NavPath
var s := 0.0  # how far along its path its centre is

# Sidestep off a fixed path (m, + to starboard), for vessels on rails that can't
# otherwise steer round anything: MarineClearance sets dodge_want to keep a CPA
# open or to work free of a hull it is jammed against; it eases back once clear.
var contact_t := 0.0  # how long it has sat pressed against another hull
var dodge := 0.0
var dodge_want := 0.0
var dodge_hold := 0.0  # seconds dodge_want stays before easing back to the path
var lean := 0.0  # (rad, + to starboard) its bow off the track, pointing into a sidestep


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
	lean = move_toward(lean, _wanted_lean(), _lean_rate() * delta)


## Points along its slant while making way; at a stop its thrusters carry it
## across and the hull stays in line with the track.
func _wanted_lean() -> float:
	if crabbing() or speed < 0.3 or absf(dodge_want - dodge) <= 0.05:
		return 0.0
	return signf(dodge_want - dodge) * atan(DODGE_SLOPE)


## Limited by the sweep of its ends, so a long hull swings slowly.
func _lean_rate() -> float:
	return END_SWING / maxf(spec.half_length, 8.0)


## Checks the pose this step reached against the hulls around it. `clear` only
## looks ahead along the path: it can't see a hull sliding or swinging sideways.
## Where the whole step would close on another hull, keeps the part of it that
## doesn't: carrying straight on, sliding across, or swinging, else holding.
func keep_hull_clear(was_s: float, was_dodge: float, was_lean: float) -> void:
	if _pose_clear(s, dodge, lean):
		return
	var slid := dodge
	var swung := lean
	dodge = was_dodge
	lean = was_lean
	if _pose_clear(s, dodge, lean):
		return
	s = was_s
	speed = 0.0
	if _pose_clear(s, slid, lean):
		dodge = slid
	elif _pose_clear(s, dodge, swung):
		lean = swung


## Whether it could lie there without closing on another hull.
func _pose_clear(at: float, off: float, turned: float) -> bool:
	var pose := pose_at(at, off, turned)
	return _hull_clear(self, pose[0], pose[1])


func _hull_clear(vessel: Vessel, p: Vector2, h: Vector2) -> bool:
	var gap := traffic.hull_gap(vessel, p, h)
	return gap >= HULL_KEEP or gap >= traffic.hull_gap(vessel, vessel.pos2(), vessel.heading2())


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


## [centre, heading] at `at` along its path, sidestepped `off` and turned
## `turned` off the track.
func pose_at(at: float, off: float, turned: float) -> Array[Vector2]:
	var t := path.tangent(at, spec.half_length * 0.4)
	return [path.sample(at) + starboard(t) * off, t.rotated(turned)]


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
