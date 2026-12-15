extends "res://tests/rule_test_case.gd"


class Docked:
	extends MarinaBoat
	var dwell := 1.0
	var order: Array[String]

	func _tick_individual(_delta: float) -> void:
		order.append(vessel_name)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if not FleetKernel.available:
		finish()
		return
	var group := MarinaBoat.BerthGroup.new()
	var order: Array[String] = []
	var boats: Array[Docked] = []
	for label in ["First", "Second", "Third"]:
		var boat := Docked.new()
		boat.vessel_name = label
		boat.order = order
		boat.berth_lead = boats.is_empty()
		root.add_child(boat)
		group.add(boat)
		boats.append(boat)
	check(
		group.tick(0.01) and order.is_empty(), "Waiting berths keep their departure opportunities"
	)
	var heading := FleetKernel.sleeping_heading(boats[0].get_instance_id())
	check(heading.length_squared() > 0.99, "A berthed hull retains its current clearance heading")
	check(group.tick(12.0), "A time step covering tied departures must wake the entire group")
	check(
		order == ["First", "Second", "Third"],
		"Tied departures get one opportunity each in tree order"
	)
	for boat in boats:
		check(
			boat.berth_group == null and boat.is_physics_processing(),
			"Each vessel resumes normal updates"
		)
		var id := boat.get_instance_id()
		boat.free()
		check(
			FleetKernel.sleeping_heading(id) == Vector2.ZERO,
			"Freed berths release their cached poses"
		)
	check_near_and_distant_motion()
	finish()


func check_near_and_distant_motion() -> void:
	var planes := PackedFloat64Array()
	for i in 6:
		planes.append_array(PackedFloat64Array([0, 1, 0, 1000]))
	planes.append_array(PackedFloat64Array([0, 20, 0]))
	FleetKernel.camera_planes(planes)
	for distance in [20.0, 1200.0]:
		var boat := Docked.new()
		root.add_child(boat)
		var id := boat.get_instance_id()
		var center := Vector2(distance, 0)
		FleetKernel.move_berthed(id, 0.01, 0, center)
		var display := boat.transform
		var heading := FleetKernel.sleeping_heading(id)
		FleetKernel.move_berthed(id, 0.05, 0, center)
		check(
			heading != FleetKernel.sleeping_heading(id),
			"Every berth updates its logical hull heading"
		)
		check(
			(display != boat.transform) == (distance < 350),
			"Close berth motion updates on every frame"
		)
		boat.free()
	FleetKernel.camera_planes(PackedFloat64Array())
