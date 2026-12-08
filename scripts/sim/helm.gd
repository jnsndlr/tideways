class_name Helm
extends RefCounted
## Free navigation for a vessel with somewhere to be, steered the way a skipper
## would rather than along a fixed line. A rough route from the nav grid says
## which way round the islands to go; the helm heads for the furthest point of it
## it can see, and a few times a second weighs up the headings and speeds open to
## it against simple rules:
##   - get there: stay near the course the vessel wants (which for a sailboat may
##     be a tack upwind rather than straight at it),
##   - keep off the land,
##   - keep clear of other vessels and of wildlife, judged by where each will be
##     over the next HORIZON seconds and how close the two would pass,
##   - when the rules of the road make it the give-way vessel, act early and
##     clearly, preferring to turn to starboard and pass astern; when it is the
##     stand-on vessel, hold course and speed until it is nearly too late,
##   - don't dither: changing its mind costs a little.
## The vessel supplies what is particular to it (see the hooks below) and does
## its own turning and speeding up; MarineTraffic's hull check stays on as a last
## resort.
##
## Hooks on the vessel:
##   helm_yaw() -> float                  heading now (+Z is yaw 0, +X is yaw PI/2)
##   helm_courses(bearing) -> Array       [[yaw, extra cost], ...] it could steer to
##                                        make good `bearing`
##   helm_speed(yaw) -> float             best speed on that heading
##   helm_role(other) -> String           why it must keep clear of `other`
##                                        (a Vessel or a Wildlife.Visit), or "" if
##                                        it is the stand-on vessel
##   helm_turn_rate() -> float            how fast it swings round (rad/s)

const DECIDE_EVERY := 0.25
const HORIZON := 60.0
const STEP_T := 2.0
const SAMPLE_COUNT := int(HORIZON / STEP_T) + 1
const SCAN := 420.0
const REPLAN_EVERY := 8.0
# Headings tried either side of each course, and the speeds tried when no
# heading at full speed keeps clear.
const OFFSETS := [0.0, 0.14, -0.14, 0.28, -0.28, 0.45, -0.45, 0.65, -0.65, 0.9, -0.9]
const SLOWER := [0.55, 0.2, 0.0]
const ESCAPES := 12
# Clear water kept: from small boats and from ships (more ahead of their bows).
# Wildlife sets its own (Wildlife.Visit.keep).
const KEEP_SMALL := 18.0
const KEEP_SHIP := 42.0
const KEEP_AHEAD_OF_SHIP := 48.0
const KEEP_MOORED := 12.0  # from boats lying at a berth or at anchor
const WILDLIFE_RADIUS := 45.0
# As the give-way vessel it opens the pass wider (like MarineTraffic.CPA_KEEP)
# from anything under way, so it acts early rather than shaving past.
const GIVE_WAY_KEEP_SMALL := 30.0
const GIVE_WAY_KEEP_SHIP := 60.0
# A stand-on vessel only acts once a pass is this close and this soon.
const STAND_ON_KEEP := 6.0
const STAND_ON_SOON := 8.0
# Water kept under the keel.
const UNDER_KEEL := 0.9

var v: HelmVessel
var traffic: MarineTraffic
var big := false
var goal := Vector2.INF
var route := PackedVector2Array()
var wp := 0
var want_yaw := 0.0
var want_speed := 0.0
var give_way_to: Variant = null  # what it is keeping clear of now, if anything
var give_way_why := ""
var blocked_land := false  # its course is closed by land just ahead

var _timer := 0.0
var _replan := 0.0
var _last := 0.0
var _slow := 0.0  # how long it has been barely making way


func _init(vessel: HelmVessel, t: MarineTraffic, large := false) -> void:
	v = vessel
	traffic = t
	big = large
	_timer = t.rng.randf() * DECIDE_EVERY
	want_yaw = vessel.helm_yaw()
	_last = want_yaw


## Sets off for `p`. False if there is no way there.
func set_goal(p: Vector2, avoid: Array[Vector3] = []) -> bool:
	goal = p
	return _plan(avoid)


func distance_left() -> float:
	return v.pos2().distance_to(goal)


