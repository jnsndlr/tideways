extends "res://tests/rule_test_case.gd"
const Trial = preload("res://scripts/world/street_grade_trial.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	_check_grade_trial()
	_check_pad_diagonals()
	_check_street_growth()
	var raw := StreetPlan.new()
	raw.nodes = PackedVector3Array(
		[Vector3.ZERO, Vector3(1, 0, 1), Vector3(48, 2, 3), Vector3(-13, 0, 0)]
	)
	for pair: Vector2i in [Vector2i(0, 2), Vector2i(1, 2), Vector2i(0, 3), Vector2i(0, 1)]:
		raw.edges.append(
			{
				"a": pair.x,
				"b": pair.y,
				"pts": PackedVector3Array([raw.nodes[pair.x], raw.nodes[pair.y]])
			}
		)
	raw.edges.append(
		{"a": 0, "b": -1, "pts": PackedVector3Array([Vector3.ZERO, Vector3(3, 0, -45)])}
	)
	var junction := Plan.new()
	var joined := StreetJunctionPlan.joined(raw, Vector3.ZERO)
	junction.build(raw, joined, Vector3.ZERO, Vector3.BACK * 26, Vector3.BACK)
	check(
		junction.street_for_edge.get(1) == 0 and not junction.street_for_edge.has(3),
		"Duplicate maps to original and internal link is excluded"
	)
	check(
		junction.movements.size() == 12,
		"Every arm including the short side street has four movements"
	)
	check(raw.edges[1].pts.size() == 2, "Raw street is intact")
	check(junction.setbacks[2] == 13, "Start at the end of a short street")
	var bent := PackedVector3Array(
		[Vector3.ZERO, Vector3(0, 0, 2), Vector3.ZERO, Vector3(48, 2, 3)]
	)
	var turns := junction.turns(bent)
	check(turns.size() == 4 and turns[0].street == 0, "Ignore a short connector inside the square")
	var loop := PackedVector3Array(
		[Vector3.ZERO, Vector3(-13, 0, 0), Vector3(-45, 0, 0), Vector3(0, 0, 1), Vector3(48, 2, 3)]
	)
	var routes := Drives.new()
	var site := MapData.Town.new()
	site.road_main_a = PackedVector3Array([Vector3.BACK * 26, Vector3.ZERO])
	site.road_main_b = loop
	site.plaza = junction
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	routes.rebuild(site, arrivals, exits)
	check(arrivals.size() == 3 and exits.size() == 1, "Preserve the route and booth count")
	check(
		(
			turns.size() == 4
			and exits.size() == 1
			and arrivals.size() == 3
			and exits[0] == turns[0].line
			and arrivals[0] == turns[1].line
		),
		"Both directions take the final street"
	)
	check(site.road_main_b == loop, "Do not rewrite the town graph")
	var gen := MapGenerator.new()
	seed(123)
	var region := gen.generate(123)
	var found := false
	var compact := false
	for town in region.towns:
		if town.name not in ["Northpoint", "Bramble Bay"]:
			continue
		var square := town.road_main_a[-1]
		var entrance := town.road_main_a[0]
		junction.build(
			town.street_plan, StreetJunctionPlan.for_town(town), square, entrance, town.dock_dir
		)
		if town.name == "Bramble Bay":
			compact = true
			check(
				(
					junction.compact
					and junction.short_arms.is_empty()
					and junction.movements.size() == 4
				),
				"Short apron needs a compact design"
			)
		else:
			found = true
		check(
			(
				junction.compact
				or (junction.movements.size() == 12 and junction.street_for_edge.get(9) == 49)
			),
			"Three paved arms, with duplicate street mapped"
		)
		var signatures := {}
		for m in junction.movements:
			var line: PackedVector3Array = m.line
			var exit: bool = m.booth == Plan.EXIT
			var v: float = Layout.EXIT_V if exit else [-14.85, -8.85, -2.85][m.booth]
			check(
				line[0 if exit else -1].is_equal_approx(
					(
						entrance
						+ town.lateral() * v
						+ (town.dock_dir * 10.0 if exit and not junction.compact else Vector3.ZERO)
					)
				),
				"Exact lane endpoint"
			)
			check(
				simple(line) and simple(m.left) and simple(m.right),
				"No crossing %s/%s" % [m.street, m.booth]
			)
			signatures[Vector2i(m.street, m.booth)] = true
		check(
			signatures.size() == (4 if junction.compact else 12),
			"Each street and booth pair appears once"
		)
		check(junction.movements[1].conflicts(junction.movements[2]), "Shared entry conflicts")
	check(found and compact, "Both reference towns generated")
	_check_street_mouths()
	_freight_corner()
	finish()


func simple(line: PackedVector3Array) -> bool:
	for i in range(1, line.size()):
		var a := Vector2(line[i - 1].x, line[i - 1].z)
		var b := Vector2(line[i].x, line[i].z)
		if (
			a.distance_to(b) < 0.001
			or (
				absf(line[i].y - line[i - 1].y)
				> MapGenerator.ROAD_GRADE_STEEP * a.distance_to(b) + 0.001
			)
		):
			return false
		for j in range(i + 2, line.size()):
			var c := Vector2(line[j - 1].x, line[j - 1].z)
			var d := Vector2(line[j].x, line[j].z)
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return false
	return true


func _check_street_mouths() -> void:
	# Seed 123, Bramble Bay node 13. Edges 1 and 4 continue across the slope,
	# while edge 5 joins obliquely where the frame 5200 pickup turned.
	var uphill := Vector3(-1.1775, 0.0, -1.5461).normalized()
	var branch := Vector3(1.9789, 0.0, -0.1337).normalized()
	var arms: Array[Vector3] = [uphill, -uphill, branch]
	var reach := RoadGeometry.junction_reach(arms)
	check(is_equal_approx(reach[0], RoadGeometry.HALF_WIDTH + 1.0), "Keep the wide side short")
	check(reach[1] > reach[0] and reach[2] == reach[1], "Set back both sides of the tight turn")
	arms.reverse()
	var reversed := RoadGeometry.junction_reach(arms)
	reversed.reverse()
	check(reach == reversed, "Street order cannot change mouth offsets")
	var slope := PackedVector3Array([Vector3.ZERO, Vector3(3, 0.4, 0), Vector3(12, 1.6, 0)])
	check(RoadGeometry.heading(slope, true) == Vector3.LEFT, "Heading ignores elevation")
	var point := RoadGeometry.point_along(slope, false, 6.0)
	check(point.is_equal_approx(Vector3(6, 0.8, 0)), "Use horizontal distance on the slope")
	check(point.is_equal_approx(RoadGeometry.point_along(slope, true, 6.0)), "Match the other end")
	check(RoadGeometry.point_along(slope, true, 20.0) == slope[0], "Never extrapolate a short arm")


## A future street is part of the plan before the first lot opens on it.
func _check_street_growth() -> void:
	var town := MapData.Town.new()
	town.dock_dir = Vector3.BACK
	town.road_main_a = PackedVector3Array([Vector3(0, 1, 26), Vector3.ZERO])
	var arm := PackedVector3Array([Vector3.ZERO, Vector3(48, 0, 0)])
	town.road_lanes.append(arm)
	town.street_plan = StreetPlan.new()
	town.street_plan.nodes = arm
	town.street_plan.edges.append({"a": 0, "b": 1, "pts": arm})
	var plan := Plan.new()
	plan.build_for_town(town)
	town.plaza = plan
	var drives := Drives.new()
	var arrivals: Array[PackedVector3Array] = []
	var exits: Array[PackedVector3Array] = []
	drives.rebuild(town, arrivals, exits)
	check(not plan.square_only, "Keep the planned street")
	check(arrivals.size() == 3 and exits.size() == 1, "Square has all routes")
	var start := Vector3.RIGHT * plan.gates[0]
	var straight := PackedVector3Array([start, start + town.road_main_a[0]])
	check(arrivals[0] == straight, "Unbuilt street starts at the square at the right height")
	check(exits[0][-1] == Vector3.RIGHT * Layout.EXIT_V, "Return to the square")
	var rig := plan.place_square_arrival(arrivals[0], 22, 0)
	check(rig[0].distance_to(start) > 11, "Trailer tail fits on the apron")
	town.street_built[0] = 1
	drives.rebuild(town, arrivals, exits)
	check(arrivals[0] == plan.movements[1].line, "New frontage activates its approach")
	check(exits[0] == plan.movements[0].line, "Exit follows the new street")
	check(plan.place_square_arrival(arrivals[0], 22, 0) == arrivals[0], "Keep the street turn")


func _check_grade_trial() -> void:
	check(Trial.select(123, {}) == null, "Default streets unchanged")
	check(Trial.select(4242, {"street-grades": ""}) == null, "Other seeds unchanged")
	check(Trial.select(7, {}) == null, "Fox Island requires explicit grading")
	check(Trial.select(7, {"street-grades": ""}) != null, "Fox Island fork selected")
	check(
		Trial.select(123, {"street-grades": "", "terminal-pair": ""}) == null, "Do not mix pilots"
	)
	var paired := {"street-grades": "", "terminal-pair": "", "probe-paired-grade": ""}
	check(Trial.select(123, paired) != null, "Explicit Northpoint crossing probe")
	check(Trial.select(42, paired) == null, "No paired crossing on other seeds")
	paired["northpoint-plaza"] = ""
	check(Trial.select(123, paired) == null, "Standalone plaza stays isolated")
	paired.erase("northpoint-plaza")
	paired.erase("street-grades")
	check(Trial.select(123, paired) == null, "The probe cannot enable grading by itself")
	var town := MapData.Town.new()
	town.id = 7
	var plan := StreetPlan.new()
	var end := Vector3(30, 3, 0)
	plan.nodes = PackedVector3Array([Vector3.ZERO, end])
	var points := PackedVector3Array([Vector3.ZERO, Vector3(5, .5, 0), Vector3(12, 1.2, 0), end])
	plan.edges.append({"a": 0, "b": 1, "pts": points})
	var reverse := points.duplicate()
	reverse.reverse()
	plan.edges.append({"a": 1, "b": 0, "pts": reverse})
	plan.edges.append({"a": 1, "b": -1, "pts": reverse})
	var key := Vector2i(7, 0)
	var trial := Trial.new(key, Vector3.ZERO)
	var view := trial.street_plan(town, plan)
	check(view.edges[0].pts[1] == Vector3(5, 0, 0), "Level the crossing")
	check(view.edges[1].pts[2] == Vector3(5, 0, 0), "Reverse arm shares the grade")
	check(view.edges[0].pts[2].y > 0 and view.edges[0].pts[2].y < 1.2, "Blend into existing slope")
	check(view.edges[0].pts[-1] == end and view.edges[2].pts == reverse, "Preserve links")
	check(plan.edges[0].pts == points and plan.edges[1].pts == reverse, "Do not move traffic")
	var terrain := Terrain.new(123, Terrain.CELL * 2)
	terrain.h_grid.resize(25)
	terrain.h_grid.fill(1.0)
	terrain.pinned.resize(25)
	terrain.pinned[13] = 1
	var crossing := MeshInstance3D.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3(-6, 0, -6), Vector3(0, 0, 6), Vector3(12, 0, -6)]
	)
	crossing.mesh = ArrayMesh.new()
	crossing.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var caps: Dictionary[int,float] = {}
	var surface := preload("res://scripts/world/road_surface.gd").new()
	var joins := {key: [crossing, []]}
	crossing.visible = false
	trial.prepare({}, joins, terrain, caps, surface)
	check(caps.is_empty(), "Ignore hidden crossings")
	crossing.visible = true
	trial.prepare({}, joins, terrain, caps, surface)
	check(caps.has(12) and caps[12] < 0 and not caps.has(13), "Clear pavement but preserve pads")
	check(terrain.h_grid[12] == 1.0, "No change to terrain used by simulation")
	crossing.free()


