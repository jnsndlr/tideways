class_name NavalVessel
extends RailVessel
## A navy vessel passing through the channel in a little convoy: a nuclear
## submarine leading, a navy tug flanking it on each side (now and then the
## Nautilus in place of the submarine). The lead keeps the path and gives way like a cargo ship; the
## flankers hold station on it, `offset` across and behind its track.
## Drawn straight from their Blender glbs, materials and all.

const DIVE_FROM := 1150.0  # the sub starts down this far short of its path's end (inside the map),
const DIVE_RUN := 520.0  # and is under after this far
const DIVE_DEPTH := 36.0
const ART_SCALE := 1.7  # the glbs are life-size; the world is drawn a bit larger

var lead: NavalVessel  # null for the lead
var offset := Vector2.ZERO  # (across to starboard, back) from the lead's track
var _bob := 0.0
var _drift := Vector3.ZERO  # phases of its slow wander about its station
var _wander := 0.0  # its clock, held while drifting on would close on another hull
var _formation_blocker: Vessel
var _waterline := PackedFloat32Array()


static func make_spec(kind: String) -> VesselSpec:
	var sp := VesselSpec.new()
	sp.id = kind
	sp.kind = "Navy"
	match kind:
		"tug":
			sp.type_name = "Navy tug"
			sp.half_length = 14.0 * ART_SCALE
			sp.half_beam = 4.9 * ART_SCALE
			sp.draft = 6.0
			sp.wash = 1.0
		"nautilus":
			sp.type_name = "Submarine?"
			sp.half_length = 30.0 * ART_SCALE
			sp.half_beam = 6.4 * ART_SCALE
			sp.draft = 12.0
			sp.wash = 0.8
		_:
			sp.type_name = "Submarine"
			sp.half_length = 48.0 * ART_SCALE
			sp.half_beam = 6.0 * ART_SCALE
			sp.draft = 14.0
			sp.wash = 0.7
	sp.cruise = 11.0
	sp.accel = 0.5
	sp.decel = 1.0
	sp.wake_spacing = 15.0
	sp.wake_life = 26.0
	sp.kelvin = 0.6
	sp.shape = Vector4(sp.half_length * 0.6, 0.1, sp.half_beam * 0.5, 0.85)
	return sp


func setup(
	t: MarineTraffic,
	nm: String,
	kind: String,
	p: NavPath,
	start: float,
	leader: NavalVessel = null,
	off := Vector2.ZERO
) -> void:
	traffic = t
	vessel_name = nm
	name = nm.validate_node_name()
	lead = leader
	offset = off
	consort = leader
	apply_spec(make_spec(kind))
	path = p
	s = start
	speed = cruise
	_bob = t.rng.randf() * TAU
	_wander = _bob
	_drift = Vector3(t.rng.randf(), t.rng.randf(), t.rng.randf()) * TAU
	_place()


func set_waterline(profile: PackedFloat32Array) -> void:
	_waterline = profile


func wake_waterline() -> PackedFloat32Array:
	var wl := _waterline if not _waterline.is_empty() else super()
	var under := _dive()
	if under <= 0.0:
		return wl
	# The foam round its hull shrinks away as it goes under.
	wl = wl.duplicate()
	for i in range(2, wl.size()):
		wl[i] *= maxf(0.0, 1.0 - under * 1.6)
	return wl


func wake_hull() -> Vector4:
	var h := super()
	# Its wash, the hull's dent in the water and its bow waves (the V) all fade as it goes under.
	var surfaced := maxf(0.0, 1.0 - _dive() * 1.6)
	h.z *= surfaced
	h.w *= surfaced
	return h


