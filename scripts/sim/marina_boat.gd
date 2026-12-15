class_name MarinaBoat
extends HelmVessel
## A small boat kept at a marina berth: sailboats and motor yachts. This is the
## part they share: backing straight out of its berth to leave, and coming in
## from off the marina along a set leg to berth bow-in. Both manoeuvres take the
## marina's lock (HarbourManoeuvres.try_lock); a boat arriving while another holds it
## waits its turn off the marina (MarineTraffic.wait_spot). Its berth is held for
## it while it is away (MarineDestinations.reserve_berth).

const REVERSE_SPEED := 2.1
const BERTH_ENTRY_RADIUS := 36.0  # take the fixed approach at the fairway entrance
# The hull length the marina's berths are laid out for (Layout.MARINA_BERTH_U);
# longer boats lie further out.
const BERTH_HALF_LENGTH := 5.4

var marina: MapData.Marina  # where it is moored, or where it last left from
var berth := 0
var dest: MapData.Marina  # where it is bound (its berth there reserved)
var dest_berth := 0
var path: NavPath  # the leg it is motoring along (backing out, or in to its berth)
var s := 0.0
var trips := 0
## Kept in a finger slip: goes out less often, and always comes home to it.
var dwell_scale := 1.0
var berth_group: BerthGroup
var berth_lead := false
var berth_release_frame := -1
var _berth_center := Vector2.ZERO
var _leaving: MapData.Marina = null  # holds this marina's lock while getting out
var _arriving := false  # holds the destination's lock
var _out_leg := false  # motoring ahead out of a slip's fairway


class BerthGroup:
	var actors: Array[WeakRef] = []
	var rows := PackedFloat64Array()

	func add(boat: MarinaBoat) -> void:
		actors.append(weakref(boat))
		rows.append_array(
			PackedFloat64Array(
				[
					boat.get_instance_id(),
					boat._bob,
					boat.get("dwell"),
					boat._swing if boat is MotorYacht else 0.0,
					boat._yaw,
					boat._berth_center.x,
					boat._berth_center.y
				]
			)
		)
		boat.berth_group = self
		if not boat.berth_lead:
			boat.set_physics_process(false)

	func release() -> void:
		for i in actors.size():
			var boat := actors[i].get_ref() as MarinaBoat
			if boat:
				boat._bob = rows[7 * i + 1]
				boat.set("dwell", rows[7 * i + 2])
				if boat is MotorYacht:
					boat._swing = rows[7 * i + 3]
				boat.berth_group = null
				boat.set_physics_process(true)

	func tick(delta: float) -> bool:
		var updated := FleetKernel.step_berths(rows, delta, Units.game_minutes(delta))
		if updated.is_empty():
			release()
			for ref in actors:
				var boat := ref.get_ref() as MarinaBoat
				if boat:
					boat._tick_individual(delta)
					boat.berth_release_frame = Engine.get_physics_frames()
			return true
		rows = updated
		return true


func _tick_individual(_delta: float) -> void:
	pass


# --- Hooks ----------------------------------------------------------------------------


## Lying in its berth.
func _moored() -> bool:
	return false


## Backed out of its berth (it still holds the marina's lock: _let_go when clear).
func _backed_out() -> void:
	pass


## In its new berth (marina and berth are now it).
func _berthed() -> void:
	pass


## Its attitude on the water, each frame it is manoeuvring.
func _pose(_delta: float) -> void:
	basis = Basis(Vector3.UP, _yaw)


# --- At the berth ---------------------------------------------------------------------


func marina_name(m: MapData.Marina) -> String:
	return traffic.sim.map.islands[m.island].name + " Marina"


## A point on berth `b`'s line at `u` out from the shore, for this boat's centre
## (a longer boat lies, and backs out, a little further out).
func _berth_pos(m: MapData.Marina, b: int, u: float) -> Vector2:
	if b >= Layout.MARINA_BERTHS:
		var slip: Dictionary = m.slips[b - Layout.MARINA_BERTHS]
		if u == Layout.MARINA_BACKOUT_U:
			return slip.out
		if u == Layout.MARINA_APPROACH_U:
			return slip.mouth
		return slip.at
	var p := m.at(u + spec.half_length - BERTH_HALF_LENGTH, m.berth_v(b))
	return Vector2(p.x, p.z)


