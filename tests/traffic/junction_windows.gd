extends RefCounted
## Seed 123, 30 FPS at 4x. Probe actual moving meshes between the map-wide
## samples. Optional swept bounds cover consecutive moving parts within each window.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const WINDOWS := [
	Vector2i(390, 539), Vector2i(1480, 1719), Vector2i(4500, 4539), Vector2i(5180, 5279)
]
const SITES := {
	"Northpoint square": Vector3(-2012.5, 3.6, 276),
	"Bramble Bay canopy": Vector3(-467, 9, -280),
	"Bramble Bay uphill": Vector3(-374, 19, -296)
}
const LUMBER := {"Lumber Bay exit": Vector3(-644.205, 3.6, 1501.938)}
const LUMBER_START := 5240
const LUMBER_END := 5500
const Sweep = preload("res://tests/traffic/junction_sweep.gd")
var sweep: Sweep
var crossing_active := false
var frames := 0
var observations := 0
var seen := {}
var _last_frame: int
var _first_frame: int
var _sites: Dictionary


func _init(last_frame := 0, first_frame := 1, sites := SITES) -> void:
	_first_frame = first_frame
	_sites = sites
	_last_frame = last_frame


static func active(frame: int) -> bool:
	for window: Vector2i in WINDOWS:
		if frame >= window.x and frame <= window.y:
			return true
	return false


func inspect(frame: int, moving: Array[Vehicle]) -> void:
	if _last_frame > 0:
		if frame != frames + _first_frame or frame > _last_frame:
			return
	elif not active(frame):
		return
	frames += 1
	var nearby: Array[Vehicle] = []
	for car in moving:
		var site := _site(car.global_position)
		if site.is_empty():
			continue
		nearby.append(car)
		seen[site] = true
	if sweep:
		sweep.inspect(frame, nearby, _site, _state)
	for i in nearby.size():
		var a := nearby[i]
		for j in range(i):
			var b := nearby[j]
			if a.global_position.distance_squared_to(b.global_position) >= 36.0 * 36.0:
				continue
			if (
				(a.entering_lot and b.is_leaving_terminal())
				or (b.entering_lot and a.is_leaving_terminal())
			):
				crossing_active = true
			if not Samples.surfaces_intersect(a, b):
				continue
			var center := (a.global_position + b.global_position) * 0.5
			observations += 1
			print(
				"CONTACT|123|",
				frame,
				"|",
				_site(center),
				"|",
				center,
				"|",
				_state(a),
				"|",
				_state(b)
			)


func sweep_covered() -> bool:
	if not sweep:
		return true
	print(
		(
			"Swept intervals %d, pairs %d, candidates %d"
			% [sweep.intervals, sweep.pairs, sweep.candidates]
		)
	)
	return (
		sweep.intervals == frames - (1 if _last_frame > 0 else WINDOWS.size()) and sweep.pairs > 0
	)


func covered() -> bool:
	if _last_frame > 0:
		return frames == _last_frame - _first_frame + 1 and seen.size() == _sites.size()
	var count := 0
	for window: Vector2i in WINDOWS:
		count += window.y - window.x + 1
	return frames == count and seen.size() == _sites.size()


func _site(point: Vector3) -> String:
	for site: String in _sites:
		if point.distance_squared_to(_sites[site]) <= 35.0 * 35.0:
			return site
	return ""


static func _state(car: Vehicle) -> String:
	var phase := "in" if car.entering_lot else ("out" if car.is_leaving_terminal() else "other")
	return "%s,%s,offset=%.2f,remaining=%d" % [car.model, phase, car.lane_v, car.path.size()]
