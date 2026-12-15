extends SceneTree
## The nightly sample stays small. Pass -- --all-sites for every authored
## layout and seed with actual schedules, including newly opened docks.
const Layouts = preload("res://tests/support/plaza_layouts.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Choice = preload("res://scripts/sim/plaza_attendant.gd")
var runs := 0
var failed := 0
var rear := INF
## Back edge of the last reserved vehicle slot in a full queue.
var queue_start := Layout.LANE_HEAD - Layout.LOT_BACK - (Layout.slots_per_lane() - .5) * Layout.SLOT
var shifted := 0
var frame := Node3D.new()


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	root.add_child(frame)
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
	var covered := sites == 173 if full else runs == 2080
	var passed := failed == 0 and rear >= 0 and is_finite(rear) and covered and shifted > 0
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
	var start := runs
	var misses := failed
	for m in plan.movements:
		if m.booth < 0:
			continue
		var lane := term.lane_at_offset(plan.gates[m.booth])
		if lane == null or lane in term.staging_lanes:
			failed += 1
			continue
		for cab in VehicleSpec.TRACTORS:
			for tow in VehicleSpec.TRAILERS:
				var car := Vehicle.new()
				car.setup(VehicleSpec.from_parts(true, cab, tow), Node3D.new(), Node3D.new())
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
				if plan.square_only:
					rear = minf(rear, (plan.square_frame * car.tail_position()).z)
				car.drive(path)
				var danger := drive(car, plan, lane.v)
				var target := term.queue_position(lane.v, Layout.slots_per_lane() - car.slots, car)
				car.park_in_lane(target, atan2(term.town.dock_dir.x, term.town.dock_dir.z))
				danger = maxf(danger, drive(car, plan, lane.v))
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


func drive(car: Vehicle, plan: RefCounted, lane: float) -> float:
	var worst := 0.0
	while not car.path.is_empty():
		car.advance_service(.016666667)
		for i in 2:
			var pose: Transform3D = (
				plan.square_frame * (car.transform if i == 0 else car.trailer_xform())
			)
			var size: Vector3 = (
				VehicleData.VARIANTS[car.model if i == 0 else car.trailer_model].size
			)
			worst = maxf(worst, overlap(pose, size, plan.depth + queue_start, lane))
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
