extends "res://tests/rule_test_case.gd"
## Check the three independent choices at a real terminal, including partial asset installs.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var authored := not "--classic-slip" in OS.get_cmdline_user_args()
	var span := authored and ResourceLoader.exists("res://assets/models/slip_mid.glb")
	var trestle := span and ResourceLoader.exists("res://assets/models/trestle_mid.glb")
	var guides := authored
	for file in ["ferry_dolphin_lod", "ferry_dolphin_small_lod", "wing_wall_lod"]:
		guides = guides and ResourceLoader.exists("res://assets/models/%s.glb" % file)
	check(SlipModel.authored_trestle == trestle, "The trestle needs the transfer span")
	_check_paved_corners(trestle)
	var region := TinyRegion.build()
	var sim := region.start(root)
	for terminal: Terminal in sim.terminals.values():
		check((terminal.slip_ramps[0] != null) == span, "Ramp state follows span availability")
		check(
			(terminal.slip_guides[0] != null) == guides, "Fitted guides need all three guide models"
		)
	if span:
		var towers := Models.slip_mesh("towers")
		check(towers == Models.slip_mesh("towers"), "Fixed towers share one immutable mesh")
		check(towers != Models.slip_mesh("span"), "The moving span has its own geometry")
	if trestle:
		check(
			not SlipModel.trestle_part("landing").verts.is_empty(), "The landing has deck geometry"
		)
	sim.free()
	finish()


func _check_paved_corners(authored: bool) -> void:
	var town := MapData.Town.new()
	town.approach_bays = 2
	town.lot_y += Layout.approach_rise(2)
	var u := town.lot_front_u()
	for sv in [-30.0, 30.0, -60.0, 60.0, -90.0, 90.0]:
		var outer := absf(sv) >= Layout.SLIP_SPACING
		town.plaza = preload("res://scripts/map/terminal_junction.gd").new() if outer else null
		var side := -signf(sv)
		var deck := MeshBuilder.new()
		var edge := 7.5
		if authored:
			edge = Layout.TRESTLE_ROAD_HALF
			var bay := SlipModel.trestle_part("bay")
			SlipModel.append_on_profile(
				deck, bay, Transform3D.IDENTITY, sv, u, town.road_y, u, outer
			)
		else:
			SlipModel.append_plain_trestle(deck, town, sv, Layout.PIER_END, false)
		var mouth := Vector3(
			sv + side * (edge + (35.0 if outer else Layout.TRESTLE_FLARE)), town.lot_y, u
		)
		var joint := Vector3(
			sv + side * edge, town.road_y(u + Layout.TRESTLE_BAY), u + Layout.TRESTLE_BAY
		)
		check(_has_vertex(deck, mouth), "Paving reaches the inside corner")
		check(_has_vertex(deck, joint), "The next bay still fits")
		var gap := SlipModel.mouth(sv, outer)
		check(gap.x < mouth.x and gap.y > mouth.x, "The lot rail leaves the corner open")
	for sv in [0.0, -60.0, 60.0]:
		var gap := Vector2(sv + Layout.TRESTLE_V_WALK, sv + Layout.TRESTLE_V_OUT)
		check(SlipModel.mouth(sv) == gap, "Unpaired mouths stay unchanged")


func _has_vertex(deck: MeshBuilder, point: Vector3) -> bool:
	for vertex in deck.verts:
		if vertex.distance_to(point) < 0.001:
			return true
	return false
