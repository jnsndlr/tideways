extends SceneTree
## Headless check for vehicles driving into each other: runs a map at 4x and counts
## pairs of vehicles (bumper-to-tail capsules a car wide) that overlap, printing a NEW
## line for each model pair, consecutive contacts for actual vehicles, and any vehicle
## held still for 150 checks. Add --mesh-contacts to probe rendered surfaces.
## With --seed=123 use --junction-windows for selected intervals or --junction-all for all frames.
## Add --junction-sweep --interpolated-contacts to sample moving meshes inside each interval.
## Use --road-sweep for a strict check of additional contacts between clear endpoints.
## Use --road-inventory to compare known default sweep hits in check_road_sweeps.py.
## Add --road-scan to report every-frame contacts outside and inside terminal approaches.
## Add --boarding-contacts to require clear boarding turns against moving and parked traffic.
## Add --deck-contacts to check moving vehicles against parked bodies on every service tick.
## Add --booth-contacts to inspect rigid inbound crossings every frame.
##
##   python3 tools/check_road_traffic.py -- --seed=123 --frames=6000

const ContactSamples := preload("res://tests/traffic/vehicle_contact_samples.gd")
const Windows = preload("res://tests/traffic/junction_windows.gd")
const HALF_W := 0.9

const RoadScan = preload("res://tests/traffic/road_contact_scan.gd")
var entries := preload("res://tests/traffic/road_entry_scan.gd").new()
var roads: RoadScan
var windows: Windows
var lumber: Windows
var main: Node
var frames := 0
var max_frames := 6000
var pairs := {}
var proximity := ContactSamples.new()
var surfaces := ContactSamples.new()
var check_surfaces := false
var check_boarding := false
var boarding_samples := 0
var boarding_hits := 0
var deck_samples := [0, 0]
var deck_contacts := 0
var check_booths := false
var booth_contacts := 0
var worst := 0.0
var vehicles_seen := 0
var _last_pos := {}
var _still := {}
var stalls := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var inventory := "--road-inventory" in args
	var sweep := "--road-sweep" in args
	if inventory and not _default_inventory(args):
		push_error("Use inventory only on default roads, separate from strict sweeps")
		quit(1)
		return
	if sweep or inventory or "--road-scan" in args:
		roads = RoadScan.new()
		roads.sweep = sweep or inventory
		roads.inventory = inventory
	check_boarding = "--boarding-contacts" in OS.get_cmdline_user_args()
	check_booths = "--booth-contacts" in OS.get_cmdline_user_args()
	check_surfaces = "--mesh-contacts" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--frames="):
			max_frames = int(a.substr(9))
	var continuous := "--junction-all" in OS.get_cmdline_user_args()
	if continuous or "--junction-windows" in OS.get_cmdline_user_args():
		if "--seed=123" not in OS.get_cmdline_user_args() or max_frames < 5280:
			push_error("Junction checks require seed 123 and at least 5280 frames")
			quit(1)
			return
		windows = Windows.new(max_frames if continuous else 0)
		if "--terminal-pair" in OS.get_cmdline_user_args():
			lumber = Windows.new(Windows.LUMBER_END, Windows.LUMBER_START, Windows.LUMBER)
	var interpolate := "--interpolated-contacts" in OS.get_cmdline_user_args()
	if interpolate or "--junction-sweep" in OS.get_cmdline_user_args():
		if not windows:
			push_error("Choose junction windows or all frames for sweeps")
			quit(1)
			return
		windows.sweep = Windows.Sweep.new()
		windows.sweep.check_meshes = interpolate
	var opening := "--opening" in OS.get_cmdline_user_args()
	var scene_path := "res://scenes/main_map.tscn" if opening else "res://scenes/sandbox.tscn"
	var scene := load(scene_path) as PackedScene
	if scene == null:
		push_error("Could not load the traffic sandbox.")
		quit(1)
		return
	main = scene.instantiate()
	if main == null:
		push_error("Could not instantiate the traffic sandbox.")
		quit(1)
		return
	root.add_child(main)
	if "--deck-contacts" in OS.get_cmdline_user_args():
		physics_frame.connect(_check_decks)


