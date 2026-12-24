extends RefCounted
## Inspect traffic on streets across the region. Include stationary counterparts,
## but leave deck and boarding-only pairs to the dedicated probes.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Sweep = preload("res://tests/traffic/junction_sweep.gd")
const CELL := 32.
var seed_id := 0
var sweep := false
var inventory := false
var between := 0
var intervals := 0
var samples := Samples.new()
var frames := 0
var candidates := 0
var towns: Array = []
var arrivals := 0
var departures := 0
var _poses := {}
var _hits := {}


class Body:
	var car: Vehicle
	var bounds: AABB
	var phase: String
	var first: Vector2i
	var envelope: AABB
	var parts: Array[Sweep.Motion] = []

	func _init(vehicle: Vehicle, box: AABB, motions: Array[Sweep.Motion]) -> void:
		car = vehicle
		bounds = box
		phase = "in" if car.entering_lot else ("out" if car.is_leaving_terminal() else "lot")
		parts = motions
		envelope = box
		for part in parts:
			envelope = envelope.merge(part.envelope)
		first = cell(envelope.position)

	static func cell(point: Vector3) -> Vector2i:
		return Vector2i(floori(point.x / CELL), floori(point.z / CELL))


func inspect(traffic: Node) -> void:
	frames += 1
	samples.begin_sample()
	var buckets := {}
	var poses := {}
	var hits := {}
	for node in traffic.get_children():
		if not node is Vehicle or node.pending_entry or not node.is_visible_in_tree():
			continue
		var box := AABB()
		var motions: Array[Sweep.Motion] = []
		for part: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not part.mesh or not part.is_visible_in_tree():
				continue
			if sweep:
				var id := part.get_instance_id()
				var pose := part.global_transform
				poses[id] = [pose, part.mesh.get_instance_id(), node.get_instance_id()]
				if (
					_poses.has(id)
					and _poses[id][1] == poses[id][1]
					and _poses[id][2] == poses[id][2]
				):
					motions.append(Sweep.Motion.new(_poses[id][0], pose, part.mesh))
			var extent := part.global_transform * part.mesh.get_aabb()
			box = box.merge(extent) if box.has_surface() else extent
		if not box.has_surface():
			continue
		var body := Body.new(node, box, motions)
		if body.phase == "in":
			arrivals += 1
		elif body.phase == "out":
			departures += 1
		var last := Body.cell(body.envelope.end)
		for x in range(body.first.x, last.x + 1):
			for y in range(body.first.y, last.y + 1):
				var key := Vector2i(x, y)
				if not buckets.has(key):
					buckets[key] = []
				var bucket: Array = buckets[key]
				for other: Body in bucket:
					# Only the first shared cell owns a pair, even on long articulated rigs.
					if (
						key != body.first.max(other.first)
						or (body.phase == "lot" and other.phase == "lot")
					):
						continue
					if body.envelope.intersects(other.envelope):
						_compare(body, other, hits)
				bucket.append(body)
	_poses = poses
	_hits = hits


func _compare(a: Body, b: Body, hits: Dictionary) -> void:
	var left := a.car.get_instance_id()
	var right := b.car.get_instance_id()
	var key := "%d/%d" % [mini(left, right), maxi(left, right)]
	if a.bounds.intersects(b.bounds):
		candidates += 1
		if Samples.surfaces_intersect(a.car, b.car):
			hits[key] = true
			_record(a, b)
			return
	if not sweep or _hits.has(key) or a.parts.is_empty() or b.parts.is_empty():
		return
	intervals += 1
	for x in a.parts:
		for y in b.parts:
			if not x.envelope.intersects(y.envelope):
				continue
			var gap := Sweep.gap(x, y)
			if gap > 0:
				continue
			var step := Sweep.first_contact(x, y)
			if step:
				between += 1
				_log_between(a, b, x, y, step, gap)
				return


func _log_between(
	a: Body, b: Body, x: Sweep.Motion, y: Sweep.Motion, step: int, gap: float
) -> void:
	var t := float(step) / Sweep.SUBDIVISIONS
	var left := x.start.interpolate_with(x.end, t) * x.box
	var right := y.start.interpolate_with(y.end, t) * y.box
	var centre := left.intersection(right).get_center()
	var moves := [
		x.start.origin.distance_to(x.end.origin), y.start.origin.distance_to(y.end.origin)
	]
	print(
		"ROAD_BETWEEN|%d|%d-%d|%d/%d|" % [seed_id, frames - 1, frames, step, Sweep.SUBDIVISIONS],
		_nearest(centre),
		"|",
		_identity(a),
		"|",
		_identity(b),
		"|box_lower_bound=%.3f|travel=%.2f,%.2f" % [gap, moves[0], moves[1]],
		"|--cam=%.2f,%.2f,58,0,65" % [centre.x, centre.z]
	)


func _record(a: Body, b: Body) -> void:
	var length := samples.record(a.car.get_instance_id(), b.car.get_instance_id())
	var centre := a.bounds.intersection(b.bounds).get_center()
	var nearest := _nearest(centre)
	print(
		"ROAD_HIT|",
		frames,
		"|",
		_identity(a),
		"|",
		_identity(b),
		"|",
		centre,
		"|",
		length,
		"|",
		nearest
	)


static func _identity(body: Body) -> String:
	var car := body.car
	return "%s,%s,%s,%.2f" % [car.model, car.trailer_model, body.phase, car.lane_v]


func report(expected: int) -> bool:
	print(
		"Road frames ",
		frames,
		", inbound/outbound vehicle-frames ",
		[arrivals, departures],
		", candidates ",
		candidates,
		", contacts ",
		samples.observations,
		", longest ",
		samples.longest
	)
	if sweep:
		print("Road pair intervals ", intervals, ", between-frame contacts ", between)
		if intervals == 0 or (between > 0 and not inventory):
			return false
	return frames == expected and arrivals > 0 and departures > 0 and candidates > 0


func _nearest(centre: Vector3) -> String:
	var nearest := ""
	var distance := INF
	for town: MapData.Town in towns:
		var squared := town.town_center.distance_squared_to(centre)
		if squared < distance:
			nearest = town.name
			distance = squared
	return nearest
