extends "res://tests/rule_test_case.gd"
const Frontage = preload("res://scripts/world/store_frontage.gd")
const Ground = preload("res://scripts/world/vehicle_grounding.gd")


func _initialize() -> void:
	var lot := MapData.TownLot.new()
	lot.kind = MapData.TownLot.Kind.BIG_BOX
	lot.model = "mega_mart"
	lot.pos = Vector3(14, 2, -38)
	lot.lot_y = 2
	lot.store_drive = PackedVector3Array([Vector3.ZERO, Vector3.FORWARD * 6, Vector3.FORWARD * 18])
	check(not Frontage.accepts(lot), "No change during construction")
	lot.completed = true
	check(Frontage.accepts(lot), "Finished raised left aisle")
	lot.pos.x = -14
	check(not Frontage.accepts(lot), "Right aisle keeps the original model")
	lot.pos.x = 14
	var path := PackedVector3Array()
	for i in range(-50, 51, 2):
		path.append(Vector3(i, 0, 0))
	var graded := Frontage.grade(lot, path)
	check(path[25] == Vector3.ZERO, "Simulation path unchanged")
	check(graded[0] == path[0] and graded[-1] == path[-1], "Keep junction heights")
	var deck := lot.lot_y + Frontage.DECK
	check(is_equal_approx(graded[25].y, deck), "Road meets the raised pad")
	var ground := Ground.new()
	var patch := MeshBuilder.new()
	Frontage.landing(lot, patch, ground)
	for x in [-4.0, 0.0, 4.0]:
		for z in [-6.0, -10.0, -20.0]:
			check(
				is_equal_approx(ground.surface.height(Vector3(x, 0, z)), deck), "Supported approach"
			)
	# Seed 4242 Northpoint has less than 18 m from the junction to the turn.
	var short := path.slice(16)
	var town := MapData.Town.new()
	town.growth_lots.append(lot)
	var plan := StreetPlan.new()
	plan.edges.append({"pts": path.slice(0, 17)})
	plan.edges.append({"pts": short})
	var visual := Frontage.graded_plan(town, plan)
	var ramp: PackedVector3Array = visual.edges[1].pts
	check(
		ramp[0] == visual.edges[0].pts[-1] and ramp[0].y > 0,
		"Both streets meet at one raised junction"
	)
	check(
		plan.edges[1].pts[0] == Vector3(-18, 0, 0) and not plan.edges[0].has("raise_by"),
		"Traffic keeps the original elevation"
	)
	check(visual.edges[0].raise_by >= ramp[0].y, "Raise retaining wall to match")
	lot.completed = false
	check(Frontage.graded_plan(town, plan) == plan, "Unfinished lots use the original streets")
	lot.completed = true
	check(is_equal_approx(ramp[7].y, deck), "Reach the pad before the near aisle edge")
	check(not is_finite(ground.surface.height(Vector3(0, 0, -2))), "Street owns its own slope")
	var visible := Ground.Surface.new()
	visible.add(patch.verts)
	var seam := Vector3(0, 0, -4.5)
	check(is_equal_approx(ground.surface.height(seam), visible.height(seam)), "Use drawn lip")
	check_late_open(lot, short)
	var standard := BigBoxes.mesh_of(lot.model)
	var open := BigBoxes.mesh_of(lot.model, true)
	check(standard[0] != open[0], "Open aisle uses a separate mesh")
	check(
		standard[1].is_equal_approx(open[1]) and standard[2].is_equal_approx(open[2]),
		"Same lot and parking centre"
	)
	check(BigBoxes.mesh_of(lot.model)[0] == standard[0], "Default cache stays independent")
	finish()


func check_late_open(lot: MapData.TownLot, line: PackedVector3Array) -> void:
	var node := preload("res://scripts/world/street_view.gd").create(1, 2, BoxMesh.new())
	var ground := Ground.new()
	var frontage := Frontage.new(
		line, RoadMesh.Style.DASHED, func(_s: float) -> float: return 1.0, 0.0, INF
	)
	frontage.refresh(node, lot, ground)
	var visible := Ground.Surface.new()
	visible.add(node.get_node("Road").mesh.get_faces())
	visible.add(node.get_node("Join").mesh.get_faces())
	check(
		is_zero_approx(visible.height(line[0])),
		"Keep the existing junction when a shop opens later"
	)
	var shoulder := Vector3(-6, 0, 6.25)
	check(
		(
			is_finite(visible.height(shoulder))
			and absf(visible.height(shoulder) - ground.surface.height(shoulder)) < .001
		),
		"Trailer shoulder is drawn and supports wheels"
	)
	node.free()
