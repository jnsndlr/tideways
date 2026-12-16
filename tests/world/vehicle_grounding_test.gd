extends "res://tests/rule_test_case.gd"
## Fit the visual models on flat, mild and steep roads. The simulation must keep
## exactly the same path, steering, trailer yaw and saved pitch.
const Ground = preload("res://scripts/world/vehicle_grounding.gd")
var ground := Ground.new()
var worst := 0.0
var cases := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	check_model_contacts()
	for slope in [-.14, -.10, -.05, 0.0, .05, .10, .14]:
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
	for crossfall in [-.14, 0.0, .14]:
		check_grade_break(crossfall)
	check_single_contact()
	check_surface_exit()
	check_deck_parking()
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


func check_surface_exit() -> void:
	# An outbound rig crosses the edge of the sampled street. Its rear wheels
	# stay on pavement after the cab leaves. A later deck drive owns its own pitch.
	var road := Ground.new()
	var a := Vector3(-12, 0, -40)
	var b := Vector3(12, 0, -40)
	var c := Vector3(12, 0, 0)
	var d := Vector3(-12, 0, 0)
	road.surface.add(PackedVector3Array([a, b, c, a, c, d]))
	var rig := VehicleFactory.from_parts(true, "tractor_day", 1, "trailer_carhauler", 1)
	root.add_child(rig)
	rig.road_traffic.fit_wheels = road.fit
	rig.position = Vector3(0, .25, 4)
	rig.drive(PackedVector3Array([Vector3(0, .25, 48)]), rig.finish_road_exit)
	var body := rig.get_child(0) as MeshInstance3D
	var tow := rig.trailer.get_child(0) as MeshInstance3D
	var pin: Vector3 = VehicleData.VARIANTS[rig.trailer_model].pin
	var hitch: Vector3 = VehicleData.VARIANTS[rig.model].hitch
	var wheels := road.axles(rig.trailer_model, tow.mesh)
	var axle := Vector3(0, wheels.z, (wheels.x + wheels.y) * .5)
	rig.advance_service(.01)
	check(
		absf((tow.global_transform * axle).y) < .04,
		"Rear wheels stay grounded after the cab clears"
	)
	for i in 32:
		rig.advance_service(.05)
		check(tow.global_transform.is_finite(), "Finite pose with one or both samples missing")
		check(
			(tow.global_transform * pin).distance_to(body.global_transform * hitch) < .001,
			"Keep hitch attached at surface edge"
		)
	check(
		tow.position.is_equal_approx(-pin) and is_zero_approx(tow.rotation.x),
		"Clear the road offset"
	)
	rig.drive(PackedVector3Array([rig.position + Vector3(0, 2, 10)]))
	rig.advance_service(.1)
	check(
		body.rotation.x < -.05 and is_zero_approx(body.position.y), "Ramp owns cab pitch after exit"
	)
	check(tow.position.is_equal_approx(-pin), "No stale trailer offset on deck")
	rig.free()


func check_single_contact() -> void:
	var road := Ground.new()
	var car := VehicleFactory.from_parts(true, "tractor_day", 1, "trailer_container", 1)
	root.add_child(car)
	var body := car.get_child(0) as MeshInstance3D
	var tow := car.trailer.get_child(0) as MeshInstance3D
	var points := road.axles(car.trailer_model, tow.mesh)
	var back := Vector3(0, points.z, points.x)
	var front := Vector3(0, points.z, points.y)
	var target := tow.global_transform * back
	var edge := target.z + .9
	var a := Vector3(-4, -2, edge - 5)
	var b := Vector3(4, -2, edge - 5)
	var c := Vector3(4, -2, edge)
	var d := Vector3(-4, -2, edge)
	road.surface.add(PackedVector3Array([a, b, c, a, c, d]))
	check(not is_finite(road.surface.height(tow.global_transform * front)), "Front sample off road")
	# The cab has its own higher section across a break in the street mesh.
	road.surface.add(
		PackedVector3Array([Vector3(-10, 0, -6), Vector3(10, 0, -6), Vector3(0, 0, 12)])
	)
	check(road.fit(car, body), "Partial coverage still supplies a pose")
	var point := tow.global_transform * back
	check(is_finite(road.surface.height(point)), "Rear contact remains on road")
	check(absf(point.y + 2.0) < .01, "Anchor the covered wheel instead of the axle centre")
	car.free()


