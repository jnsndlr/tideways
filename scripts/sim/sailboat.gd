class_name Sailboat
extends MarinaBoat
## A small sailboat that lies at a marina berth for a while, then sails to a free
## berth elsewhere (now and then out for a day sail and back home). Only leaves in
## daylight.
##
## In and out of the marina it motors with its sails down (see MarinaBoat); an
## arriving boat holds station off the marina head to wind under engine until it
## is its turn to berth. Out on open water it hoists sail and a
## Helm takes it there: it sails by the wind (fastest on a reach, unable to point
## closer than NO_GO to it, so it beats upwind in tacks), keeps off the land,
## steers round wildlife, and keeps clear of other vessels by the rules of the
## road (HelmVessel.helm_role): ferries and ships and those working with them,
## anything manoeuvring in or out of its berth, a fishing boat at work, and other
## sailboats when it is on port tack, to windward, or overtaking.

signal sails_changed(hoisted: bool)
signal sheet_changed(angle: float)

enum State { MOORED, LEAVING, SAILING, WAITING, ARRIVING }

const HEMMED_AFTER := 3.0
const MOTOR_CLEAR := 30.0
const COAST := 0.54  # slowing with no drive from the sails
const DWELL := Vector2(60.0, 260.0)  # game minutes moored between trips
const LEAVE_HOURS := Vector2(6.5, 19.5)
const GOAL_R := 42.0
const DOUSE_R := 135.0  # sails come down this far from the marina
const CLEAR_OF_MARINA := 75.0  # Release the lock and hoist sail beyond the back-out point.
const HOLD_R := 24.0  # waiting, it holds station this near its waiting spot
# Points of sail: none at all within NO_GO of the wind; close-hauled it sails
# CLOSE_HAULED off it. Speed (as a share of its cruise) by angle off the wind.
const NO_GO := 0.7
const CLOSE_HAULED := 0.78
const POLAR := [
	[0.7, 0.55], [0.8, 0.7], [1.05, 0.88], [1.57, 1.0], [2.3, 1.02], [2.7, 0.92], [PI, 0.78]
]
const MIN_TACK := 8.0

var state := State.MOORED:
	set(next):
		if (state == State.MOORED) != (next == State.MOORED) and traffic:
			traffic.roster_changed()
		state = next
var dwell := 0.0
var motoring := true
var sheet_angle := NAN  # signed radians to port; unset until the first trim
var _goals: Array[Vector2] = []
var _tack := 0  # which side of the wind it is beating on (+1 / -1), 0 if not beating
var _tack_time := 0.0
var _leg_max := 60.0
var _heel := 0.0
var _hemmed := 0.0  # how long it has lain stopped against another hull under sail
var _motor_for := 0.0  # (s) left motoring clear of one, sails down


func setup(
	t: MarineTraffic, nm: String, sp: VesselSpec, m: MapData.Marina, b: int, first_dwell: float
) -> void:
	traffic = t
	vessel_name = nm
	name = nm
	apply_spec(sp)
	marina = m
	berth = b
	dwell = first_dwell
	_bob = t.rng.randf() * TAU
	_moor()


func advance_marine(delta: float) -> void:
	if (
		berth_release_frame == Engine.get_physics_frames()
		or (berth_group and (not berth_lead or berth_group.tick(delta)))
	):
		return
	_tick_individual(delta)


func _tick_individual(delta: float) -> void:
	_bob += delta
	match state:
		State.MOORED:
			dwell -= Units.game_minutes(delta)
			if dwell <= 0.0 and _departure_hours(LEAVE_HOURS):
				depart()
			_pose_moored()
			if state == State.MOORED and wake.is_empty():
				return
		State.LEAVING:
			_back_out(delta)
		State.SAILING, State.WAITING:
			_navigate(delta)
		State.ARRIVING:
			_berth_in(delta)
	var under_way := state != State.MOORED and not (state == State.LEAVING)
	var d := Vector3(sin(_yaw), 0.0, cos(_yaw))
	wake.update(
		delta,
		global_position,
		d,
		speed * delta if under_way else 0.0,
		speed / cruise if under_way else 0.0,
		under_way and speed > 0.1
	)


func _moor() -> void:
	state = State.MOORED
	_make_fast()
	_set_sails(false)
	_pose_moored()


