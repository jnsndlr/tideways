extends SceneTree
## Town roads sit in the ground: every road starts on its lot (or the junction it
## leaves), climbs no steeper than MapGenerator.ROAD_GRADE_STEEP (the road up from
## the lot, ROAD_GRADE_CLIMB; most stay within ROAD_GRADE), and has the ground graded
## just under it (Terrain.ROAD_DROP) along its middle, and clear of its shoulders
## (away from the town centre, where the streets meet).
##   godot --headless --path . --script tests/world/road_grade_test.gd

const SEEDS := [123, 4242, 777]
func _initialize() -> void:
	if not _steep_road_keeps_its_dock_height():
		push_error("A steep road lost its pinned start or exceeded the allowed rise")
		quit(1)
		return
	if not _joining_road_keeps_downhill_street_clear():
		push_error("A joining road raised the ground above the existing downhill road bed")
		quit(1)
		return
	if not _watchtower_entry_is_level():
		push_error("The Port Rosario watchtower entrance is not level with its footing")
		quit(1)
		return
	var roads := 0
	for seed_value: int in SEEDS:
		var gen := MapGenerator.new()
		var map := gen.generate(seed_value)
		for isl in map.towns:
			if isl.road_main_a.is_empty():
				continue
			var failure := _check_square(isl)
			if failure.is_empty():
				failure = _check_holding_lot(isl, gen.terrain)
			if failure.is_empty():
				failure = _check(isl, gen.terrain)
			if not failure.is_empty():
				push_error("Seed %d, %s: %s" % [seed_value, isl.name, failure])
				quit(1)
				return
			roads += 1
	if roads == 0:
		push_error("No town roads to check")
		quit(1)
		return
	print("Checked the roads of %d towns" % roads)
	print("TEST PASSED")
	quit(0)


## This hillside needs the full grade allowance even after easing. A dock
## pins the first sample and the road eases into its climb from that height.
func _steep_road_keeps_its_dock_height() -> bool:
	var ground := PackedFloat32Array([-4, -2, 0, 2, 6, 10, 16, 20, 30, 42, 58])
	var heights := RoadGrading.fit(ground, 4.0, 0.18, 3.25)
	return (
		heights.size() == ground.size()
		and heights[0] == 3.25
		and is_equal_approx(heights[1], 3.3349829)
		and is_equal_approx(heights[-1], 9.4600563)
	)


## A level service road joins a street that continues downhill beyond the junction.
func _joining_road_keeps_downhill_street_clear() -> bool:
	var t := Terrain.new(0, Terrain.CELL * 12)
	t.h_grid.resize(t.e_grid.size())
	var street := PackedVector3Array([Vector3(0, 12, -32), Vector3(0, 4, 32)])
	var spur := PackedVector3Array([Vector3(-32, 8, 0), Vector3(0, 8, 0)])
	t.add_roads([street] as Array[PackedVector3Array], MapGenerator.ROAD_CORE, 4.0)
	var before := t.h_grid.duplicate()
	var caps := t.road_cap.duplicate()
	if not is_equal_approx(t.height_at(0, 0), 8.0 - Terrain.ROAD_DROP):
		return false
	t.add_roads([spur] as Array[PackedVector3Array], RoadGeometry.HALF_WIDTH, 4.0)
	for i in caps.size():
		if not is_nan(caps[i]) and t.h_grid[i] > before[i] + 0.0001:
			return false
	return is_equal_approx(t.height_at(-Terrain.CELL * 4.0, 0), 8.0 - Terrain.ROAD_DROP)


## The watchtower sits at the end of the station road, with its door facing the road.
func _watchtower_entry_is_level() -> bool:
	var gen := MapGenerator.new()
	gen.generate_from(
		MapLayout.load_file(MapLayout.MAIN_STORY),
		Scenario.load_file(Scenario.OPENING).region_plan()
	)
	var tower := CoastGuardLayout.WATCH_TOWER
	var entry_y := gen.terrain.height_at(tower.x, tower.y + 2.05)
	for x: float in [-5.0, 0.0, 5.0]:
		for z: float in [-5.0, 0.0, 5.0]:
			if absf(gen.terrain.height_at(tower.x + x, tower.y + z) - entry_y) > 0.15:
				return false
	return true