func _freight_corner() -> void:
	const View = preload("res://scripts/world/street_view.gd")
	for angle in [0., 1.2, PI]:
		var plan := StreetPlan.new()
		var feeder := Vector3.RIGHT.rotated(Vector3.UP, angle)
		var branch := feeder.cross(Vector3.UP)
		var centre := -feeder * 60.
		var arms: Array[Vector3] = [feeder, branch, -feeder]
		var entry := [centre, arms, [], []]
		for arm in arms:
			entry[3].append([PackedVector3Array([centre, centre + arm * 60.]), false, 0])
		var reach := PackedFloat32Array([7., 7., 7.])
		check(
			View.freight_turn(plan, entry, reach) == Vector2i(0, 1),
			"Find the feeder turn after rotation"
		)
		check(reach == PackedFloat32Array([17., 20., 7.]), "Extend only the freight corner")
		entry[3][0][0] = PackedVector3Array([centre, centre + feeder * 40.])
		check(
			View.freight_turn(plan, entry, reach) == Vector2i(-1, -1),
			"Leave unrelated streets alone"
		)


func _check_pad_diagonals() -> void:
	var trial := Trial.new()
	var terrain := Terrain.new(123, Terrain.CELL * 2)
	terrain.h_grid.resize(25)
	terrain.h_grid.fill(1.0)
	terrain.pinned.resize(25)
	terrain.pinned[6] = 1
	terrain.pinned[8] = 1
	terrain.h_grid[6] = 3.
	terrain.h_grid[8] = 3.
	var caps: Dictionary[int,float] = {12: 0.8}
	trial.clear_pads(terrain, caps, Rect2i(2, 2, 1, 1))
	check(
		trial.pad_diagonals.has(6) and trial.pad_diagonals.has(7),
		"Protect both diagonal orientations beside a high pad"
	)
	check(trial.pad_diagonals.size() == 2, "Leave the other cells alone")
	check(
		terrain.h_grid[6] == 3. and terrain.h_grid[12] == 1., "Leave the simulation heights intact"
	)