func check_grade_break(crossfall: float) -> void:
	for key in VehicleSpec.TRAILERS:
		var road := Ground.new()
		var paint := 0 if crossfall < 0 else RoadVehicleModel.PAINTS.size() - 1
		var car := VehicleFactory.from_parts(true, "tractor_day", 1, key, paint)
		root.add_child(car)
		car.road_traffic.fit_wheels = road.fit
		var tow := car.trailer.get_child(0) as MeshInstance3D
		var wheels := road.axles(key, tow.mesh)
		var original := tow.mesh
		var mid := (wheels.x + wheels.y) * .5
		var start := tow.global_transform * Vector3(0, wheels.z, mid)
		var a := Vector3(-8, 1.2 - 8 * crossfall, start.z - 8)
		var b := Vector3(8, 1.2 + 8 * crossfall, start.z - 8)
		var c := Vector3(8, -.6 + 8 * crossfall, start.z + 4)
		var d := Vector3(-8, -.6 - 8 * crossfall, start.z + 4)
		road.surface.add(PackedVector3Array([a, b, c, a, c, d]))
		road.surface.add(
			PackedVector3Array([Vector3(-15, 0, -5), Vector3(15, 0, -5), Vector3(0, 0, 15)])
		)
		car.drive(PackedVector3Array([Vector3(0, 0, 40)]))
		car.entering_lot = true
		car.advance_service(.001)
		var touching := 0
		var total := 0
		for part: MeshInstance3D in car.trailer.find_children("*", "MeshInstance3D", true, false):
			for p: Vector3 in part.mesh.get_faces():
				total += 1
				if p.y > .001:
					continue
				var point := part.global_transform * p
				var gap := point.y - road.surface.height(point)
				check(absf(gap) < .025, key + " road contact " + str(gap))
				touching += 1
		check(touching > 0 and total == original.get_faces().size(), "Keep all triangles")
		check_parts(tow, original)
		check_bogie_restore(car, road, tow)
		car.entering_lot = false
		car.advance_service(.01)
		check(tow.mesh == original and tow.get_child_count() == 0, "Reset for the deck")
		car.free()


func check_bogie_restore(car: Vehicle, road: RefCounted, tow: MeshInstance3D) -> void:
	var copy := VehicleFactory.from_parts(true, car.model, 1, car.trailer_model, car.trailer_paint)
	copy.transform = car.transform
	copy.restore_drive_motion(car.drive_motion())
	copy.entering_lot = true
	copy.road_traffic = car.road_traffic
	copy.resume_drive(Callable())
	root.add_child(copy)
	var other := copy.trailer.get_child(0) as MeshInstance3D
	check(
		tow.mesh == other.mesh and tow.get_child_count() == 1 and other.get_child_count() == 1,
		"Share split geometry on Continue"
	)
	if tow.get_child_count() and other.get_child_count():
		var a := tow.get_child(0) as MeshInstance3D
		var b := other.get_child(0) as MeshInstance3D
		check(
			a.mesh == b.mesh and a.global_transform.is_equal_approx(b.global_transform),
			"Same axle pose on Continue"
		)
		var before := a.transform
		road.surface.cells.clear()
		copy.advance_service(.01)
		check(other.get_child_count() == 0 and a.transform == before, "Independent suspension")
	copy.free()


## Compare the unpainted source with complete drawn meshes, including lights
## and both painted and fixed trailers. A new asset must still carry tyres.
func check_model_contacts() -> void:
	for key: String in VehicleData.VARIANTS:
		for paint in [0, RoadVehicleModel.PAINTS.size() - 1]:
			var mesh := RoadVehicleModel.body_mesh(key, paint)
			var low := mesh.get_aabb().position.y
			var expected := Vector3(INF, -INF, low)
			for surface in mesh.get_surface_count():
				for p: Vector3 in mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
					if p.y <= low + .02:
						expected.x = minf(expected.x, p.z)
						expected.y = maxf(expected.y, p.z)
			check(expected.is_finite() and expected.x < expected.y, key + " has wheel contacts")
			check(ground.axles(key, mesh) == expected, key + " matches the rendered tyres")


func check_parts(tow: MeshInstance3D, original: Mesh) -> void:
	var source := original.surface_get_arrays(0)
	var indices := PackedInt32Array()
	for part: MeshInstance3D in tow.get_parent().find_children("*", "MeshInstance3D", true, false):
		var drawn := part.mesh.surface_get_arrays(0)
		for attribute in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR]:
			check(drawn[attribute] == source[attribute], "Keep positions, normals and paint")
		check(part.mesh.surface_get_material(0) == original.surface_get_material(0), "Same finish")
		if drawn[Mesh.ARRAY_INDEX] != null:
			indices.append_array(drawn[Mesh.ARRAY_INDEX])
	indices.sort()
	check(
		indices == PackedInt32Array(range(source[Mesh.ARRAY_VERTEX].size())),
		"Split once per vertex"
	)


## A slot near the ramp leaves little distance to settle before the car stops.
func check_deck_parking() -> void:
	var car := VehicleFactory.from_parts(false, "sedan_compact", 1)
	var restored := VehicleFactory.from_parts(false, "sedan_compact", 1)
	root.add_child(car)
	root.add_child(restored)
	var slot := Transform3D(Basis.IDENTITY, Vector3(0, 2, 15))
	car.drive(PackedVector3Array([Vector3(0, 2, 10), slot.origin]))
	var body := car.get_child(0) as Node3D
	var tipped := false
	for tick in 300:
		car.advance_service(1.0 / 30)
		tipped = tipped or absf(body.rotation.x) > .1
		if car.path.is_empty():
			break
	check(tipped and car.path.is_empty(), "Drive up the ramp and reach the slot")
	car.park_on_deck(slot)
	restored.park_on_deck(slot)
	var fresh := restored.get_child(0) as Node3D
	check(body.transform.is_equal_approx(fresh.transform), "Park level before and after Continue")
	check(is_zero_approx(car.drive_motion().body_pitch), "Leave no ramp pitch for unloading")
	car.free()
	restored.free()