func _departure_hours(hours: Vector2) -> bool:
	var hour := traffic.sim.hour()
	return hour >= hours.x and hour < hours.y


## Made fast in its berth, bow to the float.
func _make_fast() -> void:
	_berth_center = _berth_pos(marina, berth, Layout.MARINA_BERTH_U)
	_let_go()
	free_nav = false
	speed = 0.0
	path = null
	helm = null
	var d := -marina.dir
	_yaw = atan2(d.x, d.z)
	if berth >= Layout.MARINA_BERTHS:
		_yaw = marina.slips[berth - Layout.MARINA_BERTHS].yaw


func _pose_moored() -> void:
	if not FleetKernel.available:
		var center := Vector3(_berth_center.x, sin(_bob * 1.4) * 0.12, _berth_center.y)
		var attitude := (
			Basis(Vector3.UP, _yaw + sin(_bob * 0.37) * 0.03)
			* Basis(Vector3.BACK, sin(_bob * 1.1) * 0.025)
		)
		transform = Transform3D(attitude, center)
		return
	FleetKernel.move_berthed(get_instance_id(), _bob, _yaw, _berth_center)


# --- Out and in -----------------------------------------------------------------------


## Starts backing out of its berth (the caller holds the marina's lock).
func _start_backing_out() -> void:
	if FleetKernel.available:
		FleetKernel.forget_boat(get_instance_id())
	_leaving = marina
	path = NavPath.new(
		PackedVector2Array(
			[
				_berth_pos(marina, berth, Layout.MARINA_BERTH_U),
				_berth_pos(marina, berth, Layout.MARINA_BACKOUT_U)
			]
		)
	)
	s = 0.0


func _back_out(delta: float) -> void:
	if _out_leg:
		_motor_out(delta)
		return
	var left := path.length - s
	var target := minf(REVERSE_SPEED, 0.6 + sqrt(2.0 * 1.2 * left))
	target = minf(target, yielding.safe_speed())
	speed = minf(target, speed + spec.accel * delta)
	s = minf(s + speed * delta, path.length)
	var p := path.sample(s)
	position = Vector3(p.x, sin(_bob * 1.6) * 0.15, p.y)
	_pose(delta)
	if path.length - s < 0.15:
		if berth >= Layout.MARINA_BERTHS:
			# Out of a slip: ahead down the fairway, clear of the docks.
			_out_leg = true
			speed = 0.0
			path = NavPath.new(
				PackedVector2Array([pos2(), marina.slips[berth - Layout.MARINA_BERTHS].mouth])
			)
			s = 0.0
			return
		path = null
		_backed_out()


func _motor_out(delta: float) -> void:
	var target := minf(spec.motor_speed * 0.6, yielding.safe_speed())
	speed = minf(target, speed + spec.accel * delta)
	var t := path.tangent(s)
	_yaw = rotate_toward(_yaw, atan2(t.x, t.y), spec.motor_turn * delta)
	# Swings round to the fairway before it makes much way.
	var aligned := absf(angle_difference(_yaw, atan2(t.x, t.y))) < 0.5
	s = minf(s + (speed if aligned else speed * 0.2) * delta, path.length)
	var p := path.sample(s)
	position = Vector3(p.x, sin(_bob * 1.6) * 0.15, p.y)
	_pose(delta)
	if path.length - s < 0.5:
		_out_leg = false
		path = null
		_backed_out()


## Whether it has motored far enough from the marina it is leaving to let go of it.
func _clear_of_marina(dist: float) -> bool:
	return (
		_leaving != null
		and pos2().distance_to(_berth_pos(_leaving, berth, Layout.MARINA_BACKOUT_U)) > dist
	)


## Lets go of the marina it is leaving.
func _let_go() -> void:
	if _leaving:
		traffic.harbour_manoeuvres.unlock(_leaving, self)
		_leaving = null


## Leaves the helm for the set leg in to its berth (it holds the marina's lock).
func _start_berthing() -> void:
	_let_go()
	_arriving = true
	if dest_berth >= Layout.MARINA_BERTHS:
		var entrance := _berth_pos(dest, dest_berth, Layout.MARINA_APPROACH_U)
		if pos2().distance_to(entrance) > BERTH_ENTRY_RADIUS:
			free_nav = true
			if helm == null:
				helm = Helm.new(self, traffic)
			helm.set_goal(entrance)
			return
	_start_final_approach()