func _set_sails(up: bool) -> void:
	if motoring == (not up):
		return
	motoring = not up
	sails_changed.emit(up)


## Casts off for a free berth. `progress` > 0 starts it that far through the
## passage already, under sail (for boats already out when the map opens).
func depart(progress := 0.0) -> void:
	if berth_group:
		berth_group.release()
	var pick := traffic.destinations.reserve_berth(self)
	if pick.is_empty():
		dwell = 30.0
		return
	var dm: MapData.Marina = pick[0]
	var db: int = pick[1]
	var home := dm == marina and db == berth
	var goals := _plan_goals(dm, db)
	if (
		goals.is_empty()
		or (progress <= 0.0 and not traffic.harbour_manoeuvres.try_lock(marina, self))
	):
		if not home:
			traffic.destinations.release_berth(dm, db, self)
		dwell = 30.0 if goals.is_empty() else 3.0
		return
	if progress > 0.0 and not _place_part_way(goals, progress):
		if not home:
			traffic.destinations.release_berth(dm, db, self)
		dwell = 3.0
		return
	if not home:
		traffic.destinations.release_berth(marina, berth, self)
	dest = dm
	dest_berth = db
	_goals = goals
	_arriving = false
	_stuck = 0.0
	if progress > 0.0:
		_leaving = null
		_start_sailing(true)
		speed = helm_speed(_yaw)
	else:
		state = State.LEAVING
		_start_backing_out()


