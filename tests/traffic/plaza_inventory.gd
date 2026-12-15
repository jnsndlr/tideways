extends "res://tests/rule_test_case.gd"
## Inventory of regular and compact entrances. A complete set of movements
## still needs vehicle sweeps and rendered checks before rollout.
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")
var branches := 0
var turns := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sites := 0
	var layouts: Array[String] = [
		"123",
		"opening",
		"full-network",
		"lane_sharing",
		"shared_slip",
		"slip_move",
		"tie_up_pier",
		"two_boats",
		"mission_sandbox",
		"mission_trial",
		"7",
		"42",
		"32395",
		"4242",
		"777",
		"121"
	]
	for label in layouts:
		var generator := MapGenerator.new()
		var region := _region(label, generator)
		await TownOpening.prepare_without_scenery(region, generator.terrain)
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


func _region(label: String, generator: MapGenerator) -> MapData:
	if label.is_valid_int():
		seed(int(label))
		return generator.generate(int(label))
	var plan: RegionPlan
	if label != "full-network":
		plan = Scenario.load_file("res://maps/%s.json" % label).region_plan()
	generator.route_cache_path = "res://maps/routes/main_story-%s.json" % label
	generator.town_lots_cache_path = "user://plaza-audit-%s.bin" % label
	return generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)
