extends "res://tests/rule_test_case.gd"
## Inventory of regular and compact entrances. A complete set of movements
## still needs vehicle sweeps and rendered checks before rollout.
const Layouts = preload("res://tests/support/plaza_layouts.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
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
		await TownOpening.prepare_without_scenery(region, generator.terrain)
		if label == "123":
			var launch := SessionLaunchOptions.new(["--northpoint-plaza", "--freight-approach"])
			launch.prepare_terminal_pilot(region)
			check(
				region.terminal_towns().any(func(t): return t.freight_entry != null), "Pilot found"
			)
		var docks := region.dock_towns()
		check(not docks.is_empty(), "No dock sites in " + label)
		for town in docks:
			sites += 1
			_audit(town, "%s/%s/%s" % [label, town.name, town.key])
		print(label, " sites ", docks.size(), " cumulative branches ", branches)
		await process_frame
	print("Dock sites ", sites, " branches ", branches, " turns ", turns)
	check(sites > 0 and branches > 0 and turns > 0, "Empty terminal inventory")
	finish()


func _audit(town: MapData.Town, label: String) -> void:
	if town.road_main_a.size() < 2:
		check(false, "Missing entrance " + label)
		return
	var plan := Plan.new()
	plan.build_for_town(town)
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
