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
	var standard := BigBoxes.mesh_of(lot.model)
	var open := BigBoxes.mesh_of(lot.model, true)
	check(standard[0] != open[0], "Open aisle uses a separate mesh")
	check(
		standard[1].is_equal_approx(open[1]) and standard[2].is_equal_approx(open[2]),
		"Same lot and parking centre"
	)
	check(BigBoxes.mesh_of(lot.model)[0] == standard[0], "Default cache stays independent")
	finish()
