extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var route := MapData.Route.new()
	route.length = 100.0
	var near := corridor(5, 20)
	var middle := corridor(23, 40)
	var far := corridor(44, 60)
	middle.docked[0] = Vector2i(0, 1)
	var corridors := [far, near, middle]
	var runs := FerryCorridorRun.for_route(route, true, 2.0, corridors)
	check(runs.size() == 2, "Join a three-metre gap but split a four-metre gap")
	var run := runs[0]
	check(run.entry == 7 and run.exit == 42, "Measure forward from the departure end")
	var reverse := FerryCorridorRun.for_route(route, false, 2.0, corridors)
	check(
		reverse.size() == 2 and reverse[1].entry == 62 and reverse[1].exit == 97,
		"Reverse distances and ordering include the same inset"
	)
	check(run.blocks_dock(0, false) and not run.blocks_dock(0, true), "Keep the blocked end")
	var first := Ferry.new()
	var second := Ferry.new()
	middle.owner = second
	check(run.reserve(first, 7) == second and near.owner == null, "A blocked run takes no passage")
	run.claim_available_from(first, -INF)
	check(near.owner == first and middle.owner == second, "Docked claims preserve other owners")
	run.release_before(first, 22)
	check(near.owner == first, "Keep the passage through its exit")
	run.release_before(first, 22.01)
	check(near.owner == null and middle.owner == second, "Release only passed and owned water")
	middle.owner = null
	check(
		run.reserve(first, 22.01) == null and near.owner == null and middle.owner == first,
		"Reserve remaining water without reclaiming a passed passage"
	)
	run.release_before(first, INF)
	first.free()
	second.free()
	finish()


func corridor(start: float, end: float) -> MarineTraffic.Corridor:
	var shared := MarineTraffic.Corridor.new()
	shared.span[0] = Vector2(start, end)
	shared.docked[0] = Vector2i.ZERO
	return shared