## Plans a new route to the goal round `avoid` (see NavGrid.find_path).
func replan(avoid: Array[Vector3] = []) -> bool:
	return _plan(avoid)


func _plan(avoid: Array[Vector3] = []) -> bool:
	_replan = REPLAN_EVERY
	var pts := traffic.nav.find_path(v.pos2(), goal, big, avoid)
	if pts.size() < 2:
		route = PackedVector2Array([v.pos2(), goal])
		wp = 1
		return false
	route = pts
	wp = 1
	return true


## Call every frame; re-decides every DECIDE_EVERY seconds.
func update(delta: float) -> void:
	_slow = _slow + delta if v.speed < 0.9 else 0.0
	_replan -= delta
	if _replan <= 0.0:
		_plan()
	_timer -= delta
	if _timer > 0.0:
		return
	_timer += DECIDE_EVERY
	_advance()
	_decide()


## The furthest point of the route in plain sight is where it heads.
func _advance() -> void:
	var p := v.pos2()
	var nav := traffic.nav
	while (
		wp < route.size() - 1
		and (p.distance_to(route[wp]) < 36.0 or nav.clear_line(p, route[wp + 1], big))
	):
		wp += 1
	if (
		wp < route.size() - 1
		and not nav.clear_line(p, route[wp], big)
		and _replan < REPLAN_EVERY - 2.0
	):
		_plan()


func aim() -> Vector2:
	return route[mini(wp, route.size() - 1)] if not route.is_empty() else goal


# --- Deciding ----------------------------------------------------------------


class Threat:
	var what: Variant
	var why := ""  # the rule that makes us keep clear, "" if stand-on
	var keep := 0.0
	var ahead_keep := 0.0  # extra kept clear ahead of its bow
	var moored := false  # Keep clear of a berthed or anchored stand-on vessel.
	var radius := 0.0
	var a := PackedVector2Array()  # its hull (or centre) at each sample time
	var b := PackedVector2Array()
	var fwd := PackedVector2Array()
	var centre := Vector2.ZERO  # a circle round every sample of its hull (a cheap clear-of test)
	var bound := 0.0

	var straight_direction := Vector2.ZERO
	var start := Vector2.ZERO
	var velocity := Vector2.ZERO
	var half_length := 0.0

	## Stand-on traffic only scores the first eight seconds of an encounter.
	func prediction_seconds() -> float:
		return STAND_ON_SOON if why.is_empty() and not moored else HORIZON

	func sample_moving(vessel: Vessel, position: Vector2, speed: float) -> void:
		var heading := vessel.heading2()
		var crabbing := vessel.crabbing()
		for k in int(prediction_seconds() / STEP_T) + 1:
			var d := speed * k * STEP_T
			var c := (
				position + straight_direction * d
				if straight_direction != Vector2.ZERO
				else vessel.ahead(d)
			)
			var f := heading
			if not crabbing:
				var before := maxf(d - 3.0, 0.0)
				var g: Vector2
				if straight_direction != Vector2.ZERO:
					g = (
						(position + straight_direction * (d + 3.0))
						- (position + straight_direction * before)
					)
				else:
					g = vessel.ahead(d + 3.0) - vessel.ahead(before)
				if g.length_squared() > 1e-6:
					var tangent := g.normalized()
					f = tangent * signf(tangent.dot(heading) + 1e-3)
			a.append(c - f * vessel.half_seg)
			b.append(c + f * vessel.half_seg)
			fwd.append(f)
		seal()

	func seal() -> void:
		var box := Rect2(a[0], Vector2.ZERO)
		for k in a.size():
			box = box.expand(a[k]).expand(b[k])
		centre = box.get_center()
		bound = box.size.length() * 0.5


