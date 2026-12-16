extends SceneTree
## The nightly sample stays small. Pass -- --all-sites for every authored
## layout and seed with actual schedules, including newly opened docks.
const Layouts = preload("res://tests/support/plaza_layouts.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
const Canopy = preload("res://tests/support/plaza_headroom.gd")
const Apron = preload("res://scripts/sim/terminal_apron.gd")
var canopy := Canopy.new()
var exits := 0
var context := ""
var runs := 0
var failed := 0
var rear := INF
var shifted := 0
var frame := Node3D.new()


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	root.add_child(frame)
	_check_coverage_control()
	# The far end rises above the obstruction, but only the low end passes below it.
	var tilt := Transform3D(Basis(Vector3.RIGHT, -PI / 6), Vector3.ZERO)
	var tilted := AABB(Vector3.ZERO, Vector3(2, 2, 8))
	var beam := AABB(Vector3(0, 3, 0), Vector3(2, 0, 1))
	var gap := Canopy.headroom(tilt, tilted, beam)
	var span := AABB(Vector3(0, 4.9, 0), Vector3(5, 0, 7))
	var truck := AABB(Vector3(1, 0, -1), Vector3(2, 5, 8))
	if (
		gap <= 0
		or not is_finite(gap)
		or not is_equal_approx(Canopy.headroom(Transform3D.IDENTITY, truck, span), -.1)
		or is_finite(
			Canopy.headroom(Transform3D.IDENTITY, truck, AABB(Vector3(4, 4.9, 0), span.size))
		)
	):
		push_error("Overhead obstruction control failed")
		failed += 1
	var sites := 0
	var full := "--all-sites" in OS.get_cmdline_user_args()
	var sample: Array[String] = ["123", "777", "121", "32395", "7"]
	for label in Layouts.LAYOUTS if full else sample:
		var generator := MapGenerator.new()
		var region := Layouts.region(label, generator)
		await TownOpening.prepare_without_scenery(region, generator.terrain)
		var sim: Simulation
		if full:
			sim = Simulation.new(VehicleFactory.create, false, false)
			root.add_child(sim)
			await sim.setup(region, generator.terrain, Layouts.scenario(label))
		for town in region.dock_towns():
			if not full and not _sample_site(label, town.name):
				continue
			sites += 1
			var dests: Array[int] = []
			if full:
				var live: Terminal = sim.terminals.get(town.id)
				if not live:
					live = sim.open_terminal(town)
				if not live:
					push_error("Missing terminal: " + label + "/" + town.name)
					failed += 1
					continue
				dests = live.lane_keys()
			else:
				dests = town.route_ids()
			_sweep_site(town, label, dests)
		if sim:
			sim.free()
		print("DONE ", label, " ", sites, " failures ", failed)
		await process_frame
	frame.free()
	print("SWEEPS ", runs, " failures ", failed, " rear ", rear)
	var covered := sites == 173 and runs == 15800 if full else sites == 11 and runs == 2080
	print("Overhead samples ", canopy.samples, " minimum ", canopy.minimum, " ", canopy.closest)
	print("Outbound sweeps ", exits)
	var passed := (
		exits == (14720 if full else 2080)
		and is_finite(canopy.minimum)
		and canopy.minimum > 0
		and failed == 0
		and rear >= 0
		and is_finite(rear)
		and covered
		and shifted > 0
	)
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func _sample_site(label: String, town: String) -> bool:
	if label == "7":
		return town == "Fox Island"
	return town in ["Bramble Bay", "Driftwood", "Madrona", "Westcove", "Northpoint"]


## Empty copies keep a prefilled queue from rejecting a legal assignment.
func _sweep_site(town: MapData.Town, label: String, dests: Array[int]) -> void:
	var term := Terminal.new()
	term.town = town
	term.transform = town.terminal_xform()
	frame.add_child(term)
	term.build_lanes(dests)
	audit(term, label)
	if term.site_lanes.is_empty() and term.can_stage_construction():
		for i in town.construction_staging_lanes:
			term.staging_lanes.append(term.lanes[term.lane_keys()[0]][i])
		audit(term, label)
	# Force a reader change by temporarily closing the aligned lane.
	# This supplements the construction crew's actual outer-lane closures.
	term.staging_lanes.clear()
	if town.name == "Bramble Bay" and label == "123":
		for v in Plan.service_gates(term.lanes.values(), []):
			term.staging_lanes.append(term.lane_at_offset(v))
		shifted += 1
		audit(term, label)
	term.free()


## Counting sweeps alone misses a duplicated reader replacing another turn.
func _coverage_error(plan: Plan, turns: Array[Plan.Movement], square: bool) -> String:
	var arms := plan.setbacks.keys()
	if square:
		arms.append(-1)
	var expected := {}
	for arm in arms:
		for booth in range(Plan.EXIT, plan.gates.size()):
			expected[Vector2i(arm, booth)] = true
	for turn in turns:
		var pair := Vector2i(turn.street, turn.booth)
		if turn.line.size() < 2 or not expected.erase(pair):
			return "Invalid or duplicate arm/booth %s" % pair
	if not expected.is_empty():
		return "Missing arm/booth %s" % [expected.keys()]
	return ""


func _check_coverage_control() -> void:
	var plan := Plan.new()
	plan.setbacks[4] = Plan.SETBACK
	var line := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
	for booth in range(Plan.EXIT, plan.gates.size()):
		plan.movements.append(Plan.Movement.new(4, booth, line))
	if not _coverage_error(plan, plan.movements, false).is_empty():
		failed += 1
	plan.movements[0] = plan.movements[1]
	if _coverage_error(plan, plan.movements, false).is_empty():
		push_error("A duplicate arrival replaced an exit")
		failed += 1


func audit(term: Terminal, key: String) -> void:
	var groups := term.lanes.values()
	var plan := Plan.new()
	plan.build_for_town(term.town, Plan.service_gates(groups, term.staging_lanes))
	if (
		plan.movements.is_empty()
		or plan.gates.size() != groups.size()
		or not plan.short_arms.is_empty()
	):
		print("MISSING ", key, " ", term.town.name, " ", plan.gates, " ", groups.size())
		failed += 1
		return
	var turns: Array[Plan.Movement] = plan.movements.duplicate()
	var square := plan.square_only
	# A planned street may exist before the first frontage opens.
	if not square:
		for source in Drives.branches_for(term.town):
			if source.size() == 1:
				square = true
				turns.append_array(plan.turns(source))
				break
	var problem := _coverage_error(plan, turns, square)
	if not problem.is_empty():
		push_error("%s/%s: %s" % [key, term.town.name, problem])
		failed += 1
		return
	if not canopy.prepare(term.town, plan):
		push_error("Missing or misplaced overhead signs at " + key + "/" + term.town.name)
		failed += 1
		return
	var original := term.town.plaza
	term.town.plaza = plan
	var start := runs
	var misses := failed
	for m in turns:
		if m.booth == Plan.EXIT:
			_sweep_exit(term, plan, m, key)
			continue
		context = "%s/%s arm %s gate %s" % [key, term.town.name, m.street, m.booth]
		var lane := term.lane_at_offset(plan.gates[m.booth])
		if lane == null or lane in term.staging_lanes:
			failed += 1
			continue
		for cab in VehicleSpec.TRACTORS:
			for tow in VehicleSpec.TRAILERS:
				var car := VehicleFactory.from_parts(true, cab, 0, tow, 0)
				car.road_traffic.fit_wheels = canopy.grounding.fit
				frame.add_child(car)
				var path := m.line.duplicate()
				var h: Vector3 = (path[1] - path[0]).normalized()
				car.rotation.y = atan2(h.x, h.z)
				var choice := Choice.new(plan.gates)
				for group: Array in groups:
					if lane in group:
						choice.consider(
							group,
							term.staging_lanes,
							term.slots_per_lane,
							car.slots,
							true,
							h.dot(term.town.lateral()),
							m.booth
						)
				if choice.gate != m.booth or choice.lane != lane:
					failed += 1
					car.free()
					continue
				choice.finish_path(path, term, true)
				path = plan.place_square_arrival(path, car.length, car.center_offset)
				car.position = path[0]
				car.straighten()
				if m.street == -1:
					rear = minf(rear, (plan.square_frame * car.tail_position()).z)
				var before := canopy.samples
				car.drive(path)
				car.entering_lot = true
				canopy.measure(car, context)
				var setback := Apron.head_margin(term, lane)
				var mouth := (
					plan.depth
					+ Layout.LANE_HEAD
					- Layout.LOT_BACK
					- setback
					- (Layout.slots_per_lane() - 1) * Apron.queue_pitch(term, setback)
					- Layout.SLOT * .5
				)
				var danger := drive(car, plan, lane.v, mouth)
				var target := term.queue_position(
					Apron.queue_lateral(term, lane.v),
					Layout.slots_per_lane() - car.slots,
					car,
					setback
				)
				car.park_in_lane(target, atan2(term.town.dock_dir.x, term.town.dock_dir.z))
				danger = maxf(danger, drive(car, plan, lane.v, mouth))
				var seen := canopy.samples - before
				if seen.x == 0 or seen.y == 0:
					push_error(
						"Missing cab or trailer passage %s %s %s %s" % [context, cab, tow, seen]
					)
					failed += 1
				if danger > 0:
					if failed == misses:
						print(
							"FIRST ",
							key,
							" ",
							term.town.name,
							" ",
							m.street,
							" ",
							lane.v,
							" ",
							cab,
							" ",
							tow,
							" ",
							danger
						)
					failed += 1
				car.free()
				runs += 1
	term.town.plaza = original
	print(
		"SITE ",
		key,
		" ",
		term.town.name,
		" staging ",
		term.staging_lanes.size(),
		" gates ",
		plan.gates,
		" cases ",
		runs - start,
		" failed ",
		failed - misses
	)


func drive(car: Vehicle, plan: RefCounted, lane: float, mouth: float) -> float:
	var worst := 0.0
	while not car.path.is_empty():
		car.advance_service(.016666667)
		canopy.measure(car, context)
		for i in 2:
			var pose: Transform3D = (
				plan.square_frame * (car.transform if i == 0 else car.trailer_xform())
			)
			var size: Vector3 = (
				VehicleData.VARIANTS[car.model if i == 0 else car.trailer_model].size
			)
			worst = maxf(worst, overlap(pose, size, mouth, lane))
	return worst


## Clip each body edge to the queue mouth. A trailer can straddle the
## boundary even when the corners ahead of the line are inside the lane.
func overlap(pose: Transform3D, size: Vector3, mouth: float, lane: float) -> float:
	var x := pose.basis.x * size.x * .5
	var z := pose.basis.z * size.z * .5
	var c := pose.origin
	var prev := c - x + z
	var worst := 0.0
	for pt: Vector3 in [c - x - z, c + x - z, c + x + z, c - x + z]:
		if pt.z >= mouth:
			worst = maxf(worst, absf(pt.x - lane))
		if (pt.z >= mouth) != (prev.z >= mouth):
			var cut := lerpf(prev.x, pt.x, (mouth - prev.z) / (pt.z - prev.z))
			worst = maxf(worst, absf(cut - lane))
		prev = pt
	return worst - Layout.LANE_WIDTH * .5


func _sweep_exit(term: Terminal, plan: Plan, movement: Plan.Movement, key: String) -> void:
	for i in term.town.slips.size():
		if term.town.slips[i].tie_up or term.town.slips[i].building:
			continue
		var path := PackedVector3Array()
		Apron.append_exit(term, path, term.town.slip_offset(i), true, movement.line, plan)
		context = "%s/%s arm %d slip %d" % [key, term.town.name, movement.street, i]
		var heading := (path[1] - path[0]).normalized()
		for cab in VehicleSpec.TRACTORS:
			for tow in VehicleSpec.TRAILERS:
				var car := VehicleFactory.from_parts(true, cab, 0, tow, 0)
				car.road_traffic.fit_wheels = canopy.grounding.fit
				frame.add_child(car)
				car.position = path[0]
				car.rotation.y = atan2(heading.x, heading.z)
				car.straighten()
				car.drive(path, car.finish_road_exit)
				var before := canopy.samples
				while not car.path.is_empty():
					car.advance_service(1.0 / 60.0)
					canopy.measure(car, context)
				var seen := canopy.samples - before
				if seen.x == 0 or seen.y == 0:
					push_error("Missing outbound passage %s %s %s" % [context, cab, tow])
					failed += 1
				car.free()
				exits += 1
