extends "res://tests/rule_test_case.gd"
## Long shortcuts must still notice one forbidden cell between coarse samples.


class OpenWater:
	extends Terrain

	func height_at(_x: float, _z: float) -> float:
		return -30.


func _initialize() -> void:
	var map := MapData.new()
	map.half_size = 1100.
	var nav := NavGrid.new(map, OpenWater.new(0, 10.))
	var a := Vector2i(10, 40)
	var b := Vector2i(143, 40)
	var start := nav.center(a)
	var end := nav.center(b)
	for big in [false, true]:
		var grid := nav.large if big else nav.small
		grid.set_point_solid(a)
		grid.set_point_solid(b)
		check(nav.clear_line(start, end, big), "Blocked endpoints can still serve a berth")
		for x in range(a.x + 1, b.x):
			var obstacle := Vector2i(x, a.y)
			grid.set_point_solid(obstacle)
			check(not nav.clear_line(start, end, big), "Missed obstacle at %s" % obstacle)
			grid.set_point_solid(obstacle, false)
		grid.set_point_solid(a, false)
		grid.set_point_solid(b, false)
		check(nav.clear_line(start, start, big), "A zero-length course stays open")
		grid.set_point_weight_scale(a + Vector2i(7, 0), 10.)
		check(nav.clear_line(start, end, big), "High cost alone must not block sight")
		var route := nav.find_path(start, end, big)
		check(route.size() > 2, "A shortcut cannot cross the expensive cell the route avoids")
		grid.set_point_weight_scale(a + Vector2i(7, 0), 1.)
		check(nav.find_path(start, end, big) == PackedVector2Array([start, end]), "Clear passage")
	finish()
