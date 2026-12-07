class_name SimulationLaunchSettings
extends RefCounted
## Diagnostic overrides for one company session. An empty size list uses regional demand.

var hulls: FerryHullCatalog
var rough_landings: bool
var ferry_sizes: Array[int]


func _init(rough := false, sizes: Array[int] = [], catalog := FerryHullCatalog.new()) -> void:
	hulls = catalog
	rough_landings = rough
	ferry_sizes = sizes.duplicate()
	ferry_sizes.make_read_only()
