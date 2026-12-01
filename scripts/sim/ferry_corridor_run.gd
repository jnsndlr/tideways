class_name FerryCorridorRun
extends RefCounted
## A group of adjacent shared passages that a ferry reserves together.
## Distances increase from the departure end for this crossing direction.


class Passage:
	var entry: float
	var exit: float
	var corridor: MarineTraffic.Corridor

	func _init(first: float, last: float, shared: MarineTraffic.Corridor) -> void:
		entry = first
		exit = last
		corridor = shared


var entry: float
var exit: float
var passages: Array[Passage] = []


static func for_route(
	route: MapData.Route, at_a: bool, inset: float, corridors: Array
) -> Array[FerryCorridorRun]:
	var ordered: Array[Passage] = []
	for corridor: MarineTraffic.Corridor in corridors:
		var span: Vector2 = corridor.span[route.id]
		var first := span.x + inset if at_a else route.length + inset - span.y
		var last := span.y + inset if at_a else route.length + inset - span.x
		ordered.append(Passage.new(first, last, corridor))
	ordered.sort_custom(func(a: Passage, b: Passage): return a.entry < b.entry)
	var runs: Array[FerryCorridorRun] = []
	for passage in ordered:
		if runs.is_empty() or passage.entry > runs[-1].exit + 3.0:
			var run := FerryCorridorRun.new()
			run.entry = passage.entry
			run.exit = passage.exit
			runs.append(run)
		runs[-1].exit = maxf(runs[-1].exit, passage.exit)
		runs[-1].passages.append(passage)
	return runs


func holder(boat: Ferry, at: float) -> Ferry:
	for passage in passages:
		var owner := passage.corridor.owner
		if at <= passage.exit and owner != null and owner != boat:
			return owner
	return null


## Reserve the remaining passages together or return the ferry blocking the run.
func reserve(boat: Ferry, at: float) -> Ferry:
	var blocker := holder(boat, at)
	if blocker == null:
		claim_available_from(boat, at)
	return blocker


func claim_available_from(boat: Ferry, at: float) -> void:
	for passage in passages:
		if passage.exit >= at and passage.corridor.owner == null:
			passage.corridor.owner = boat


func release_before(boat: Ferry, at: float) -> void:
	for passage in passages:
		if passage.exit < at and passage.corridor.owner == boat:
			passage.corridor.owner = null


func blocks_dock(route_id: int, end_a: bool) -> bool:
	for passage in passages:
		var docked: Vector2i = passage.corridor.docked[route_id]
		if (docked.x if end_a else docked.y) == 1:
			return true
	return false
