class_name TallShip
extends HelmVessel
## The Lady Washington: a brig kept alongside the long head of one marina
## (MapData.tall_ship_marina). Each morning she warps off her berth and takes
## a day sail round the island, then comes back alongside in the afternoon.
## While she is kept there the island's town draws more tourists.

enum State { MOORED, CASTING_OFF, SAILING, COMING_IN, WARPING_IN }

const ART := "res://assets/models/lady_washington.glb"
const SAIL_AT := 10.0  # casts off at this hour
const HOME_BY := 14.5  # turns for home at the next mark after this hour
const TOURISM := 15.0  # added to the town's tourism attractiveness
const OFF_BERTH := 38.0  # where she comes back to before working in sideways
const PUSH_OFF := 7.0  # how far she pushes off the head before sailing ahead
const WARP_SPEED := 0.9
const GOAL_R := 45.0

var state := State.MOORED
var marina: MapData.Marina
var _goals: Array[Vector2] = []
var _sailed_day := -1
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _t := 0.0
var _from_yaw := 0.0
var _anim: AnimationPlayer
var _sail_clip := ""


static func make_spec() -> VesselSpec:
	var s := VesselSpec.new()
	s.id = "lady_washington"
	s.hull = VesselSpec.Hull.SLOOP
	s.kind = "Tall ship"
	s.type_name = "Brig"
	s.half_length = 14.0
	s.half_beam = 3.0
	s.pad = 1.5
	s.draft = 3.2
	s.cruise = 4.6
	s.motor_speed = 2.4
	s.accel = 0.25
	s.decel = 0.45
	s.turn = 0.12
	s.motor_turn = 0.16
	s.wake_spacing = 9.0
	s.wake_life = 18.0
	s.wash = 0.35
	s.kelvin = 0.5
	s.shape = Vector4(8.0, 0.1, 2.6, 0.8)
	s.art_path = ART
	s.art_yaw = PI  # (modelled bow to -Z)
	s.art_textured = true  # (canvas sails and planked deck are image textures)
	return s


static func spawn(t: MarineTraffic) -> TallShip:
	var m := t.sim.map.tall_ship_marina()
	if m == null or not m.tall_ship or not ResourceLoader.exists(ART):
		return null
	var ship := TallShip.new()
	t.sim.add_child(ship)
	ship.setup(t, m)
	t.register(ship, MarineTraffic.RANK_POWER)
	return ship


func setup(t: MarineTraffic, m: MapData.Marina) -> void:
	traffic = t
	marina = m
	vessel_name = "Lady Washington"
	name = vessel_name
	apply_spec(make_spec())
	_bob = t.rng.randf() * TAU
	_moor()
	for town in t.sim.map.towns:
		if town.island == m.island:
			t.sim.town_growth.state_for_town(town).tall_ship_bonus = TOURISM


func status_text() -> String:
	match state:
		State.MOORED:
			return "Alongside at %s Marina, open to visitors" % _island_name()
		State.SAILING:
			return "Day sail round %s" % _island_name()
	return (
		"Working in to her berth"
		if state == State.WARPING_IN or state == State.COMING_IN
		else "Casting off"
	)


func _island_name() -> String:
	return traffic.sim.map.islands[marina.island].name


func _berth() -> Vector2:
	return Vector2(marina.tall_ship_at.x, marina.tall_ship_at.z)


## Out from her berth, square off the head's face.
func _off_berth() -> Vector2:
	var d := Vector2(marina.dir.x, marina.dir.z)
	return _berth() + d * OFF_BERTH


func _process(delta: float) -> void:
	_bob += delta
	_set_sails()
	match state:
		State.MOORED:
			_pose_at(_berth(), marina.tall_ship_yaw, 0.08)
			var h := traffic.sim.hour()
			if _sailed_day != traffic.sim.day and h >= SAIL_AT and h < HOME_BY - 2.0:
				_cast_off()
		State.CASTING_OFF, State.WARPING_IN:
			_warp(delta)
		State.SAILING, State.COMING_IN:
			_navigate(delta)
	var under_way := state != State.MOORED
	var d := Vector3(sin(_yaw), 0.0, cos(_yaw))
	wake.update(
		delta,
		global_position,
		d,
		speed * delta if under_way else 0.0,
		clampf(speed / cruise, 0.0, 1.0) if under_way else 0.0,
		under_way and speed > 0.4
	)


func _moor() -> void:
	state = State.MOORED
	free_nav = false
	speed = 0.0
	helm = null
	_yaw = marina.tall_ship_yaw


