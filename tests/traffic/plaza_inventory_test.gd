extends "res://tests/rule_test_case.gd"
## Inventory of regular and compact entrances. A complete set of movements
## still needs vehicle sweeps and rendered checks before rollout.
const Layouts = preload("res://tests/support/plaza_layouts.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
# Each authored layout contains the same 14 dock sites, built or purchasable.
const SEEDED_SITES := {"123": 6, "7": 8, "42": 6, "32395": 7, "4242": 7, "777": 7, "121": 6}
var widths := {}
var branches := 0
var turns := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	# Equal endpoints can hide a broken turn in either direction.
	var turn := PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.ONE])
	var detour := PackedVector3Array([Vector3.ZERO, Vector3.LEFT, Vector3.ONE])
	for exit in [false, true]:
		check(not _follows(detour, turn, exit), "Accepted a disconnected turn")
	var sites := 0
	for label in Layouts.LAYOUTS:
		var generator := MapGenerator.new()
		var region := Layouts.region(label, generator)
		var folder: DirAccess
		if label == "opening":
			folder = DirAccess.create_temp("plaza-opening")
			if not folder:
				check(false, "Unable to create an isolated town cache")
				finish()
				return
			region.town_lots_cache_path = folder.get_current_dir().path_join("lots.bin")
		await TownOpening.prepare_without_scenery(region, generator.terrain)
		if label == "123":
			var launch := SessionLaunchOptions.new(["--northpoint-plaza", "--freight-approach"])
			launch.prepare_terminal_pilot(region)
			check(
				region.terminal_towns().any(func(t): return t.freight_entry != null), "Pilot found"
			)
		var docks := region.dock_towns()
		var expected: int = SEEDED_SITES[label] if label.is_valid_int() else 14
		check(
			docks.size() == expected,
			"%s expected %d sites, got %d" % [label, expected, docks.size()]
		)
		var seen := {}
		for dock in docks:
			check(not seen.has(dock.key), "Duplicate dock in %s at %s" % [label, dock.key])
			seen[dock.key] = true
		if label == "opening":
			await _check_cached(label, region)
		for town in docks:
			sites += 1
			_audit(town, "%s/%s/%s" % [label, town.name, town.key])
		print(label, " sites ", docks.size(), " cumulative branches ", branches)
		await process_frame
	print("Dock sites ", sites, " branches ", branches, " turns ", turns)
	check(sites == 173, "Expected all 173 dock sites")
	for width in [72, 90, 150]:
		check(widths.has(width), "Missing %d m lot" % width)
	check(branches > 0 and turns == branches * (Plan.standard_gates().size() + 1), "Missing turns")
	finish()


func _audit(town: MapData.Town, label: String) -> void:
	if town.road_main_a.size() < 2:
		check(false, "Missing entrance " + label)
		return
	var plan := Plan.new()
	plan.build_for_town(town)
	widths[roundi(town.lot_half_width * 2)] = true
	check(not plan.movements.is_empty() and plan.short_arms.is_empty(), "Missing arms " + label)
	var sources := Drives.branches_for(town)
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	var original := town.plaza
	town.plaza = plan
	Drives.new().rebuild(town, arrivals, exits)
	town.plaza = original
	var lanes := plan.gates.size()
	if town.freight_entry != null:
		check(town.name == "Northpoint", "Only the marked turn")
		_check_site(town)
		_check_freight(arrivals, town.freight_entry, lanes)
	if exits.size() != sources.size() or arrivals.size() != lanes * sources.size():
		check(false, "Incomplete arrival or exit list " + label)
		return
	for i in sources.size():
		branches += 1
		var context := "%s branch %d" % [label, i]
		var moves := plan.turns(plan.departure(sources[i]))
		if moves.size() != lanes + 1:
			check(false, "No matching arm " + context)
			continue
		for j in moves.size():
			var movement := moves[j]
			var booth := j - 1
			var exit := booth == Plan.EXIT
			var route := exits[i] if exit else arrivals[i * lanes + booth]
			check(movement.booth == booth, "Unexpected booth order " + context)
			check(
				_follows(route, movement.line, exit),
				"Disconnected movement %s booth %d" % [context, booth]
			)
			turns += 1


## Traffic must follow the entire turn, even when a fallback route has the same endpoint.
static func _follows(route: PackedVector3Array, line: PackedVector3Array, exit: bool) -> bool:
	if line.size() < 2 or route.size() < line.size():
		return false
	var first := 0 if exit else route.size() - line.size()
	return route.slice(first, first + line.size()) == line


func _check_freight(paths: Array[PackedVector3Array], entry: RefCounted, lanes: int) -> void:
	for i in paths.size():
		var source := paths[i].duplicate()
		var run: PackedVector3Array = entry.route(paths[i])
		check(source == paths[i], "Original street preserved")
		if i >= 5 * lanes:
			check(run == source, "Through streets and store approaches unchanged")
		else:
			check(
				run.size() < source.size() and run[-1].distance_to(source[-1]) < .01,
				"Retain selected reader"
			)
			check(entry.START - entry.REAR > 25., "Room for full cab and trailer")


func _check_site(town: MapData.Town) -> void:
	const Site = preload("res://scripts/sim/town_build_site.gd")
	var plan: RefCounted = town.plaza
	check(
		plan.apron.contains(plan.square_frame * town.freight_entry.frame * Vector3(-50, 0, -6)),
		"Keep lights off the driveway"
	)

	var probe := MapData.Town.new()
	probe.plaza = plan
	var reserved := 0
	for lot in town.growth_lots:
		if lot.kind != MapData.TownLot.Kind.LANDMARK:
			continue
		reserved += 1
		probe.growth_lots = [lot]
		for model: String in Site.BOUNDS:
			var before: Array = plan.apron.extensions
			plan.apron.extensions = []
			var existing := Site.claim_landmark(probe, model)
			plan.apron.extensions = before
			if existing:
				lot.occupied = false
				check(Site.claim_landmark(probe, model) == lot, "Freight blocks " + model)
				lot.occupied = false
	check(reserved > 0, "Expected future Northpoint landmarks")


func _check_cached(label: String, fresh: MapData) -> void:
	var path := fresh.town_lots_cache_path
	var digest := FileAccess.get_sha256(path)
	check(not digest.is_empty(), "Missing fresh town lot bake")
	var generator := MapGenerator.new()
	var cached := Layouts.region(label, generator)
	cached.town_lots_cache_path = path
	await TownOpening.prepare_without_scenery(cached, generator.terrain)
	check(FileAccess.get_sha256(path) == digest, "Cached lots changed on reload")
	check(_entrances(fresh) == _entrances(cached), "Entrance or frontage changed on reload")


func _entrances(region: MapData) -> Dictionary:
	var result := {}
	for town in region.dock_towns():
		var plan := Plan.new()
		plan.build_for_town(town)
		var rows := [plan.depth, plan.compact, plan.gates, town.lot_half_width]
		for move in plan.movements:
			rows.append([move.street, move.booth, move.line])
		for lot in town.growth_lots:
			rows.append([lot.pos, lot.kind, lot.occupied])
		result[town.key] = rows
	return result