func _decide() -> void:
	var p := v.pos2()
	var yaw := v.helm_yaw()
	var to := aim() - p
	var bearing := atan2(to.x, to.y) if to.length_squared() > 1e-4 else yaw
	var courses: Array = v.helm_courses(bearing)
	var my_r := v.hull_radius + v.half_seg * 0.5
	if (
		v is MarinaBoat
		and not big
		and traffic._clearance.native_current
		and traffic.hull_gap(v, p, v.heading2()) >= 6.0
	):
		var moving := _threats(p, traffic._clearance._working)
		if _compiled_course(p, yaw, courses, moving, my_r):
			return
	var threats := _threats(p)
	var best_cost := INF
	var best_yaw := yaw
	var best_speed := 0.0
	var best_threat: Threat = null
	var base_yaw: float = courses[0][0]
	var base_speed := v.helm_speed(base_yaw)
	var base_land := _land_cost(p, base_yaw, base_speed)
	blocked_land = base_land > 1.0
	var now_gap := traffic.hull_gap(v, p, v.heading2())
	# For a single preferred course, every alternative adds at least the
	# first offset's cost. A clear preferred course below that cost wins.
	if (
		v is MarinaBoat
		and courses.size() == 1
		and courses[0][1] == 0.0
		and base_land == 0.0
		and base_speed >= 1.2
		and absf(angle_difference(base_yaw, _last)) * 0.5 < absf(OFFSETS[1]) * 1.2
		and now_gap >= 6.0
		and _clear_cruise(p, yaw, base_yaw, base_speed, my_r, threats)
	):
		want_yaw = base_yaw
		want_speed = base_speed
		_last = base_yaw
		give_way_to = null
		give_way_why = ""
		return
	# Headings to weigh up: either side of each course it could steer, and (at a
	# price) every way round, so it can always turn away from trouble.
	var cands: Array = []
	for c in courses:
		for o: float in OFFSETS:
			cands.append([c[0] + o, c[1] + absf(o) * 1.2, o])
	for k in ESCAPES:
		var h := base_yaw + k * TAU / ESCAPES
		var o := angle_difference(base_yaw, h)
		if absf(o) > 1.0:
			cands.append([h, 2.0 + absf(o) * 0.5, o])
	# Nothing it could reach on any of them, whatever it does, needs weighing.
	var max_top := 0.0
	for c: Array in cands:
		max_top = maxf(max_top, v.helm_speed(c[0]))
	var near: Array[Threat] = []
	for t: Threat in threats:
		if p.distance_to(t.centre) <= max_top * HORIZON + _clear_of(t, my_r):
			near.append(t)
	threats = near
	# Hard up against another hull, it can only go where the hull check lets it
	# (MarineTraffic: no nearer than it is); and if that one is waiting for it to
	# get out of the way, sitting still settles nothing.
	var pinned := now_gap < 6.0
	var deadlock := (
		v.blocked_by_hull and is_instance_valid(v.blocker) and v.blocker.yielding.waits_for(v)
	)
	for round in 2:
		var factors := [1.0] if round == 0 else SLOWER
		for c: Array in cands:
			var h: float = c[0]
			var o: float = c[2]
			var turn_cost := absf(angle_difference(h, _last)) * 0.5
			# Terrain, traffic and slowing can only add to the course and turn cost.
			# A tie keeps the earlier heading, so skip its terrain and hull queries too.
			if c[1] + turn_cost >= best_cost:
				continue
			var top := v.helm_speed(h)
			var land := _land_cost(p, h, top)
			if pinned:
				var d := Vector2(sin(h), cos(h))
				if traffic.hull_gap(v, p + d * 3.0, d) < minf(0.9, now_gap) - 0.001:
					land += 20.0
			for f: float in factors:
				var sp := top * f
				var cost: float = c[1] + (1.0 - f) * 1.5 + land
				cost += turn_cost
				# Barely making way (in irons, say) is no way to get anywhere, and
				# the longer it goes on the more it is worth a big turn to get going.
				if sp < 1.2:
					cost += 1.5 + minf(_slow * 0.15, 4.0) + (6.0 if deadlock else 0.0)
				var worst := 0.0
				var worst_t: Threat = null
				for t: Threat in threats:
					# Remaining penalties can only add cost. Ties keep the first winner.
					if cost >= best_cost:
						break
					var pen := _pass_cost(p, yaw, h, sp, my_r, t)
					if t.why != "" and o > 0.0 and pen > 0.0:
						# Give-way turns go to starboard.
						pen += 0.6
					if pen > worst:
						worst = pen
						worst_t = t
					cost += pen
				if cost < best_cost:
					best_cost = cost
					best_yaw = h
					best_speed = sp
					best_threat = worst_t if worst > 0.0 else null
		# Slowing down is only worth trying if every full-speed heading leaves
		# someone too close.
		if best_threat == null:
			break
	want_yaw = best_yaw
	want_speed = best_speed
	_last = best_yaw
	# Who it is keeping clear of: whatever would be too close on the course it
	# wanted, if it has turned or slowed for it.
	give_way_to = null
	give_way_why = ""
	var changed := (
		absf(angle_difference(best_yaw, base_yaw)) > 0.1
		or best_speed < v.helm_speed(base_yaw) * 0.8
	)
	if changed:
		var worst := 0.0
		for t: Threat in threats:
			if t.why == "":
				continue
			var pen := _pass_cost(p, yaw, base_yaw, v.helm_speed(base_yaw), my_r, t)
			if pen > worst:
				worst = pen
				give_way_to = t.what
				give_way_why = t.why
	elif best_threat != null and best_threat.why != "":
		give_way_to = best_threat.what
		give_way_why = best_threat.why