func _pose_at(p: Vector2, yaw: float, roll: float) -> void:
	position = Vector3(p.x, sin(_bob * 0.9) * 0.1, p.y)
	basis = (
		Basis(Vector3.UP, yaw + sin(_bob * 0.21) * 0.01)
		* Basis(Vector3.BACK, sin(_bob * 0.7) * roll * 0.3)
	)


## Off sideways from her berth (or in to it), as if warped by lines and a tender.
func _cast_off() -> void:
	_sailed_day = traffic.sim.day
	_goals = _loop()
	if _goals.is_empty():
		return
	state = State.CASTING_OFF
	_from = _berth()
	_to = _berth() + Vector2(marina.dir.x, marina.dir.z) * PUSH_OFF
	_t = 0.0


## Furled alongside; set as she gets under way, drawing while sailing, and
## furled again as she comes in to work alongside.
func _set_sails() -> void:
	if _anim == null:
		var found := find_children("*", "AnimationPlayer", true, false)
		if found.is_empty():
			return
		_anim = found[0]
		if _anim.has_animation("SailBillow"):
			_anim.get_animation("SailBillow").loop_mode = Animation.LOOP_LINEAR
		_anim.play("SailFurl")
		_anim.seek(_anim.current_animation_length, true)
		_sail_clip = "SailFurl"
	var want := "SailFurl"
	if state == State.SAILING or state == State.COMING_IN:
		want = (
			"SailUnfurl" if _sail_clip == "SailFurl" or _sail_clip == "SailUnfurl" else "SailBillow"
		)
		if _sail_clip == "SailUnfurl" and not _anim.is_playing():
			want = "SailBillow"
	if want == _sail_clip:
		return
	_sail_clip = want
	_anim.play(want)


func _warp(delta: float) -> void:
	var length := _from.distance_to(_to)
	_t = minf(_t + WARP_SPEED * delta / maxf(length, 0.1), 1.0)
	speed = WARP_SPEED
	var e := _t * _t * (3.0 - 2.0 * _t)
	if state == State.WARPING_IN:
		_yaw = lerp_angle(_from_yaw, marina.tall_ship_yaw, e)
	_pose_at(_from.lerp(_to, e), _yaw, 0.0)
	if _t < 1.0:
		return
	if state == State.WARPING_IN:
		_moor()
		return
	state = State.SAILING
	free_nav = true
	helm = Helm.new(self, traffic)
	helm.set_goal(_goals[0])


func _navigate(delta: float) -> void:
	if helm.distance_left() < GOAL_R:
		if state == State.COMING_IN:
			# Square to her berth, then in sideways.
			state = State.WARPING_IN
			_from = pos2()
			_from_yaw = _yaw
			_to = _berth()
			_t = 0.0
			return
		_goals.pop_front()
		if _goals.is_empty() or traffic.sim.hour() >= HOME_BY:
			state = State.COMING_IN
			helm.set_goal(_off_berth())
		else:
			helm.set_goal(_goals[0])
	helm.update(delta)
	var want_yaw := helm.want_yaw
	var target := helm.want_speed
	if state == State.COMING_IN:
		var left := pos2().distance_to(_off_berth())
		target = minf(target, 0.6 + sqrt(2.0 * spec.decel * left))
	_make_way(delta, want_yaw, target, spec.turn)
	_pose(delta)


func _pose(_delta: float) -> void:
	var heel := clampf(speed / cruise, 0.0, 1.0) * 0.05
	basis = Basis(Vector3.UP, _yaw) * Basis(Vector3.BACK, heel + sin(_bob * 0.6) * 0.012)
	position.y = sin(_bob * 0.9) * 0.12


## Open-water marks along part of her island's coast, out from the marina (she
## turns for home after the last).
func _loop() -> Array[Vector2]:
	var map := traffic.sim.map
	var isl: MapData.Island = map.islands[marina.island]
	var c := isl.center
	var a0 := (_berth() - c).angle()
	var r0 := _berth().distance_to(c)
	var turn := 1.0 if traffic.rng.randf() < 0.5 else -1.0
	var goals: Array[Vector2] = []
	var from := _off_berth()
	for k in range(1, 4):
		var a := a0 + turn * k * TAU / 12.0
		for extra: float in [140.0, 260.0, 400.0]:
			var p := c + Vector2(cos(a), sin(a)) * (r0 + extra)
			if (
				traffic.nav.open_at(p, false)
				and not traffic.nav.find_path(from, p, false).is_empty()
			):
				goals.append(p)
				from = p
				break
	return goals
