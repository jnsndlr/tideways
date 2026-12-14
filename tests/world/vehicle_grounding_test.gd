extends "res://tests/rule_test_case.gd"
## Fit the visual models on a mild road grade. The simulation must keep
## exactly the same path, steering, trailer yaw and saved pitch.
const Ground = preload("res://scripts/world/vehicle_grounding.gd")
var ground := Ground.new()
var worst := 0.0
var cases := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for slope in [-.05, .05]:
		ground = Ground.new()
		var a := Vector3(-20, -40 * slope, -40)
		var b := Vector3(20, -40 * slope, -40)
		var c := Vector3(20, 40 * slope, 40)
		var d := Vector3(-20, 40 * slope, 40)
		ground.surface.add(PackedVector3Array([a, b, c, a, c, d]))
		check_reopen(slope, false)
		check_reopen(slope, true)
		for key in VehicleSpec.VEHICLES:
			exercise(false, key, "", slope)
		for key in VehicleSpec.TRUCKS:
			if key != "rig":
				exercise(true, key, "", slope)
		for cab in VehicleSpec.TRACTORS:
			for tow in VehicleSpec.TRAILERS:
				exercise(true, cab, tow, slope)
	print("Grounding cases ", cases, " worst wheel error ", worst)
	check(worst < .04, "Wheel contacts stay within four centimetres on constant grades")
	finish()


func exercise(truck: bool, key: String, tow: String, slope: float) -> void:
	var car := VehicleFactory.from_parts(truck, key, 0, tow, -1 if tow.is_empty() else 0)
	root.add_child(car)
	car.road_traffic.fit_wheels = ground.fit
	car.drive(PackedVector3Array([Vector3(0, 20 * slope, 20), Vector3(0, 30 * slope, 30)]))
	car.entering_lot = true
	car.advance_service(.1)
	var saved := car.drive_motion()
	var body := car.get_child(0) as MeshInstance3D
	measure(body, key, slope)
	if car.trailer:
		var mesh := car.trailer.get_child(0) as MeshInstance3D
		measure(mesh, tow, slope)
		var pin: Vector3 = mesh.global_transform * VehicleData.VARIANTS[tow].pin
		var hitch: Vector3 = body.global_transform * VehicleData.VARIANTS[key].hitch
		check(pin.distance_to(hitch) < .001, "Hitch remains attached")
	var other := VehicleFactory.from_parts(truck, key, 0, tow, -1 if tow.is_empty() else 0)
	root.add_child(other)
	other.drive(PackedVector3Array([Vector3(0, 20 * slope, 20), Vector3(0, 30 * slope, 30)]))
	other.entering_lot = true
	other.advance_service(.1)
	check(
		other.drive_motion() == saved and car.transform == other.transform, "Preserve driving state"
	)
	other.road_traffic.fit_wheels = ground.fit
	other.restore_drive_motion(saved)
	other.resume_drive(Callable())
	check(other.get_child(0).transform.is_equal_approx(body.transform), "Restore visual pose")
	car.free()
	other.free()
	cases += 1


func measure(mesh: MeshInstance3D, key: String, slope: float) -> void:
	var axles := ground.axles(key, mesh.mesh)
	for z in [axles.x, axles.y]:
		var p := mesh.global_transform * Vector3(0, axles.z, z)
		worst = maxf(worst, absf(p.y - p.z * slope))


func check_reopen(slope: float, outbound: bool) -> void:
	var car := VehicleFactory.from_parts(true, "tractor_day", 1, "trailer_carhauler", 1)
	root.add_child(car)
	car.road_traffic.fit_wheels = ground.fit
	car.drive(
		PackedVector3Array([Vector3(0, 20 * slope, 20), Vector3(0, 30 * slope, 30)]),
		car.finish_road_exit if outbound else Callable()
	)
	car.entering_lot = not outbound
	car.advance_service(.1)
	var record := (
		JSON.parse_string(JSON.stringify(VehicleMotionSnapshot.capture(car), "", true, true))
		as Dictionary
	)
	# Continue restores motion before assigning road traffic and attaching the vehicle.
	var copy := VehicleFactory.from_parts(true, "tractor_day", 1, "trailer_carhauler", 1)
	check(VehicleMotionSnapshot.restore(record, copy), "Decode moving rig")
	copy.resume_drive(copy.finish_road_exit if outbound else Callable())
	copy.entering_lot = not outbound
	copy.road_traffic = car.road_traffic
	root.add_child(copy)
	for frame in 2:
		var context := "outbound=%s slope=%s frame=%s" % [outbound, slope, frame]
		check(
			copy.get_child(0).transform.is_equal_approx(car.get_child(0).transform),
			"Cab pose " + context
		)
		check(
			copy.trailer.get_child(0).transform.is_equal_approx(car.trailer.get_child(0).transform),
			"Trailer pose " + context
		)
		car.advance_service(.1)
		copy.advance_service(.1)
	car.free()
	copy.free()