func _check(isl: MapData.Town, t: Terrain) -> String:
	var main := isl.road_main_a
	if absf(main[0].y - isl.lot_y) > 0.01:
		return "main road starts at %.2f, lot at %.2f" % [main[0].y, isl.lot_y]
	# The three ticket approaches widen the road on the inbound side.
	var length := (main[0] - main[-1]).dot(isl.dock_dir)
	for p in main:
		var spread := Layout.ticket_spread((main[0] - p).dot(isl.dock_dir), length)
		if spread <= 0.0:
			break
		var outer := p - isl.lateral() * (RoadMesh.HALF + Layout.TICKET_EXTRA_WIDTH * spread)
		# Where the front street leaves the square across the ticket fan, it sets the ground.
		var crossed := false
		for front in isl.road_cross + isl.road_lanes:
			for q in front:
				if Vector2(q.x - outer.x, q.z - outer.z).length() < RoadMesh.HALF + 3.0:
					crossed = true
		if crossed:
			continue
		var gap := p.y - t.height_v(outer)
		if gap < -0.06 or gap > 1.5:
			return "ground %.2f m below the outer ticket lane at %s" % [gap, outer]
	var lines: Array[PackedVector3Array] = [main]
	if isl.road_main_b.size() > 1:
		lines.append(isl.road_main_b)
	lines.append_array(isl.road_cross)
	var centre := main[main.size() - 1]
	for line in lines:
		if line != main and line[0].distance_to(centre) > 0.01:
			return "a street doesn't leave from the town square"
	var junctions: Array[Vector3] = [centre]
	for lane in isl.road_lanes:
		junctions.append(lane[0])
	lines.append_array(isl.road_lanes)
	for line in lines:
		for i in line.size():
			var p := line[i]
			if i > 0:
				var q := line[i - 1]
				var run := Vector2(p.x - q.x, p.z - q.z).length()
				var limit := (
					MapGenerator.ROAD_GRADE_CLIMB
					if line == main or line == isl.road_main_b
					else MapGenerator.ROAD_GRADE_STEEP
				)
				if absf(p.y - q.y) > run * limit + 0.001:
					return "grade %.1f%% at %s" % [absf(p.y - q.y) / run * 100.0, p]
			var d := line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]
			d.y = 0.0
			var right := d.normalized().cross(Vector3.UP)
			# Where streets meet, the ground follows whichever is nearer.
			# Where two streets meet or pass close, the ground follows whichever is nearer.
			var at_junction := false
			for j in junctions:
				if p.distance_to(j) < 14.0:
					at_junction = true
			for other in lines:
				if other == line or at_junction:
					continue
				for q in other:
					if (
						Vector2(q.x - p.x, q.z - p.z).length()
						< (MapGenerator.ROAD_CORE + 4.0) * 2.0
					):
						at_junction = true
						break
			if at_junction:
				continue
			var g := t.height_v(p)
			# Grid points on a steep, curving climb interpolate a little off either
			# way: never up through the road, nor down past its skirt.
			var floor_gap := 0.0 if line == main or line == isl.road_main_b else -0.06
			if p.y - g < floor_gap or p.y - g > RoadMesh.SKIRT:
				return "ground %.2f m under the road's middle at %s" % [p.y - g, p]
			# At the edges, the ground between grid points may come up a little, but
			# not through the shoulder, nor so far down the skirt shows a gap.
			for v: float in [-RoadMesh.HALF, RoadMesh.HALF]:
				var gap := p.y - RoadMesh.SHOULDER_DROP - t.height_v(p + right * v)
				# Curving streets cross the 4 m grid at angles: allow a little more there.
				var under := -0.06 if line == main or line == isl.road_main_b else -0.2
				if gap < under or gap > RoadMesh.SKIRT:
					return "ground %.2f m under the shoulder at %s (%+.0f m across)" % [gap, p, v]
	return ""


## On seed 123 the nearest street node was outside each lot at Bramble Bay
## and Driftwood, but the road from the square crossed the holding lanes.
func _check_holding_lot(town: MapData.Town, terrain: Terrain) -> String:
	var lot := town.lot_xform()
	var local := lot.affine_inverse()
	var joined := false
	for road in town.road_lanes:
		if road[0].distance_to(town.road_main_a[-1]) < 0.01:
			joined = true
		for point in road:
			var p := local * point
			if absf(p.x) < town.lot_half_width and p.z > Layout.LOT_BACK and p.z < Layout.LOT_FRONT:
				return "town road crosses the holding lot at %s" % point
	if not joined and not town.road_lanes.is_empty():
		return "the square lost its connection to the streets"
	for x in range(-int(town.lot_half_width), int(town.lot_half_width) + 1):
		for u in range(int(Layout.LOT_BACK), int(Layout.LOT_FRONT) + 1):
			var point := lot * Vector3(x, Layout.LOT_Y, u)
			if terrain.height_v(point) > town.lot_y:
				return "graded ground rises through the holding lot at %s" % point
	return ""


func _check_square(town: MapData.Town) -> String:
	var plan := StreetJunctionPlan.for_town(town)
	if plan == null:
		return ""
	var seen := {}
	var square := town.road_main_a[-1]
	for edge in plan.edges:
		var line: PackedVector3Array = edge.pts
		if line.is_empty():
			continue
		for at_start in [true, false]:
			var point := line[0] if at_start else line[-1]
			if point.distance_to(square) >= RoadGeometry.HALF_WIDTH * 2.0:
				continue
			if not point.is_equal_approx(square):
				return "Two junctions occupy the ferry square"
			var arm: int = edge.b if at_start else edge.a
			if arm >= 0 and seen.has(arm):
				return "Duplicate road into the ferry square"
			seen[arm] = true
	return ""
