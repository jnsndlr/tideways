class_name ModelSelection
extends RefCounted
## Art switches apply to the whole process. Only bare switches select a classic family.

const ROAD_VEHICLES := "res://assets/models/vehicles.glb"

var impostor_distance := 500.0
var broad_card_distance := 1000.0
var lod_fade := 30.0
var pine_distances := Vector3(150.0, 400.0, 1000.0)
var card_contrast := 0.6
var card_saturation := 0.85
var card_yellow_cap := 0.65
var card_low_sun := 0.7
var card_low_sun_direct := 0.3
var _flags: Dictionary[String, bool] = {}


func _init(arguments: PackedStringArray) -> void:
	var seen := {}
	for argument in arguments:
		if not argument.begins_with("--"):
			continue
		var pair := argument.trim_prefix("--").split("=", true, 1)
		if pair.size() == 1:
			_flags[pair[0]] = true
			continue
		match pair[0]:
			"impostor", "broad-card", "lod-fade":
				# These scalar overrides have always used the first supplied value.
				if seen.has(pair[0]):
					continue
				seen[pair[0]] = true
				var distance := pair[1].to_float()
				match pair[0]:
					"impostor":
						impostor_distance = distance
					"broad-card":
						broad_card_distance = distance
					"lod-fade":
						lod_fade = distance
			"mpine":
				var distances := pair[1].split_floats(",")
				if distances.size() >= 3:
					pine_distances = Vector3(distances[0], distances[1], distances[2])
			"card-tone":
				var values := pair[1].split_floats(",")
				if values.size() >= 2:
					card_contrast = values[0]
					card_saturation = values[1]
					if values.size() > 2:
						card_yellow_cap = values[2]
					if values.size() > 3:
						card_low_sun = values[3]
					if values.size() > 4:
						card_low_sun_direct = values[4]
	_flags.make_read_only()


func enabled(option: String) -> bool:
	return _flags.has(option)


func uses_asset(family: String, path: String) -> bool:
	return not enabled("classic-" + family) and ResourceLoader.exists(path)