func _start_final_approach() -> void:
	free_nav = false
	helm = null
	path = _plan_berthing()
	s = 0.0


## From where it is to the approach point, then straight in to the berth.
func _plan_berthing() -> NavPath:
	var to := _berth_pos(dest, dest_berth, Layout.MARINA_APPROACH_U)
	var main := traffic.nav.find_path(pos2(), to, false)
	if main.is_empty():
		main = PackedVector2Array([pos2(), to])
	main = traffic.nav.finish(main, 0.0, 18.0, 2, hull_radius + 3.0)
	if dest_berth >= Layout.MARINA_BERTHS:
		main.append(_berth_pos(dest, dest_berth, Layout.MARINA_BACKOUT_U))
	main.append(_berth_pos(dest, dest_berth, Layout.MARINA_BERTH_U))
	return NavPath.new(main)


## Close-quarters margin applies only along the last leg of a reserved finger slip.
func entering_finger_beside(other: MarinaBoat) -> bool:
	return (
		_arriving
		and dest_berth >= Layout.MARINA_BERTHS
		and path != null
		and path.cum.size() >= 2
		and s >= path.cum[-2]
		and other.marina == dest
		and other.berth != dest_berth
		and other.berth >= Layout.MARINA_BERTHS
		and other._moored()
	)


func _berth_in(delta: float) -> void:
	if helm != null:
		if helm.distance_left() > BERTH_ENTRY_RADIUS:
			helm.update(delta)
			_make_way(
				delta, helm.want_yaw, minf(helm.want_speed, spec.motor_speed), spec.motor_turn
			)
			_pose(delta)
			return
		_start_final_approach()
	var left := path.length - s
	var target := minf(spec.motor_speed * 0.6, 0.9 + sqrt(2.0 * 0.9 * left))
	target = minf(target, yielding.safe_speed())
	speed = minf(target, speed + spec.accel * delta)
	var t := path.tangent(s)
	_yaw = rotate_toward(_yaw, atan2(t.x, t.y), spec.motor_turn * delta)
	# Into a slip it swings round at the corner before it makes much way, as it
	# does leaving: turning as it goes, its stern swept into the next slip's boat.
	var into_slip := dest_berth >= Layout.MARINA_BERTHS and left < 24.0
	var aligned := absf(angle_difference(_yaw, atan2(t.x, t.y))) < 0.35
	s = minf(s + (speed if aligned or not into_slip else speed * 0.15) * delta, path.length)
	var p := path.sample(s)
	position = Vector3(p.x, sin(_bob * 1.6) * 0.15, p.y)
	_pose(delta)
	if path.length - s < 0.06:
		traffic.harbour_manoeuvres.unlock(dest, self)
		_arriving = false
		marina = dest
		berth = dest_berth
		trips += 1
		_berthed()


# --- Vessel ---------------------------------------------------------------------------


func waiting_on() -> Array[Vessel]:
	var out := super()
	if waiting_for_berth():
		var h := traffic.harbour_manoeuvres.lock_holder(dest)
		if h != null:
			out.append(h)
	return out


func lock_point(h: MapData.Harbour) -> Vector2:
	if not _moored() and h == dest and dest != null:
		return _berth_pos(dest, dest_berth, Layout.MARINA_BERTH_U)
	if h == marina:
		return _berth_pos(marina, berth, Layout.MARINA_BERTH_U)
	return Vector2.INF


func queued_at(h: MapData.Harbour) -> bool:
	return waiting_for_berth() and dest == h


func heading2() -> Vector2:
	if FleetKernel.available and _moored():
		var heading := FleetKernel.sleeping_heading(get_instance_id())
		if heading != Vector2.ZERO:
			return heading
	return super()


func wants_to_move() -> bool:
	return not _moored()


func straight_prediction_direction() -> Vector2:
	if path != null or not wants_to_move():
		return Vector2.ZERO
	return _open_water_direction()


func _open_water_direction() -> Vector2:
	return Vector2(sin(_yaw), cos(_yaw))


func ahead(d: float) -> Vector2:
	if path != null:
		return path.sample(s + d)
	if _moored():
		return pos2()
	return pos2() + _open_water_direction() * d


func path_left() -> float:
	if path != null:
		return path.length - s
	if helm != null:
		return helm.distance_left() + 30.0
	return 0.0


func _exit_tree() -> void:
	if FleetKernel.available:
		FleetKernel.forget_boat(get_instance_id())
