class_name SessionLaunchOptions
extends RefCounted
## The process command line selects the initial scene and supplies session options.

enum Entry { MENU, MAIN_MAP, SANDBOX }

var models: ModelSelection
var simulation: SimulationLaunchSettings
var entry := Entry.MENU
var values: Dictionary[String, String] = {}


func _init(arguments: PackedStringArray) -> void:
	models = ModelSelection.new(arguments)
	if not arguments.is_empty():
		entry = Entry.MAIN_MAP if "--main" in arguments else Entry.SANDBOX
	var raw_sizes := ""
	var force_sizes := false
	for argument in arguments:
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
		"--rough-landings" in arguments, sizes, FerryHullAssets.select(models)
	)
	values.make_read_only()
