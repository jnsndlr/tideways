class_name SimulationLaunchSettings
extends RefCounted
## Diagnostic overrides for one company session. An empty size list uses regional demand.

var rough_landings: bool
var ferry_sizes: Array[int]


func _init(rough := false, sizes: Array[int] = []) -> void:
	rough_landings = rough
	ferry_sizes = sizes.duplicate()
	ferry_sizes.make_read_only()
