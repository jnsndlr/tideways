class_name RoadTraffic
extends RefCounted
## Moving cars in one simulation. Index their cached tail positions, which are
## the same positions used by the bumper and trailer clearance checks.
const CELL_SIZE := 128.0
const MIN_INDEXED_FLEET := 16

var fit_wheels: Callable
var booth_aisle := BoothAisleReservations.new()
var moving: Array[Vehicle] = []
var _cells: Dictionary[Vector2i, Array] = {}
var _locations: Dictionary[Vehicle, Vector2i] = {}


func add(car: Vehicle, tail: Vector3) -> void:
	if not _locations.has(car):
		moving.append(car)
		relocate(car, tail)


func remove(car: Vehicle) -> void:
	booth_aisle.release(car.get_instance_id())
	if _locations.has(car):
		_unlink(car, _locations[car])
		_locations.erase(car)
		moving.erase(car)


func relocate(car: Vehicle, tail: Vector3) -> void:
	var cell := Vector2i(floori(tail.x / CELL_SIZE), floori(tail.z / CELL_SIZE))
	if _locations.has(car):
		var previous := _locations[car]
		if previous == cell:
			return
		_unlink(car, previous)
	_locations[car] = cell
	if not _cells.has(cell):
		_cells[cell] = []
	_cells[cell].append(car)


func _unlink(car: Vehicle, cell: Vector2i) -> void:
	var members := _cells[cell]
	members.erase(car)
	if members.is_empty():
		_cells.erase(cell)


func nearby(bumper: Vector3, squared_range: float) -> Array[Vehicle]:
	var radius := sqrt(squared_range) + 0.01
	if radius > CELL_SIZE or moving.size() < MIN_INDEXED_FLEET:
		return moving
	var lo := Vector2i(
		floori((bumper.x - radius) / CELL_SIZE), floori((bumper.z - radius) / CELL_SIZE)
	)
	var hi := Vector2i(
		floori((bumper.x + radius) / CELL_SIZE), floori((bumper.z + radius) / CELL_SIZE)
	)
	var result: Array[Vehicle] = []
	for x in range(lo.x, hi.x + 1):
		for z in range(lo.y, hi.y + 1):
			var members: Variant = _cells.get(Vector2i(x, z))
			if members != null:
				result.append_array(members)
	return result


## A turn becoming available does not imply that the feeder street is clear.
func entry_clear(car: Vehicle, start: Vector3, next: Vector3) -> bool:
	var axis := (next - start).normalized()
	var nose := start + axis * (car.length * .5 + car.center_offset)
	var tail := nose - axis * car.length
	for other in nearby(nose, 80.0 * 80.0):
		# A tractor's cab can turn back through the spawn point while
		# the trailer is still on the previous street.
		if other.uphill_queue and other.entering_lot and other.trailer:
			var radius := other.length * .5 + Vehicle.FOLLOW_GAP
			var nearest := Geometry3D.get_closest_point_to_segment(
				other.global_position, tail, nose
			)
			if nearest.distance_to(other.global_position) < radius:
				return false
		var back := other.tail_position()
		var front := (
			other.global_position
			+ other.global_basis.z.normalized() * (other.length * .5 + other.center_offset)
		)
		var points := Geometry3D.get_closest_points_between_segments(tail, nose, back, front)
		if points[0].distance_to(points[1]) < Vehicle.FOLLOW_WIDTH + Vehicle.FOLLOW_GAP:
			return false
	return true
