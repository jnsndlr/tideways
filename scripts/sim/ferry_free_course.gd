class_name FerryFreeCourse
extends RefCounted
## The water path a diverted ferry is steering and its optional connection back to a route.


class DockJoin:
	var route: MapData.Route
	var distance: float
	var from_town: int
	var to_town: int
	var slip: int

	func _init(leg: MapData.Route, at: float, origin: int, destination: int, dock: int) -> void:
		route = leg
		distance = at
		from_town = origin
		to_town = destination
		slip = dock


var target := Vector3.ZERO
var path := PackedVector2Array()
var waypoint := 0
var yaw := 0.0
var stuck := 0.0
var dock_join: DockJoin


func remaining(me: Vector2) -> float:
	if path.size() < 2:
		return me.distance_to(Vector2(target.x, target.z))
	var k := clampi(waypoint, 1, path.size() - 1)
	var d := me.distance_to(path[k])
	for i in range(k, path.size() - 1):
		d += path[i].distance_to(path[i + 1])
	return d


## Where she'll be `d` further along her planned path (for others' hull checks).
func ahead(p: Vector2, d: float) -> Vector2:
	if path.size() < 2:
		return p
	var k := clampi(waypoint, 1, path.size() - 1)
	while k < path.size():
		var q: Vector2 = path[k]
		var seg := p.distance_to(q)
		if d <= seg:
			return p.move_toward(q, d)
		d -= seg
		p = q
		k += 1
	return p
