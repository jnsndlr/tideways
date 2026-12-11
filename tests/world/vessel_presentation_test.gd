extends "res://tests/rule_test_case.gd"
## Actors expose the rule state; fitting and removing a view only changes what is drawn.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sim := TinyRegion.build().start(root)
	sim.process_mode = Node.PROCESS_MODE_DISABLED
	check_station_fleet(sim)
	check_brig(sim)
	check_held_ferry(sim.ferries[0])
	sim.free()
	finish()


func check_station_fleet(sim: Simulation) -> void:
	for kind: String in CoastGuardBoat.KINDS:
		var boat := CoastGuardBoat.new()
		sim.add_child(boat)
		boat.setup_berth(sim.marine, kind, [[100.0, 200.0, 0.5]])
		check(boat.get_child_count() == 0, "Coast Guard patrol setup leaves the hull undressed")
		NavalVesselView.fit(boat)
		var art := boat.get_child(0) as Node3D
		check(
			(
				art.scene_file_path == "res://assets/models/coast_guard/%s.glb" % kind
				and art.transform.is_equal_approx(Transform3D.IDENTITY)
			),
			"The station boat keeps its own authored hull, scale and bow heading"
		)
		boat.free()


func check_brig(sim: Simulation) -> void:
	var ship := TallShip.new()
	sim.add_child(ship)
	ship.apply_spec(TallShip.make_spec())
	var view := TallShipView.new(ship)
	ship.add_child(view)
	var art := view.get_child(0) as Node3D
	check(
		(
			art.scene_file_path == "res://assets/models/lady_washington.glb"
			and art.basis.is_equal_approx(Basis(Vector3.UP, PI))
		),
		"The brig keeps its textured scene with the bow turned to +Z"
	)
	var player: AnimationPlayer = art.find_children("*", "AnimationPlayer", true, false)[0]
	check(player.assigned_animation == &"SailFurl", "Sails are furled alongside")
	ship.state = TallShip.State.CASTING_OFF
	check(player.assigned_animation == &"SailFurl", "Sails remain furled casting off")
	ship.state = TallShip.State.SAILING
	check(player.assigned_animation == &"SailUnfurl", "Going under sail unfurls the canvas")
	player.advance(player.current_animation_length + 0.1)
	check(player.assigned_animation == &"SailBillow", "Unfurl finishes into the billow loop")
	ship.state = TallShip.State.COMING_IN
	check(player.assigned_animation == &"SailBillow", "Sails stay set on the approach")
	ship.state = TallShip.State.WARPING_IN
	check(player.assigned_animation == &"SailFurl", "Sails furl while warping alongside")
	ship.remove_child(view)
	ship.state = TallShip.State.SAILING
	ship.add_child(view)
	check(player.assigned_animation == &"SailUnfurl", "Refitting observes the current sail state")
	ship.free()


func check_held_ferry(ferry: Ferry) -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	ferry.berth = FerryLayUp.Berth.TIED_UP
	ferry.passengers_aboard.append({"dest": 0})
	ferry.advance_service(0.0)
	check(ferry.held_aboard() and ferry.get_child_count() == 0, "Holding travelers needs no art")
	var view := FerryView.new(ferry)
	ferry.add_child(view)
	var icon: Node3D
	for child in view.get_children():
		if child.scene_file_path == "res://assets/models/warning_icon.glb":
			icon = child
	check(icon != null and icon.visible, "Fitting a view shows the held ferry warning")
	if icon:
		for direction in [Vector3.FORWARD, Vector3.RIGHT]:
			cam.global_position = ferry.global_position + direction * 60.0 + Vector3.UP * 20.0
			ferry.advance_service(0.0)
			var facing := icon.global_basis.z.normalized()
			check(facing.is_equal_approx(direction), "Warning turns to face the camera")
		ferry.passengers_aboard.clear()
		ferry.advance_service(0.0)
		check(not icon.visible, "An empty ferry leaves no visible warning")
	cam.free()
