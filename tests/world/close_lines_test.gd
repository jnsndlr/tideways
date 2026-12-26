extends "res://tests/rule_test_case.gd"
## The authored map's close lines: shorter, well off land, and open only to captains
## who may go that near. A boat's whole hull keeps in deep water on every one of them.

const HULL_ROOM := 18.0
const DEEP := -3.0
const CLEAR_OF_DOCK := 200.0


func _initialize() -> void:
	var generator := MapGenerator.new()
	generator.route_cache_path = "res://maps/routes/main_story-two_boats.json"
	var plan := Scenario.load_file("res://maps/two_boats.json").region_plan()
	var map := generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)
	var pool := CaptainPool.new()
	check(pool.by_id("tran").shore_clearance == 50.0, "Seamanship nine goes to 50 m")
	check(pool.by_id("stubbs").shore_clearance == 100.0, "Seamanship seven goes to 100 m")
	check(pool.by_id("haugland").shore_clearance == 150.0, "Others keep 150 m")
	var ids := {}
	var much_shorter := 0
	var lane := Ferry.lane_width(FerryHullCatalog.new())
	for route in map.routes:
		check(route.line_for(Captain.ORDINARY_CLEARANCE) == route, "Others sail the ordinary line")
		check(not ids.has(route.id), "Every line has its own ID")
		ids[route.id] = true
		var best := route.line_for(50.0)
		check(best.length <= route.line_for(100.0).length, "Going nearer is never longer")
		much_shorter += int(best.length < route.length * 0.7)
		for line in route.close_lines:
			check(not ids.has(line.id), "Every line has its own ID")
			ids[line.id] = true
			check(line.length < route.length, line.key + " is shorter")
			check(
				(
					line.point_at(0.0).distance_to(route.point_at(0.0)) < 0.1
					and line.point_at(line.length).distance_to(route.point_at(route.length)) < 0.1
				),
				line.key + " runs dock to dock"
			)
			FerryLanes.find_narrows(line, map, generator.terrain, lane)
			_check_water(line, generator.terrain, lane)
	check(much_shorter >= 20, "Going close in opens much shorter lines: %d" % much_shorter)
	# The route Heron sails when a two-boat company starts.
	var heron := map.routes.filter(
		func(r: MapData.Route) -> bool: return r.key == "link-island-2/0-island-7/0"
	)
	check(heron.size() == 1 and heron[0].line_for(50.0) != heron[0], "Heron's route has one")
	finish()


## Down the centre and on both lanes, where two boats share it.
func _check_water(line: MapData.Line, terrain: Terrain, lane: float) -> void:
	var s := CLEAR_OF_DOCK
	while s < line.length - CLEAR_OF_DOCK:
		var p := line.point_at(s)
		var along := (line.point_at(s + 2.0) - line.point_at(s - 2.0)).normalized()
		var side := Vector3.UP.cross(along)
		var out := FerryLanes.offset(line, s, lane).x
		for at: float in [-out - HULL_ROOM, -out, 0.0, out, out + HULL_ROOM]:
			if terrain.height_v(p + side * at) > DEEP:
				check(false, "%s runs aground %.0f m along, %.0f m out" % [line.key, s, at])
				return
		s += 10.0