func _compiled_course(
	p: Vector2, yaw: float, courses: Array, threats: Array[Threat], radius: float
) -> bool:
	if v.blocked_by_hull and is_instance_valid(v.blocker) and v.blocker.yielding.waits_for(v):
		return false
	var nav := traffic.nav
	var sea := nav.terrain
	var sail := v as Sailboat
	var using_wind := sail != null and not sail.motoring
	var speed := sail.cruise * sail._breeze() if using_wind else v.helm_speed(yaw)
	var config := PackedFloat64Array(
		[
			p.x,
			p.y,
			yaw,
			_last,
			_slow,
			radius,
			v.helm_turn_rate(),
			speed,
			traffic.sim.wind_yaw(),
			maxf(v.spec.half_length - 6, 0),
			-v.spec.draft - UNDER_KEEL,
			float(using_wind),
			sea.n,
			nav.n,
			sea.half_size,
			Terrain.CELL,
			nav.ext,
			NavGrid.CELL,
			courses.size(),
			threats.size(),
			v.get_instance_id()
		]
	)
	var geom := PackedVector2Array()
	for course: Array in courses:
		config.append(course[0])
		config.append(course[1])
	for t in threats:
		var straight := t.straight_direction != Vector2.ZERO
		var o := t.what as Vessel
		if straight and o.crabbing():
			return false
		config.append_array(
			PackedFloat64Array(
				[
					t.keep,
					t.ahead_keep,
					t.radius,
					t.bound,
					float(not t.why.is_empty()),
					float(t.moored),
					float(t.what is Ferry),
					-1 if straight else t.a.size(),
					maxf(o.speed, o.cruise * 0.4) if straight else 0.0,
					t.half_length,
					o.get_instance_id() if o else -1
				]
			)
		)
		geom.append(t.centre)
		if straight:
			geom.append(o.pos2())
			geom.append(t.straight_direction)
			geom.append(o.heading2())
		else:
			for k in t.a.size():
				geom.append(t.a[k])
				geom.append(t.b[k])
				geom.append(t.fwd[k])
	var choice := FleetKernel.steer(config, geom, sea.h_grid, nav.helm_water)
	if choice.is_empty():
		return false
	want_yaw = choice[0]
	want_speed = choice[1]
	_last = want_yaw
	blocked_land = bool(choice[3])
	var index := int(choice[2])
	give_way_to = threats[index].what if index >= 0 else null
	give_way_why = threats[index].why if index >= 0 else ""
	return true


func _clear_cruise(
	p: Vector2, yaw: float, course: float, speed: float, radius: float, threats: Array[Threat]
) -> bool:
	for threat in threats:
		if threat.what is Ferry or _pass_cost(p, yaw, course, speed, radius, threat) > 0.0:
			return false
	return true


