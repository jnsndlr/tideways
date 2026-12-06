class_name Vessel
extends Node3D
## Anything afloat that gets under way: ferries, ships and small craft. Each hull
## is a capsule on the water plane (a segment of ±half_seg along the heading,
## widened by hull_radius). Every frame MarineTraffic looks along each moving
## vessel's path and sets `clear`, how far its centre may still go before it would
## touch another hull or cut across the path ahead of a higher-ranked vessel; the
## vessel then keeps its speed low enough to stop within it. A vessel steering its
## own way (free_nav) keeps clear of others' paths itself, so for it this is only
## the last-resort check against touching another hull.

## What it is doing as far as the rules of the road go (see HelmVessel.helm_role):
## lying at a berth or anchor, manoeuvring in or out of one, restricted in how it
## can manoeuvre (working with a ship), fishing, under sail, under power, or a
## ship (ferries and cargo ships, which everything smaller keeps clear of).
enum Road { MOORED, MANOEUVRING, RESTRICTED, FISHING, SAIL, POWER, SHIP }

# Held up this long without making way, a vessel stops giving way to paths and
# CPAs (only hulls still count) for STUCK_GO seconds and works its own way out.
const STUCK_AFTER := 8.0
const STUCK_GO := 10.0

const DODGE_SLOPE := 0.3  # metres across per metre run while sidestepping
const DODGE_CRAB := 0.7  # m/s across when barely moving (thrusters)
var vessel_name := ""
var spec: VesselSpec      # its type (ferries don't have one)
var speed := 0.0
var cruise := 3.0
var yield_decel := 3.0    # braking used to stop short of a conflict
var rank := 0             # higher ranks keep their course; lower ones give way
var half_seg := 3.0:
	set(value):
		half_seg = value
		if neighborhood:
			neighborhood.include_reach(self)
var hull_radius := 3.0:
	set(value):
		hull_radius = value
		if neighborhood:
			neighborhood.include_reach(self)
var claim_step := 6.0     # spacing of the points MarineTraffic samples ahead
var hold := INF           # how far it means to go for now (short of a channel or berth it is waiting for)
var model_variant := 0
var room_seed := 0.0            # stable pattern of lit rooms as the vessel moves
var wake: WakeTrail       # its trail on the water, if it leaves one
var free_nav := false     # steering its own way (a Helm), not along a fixed path
var consort: Vessel = null   # the ship it is working alongside, if any (their hulls don't count against each other)

# Set by MarineTraffic each frame.
var clear := INF
var blocker: Vessel = null
var blocked_by_hull := false  # (rather than by giving way to another's path)
var cpa_cap := INF  # speed it may make and still keep a passing ship's CPA open
# Advanced on the movement clock for this vessel.
var stuck_t := 0.0  # how long it has been held up without making way
var go_t := 0.0  # while > 0, it has stopped giving way (only hulls count) to work free
var contact_t := 0.0  # how long it has sat pressed against another hull

# Sidestep off a fixed path (m, + to starboard), for vessels on rails that can't
# otherwise steer round anything: MarineClearance sets dodge_want to keep a CPA
# open or to work free of a hull it is jammed against; it eases back once clear.
var dodge := 0.0
var dodge_want := 0.0
var dodge_hold := 0.0  # seconds dodge_want stays before easing back to the path

var neighborhood: VesselNeighborhood
var neighborhood_order := 0
var neighborhood_bounds := Rect2()
var _waterline_dimensions := Vector2.ZERO
var _waterline_shape := Vector4.ZERO
var _generated_waterline := PackedFloat32Array()


func _notification(what: int) -> void:
	if neighborhood == null:
		return
	match what:
		NOTIFICATION_PREDELETE:
			neighborhood.remove(self)
		NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
			var pos := position
			if not top_level and neighborhood_bounds.has_point(Vector2(pos.x, pos.z)):
				return
			neighborhood.relocate(self)
		NOTIFICATION_ENTER_TREE, NOTIFICATION_UNPARENTED:
			neighborhood.relocate(self)


