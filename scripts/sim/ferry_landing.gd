class_name FerryLanding
extends RefCounted
## Hull angles and one-shot guide contacts for the current approach.

const BOUNCE_EASE := deg_to_rad(3.0)

var lie := 0.0
var askew := 0.0
var side := 0.0  # which way (her x) her landing end comes in off centre; 0 until chosen
var approach_angle := 0.0  # how far askew (radians)
var bounce := 0.0  # rebound off a dolphin, added to _askew (radians)
var struck := false  # already hit a dolphin this landing
var kicked := false  # already kicked off a wing wall this landing
var bob_time := 0.0


func reset_approach() -> void:
	side = 0.0
	askew = 0.0
	struck = false
	kicked = false


func ease_bounce(delta: float) -> void:
	bounce = move_toward(bounce, 0.0, delta * maxf(BOUNCE_EASE, absf(bounce) * 1.5))


## The target angle depends on the unswung hull and slip geometry. Compression
## and the current angle still evolve on each tick. Never retain a scene node.
class GuideFit:
	var angle := 0.0
	var _guide_id := 0
	var _size := 0
	var _hull_id := 0
	var _guide_pose := Transform3D.IDENTITY
	var _base := Transform3D.IDENTITY
	var _askew := 0.0
	var _minus := false
	var _tide := 0.0

	func matches(
		g: SlipGuides, hull: FerryClass, base: Transform3D, askew: float, minus: bool, tide: float
	) -> bool:
		return (
			_guide_id == g.get_instance_id()
			and _size == g.size
			and _hull_id == hull.get_instance_id()
			and _guide_pose == g.global_transform
			and _base == base
			and _askew == askew
			and _minus == minus
			and _tide == tide
		)

	func record(
		g: SlipGuides,
		hull: FerryClass,
		base: Transform3D,
		askew: float,
		minus: bool,
		tide: float,
		target: float
	) -> void:
		_guide_id = g.get_instance_id()
		_size = g.size
		_hull_id = hull.get_instance_id()
		_guide_pose = g.global_transform
		_base = base
		_askew = askew
		_minus = minus
		_tide = tide
		angle = target
