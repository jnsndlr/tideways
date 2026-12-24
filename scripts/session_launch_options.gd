class_name SessionLaunchOptions
extends RefCounted
## The process command line selects the initial scene and supplies session options.

enum Entry { MENU, MAIN_MAP, SANDBOX }

var models: ModelSelection
var simulation: SimulationLaunchSettings
var values: Dictionary[String, String] = {}
var _with_audio: bool
var _initial_entry := Entry.MENU


func _init(arguments: PackedStringArray) -> void:
	_with_audio = "--with-audio" in arguments
	models = ModelSelection.new(arguments)
	var raw_sizes := ""
	var force_sizes := false
	for argument in arguments:
		if argument == "--main" or argument.begins_with("--scenario="):
			_initial_entry = Entry.MAIN_MAP
		elif argument.begins_with("--seed=") and _initial_entry == Entry.MENU:
			_initial_entry = Entry.SANDBOX
		if argument.begins_with("--ferry-sizes="):
			raw_sizes = argument.trim_prefix("--ferry-sizes=")
			force_sizes = true
		if argument.begins_with("--"):
			var pair := argument.substr(2).split("=", true, 1)
			values[pair[0]] = pair[1] if pair.size() > 1 else "1"
	var sizes: Array[int] = []
	if force_sizes:
		for size in raw_sizes.split(","):
			sizes.append(clampi(int(size), 1, FerryClass.MAX_SIZE))
	simulation = SimulationLaunchSettings.new(
		"--rough-landings" in arguments,
		sizes,
		FerryHullAssets.select(models),
		traffic_profile(models, ResourceLoader.exists(ModelSelection.ROAD_VEHICLES))
	)
	values.make_read_only()


## Local release playtests use a preset feature. Shipping releases follow player settings.
func mute_development_audio(debug_build: bool, playtest: bool) -> bool:
	return (debug_build or playtest) and not _with_audio


static func traffic_profile(selection: ModelSelection, has_art: bool) -> VehicleSpec.Profile:
	if selection.enabled("classic-cars") or not has_art:
		return VehicleSpec.Profile.CLASSIC
	return VehicleSpec.Profile.AUTHORED


## A direct world launch or the first menu consumes this process startup request.
func take_initial_entry() -> Entry:
	var requested := _initial_entry
	_initial_entry = Entry.MENU
	return requested


## Select only the reviewed fixture for this isolated road experiment.
func prepare_roads(generator: MapGenerator, seed_value: int, authored := false) -> void:
	generator.approach_site = ""
	if not values.has("uphill-roads"):
		return
	if authored:
		if seed_value == 6839 and generator.town_lots_cache_path.contains("main_story-opening"):
			generator.approach_site = "Cattle Head Point"
	elif seed_value == 123:
		generator.approach_site = "Bramble Bay"
	elif seed_value == 42:
		generator.approach_site = "Orca Point"