## Whether it is trying to get somewhere (moored or docked vessels aren't).
func wants_to_move() -> bool:
	return false


## Where the centre will be after advancing `d` further along its path.
func ahead(_d: float) -> Vector2:
	return pos2()


## World-space direction when ahead(d) follows a straight line from pos2().
## Zero leaves predictions to the vessel's own path sampler.
func straight_prediction_direction() -> Vector2:
	return Vector2.ZERO


## Distance left along its current path.
func path_left() -> float:
	return 0.0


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


## Moving sideways along its path (a fishing boat coming alongside), rather than
## ahead or astern.
func crabbing() -> bool:
	return false


func pos2() -> Vector2:
	var p := global_position
	return Vector2(p.x, p.z)


func heading2() -> Vector2:
	var z := global_transform.basis.z
	var h := Vector2(z.x, z.z)
	return h.normalized() if h.length_squared() > 1e-8 else Vector2.DOWN


## How far ahead it checks for conflicts: always enough to stop from cruise.
func self_look() -> float:
	return cruise * cruise / (2.0 * yield_decel) + half_seg + 12.0


## How much of its path ahead it shows others (who must stay out of it if they
## rank lower): grows with speed, never less than it needs to stop from cruise,
## but no further than it may actually go now (so a vessel that is itself held
## up doesn't hold up the one it is waiting for).
func shown_look() -> float:
	var look := maxf(speed * 6.0 + speed * speed / (2.0 * yield_decel) + half_seg + 9.0, self_look())
	return minf(look, minf(clear, hold))


## The caller supplies this vessel's movement clock, once per movement step.
func advance_yield_timer(delta: float) -> void:
	if not wants_to_move():
		stuck_t = 0.0
	elif go_t > 0.0:
		go_t = maxf(0.0, go_t - delta)
	elif speed < 0.4 and not resting() and path_left() > 20.0 and hold > 20.0:
		stuck_t += delta
		if stuck_t > STUCK_AFTER:
			stuck_t = 0.0
			go_t = STUCK_GO
	else:
		stuck_t = 0.0


## Fastest it may go and still stop within `clear`.
func yield_speed() -> float:
	return minf(sqrt(2.0 * yield_decel * maxf(clear - 1.5, 0.0)), cpa_cap)


## Whether it is held up waiting on `v`, directly (its hull or path, or something
## `v` holds) or through others that are themselves waiting, in a ring of any
## size up to a handful.
func waits_for(v: Vessel) -> bool:
	var seen := {self: true}
	var frontier: Array[Vessel] = [self]
	for depth in 6:
		var next: Array[Vessel] = []
		for w in frontier:
			for u in w.waiting_on():
				if u == v:
					return true
				if not seen.has(u):
					seen[u] = true
					next.append(u)
		if next.is_empty():
			return false
		frontier = next
	return false


## Waiting its turn to enter a marina or wharf berth.
func waiting_for_berth() -> bool:
	return false


## The vessels it is held up by directly.
func waiting_on() -> Array[Vessel]:
	var out: Array[Vessel] = []
	if is_instance_valid(blocker):
		out.append(blocker)
	return out


## Whether `a` and `b` are working together alongside (their hulls may lie close).
static func paired(a: Vessel, b: Vessel) -> bool:
	return a.consort == b or b.consort == a


## Where at `h` it is going to or from, so others may manoeuvre there at the
## same time well clear of it (MarineTraffic.try_lock); INF to have it alone.
func lock_point(_h: MapData.Harbour) -> Vector2:
	return Vector2.INF


## Whether it is still waiting its turn at `h` (see MarineTraffic.try_lock).
func queued_at(_h: MapData.Harbour) -> bool:
	return true


func road() -> Road:
	return Road.SHIP


