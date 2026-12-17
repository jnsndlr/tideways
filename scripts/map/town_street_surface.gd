class_name TownStreetSurface
extends RefCounted
## Street surface progression, in the street plan's edge order.
## Values are also the road shader's road_stage values for visible streets.

enum Stage { HIDDEN = -1, DIRT, GRAVEL, PAVED }
const GRAVEL_AT := 0.4
const PAVED_AT := 0.8
const ZONE_HEAD_START := [0.3, 0.1, 0.0, 0.3]  # StreetPlan.Zone order
const UNREACHED := -2


## Streets inherit at least the best surface they connect back to the town square.
## Edges outside the square's connected component remain hidden, even when pinned.
static func stages(town: MapData.Town, show_routes := false) -> PackedInt32Array:
	var plan := town.street_plan
	var result := PackedInt32Array()
	if plan == null:
		return result
	result.resize(plan.edges.size())
	result.fill(Stage.HIDDEN)
	if result.is_empty() or plan.nodes.is_empty():
		return result

	var square := _square_node(town)
	var adjacent := {}
	for edge in plan.edges.size():
		for node: int in [plan.edges[edge].a, plan.edges[edge].b]:
			if node >= 0:
				(adjacent.get_or_add(node, []) as Array).append(edge)

	# Record each edge's parent by walking outward from the square in plan order.
	var parents := PackedInt32Array()
	parents.resize(plan.edges.size())
	parents.fill(UNREACHED)
	var order: Array[int] = []
	var queue: Array[Vector2i] = [Vector2i(square, -1)]  # node and incoming edge
	var seen := {square: true}
	var cursor := 0
	while cursor < queue.size():
		var visit := queue[cursor]
		cursor += 1
		for edge: int in adjacent.get(visit.x, []):
			if parents[edge] != UNREACHED:
				continue
			parents[edge] = visit.y
			order.append(edge)
			result[edge] = Stage.PAVED if town.street_pinned.has(edge) else _local_stage(town, edge)
			for node: int in [plan.edges[edge].a, plan.edges[edge].b]:
				if node >= 0 and not seen.has(node):
					seen[node] = true
					queue.append(Vector2i(node, edge))

	for i in range(order.size() - 1, -1, -1):
		var edge := order[i]
		var parent := parents[edge]
		if parent >= 0:
			result[parent] = maxi(result[parent], result[edge])
	if show_routes or town.trial_uphill_queue:
		_reveal_approaches(town, result)
	return result


## A short drive can use more edges than the original construction order.
## Preserve those streets and expose the approaches drivers actually take.
static func _reveal_approaches(town: MapData.Town, stages: PackedInt32Array) -> void:
	var approaches := town.street_plan.drive_approaches(town)
	var original := stages.duplicate()
	for edge in approaches:
		if original[edge] != Stage.HIDDEN:
			continue
		for destination: int in approaches[edge]:
			stages[edge] = maxi(stages[edge], original[destination])


static func _square_node(town: MapData.Town) -> int:
	var root := 0
	if not town.road_main_a.is_empty():
		var end := town.road_main_a[-1]
		var nodes := town.street_plan.nodes
		for i in nodes.size():
			if nodes[i].distance_to(end) < nodes[root].distance_to(end):
				root = i
	return root


static func _local_stage(town: MapData.Town, edge: int) -> Stage:
	var built := int(town.street_built.get(edge, 0))
	if built <= 0:
		return Stage.HIDDEN
	var total := maxi(int(town.street_lots.get(edge, 0)), 1)
	var zone: int = town.street_plan.edges[edge].zone
	var share := float(built) / float(total) + float(ZONE_HEAD_START[zone])
	if share >= PAVED_AT:
		return Stage.PAVED
	return Stage.GRAVEL if share >= GRAVEL_AT else Stage.DIRT