## The opt-in replay must use the same pilot selection as a playable launch.
func prepare_terminal_pilot(map: MapData) -> void:
	# The joined-up junction pilots jam solid with the general rules.
	var junctions := values.has("terminal-pair") or values.has("northpoint-plaza")
	if junctions or values.has("uphill-roads") or values.has("old-right-of-way"):
		_use_old_right_of_way(map)
	if values.has("local-exits"):
		for town in map.dock_towns():
			town.trial_local_exits = true
	if map.map_seed == 123:
		for town in map.dock_towns():
			town.trial_exit_bends = (
				values.has("exit-bends")
				and (
					town.name
					in ["Northpoint", "Lumber Bay", "Driftwood", "Bramble Bay", "Sunset Point"]
				)
			)
			if town.name == "Tern Island":
				town.trial_merge = values.has("tern-merge")
	if map.map_seed == 777 and values.has("madrona-turns"):
		for town in map.dock_towns():
			if town.name == "Madrona":
				town.trial_merge = true
				town.trial_bend_following = values.has("madrona-exit")
				town.trial_ticket_curve = values.has("madrona-apron")
	if map.map_seed == 777 and values.has("gull-exit"):
		for town in map.dock_towns():
			if town.name == "Gull Rock":
				town.trial_gate_yield = values.has("gull-gate")
				town.trial_exit_fold = true
				town.trial_exit_bends = true
	if values.has("tern-exit") and map.map_seed == 123:
		for town in map.dock_towns():
			if town.name == "Tern Island" and not town.plaza:
				town.exit_connector = preload("res://scripts/sim/terminal_drives.gd").plan_exit(
					town
				)
	if map.map_seed == 777 and values.has("lumber-slip"):
		for town in map.dock_towns():
			town.trial_slip_flare = town.name == "Lumber Bay"
	if values.has("store-access"):
		for town in map.terminal_towns():
			town.trial_store_access = true
	var pair := values.has("terminal-pair")
	if values.has("uphill-roads"):
		for town in map.dock_towns():
			if town.street_plan and town.street_plan.trial_approach:
				preload("res://scripts/sim/plaza_admissions.gd").prepare_uphill(town)
	if map.map_seed == 123 and (pair or values.has("northpoint-plaza")):
		for town in map.terminal_towns():
			if (
				town.name == "Northpoint"
				or (pair and town.name == "Bramble Bay" and not town.plaza)
			):
				var junction = preload("res://scripts/map/terminal_junction.gd").new()
				town.trial_bend_following = (
					town.name == "Northpoint" and values.has("northpoint-merge")
				)
				junction.build_for_town(town)
				if not junction.movements.is_empty() and junction.short_arms.is_empty():
					town.plaza = junction
					if values.has("freight-approach"):
						preload("res://scripts/map/freight_entry.gd").install(town)


## Drive as before TID-573: rules only in the towns named by a pilot flag. For
## comparison and the older pilot replays. Delete it when those retire.
func _use_old_right_of_way(map: MapData) -> void:
	for town in map.dock_towns():
		town.trial_inbound_merge = false
		town.trial_turn_clearance = false
		town.trial_opposing_gap = false
		town.trial_street_entry = false
		town.trial_trim_approach = false
		town.trial_trim_fold = false
		if map.map_seed == 123:
			_old_pilot_rules_123(town)
		elif map.map_seed == 777:
			_old_pilot_rules_777(town)


func _old_pilot_rules_123(town: MapData.Town) -> void:
	match town.name:
		"Bramble Bay":
			town.trial_trim_approach = values.has("bramble-turns") and values.has("uphill-roads")
		"Northpoint":
			town.trial_trim_approach = (
				values.has("northpoint-turns") and values.has("terminal-pair")
			)
		"Lumber Bay":
			town.trial_trim_fold = values.has("lumber-merge")
			town.trial_inbound_merge = values.has("lumber-merge")
			town.trial_street_entry = town.trial_inbound_merge
		"Driftwood":
			town.trial_inbound_merge = values.has("driftwood-merge")
			town.trial_street_entry = town.trial_inbound_merge
			town.trial_trim_approach = town.trial_street_entry
		"Sunset Point":
			town.trial_street_entry = values.has("sunset-merge")
			town.trial_inbound_merge = town.trial_street_entry


func _old_pilot_rules_777(town: MapData.Town) -> void:
	match town.name:
		"Madrona":
			town.trial_opposing_gap = values.has("madrona-turns")
			town.trial_street_entry = values.has("madrona-turns")
			town.trial_trim_fold = values.has("madrona-turns") and values.has("madrona-exit")
		"Gull Rock":
			town.trial_trim_fold = values.has("gull-exit") and values.has("gull-crossings")
			town.trial_inbound_merge = town.trial_trim_fold
			town.trial_street_entry = town.trial_trim_fold
		"Tern Island":
			town.trial_inbound_merge = values.has("tern-entry")
			town.trial_turn_clearance = values.has("tern-entry")
			town.trial_street_entry = values.has("tern-entry")