## The subs are painted in vertex colours, which the imported materials ignore.
func advance_marine(delta: float) -> void:
	_bob += delta
	if lead != null and not is_instance_valid(lead):
		lead = null
	if lead != null:
		# Never quite in step: dropping back a few metres and catching up again,
		# easing in and out across the track.
		_wander += delta
		var course := lead.heading2()
		if not _hull_clear(self, lead.pos2() + station_offset(course), course):
			_wander -= delta
		var lag := 3.5 * sin(_wander * 0.06 + _drift.x) + 1.5 * sin(_wander * 0.17 + _drift.y)
		var s_new := lead.s - offset.y - lag
		speed = maxf(0.0, (s_new - s) / delta) if delta > 0.0 else lead.speed
		s = s_new
	else:
		speed = move_toward(speed, cruise, (spec.accel if cruise > speed else spec.decel) * delta)
		speed = minf(speed, yielding.safe_speed())
		# The escorts follow this vessel's progress along the shared route.
		# A clearance limit on either flank must therefore slow the formation.
		_formation_blocker = null
		for escort in traffic.convoy:
			var obstacle := escort.blocker
			if escort.lead != self or not is_instance_valid(obstacle) or obstacle == self:
				continue
			if obstacle is NavalVessel and obstacle.lead == self:
				continue
			var cap := escort.yielding.safe_speed()
			if cap < speed:
				speed = cap
				_formation_blocker = obstacle
		var previous_s := s
		var previous_dodge := dodge
		var previous_lean := lean
		s += speed * delta
		step_dodge(delta)
		keep_hull_clear(previous_s, previous_dodge, previous_lean)
	# Out at the end of its path (and never run past it: pinned there, its wake would
	# keep counting distance and smear into a streak).
	if s >= path.length:
		_leave()
		return
	_place()
	var h := heading2()
	var under := _dive()
	visible = under < 1.0
	# Going down it lays no more wake; half under, its old trail has long faded and it
	# leaves the water's wakes altogether (the shader has no clean way to draw a hull
	# that is shrinking away).
	if under >= 0.45:
		wake.clear()
		return
	wake.update(
		delta,
		Vector3(global_position.x, 0.0, global_position.z),
		Vector3(h.x, 0.0, h.y),
		speed * delta,
		speed / cruise * (1.0 - under),
		speed > 0.3 and under <= 0.0
	)


## How far down a submarine is in its dive at the end, 0 (surfaced) to 1 (gone).
func _dive() -> float:
	if lead != null or spec.id == "tug":
		return 0.0
	return clampf((s - (path.length - DIVE_FROM)) / DIVE_RUN, 0.0, 1.0)


func _leave() -> void:
	# Once the lead is beyond the map, retire its flankers at their stations.
	# A surviving escort would acquire the centreline when the leader is freed.
	if lead == null:
		for escort: NavalVessel in traffic.convoy.duplicate():
			if escort.lead == self:
				escort._leave()
	set_physics_process(false)
	traffic.remove(self)
	queue_free()


func _place() -> void:
	var pose := pose_at(s, dodge, lean)
	var p := pose[0]
	var t := pose[1]
	if lead != null:
		t = lead.heading2()
		p = lead.pos2() + station_offset(t)
	var under := _dive()
	position = Vector3(
		p.x, sin(_bob * 0.6) * 0.2 * (1.0 - under) - DIVE_DEPTH * smoothstep(0.0, 1.0, under), p.y
	)
	var yaw := atan2(t.x, t.y)
	# Nose down as it goes under, levelling off once it's down.
	basis = (
		Basis(Vector3.UP, yaw)
		* Basis(Vector3.RIGHT, 0.07 * sin(PI * under))
		* Basis(Vector3.BACK, sin(_bob * 0.45) * 0.01)
	)


## The flankers turn and slide with the lead, so its way must be clear for them too.
func _pose_clear(at: float, off: float, turned: float) -> bool:
	if not super(at, off, turned):
		return false
	var pose := pose_at(at, off, turned)
	for escort in traffic.convoy:
		if escort.lead != self:
			continue
		if not _hull_clear(escort, pose[0] + escort.station_offset(pose[1]), pose[1]):
			return false
	return true


func wants_to_move() -> bool:
	return true


func waiting_on() -> Array[Vessel]:
	var out := super()
	if is_instance_valid(_formation_blocker) and _formation_blocker not in out:
		out.append(_formation_blocker)
	return out


func ahead(d: float) -> Vector2:
	if d <= 0.0:
		return pos2()
	if lead != null:
		var point := lead.ahead(d)
		var direction := (lead.ahead(d + 4.0) - point).normalized()
		if direction.is_zero_approx():
			direction = lead.heading2()
		return point + station_offset(direction)
	return rail_ahead(path, s, d, spec.half_length * 0.4)


## Where a flanker keeps from the lead's centre, with the lead heading `direction`.
func station_offset(direction: Vector2) -> Vector2:
	var across := (
		offset.x + 2.0 * sin(_wander * 0.045 + _drift.z) + 0.8 * sin(_wander * 0.13 + _drift.x)
	)
	var lag := (
		offset.y + 3.5 * sin(_wander * 0.06 + _drift.x) + 1.5 * sin(_wander * 0.17 + _drift.y)
	)
	return starboard(direction) * across - direction * lag


func can_dodge() -> bool:
	return lead == null and wants_to_move() and _dive() <= 0.0


func dodge_room(off: float) -> bool:
	return rail_room(path, s, off, minf(240.0, path_left()), traffic.sim.terrain, spec.draft + 2.0)


func path_left() -> float:
	return path.length - s


func status_text() -> String:
	var holding := yielding.holding_text()
	if holding != "":
		return holding
	return "Passing through in convoy" if lead == null else "Holding station on " + lead.vessel_name
