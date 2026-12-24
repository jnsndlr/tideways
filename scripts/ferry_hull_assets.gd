class_name FerryHullAssets
extends RefCounted
## The installed hull selects both the matching deck layout and its rendered model.

const SMALL_GLB := "res://assets/models/guemes_mid.glb"
const HIYU_GLB := "res://assets/models/hiyu_mid.glb"
const MID_GLB := "res://assets/models/ferry_mid.glb"
const ISQ_GLB := "res://assets/models/issaquah_mid.glb"
const JUMBO_GLB := "res://assets/models/jumbo_mk_ii.glb"
const BY_SIZE := ["", SMALL_GLB, HIYU_GLB, MID_GLB, ISQ_GLB, JUMBO_GLB]


## Resolve installed art into the hull data used by ferries and slip guides.
static func select(models: ModelSelection) -> FerryHullCatalog:
	var mask := 0
	for size in range(1, BY_SIZE.size()):
		if models.uses_asset("ferry", BY_SIZE[size]):
			mask |= 1 << (size - 1)
	return FerryHullCatalog.new(mask, models.enabled("jumbo-clearance"))
