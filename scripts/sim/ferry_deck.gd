class_name FerryDeck
extends RefCounted
## Slot reservations for one crossing. A booking occupies consecutive rows in one lane.

var layout: FerryClass
var occupants := PackedInt64Array()  # Vehicle instance IDs; zero marks an empty slot.


func _init(ferry_class: FerryClass) -> void:
	layout = ferry_class
	occupants.resize(layout.lanes * layout.rows)


func clear() -> void:
	occupants.fill(0)


func reserve(slot: int, length_in_slots: int, from_a: bool, vehicle_id: int) -> void:
	var step := layout.lanes if from_a else -layout.lanes
	for k in length_in_slots:
		occupants[slot + k * step] = vehicle_id


## Frees the slots `vehicle_id` holds (it drove off at its stop).
func release(vehicle_id: int) -> void:
	for i in occupants.size():
		if occupants[i] == vehicle_id:
			occupants[i] = 0


func find_space(length_in_slots: int, tall: bool, from_a: bool) -> int:
	var fallback := -1
	for offset in layout.rows - length_in_slots + 1:
		var row := offset if from_a else layout.rows - 1 - offset
		for lane in layout.lanes:
			var slot := row * layout.lanes + lane
			if not _fits(slot, length_in_slots, from_a) or not layout.lane_allows(lane, tall):
				continue
			if layout.lane_suits(lane, tall):
				return slot
			if fallback < 0:
				fallback = slot
	return fallback


func _fits(slot: int, length_in_slots: int, from_a: bool) -> bool:
	var step := layout.lanes if from_a else -layout.lanes
	for k in length_in_slots:
		var cell := slot + k * step
		if occupants[cell] != 0 or layout.blocked.has(cell):
			return false
	return true


## Ferry-local waypoints between a tween lane and the apron at either end.
## The wide Jumbo’s inner rail curves out by the rescue-boat bay, then back in.
func ramp_path(x: float, end: float, down: bool) -> PackedVector3Array:
	var top := layout.ramp_top
	var foot := layout.ramp_foot
	var stations := PackedVector2Array([top])
	if layout.wide_jumbo:
		stations.append_array([Vector2(14.6, 62.0), Vector2(13.9, 68.0), Vector2(12.4, 74.0)])
	stations.append(foot)
	var points := PackedVector3Array([Vector3(x, layout.upper_y, end * (top.y - 5.0))])
	for station in stations:
		var t := inverse_lerp(top.y, foot.y, station.y)
		var y := lerpf(layout.upper_y, Layout.DECK_Y, t)
		points.append(Vector3(signf(x) * station.x, y, end * station.y))
	if not layout.wide_jumbo:
		points.append(Vector3(signf(x) * foot.x, Layout.DECK_Y, end * (foot.y + 2.5)))
	if not down:
		points.reverse()
	return points
