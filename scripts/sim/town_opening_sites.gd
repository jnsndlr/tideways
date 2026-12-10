class_name TownOpeningSites
extends RefCounted
## Regenerated buildings and paving have no saved construction jobs. Restore
## their baseline before replaying completed jobs and reserving active sites.

var _occupied: Dictionary[MapData.TownLot, bool] = {}
var _built: Dictionary
var _pinned: Dictionary


func _init(town: MapData.Town) -> void:
	_built = town.street_built.duplicate()
	_pinned = town.street_pinned.duplicate()
	for lot in town.growth_lots:
		if lot.occupied:
			_occupied[lot] = true


func contains(lot: MapData.TownLot) -> bool:
	return _occupied.has(lot)


func restore(town: MapData.Town) -> void:
	town.street_built = _built.duplicate()
	town.street_pinned = _pinned.duplicate()
	for lot in town.growth_lots:
		lot.occupied = contains(lot)
		lot.completed = lot.occupied