## Everything near enough to matter, with where it will be at each sample time.
func _threats(p: Vector2, candidates: Array[Vessel] = []) -> Array[Threat]:
	var out: Array[Threat] = []
	if candidates.is_empty():
		candidates = traffic.helm_candidates(p, SCAN)
	for o in candidates:
		if o == v or not is_instance_valid(o):
			continue
		var reach := SCAN + o.half_seg + o.hull_radius
		var position := o.global_position
		if absf(position.x - p.x) > reach or absf(position.z - p.y) > reach:
			continue
		# (Working alongside a ship, it is no threat to it, nor it to the ship.)
		if (
			VesselYield.paired(v, o)
			and (v.road() == Vessel.Road.RESTRICTED or o.road() == Vessel.Road.RESTRICTED)
		):
			continue
		var q := Vector2(position.x, position.z)
		var t := Threat.new()
		t.what = o
		t.why = v.helm_role(o)
		var ship := o.half_seg > 18.0
		t.keep = KEEP_SHIP if ship else KEEP_SMALL
		t.ahead_keep = KEEP_AHEAD_OF_SHIP if ship and o.speed > 0.9 else 0.0
		t.radius = o.hull_radius
		if t.why != "" and o.wants_to_move():
			t.keep = GIVE_WAY_KEEP_SHIP if ship else GIVE_WAY_KEEP_SMALL
		if o.road() == Vessel.Road.MOORED:
			t.moored = true
			t.keep = KEEP_MOORED
		# One that wants to get going is reckoned to be about to, even if it is
		# stopped (waiting for this one to get out of its way, perhaps).
		var moving := o.wants_to_move()
		var osp := maxf(o.speed, o.cruise * 0.4)
		if not moving:
			var heading := o.heading2()
			t.a.append(q - heading * o.half_seg)
			t.b.append(q + heading * o.half_seg)
			t.fwd.append(heading)
			t.seal()
			out.append(t)
			continue
		t.straight_direction = o.straight_prediction_direction()
		if t.straight_direction == Vector2.ZERO:
			t.sample_moving(o, q, osp)
		else:
			# Every endpoint lies within half a hull length of this swept centre line.
			# Allow one centimetre for rounding at map coordinates.
			t.start = q
			t.velocity = t.straight_direction * osp
			t.half_length = o.half_seg
			var sweep := t.straight_direction * (osp * t.prediction_seconds())
			t.centre = q + sweep * 0.5
			t.bound = sweep.length() * 0.5 + o.half_seg + 0.01
		out.append(t)
	if traffic.sim.wildlife:
		for w: Wildlife.Visit in traffic.sim.wildlife.active_visits():
			var keep := w.keep()
			var q := Vector2(w.pos.x, w.pos.z)
			if keep <= 0.0 or q.distance_to(p) > SCAN + keep:
				continue
			var t := Threat.new()
			t.what = w
			t.why = v.helm_role(w)
			t.keep = keep
			t.radius = WILDLIFE_RADIUS
			var f := Vector2(sin(w.heading), cos(w.heading))
			for k in SAMPLE_COUNT:
				var c := q + f * w.speed * k * STEP_T
				t.a.append(c)
				t.b.append(c)
				t.fwd.append(f)
			t.seal()
			out.append(t)
	return out


