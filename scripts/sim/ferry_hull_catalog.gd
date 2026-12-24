class_name FerryHullCatalog
extends RefCounted
## Resolved fleet geometry for a company. Bit zero selects the authored size-one hull.

const ALL_AUTHORED := (1 << FerryClass.MAX_SIZE) - 1
var _wide_jumbo: bool
var _authored_sizes: int
var _classes: Dictionary[int, FerryClass] = {}
var _largest_radius := -1.0


func _init(authored_sizes := ALL_AUTHORED, wide_jumbo := false) -> void:
	_wide_jumbo = wide_jumbo
	_authored_sizes = authored_sizes


func of(size: int) -> FerryClass:
	if not _classes.has(size):
		_classes[size] = FerryClass.new(
			size, (_authored_sizes & (1 << (size - 1))) != 0, _wide_jumbo
		)
	return _classes[size]


func largest_radius() -> float:
	if _largest_radius < 0.0:
		for size: int in FerryClass.TABLE:
			_largest_radius = maxf(_largest_radius, of(size).hull_radius)
	return _largest_radius