## Why others must keep out of its way when its road() is RESTRICTED.
func restricted_text() -> String:
	return ""


## Stopped on purpose though it wants to move (hauling a net, standing by).
func resting() -> bool:
	return false


## Its hull and wake as the water shader draws them: half beam, length, how hard
## its props churn the water astern (0 for none, 1 for a ferry's) and the size of
## its Kelvin waves relative to a ferry's.
func wake_hull() -> Vector4:
	if spec:
		return spec.wake_hull()
	return Vector4(hull_radius, (half_seg + hull_radius) * 2.0, 0.0, 1.0)


## Its outline as the water shader draws it: how far back from the stem the bow
## narrows, the half-width at the stem (as a fraction of the half beam), and the
## same for the stern.
func wake_shape() -> Vector4:
	if spec:
		return spec.shape
	return Vector4((half_seg + hull_radius) * 0.4, 0.2, 3.0, 0.8)


## Its outline where the water meets the hull, as the water shader draws the foam
## hugging it: how far back from the bow end of its wake trail (half its length ahead
## of it) the waterline starts, its length at the waterline, then HullWaterline.STATIONS
## half-widths evenly spaced from stem to stern (metres). By default, the outline
## wake_hull and wake_shape describe.
func wake_waterline() -> PackedFloat32Array:
	var hull := wake_hull()
	var dimensions := Vector2(hull.x, hull.y)
	var shape := wake_shape()
	# Prop wash and Kelvin strength vary with speed, while these widths depend
	# only on the beam, length and the bow and stern shape.
	if (
		dimensions != _waterline_dimensions
		or shape != _waterline_shape
		or _generated_waterline.is_empty()
	):
		_generated_waterline = HullWaterline.from_shape(hull, shape)
		_waterline_dimensions = dimensions
		_waterline_shape = shape
	return _generated_waterline.duplicate()


## Reverse thrust thrown out ahead of the bow, 0..1.
func front_thrust() -> float:
	return 0.0


## Ahead throttle (0..1) held lying alongside, pushing her in: wash astern of her.
func stern_push() -> float:
	return 0.0


# --- Helm hooks (for vessels steering their own way; see Helm) ---------------------

func helm_yaw() -> float:
	var h := heading2()
	return atan2(h.x, h.y)


## Headings it could steer to make good `bearing`, as [[yaw, extra cost], ...].
func helm_courses(bearing: float) -> Array:
	return [[bearing, 0.0]]


## Best speed on heading `yaw`.
func helm_speed(_yaw: float) -> float:
	return cruise


## How fast it can swing round, rad/s (the helm reckons on it to judge a turn).
func helm_turn_rate() -> float:
	return 0.6


## Why it must keep clear of `other` (a Vessel or a Wildlife.Visit), or "" if it
## is the stand-on vessel.
func helm_role(_other: Variant) -> String:
	return "Keeping clear"


func kind_text() -> String:
	return spec.kind if spec else "Vessel"


## Its type, if it has one ("Cruising yacht").
func type_text() -> String:
	return spec.type_name if spec else kind_text()


## Applies the handling and wake and remembers the selected model variant.
func apply_spec(s: VesselSpec, variant := 0) -> void:
	spec = s
	model_variant = variant
	cruise = s.cruise
	yield_decel = s.decel
	half_seg = s.half_seg()
	hull_radius = s.radius()
	claim_step = clampf(s.half_length, 6.0, 15.0)
	wake = s.make_wake()
	room_seed = randf_range(1.0, 1000.0)


func status_text() -> String:
	return ""


func holding_for_clearance() -> bool:
	return wants_to_move() and speed < 0.6 and clear < 6.0 and is_instance_valid(blocker)


## The blocking vessel's name for status lines, if it is holding for one.
func holding_text() -> String:
	if holding_for_clearance():
		return "Holding for " + blocker.vessel_name
	return ""