static func _default_inventory(args: PackedStringArray) -> bool:
	for arg in args:
		if (
			arg not in ["--verify", "--road-inventory", "--opening", "--frames=6000"]
			and not arg.begins_with("--seed=")
		):
			return false
	return true


func _collect(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Vehicle:
			# A reservation has no road footprint until the rig enters.
			if c.pending_entry:
				if c.visible or c in main.sim.moving_vehicles or c.path.is_empty():
					push_error("Deferred truck visible, indexed or missing its route")
					quit(1)
				continue
			out.append(c)
		elif c is Node3D:
			_collect(c, out)


func _process(_delta: float) -> bool:
	if frames == 0 and (main == null or main.get("sim") == null):
		push_error("Traffic sandbox initialization failed before the first frame.")
		quit(1)
		return false
	frames += 1
	entries.inspect(main.sim)
	if frames == 1 and roads:
		roads.seed_id = main.map.map_seed
		roads.towns = main.map.terminal_towns()
		print(
			"ROAD_LAYOUT|",
			main.map.map_seed,
			"|",
			"opening" if "--opening" in OS.get_cmdline_user_args() else "sandbox"
		)
	if frames == 5:
		Engine.time_scale = 4.0
	if roads:
		roads.inspect(main.sim.traffic)
	if windows:
		windows.inspect(frames, main.sim.moving_vehicles)
	if lumber:
		lumber.inspect(frames, main.sim.moving_vehicles)
	if check_boarding:
		_check_boarding()
	if frames >= max_frames:
		var ledger: CompanyLedger = main.sim.ledger
		var trips: Array[int] = []
		for ferry: Ferry in main.sim.ferries:
			trips.append(ferry.trips)
		print(
			"Trips, vehicles, walk-ons, fares: ",
			[trips, ledger.cars_total, ledger.passengers_total, ledger.revenue_total]
		)
		if check_booths:
			print("Rigid booth contact frames ", booth_contacts)
		entries.report()
		if not _coverage_ok():
			quit(1)
			return false
		print("stalls %d" % stalls)
		print(
			(
				"vehicles max %d, overlapping pairs %d, pair-frames %d, worst depth %.2f"
				% [vehicles_seen, pairs.size(), proximity.observations, worst]
			)
		)
		var lasting := 0
		for p in pairs.keys():
			if pairs[p] >= 4:
				lasting += 1
				print("  ", p, " x", pairs[p])
		print("model-pair labels with >= 4 observations %d" % lasting)
		_report_episodes("proximity", proximity)
		if check_surfaces:
			_report_episodes("mesh surface", surfaces)
		if "--verify" in OS.get_cmdline_user_args():
			if stalls > 0 or entries.stalls > 0 or vehicles_seen == 0:
				push_error("Expected traffic to run without stalled vehicles")
				quit(1)
				return false
			print("TEST PASSED")
		return true
	if check_booths:
		_check_booths()
	if frames % 5 != 0:
		return false
	proximity.begin_sample()
	if check_surfaces:
		surfaces.begin_sample()
	var vs: Array = []
	_collect(main.sim, vs)
	vehicles_seen = maxi(vehicles_seen, vs.size())
	for v: Vehicle in main.sim.moving_vehicles:
		var p := v.global_position
		if _last_pos.has(v) and p.distance_to(_last_pos[v]) < 0.01 and v.delay <= 0.0:
			_still[v] = _still.get(v, 0) + 1
			if _still[v] == 150:
				stalls += 1
				var why := ""
				for o: Vehicle in main.sim.moving_vehicles:
					if o != v and v._room_to(o) < 0.5:
						why += (
							" %s(%s leader=%s d=%.1f fwd·=%.2f)"
							% [
								o.model,
								o.global_position,
								o == v.leader,
								o.global_position.distance_to(p),
								o._g_fwd.dot(v._g_fwd)
							]
						)
				print("STALL %s at %s path %d blocked by:%s" % [v.model, p, v.path.size(), why])
		else:
			_still[v] = 0
		_last_pos[v] = p
	var seg := []
	for v: Vehicle in vs:
		var f := v._front()
		var t := v.tail_position()
		# (Pulled in by the half-width at each end: the capsule then ends at the bumpers.)
		var a := Vector2(f.x, f.z)
		var b := Vector2(t.x, t.z)
		var d := (b - a).normalized() * HALF_W
		seg.append([a + d, b - d, (f.y + t.y) * 0.5])
	for i in vs.size():
		for j in range(i + 1, vs.size()):
			if absf(seg[i][2] - seg[j][2]) > 1.5:
				continue
			if seg[i][0].distance_to(seg[j][0]) > 60.0:
				continue
			var cp := Geometry2D.get_closest_points_between_segments(
				seg[i][0], seg[i][1], seg[j][0], seg[j][1]
			)
			var d: float = cp[0].distance_to(cp[1])
			if d < 2.0 * HALF_W:
				var a: Vehicle = vs[i]
				var b: Vehicle = vs[j]
				var a_motion := "m" if a.is_physics_processing() else "p"
				var b_motion := "m" if b.is_physics_processing() else "p"
				var key := "%s(%s)/%s(%s)" % [a.model, a_motion, b.model, b_motion]
				if not pairs.has(key):
					var rel := Vector2(
						b.global_position.x - a.global_position.x,
						b.global_position.z - a.global_position.z
					)
					var fa := (
						Vector2(a.global_transform.basis.z.x, a.global_transform.basis.z.z)
						. normalized()
					)
					print(
						(
							"NEW %s  in %s/%s  along %.1f lat %.1f  len %.1f/%.1f  slots %d/%d  leader %s  path %d/%d"
							% [
								key,
								a.get_parent().name,
								b.get_parent().name,
								rel.dot(fa),
								rel.cross(fa),
								a.length,
								b.length,
								a.slots,
								b.slots,
								a.leader == b or b.leader == a,
								a.path.size(),
								b.path.size()
							]
						)
					)
				pairs[key] = pairs.get(key, 0) + 1
				var a_id := a.get_instance_id()
				var b_id := b.get_instance_id()
				if proximity.record(a_id, b_id) == ContactSamples.LASTING:
					print("SUSTAINED frame %d %s ids %d/%d" % [frames, key, a_id, b_id])
				if check_surfaces:
					var hit := ContactSamples.surfaces_intersect(a, b)
					if hit:
						surfaces.record(a_id, b_id)
					print(
						"SURFACES frame %d %s ids %d/%d contact %s" % [frames, key, a_id, b_id, hit]
					)
				worst = maxf(worst, 2.0 * HALF_W - d)
	return false


func _report_episodes(label: String, samples: ContactSamples) -> void:
	print(
		(
			"%s observations %d, episodes >= %d consecutive samples %d, longest %d"
			% [
				label,
				samples.observations,
				ContactSamples.LASTING,
				samples.lasting_episodes,
				samples.longest
			]
		)
	)


func _coverage_ok() -> bool:
	if roads and not roads.report(max_frames):
		push_error("Incomplete road scan or unexpected between-frame contact")
		return false
	# The ordinary map is compared to its recorded contacts by the CI runner.
	# All paired checks require zero contacts, including outside the scheduled windows.
	var paired := "--terminal-pair" in OS.get_cmdline_user_args()
	if paired and check_booths and booth_contacts > 0:
		push_error("Expected clear paired terminal booths")
		return false
	if not _junctions_clear(paired):
		return false
	if check_boarding:
		print("Boarding vehicle-frames ", boarding_samples, ", contacts ", boarding_hits)
		if boarding_hits > 0 or boarding_samples == 0:
			push_error("Expected active boarding without vehicle contacts")
			return false
	return _deck_coverage_ok()


func _junctions_clear(paired: bool) -> bool:
	if windows:
		print("Junction frames ", windows.frames, ", contacts ", windows.observations)
		if not windows.covered():
			push_error("Incomplete junction windows or missing site traffic")
			return false
		if not windows.sweep_covered():
			push_error("Incomplete swept coverage")
			return false
		if windows.sweep and windows.sweep.check_meshes:
			print("Interpolated part contacts ", windows.sweep.contacts)
			if windows.sweep.contacts > 0:
				return false
		if paired and windows.observations > 0:
			push_error("Expected clear paired terminal junctions")
			return false
	if lumber:
		print("Lumber Bay frames ", lumber.frames, ", contacts ", lumber.observations)
		if not lumber.covered() or not lumber.crossing_active or lumber.observations > 0:
			push_error("Expected active, clear Lumber Bay exit")
			return false
	return true


func _deck_coverage_ok() -> bool:
	if physics_frame.is_connected(_check_decks):
		print("Deck pairs boarding / leaving ", deck_samples, ", contacts ", deck_contacts)
		if deck_samples.has(0) or deck_contacts > 0:
			push_error("Expected clear deck traffic in both directions")
			return false
	return true


## The five-frame sampling interval can skip a whole booth crossing. Check actual
## meshes here independently of the bumper corridor used to decide when to wait.
func _check_booths() -> void:
	for crossing: Vehicle in main.sim.moving_vehicles:
		if not crossing.entering_lot or crossing.trailer or crossing.path.size() != 1:
			continue
		for car: Vehicle in main.sim.moving_vehicles:
			if not car.entering_lot or car.path.size() < 2 or car.leader == crossing:
				continue
			if car.global_position.distance_squared_to(crossing.global_position) > 60.0 * 60.0:
				continue
			var heading := car.global_transform.basis.z.normalized()
			if heading.dot(crossing.global_transform.basis.z.normalized()) >= Vehicle.SAME_WAY:
				continue
			if ContactSamples.surfaces_intersect(car, crossing):
				booth_contacts += 1
				var pair := "%s / %s" % [car.model, crossing.model]
				print("BOOTH ", frames, " ", pair, " at ", car.global_position)


func _check_boarding() -> void:
	for car: Vehicle in main.sim.moving_vehicles:
		for term: Terminal in main.sim.terminals.values():
			if term.boarding_lane_for(car) == null:
				continue
			boarding_samples += 1
			for other: Vehicle in main.sim.traffic.get_children():
				if other == car:
					continue
				if car.global_position.distance_squared_to(other.global_position) > 36.0 * 36.0:
					continue
				if ContactSamples.surfaces_intersect(car, other):
					boarding_hits += 1
					print("BOARD ", frames, " ", term.town.name, " ", car.model, " / ", other.model)
			break


## Boarding cars can brush a parked one for a frame on most maps, before and after
## TID-573. Seed 123's ordinary run has this one. Any other contact there fails.
func _known_deck_contact(contact: String) -> bool:
	var arguments := OS.get_cmdline_user_args()
	return (
		contact == "5266 Tidewater truck_box / truck_step"
		and "--seed=123" in arguments
		and not "--terminal-pair" in arguments
	)


## Read the previous completed service step before the next physics callbacks.
## Parked vehicles belong to the ferry, outside sim.traffic.
func _check_decks() -> void:
	if FerryServiceClock.step_seconds <= 0.0:
		return
	for ferry: Ferry in main.sim.ferries:
		if ferry.state not in [FerryVoyage.State.LOADING, FerryVoyage.State.UNLOADING]:
			continue
		var parked: Array[Vehicle] = []
		for child in ferry.get_children():
			if child is Vehicle:
				parked.append(child)
		for car: Vehicle in main.sim.moving_vehicles:
			var leaving := car.is_leaving_terminal()
			if not leaving and not ferry.deck.occupants.has(car.get_instance_id()):
				continue
			for other in parked:
				var reach := car.length + other.length
				if car.global_position.distance_squared_to(other.global_position) > reach * reach:
					continue
				deck_samples[int(leaving)] += 1
				if ContactSamples.surfaces_intersect(car, other):
					var contact := "%d %s %s / %s" % [frames, ferry.name, car.model, other.model]
					print("Deck contact ", contact)
					if not _known_deck_contact(contact):
						deck_contacts += 1
