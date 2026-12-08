class_name Vessel
extends WaterborneBody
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

var vessel_name := ""
var spec: VesselSpec  # its type (ferries don't have one)
var speed := 0.0
var cruise := 3.0
var yield_decel := 3.0  # braking used to stop short of a conflict
var rank := 0  # higher ranks keep their course; lower ones give way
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
var claim_step := 6.0  # spacing of the points MarineTraffic samples ahead
var hold := INF  # how far it means to go for now (short of a channel or berth it is waiting for)
var model_variant := 0
var room_seed := 0.0  # stable pattern of lit rooms as the vessel moves
var free_nav := false  # steering its own way (a Helm), not along a fixed path
var consort: Vessel = null  # Ignore hull conflicts with the ship we work alongside.

# Set by MarineTraffic each frame.
var clear := INF
var blocker: Vessel = null
var blocked_by_hull := false  # (rather than by giving way to another's path)
var cpa_cap := INF  # speed it may make and still keep a passing ship's CPA open
var yielding := VesselYield.new(self)

var neighborhood: VesselNeighborhood
var neighborhood_order := 0
var neighborhood_bounds := Rect2()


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


## Moving sideways along its path (a fishing boat coming alongside), rather than
## ahead or astern.
func crabbing() -> bool:
	return false


## How far ahead it checks for conflicts: always enough to stop from cruise.
func self_look() -> float:
	return cruise * cruise / (2.0 * yield_decel) + half_seg + 12.0


## How much of its path ahead it shows others (who must stay out of it if they
## rank lower): grows with speed, never less than it needs to stop from cruise,
## but no further than it may actually go now (so a vessel that is itself held
## up doesn't hold up the one it is waiting for).
func shown_look() -> float:
	var look := maxf(
		speed * 6.0 + speed * speed / (2.0 * yield_decel) + half_seg + 9.0, self_look()
	)
	return minf(look, minf(clear, hold))


## Waiting its turn to enter a marina or wharf berth.
func waiting_for_berth() -> bool:
	return false


## The vessels it is held up by directly.
func waiting_on() -> Array[Vessel]:
	var out: Array[Vessel] = []
	if is_instance_valid(blocker):
		out.append(blocker)
	return out


## Where at `h` it is going to or from, so others may manoeuvre there at the
## same time well clear of it (HarbourManoeuvres.try_lock); INF to have it alone.
func lock_point(_h: MapData.Harbour) -> Vector2:
	return Vector2.INF


## Whether it is still waiting its turn at `h` (see HarbourManoeuvres.try_lock).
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
