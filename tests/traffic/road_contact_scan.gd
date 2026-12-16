extends RefCounted
## Inspect traffic on streets across the region. Include stationary counterparts,
## but leave deck and boarding-only pairs to the dedicated probes.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const CELL := 32.
var samples := Samples.new()
var frames := 0
var candidates := 0
var towns: Array = []
var arrivals := 0
var departures := 0


class Body:
	var car: Vehicle
	var bounds: AABB
	var phase: String
	var first: Vector2i

	func _init(vehicle: Vehicle, box: AABB) -> void:
		car = vehicle
		bounds = box
		phase = "in" if car.entering_lot else ("out" if car.is_leaving_terminal() else "lot")
		first = cell(box.position)

	static func cell(point: Vector3) -> Vector2i:
		return Vector2i(floori(point.x / CELL), floori(point.z / CELL))


func inspect(traffic: Node) -> void:
	frames += 1
	samples.begin_sample()
	var buckets := {}
	for node in traffic.get_children():
		if not node is Vehicle or node.pending_entry or not node.is_visible_in_tree():
			continue
		var box := AABB()
		for part: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			if not part.mesh or not part.is_visible_in_tree():
				continue
			var extent := part.global_transform * part.mesh.get_aabb()
			box = box.merge(extent) if box.has_surface() else extent
		if not box.has_surface():
			continue
		var body := Body.new(node, box)
		if body.phase == "in":
			arrivals += 1
		elif body.phase == "out":
			departures += 1
		var last := Body.cell(box.end)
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
					if box.intersects(other.bounds):
						_compare(body, other)
				bucket.append(body)


func _compare(a: Body, b: Body) -> void:
	candidates += 1
	if not Samples.surfaces_intersect(a.car, b.car):
		return
	var length := samples.record(a.car.get_instance_id(), b.car.get_instance_id())
	var centre := a.bounds.intersection(b.bounds).get_center()
	var nearest := ""
	var distance := INF
	for town: MapData.Town in towns:
		var squared := town.town_center.distance_squared_to(centre)
		if squared < distance:
			nearest = town.name
			distance = squared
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
	return frames == expected and arrivals > 0 and departures > 0 and candidates > 0