## Where it is bound: (on a day sail, somewhere out on open water first, then)
## the waiting point off the destination marina.
func _plan_goals(dm: MapData.Marina, db: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var from := _berth_pos(marina, berth, Layout.MARINA_BACKOUT_U)
	if dm == marina:
		for k in traffic.rng.randi_range(1, 2):
			var via := _waypoint(from if out.is_empty() else out.back())
			if via == Vector2.INF:
				break
			out.append(via)
		if out.is_empty():
			return out
	out.append(traffic.wait_spot(dm, db))
	return out


## Somewhere out on open water for a day sail.
func _waypoint(from: Vector2) -> Vector2:
	var nav := traffic.nav
	var lim := traffic.sim.map.half_size - 120.0
	for k in 16:
		var a := traffic.rng.randf() * TAU
		var p := from + Vector2(cos(a), sin(a)) * traffic.rng.randf_range(240.0, 660.0)
		if (
			absf(p.x) < lim
			and absf(p.y) < lim
			and nav.open_at(p, false)
			and not nav.find_path(from, p, false).is_empty()
		):
			return p
	return Vector2.INF


## Puts it `progress` of the way along its first passage, pointing along it.
func _place_part_way(goals: Array[Vector2], progress: float) -> bool:
	var from := _berth_pos(marina, berth, Layout.MARINA_BACKOUT_U)
	var pts := traffic.nav.find_path(from, goals[0], false)
	if pts.size() < 2:
		return false
	var p := NavPath.new(pts)
	if p.length < 240.0:
		return false
	var at := p.sample(p.length * progress)
	if not traffic.is_clear(at, 24.0, self) or not traffic.nav.open_at(at, false):
		return false
	var t := p.tangent(p.length * progress)
	_yaw = atan2(t.x, t.y)
	position = Vector3(at.x, 0.0, at.y)
	return true


# --- In and out of the marina, under engine ----------------------------------------


func _moored() -> bool:
	return state == State.MOORED


func waiting_for_berth() -> bool:
	return state == State.WAITING


func _backed_out() -> void:
	_start_sailing(false)


func _berthed() -> void:
	dwell = traffic.rng.randf_range(DWELL.x, DWELL.y) * dwell_scale
	_moor()


func _start_sailing(sails_up: bool) -> void:
	state = State.SAILING
	free_nav = true
	_set_sails(sails_up)
	_tack = 0
	helm = Helm.new(self, traffic)
	helm.set_goal(_goals[0])


# --- Out on the water ---------------------------------------------------------------


func _navigate(delta: float) -> void:
	if _clear_of_marina(CLEAR_OF_MARINA):
		_let_go()
		_set_sails(true)
	var final := _goals.size() == 1
	if state == State.SAILING:
		if not motoring and final and helm.distance_left() < DOUSE_R:
			_set_sails(false)
		if helm.distance_left() < GOAL_R:
			if not final:
				_goals.pop_front()
				helm.set_goal(_goals[0])
			elif traffic.harbour_manoeuvres.try_lock(dest, self):
				_begin_berthing()
				return
			else:
				_let_go()
				state = State.WAITING
				traffic.harbour_manoeuvres.queue_for(dest, self)
	if state == State.WAITING and traffic.harbour_manoeuvres.try_lock(dest, self):
		_begin_berthing()
		return
	_motor_clear(delta, final)
	helm.update(delta)
	_sync_tack(delta)
	var want_yaw := helm.want_yaw
	var target := helm.want_speed
	# Waiting its turn: holds station on its spot, head to wind, unless something
	# needs keeping clear of.
	if state == State.WAITING:
		target = minf(target, 2.7)
		if helm.distance_left() < HOLD_R and helm.give_way_to == null:
			want_yaw = traffic.sim.wind_yaw()
			target = 0.0
	_make_way(delta, want_yaw, target, spec.motor_turn if motoring else spec.turn)
	position.y = sin(_bob * 1.6) * 0.15
	_pose(delta)


## Stopped hard up against another hull (under a ship's bow, say), the sails
## can't get it out on every heading: it starts the engine and motors clear for
## a while, then hoists sail again.


func _motor_clear(delta: float, final: bool) -> void:
	if state == State.SAILING and not motoring and blocked_by_hull and speed < 0.3:
		_hemmed += delta
	else:
		_hemmed = 0.0
	if _hemmed > HEMMED_AFTER:
		_hemmed = 0.0
		_motor_for = MOTOR_CLEAR
		_set_sails(false)
	if _motor_for > 0.0:
		_motor_for -= delta
		if (
			_motor_for <= 0.0
			and state == State.SAILING
			and not (final and helm.distance_left() < DOUSE_R)
		):
			_set_sails(true)


func _begin_berthing() -> void:
	state = State.ARRIVING
	_set_sails(false)
	_start_berthing()


## Keeps track of which tack it is beating on, and asks for a tack when one leg
## has gone on long enough with the mark on the other side.
func _sync_tack(delta: float) -> void:
	_tack_time += delta
	if motoring:
		_tack = 0
		return
	var off := angle_difference(traffic.sim.wind_yaw(), helm.want_yaw)
	if absf(off) > CLOSE_HAULED + 0.25:
		_tack = 0
		return
	var side := 1 if off > 0.0 else -1
	if side != _tack:
		_tack = side
		_tack_time = 0.0
		_leg_max = traffic.rng.randf_range(45.0, 100.0)


## Breeze strength scales how fast it sails.
func _breeze() -> float:
	return clampf(0.6 + traffic.sim.wind_speed / 40.0, 0.65, 1.25)


## Speed made on a heading `off` radians off the wind, as a share of its cruise.
static func polar(off: float) -> float:
	off = absf(off)
	if off < NO_GO:
		return 0.12 * off / NO_GO
	for i in range(1, POLAR.size()):
		if off <= POLAR[i][0]:
			var a: Array = POLAR[i - 1]
			var b: Array = POLAR[i]
			return lerpf(a[1], b[1], (off - a[0]) / (b[0] - a[0]))
	return POLAR.back()[1]


## Heel to leeward and the sails sheeted out to leeward, eased as the wind goes
## aft; they swing across as it tacks or gybes.
func _pose(delta: float) -> void:
	var w := traffic.sim.wind_from()
	var right := Vector2(-cos(_yaw), sin(_yaw))
	var lee := 1.0 if w.dot(right) > 0.0 else -1.0  # +1: leeward is to port
	var off := absf(angle_difference(_yaw, traffic.sim.wind_yaw()))
	var sails := not motoring and state != State.MOORED
	var sheet := clampf((off - 0.6) * 0.55, 0.12, 1.35) * lee if sails else 0.0
	var angle := move_toward(0.0 if is_nan(sheet_angle) else sheet_angle, sheet, 1.4 * delta)
	if angle != sheet_angle:
		sheet_angle = angle
		sheet_changed.emit(angle)
	var heel := (
		-0.13 * lee * clampf(speed / cruise, 0.0, 1.0) * clampf(sin(off) * 1.3, 0.3, 1.0)
		if sails
		else 0.0
	)
	_heel = move_toward(_heel, heel, 0.15 * delta)
	basis = Basis(Vector3.UP, _yaw) * Basis(Vector3.BACK, _heel + sin(_bob * 1.2) * 0.03)


# --- Helm hooks ---------------------------------------------------------------------


## Coming about, the sails stop driving it as it turns through the wind, but it
## carries its way through the tack, slowing only gradually.
func _coast() -> float:
	return COAST


func helm_speed(yaw: float) -> float:
	if motoring:
		return spec.motor_speed
	return cruise * _breeze() * polar(angle_difference(traffic.sim.wind_yaw(), yaw))


## Straight for it, unless that is too close to the wind: then close-hauled on
## the tack it is on, or (for a little more) the other one. It reaches the layline
## when the mark comes out of the no-go zone, and sails straight for it from there.
func helm_courses(bearing: float) -> Array:
	if motoring:
		return [[bearing, 0.0]]
	var wy := traffic.sim.wind_yaw()
	var off := angle_difference(wy, bearing)
	if absf(off) >= CLOSE_HAULED:
		return [[bearing, 0.0]]
	var side := _tack
	if side == 0:
		side = 1 if off > 0.0 else -1
	# A long leg with the mark on the other side: time to go about.
	if _tack_time > _leg_max and off * side < 0.0:
		side = -side
	var other_cost := 0.4 if _tack_time > MIN_TACK else 1.5
	return [[wy + side * CLOSE_HAULED, 0.0], [wy - side * CLOSE_HAULED, other_cost]]


func road() -> Road:
	match state:
		State.MOORED:
			return Road.MOORED
		State.LEAVING, State.ARRIVING:
			return Road.MANOEUVRING
	return Road.POWER if motoring else Road.SAIL


## Two sailboats under sail: one on port tack keeps clear of one on starboard
## tack; on the same tack, the one to windward keeps clear.
func _same_kind(o: Vessel) -> String:
	if motoring or not (o is Sailboat):
		return _crossing(o)
	var b := o as Sailboat
	var mine := _tack_side()
	var theirs := b._tack_side()
	if mine != theirs:
		return "Giving way to %s on starboard tack" % b.vessel_name if mine < 0 else ""
	var w := traffic.sim.wind_from()
	if pos2().dot(w) > b.pos2().dot(w):
		return "Giving way to %s to leeward" % b.vessel_name
	return ""


## +1 on starboard tack (wind over the starboard side), -1 on port tack.
func _tack_side() -> int:
	var right := Vector2(-cos(_yaw), sin(_yaw))
	return 1 if traffic.sim.wind_from().dot(right) > 0.0 else -1


# --- Vessel ---------------------------------------------------------------------------


func wake_hull() -> Vector4:
	# Under engine, a little prop wash.
	var h := spec.wake_hull()
	if motoring:
		h.z = maxf(h.z, 0.55)
	return h


func status_text() -> String:
	var holding := yielding.holding_text()
	if holding != "":
		return holding
	match state:
		State.MOORED:
			return "Moored at " + marina_name(marina)
		State.LEAVING:
			return "Leaving " + marina_name(marina)
		State.WAITING:
			return "Waiting to berth at " + marina_name(dest)
		State.ARRIVING:
			return "Berthing at " + marina_name(dest)
	return _sailing_status_text()


func _sailing_status_text() -> String:
	if helm and helm.give_way_why != "":
		return helm.give_way_why
	if _leaving:
		return "Motoring out of " + marina_name(_leaving)
	if motoring:
		return "Motoring in to " + marina_name(dest)
	var off := absf(angle_difference(_yaw, traffic.sim.wind_yaw()))
	var tack := "starboard tack" if _tack_side() > 0 else "port tack"
	if _tack != 0:
		return "Beating to windward on " + tack
	var point := "running before the wind"
	if off < 1.1:
		point = "close reach"
	elif off < 1.9:
		point = "beam reach"
	elif off < 2.6:
		point = "broad reach"
	var where := (
		"Day sail" if dest == marina and _goals.size() > 1 else "Sailing to " + marina_name(dest)
	)
	return "%s · %s" % [where, point]