## Penalty for passing `t` on heading `h` at `sp` (0 if it keeps well clear).
## Turning takes time, so it reckons on holding its present heading for the first
## part of the turn.
func _pass_cost(p: Vector2, yaw: float, h: float, sp: float, my_r: float, t: Threat) -> float:
	var turn_t := absf(angle_difference(yaw, h)) / v.helm_turn_rate()
	var d0 := Vector2(sin(yaw), cos(yaw))
	var d1 := Vector2(sin(h), cos(h))
	var stand_on := t.why == ""
	# Every pose it reckons on lies along the two legs below; a threat that stays
	# further than any keep from both legs costs nothing (most boats in a marina).
	var early_end := p + d0 * sp * minf(HORIZON, turn_t * 0.5)
	var clear := _clear_of(t, my_r)
	if (
		(
			Geometry2D.get_closest_point_to_segment(t.centre, p, early_end).distance_to(t.centre)
			> clear
		)
		and (
			(
				Geometry2D
				. get_closest_point_to_segment(t.centre, early_end, early_end + d1 * sp * HORIZON)
				. distance_to(t.centre)
			)
			> clear
		)
	):
		return 0.0
	if t.straight_direction != Vector2.ZERO:
		# Measure the two helms in relative coordinates. Their paths may cross
		# in space at different times without either hull ever getting near.
		var horizon := t.prediction_seconds()
		var early_time := minf(turn_t * 0.5, horizon)
		var start := p - t.start
		var corner := start + (d0 * sp - t.velocity) * early_time
		var end := corner + (d1 * sp - t.velocity) * (horizon - early_time)
		var keep := STAND_ON_KEEP if stand_on else t.keep + t.ahead_keep
		var limit := my_r + t.radius + t.half_length + keep + 0.05
		if (
			(
				(
					Geometry2D
					. get_closest_point_to_segment(Vector2.ZERO, start, corner)
					. length_squared()
				)
				> limit * limit
			)
			and (
				Geometry2D.get_closest_point_to_segment(Vector2.ZERO, corner, end).length_squared()
				> limit * limit
			)
		):
			return 0.0
	if t.a.is_empty():
		var vessel := t.what as Vessel
		t.sample_moving(vessel, vessel.pos2(), maxf(vessel.speed, vessel.cruise * 0.4))
	var worst := 0.0
	var total := 0.0
	# (Now is the same whichever way it turns, so it doesn't count towards the
	# worst; the average still rewards getting further away when already close.)
	# A stationary target has one hull while our own boat keeps moving.
	var last_pose := t.a.size() - 1
	for k in SAMPLE_COUNT:
		var pose := mini(k, last_pose)
		var time := k * STEP_T
		if stand_on and time > STAND_ON_SOON and not t.moored:
			break
		var early := minf(time, turn_t * 0.5)
		var me := p + d0 * sp * early + d1 * sp * (time - early)
		var cp := Geometry2D.get_closest_point_to_segment(me, t.a[pose], t.b[pose])
		var gap := me.distance_to(cp) - t.radius - my_r
		var keep := STAND_ON_KEEP if stand_on and not t.moored else t.keep
		# Crossing ahead of a ship under way needs a lot more room than astern.
		if not stand_on and t.ahead_keep > 0.0 and (me - t.b[pose]).dot(t.fwd[pose]) > -2.0:
			keep += t.ahead_keep
		if gap < keep:
			var urgency := 1.6 - time / HORIZON
			var pen := (keep - gap) / keep * urgency * 6.0
			total += pen
			if k > 0:
				worst = maxf(worst, pen)
	return worst + total / SAMPLE_COUNT


## Further than this from every pose it reckons on, `t` costs nothing.
static func _clear_of(t: Threat, my_r: float) -> float:
	return t.bound + t.radius + my_r + maxf(t.keep, STAND_ON_KEEP) + t.ahead_keep


## How much land (or the edge of the map) closes the way ahead on heading `h`.
func _land_cost(p: Vector2, h: float, sp: float) -> float:
	var d := Vector2(sin(h), cos(h))
	var look := 30.0 + maxf(sp, 3.0) * 7.0
	var nav := traffic.nav
	var here := nav.cell(p)
	# (Its routes may run a little way off the edge of the map, round an island.)
	var bound := traffic.nav.ext - NavGrid.CELL * 2.0
	# Measured from just behind the bow, however long the hull.
	var lead := maxf(v.spec.half_length - 6.0, 0.0)
	var shoal := -v.spec.draft - UNDER_KEEL
	var s := 6.0
	while s <= look:
		var q := p + d * (s + lead)
		var blocked := absf(q.x) > bound or absf(q.y) > bound
		if not blocked and nav.cell(q) != here:
			blocked = not nav.open_at(q, big)
		# Rocks and shoals too small for the grid to see.
		if not blocked:
			blocked = nav.terrain.height_at(q.x, q.y) > shoal
		if blocked:
			# Right ahead, it's out of the question.
			return 4.0 * (1.0 - s / (look + 9.0)) + 0.5 + (30.0 if s <= 18.0 else 0.0)
		s += 6.0
	return 0.0
