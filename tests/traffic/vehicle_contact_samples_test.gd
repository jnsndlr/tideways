extends "res://tests/rule_test_case.gd"

const Windows = preload("res://tests/traffic/junction_windows.gd")
const ContactSamples := preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var samples := ContactSamples.new()
	var a := 1 << 36
	for i in 5:
		samples.begin_sample()
		if i % 2 == 0:
			samples.record(a, 8)
		else:
			samples.record(8, a)
		samples.record(a + i + 1, 8)
	check(samples.observations == 10, "Keep aggregate observations for every vehicle pair")
	check(samples.longest == 5, "Reversing collection order preserves the same pair")
	check(samples.lasting_episodes == 1, "One sustained contact counts as one episode")
	samples.begin_sample()
	for i in 4:
		samples.begin_sample()
		samples.record(a, 8)
	check(samples.lasting_episodes == 2, "A sample without a contact separates episodes")
	var first := Vehicle.new()
	var second := Vehicle.new()
	root.add_child(first)
	root.add_child(second)
	var body := _box(first)
	var trailer := _box(second)
	body.position = Vector3(4, 0, 5)
	trailer.position = Vector3(0, 0, 5)
	check(not ContactSamples.surfaces_intersect(first, second), "Separate mesh surfaces")
	trailer.position = Vector3(4.4, 0.2, 5.3)
	trailer.rotation.y = 0.4
	check(ContactSamples.surfaces_intersect(first, second), "Detect a rotated trailer body")
	_check_roads()
	_check_windows(first, second)
	_check_lumber(first, second)
	_check_full_run(first, second)
	trailer.hide()
	check(not ContactSamples.surfaces_intersect(first, second), "Skip hidden geometry")
	trailer.show()
	_check_sweep(first, second)
	first.free()
	second.free()
	finish()


func _box(vehicle: Vehicle) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = BoxMesh.new()
	vehicle.add_child(part)
	return part


func _check_windows(first: Vehicle, second: Vehicle) -> void:
	var windows := Windows.new()
	var cars: Array[Vehicle] = [first, second]
	first.position = Windows.SITES["Bramble Bay canopy"]
	second.position = first.position
	windows.inspect(5259, cars)
	check(windows.observations == 1, "Detect a mesh hit between five-frame samples")
	windows.inspect(5280, cars)
	check(windows.frames == 1, "Stop at the end of the window")
	check(not windows.covered(), "One busy site cannot satisfy full coverage")
	var empty := Windows.new()
	for frame in 6000:
		empty.inspect(frame, [])
	check(empty.frames == 530 and not empty.covered(), "No traffic cannot pass the diagnostic")
	for interval: Vector2i in Windows.WINDOWS:
		check(Windows.active(interval.x) and Windows.active(interval.y), "Include both endpoints")
		check(
			not Windows.active(interval.x - 1) and not Windows.active(interval.y + 1),
			"Exclude adjacent frames"
		)


func _check_lumber(first: Vehicle, second: Vehicle) -> void:
	var scan := Windows.new(Windows.LUMBER_END, Windows.LUMBER_START, Windows.LUMBER)
	var cars: Array[Vehicle] = [first, second]
	first.position = Windows.LUMBER["Lumber Bay exit"]
	second.position = first.position
	first.entering_lot = true
	scan.inspect(Windows.LUMBER_START - 1, cars)
	check(scan.frames == 0, "Exclude the frame before the exit window")
	for frame in range(Windows.LUMBER_START, Windows.LUMBER_END):
		scan.inspect(frame, [first])
	check(not scan.covered() and not scan.crossing_active, "One stream cannot verify a crossing")
	second.drive(PackedVector3Array([second.position + Vector3.RIGHT]), second.finish_road_exit)
	scan.inspect(Windows.LUMBER_END, cars)
	check(scan.covered() and scan.crossing_active, "Include the last crossing frame")
	check(scan.observations == 1, "Report a Lumber Bay mesh contact")
	first.entering_lot = false
	second.drive(PackedVector3Array())


func _check_full_run(first: Vehicle, second: Vehicle) -> void:
	var scan := Windows.new(6000)
	var cars: Array[Vehicle] = [first, second]
	var sites := {809: "Bramble Bay uphill", 1102: "Bramble Bay canopy", 4332: "Northpoint square"}
	for frame in range(1, 6001):
		if frame in sites:
			first.position = Windows.SITES[sites[frame]]
			second.position = first.position
			scan.inspect(frame, cars)
		else:
			scan.inspect(frame, [])
	check(scan.observations == 3, "Find contacts at all three sites outside scheduled windows")
	check(scan.frames == 6000 and scan.covered(), "Cover the entire replay")
	var skipped := Windows.new(3)
	skipped.inspect(1, cars)
	skipped.inspect(1, cars)
	skipped.inspect(3, cars)
	check(skipped.frames == 1, "A duplicate cannot replace a skipped frame")


func _check_sweep(first: Vehicle, second: Vehicle) -> void:
	var scan := Windows.new()
	scan.sweep = Windows.Sweep.new()
	scan.sweep.check_meshes = true
	var cars: Array[Vehicle] = [first, second]
	var a := first.get_child(0) as MeshInstance3D
	var b := second.get_child(0) as MeshInstance3D
	first.model = "pickup"
	second.model = "sedan"
	first.position = Windows.SITES["Northpoint square"]
	second.position = first.position
	a.transform = Transform3D.IDENTITY
	b.transform = Transform3D.IDENTITY
	a.position.x = -4
	scan.inspect(390, cars)
	a.position.x = 2
	scan.inspect(391, cars)
	check(scan.observations == 0, "Both frame endpoints are clear")
	check(scan.sweep.candidates == 1, "Catch a between-frame crossing away from the midpoint")
	check(scan.sweep.contacts == 1, "Confirm the crossing on the moving meshes")
	a.position.x = -4
	scan.inspect(1480, cars)
	check(scan.sweep.intervals == 1, "Never sweep across unrelated windows")
	a.position.x = 2
	b.position.y = 4
	scan.inspect(1481, cars)
	check(scan.sweep.candidates == 1, "Clear the crossing when one car climbs above the other")
	check(scan.sweep.contacts == 1, "No extra contact above the road")
	var bar := BoxMesh.new()
	bar.size = Vector3(.4, .4, 10)
	var left := Transform3D(Basis(Vector3.UP, -1.0), Vector3.ZERO)
	var right := Transform3D(Basis(Vector3.UP, 1.0), Vector3.ZERO)
	var pivot := Windows.Sweep.Motion.new(left, right, bar)
	var post := Transform3D(Basis.IDENTITY, Vector3(0, 0, 4))
	var bounds := BoxMesh.new()
	bounds.size = Vector3.ONE * .5
	var fixed := Windows.Sweep.Motion.new(post, post, bounds)
	check(Windows.Sweep.gap(pivot, fixed) < 0, "Rotating trailer sweeps across a stationary post")
	var parallel := Windows.Sweep.Motion.new(left, left, bar)
	check(Windows.Sweep.gap(parallel, fixed) > 0, "Separated stationary bodies")


func _check_roads() -> void:
	var scan := preload("res://tests/traffic/road_contact_scan.gd").new()
	var traffic := Node3D.new()
	root.add_child(traffic)
	var a := Vehicle.new()
	var b := Vehicle.new()
	traffic.add_child(a)
	traffic.add_child(b)
	# A remote trailer straddles four cells, well away from the tractor origin.
	a.position.x = -64.
	var trailer := _box(a)
	trailer.position.x = 64.
	_box(b).position = Vector3(.2, .2, .2)
	scan.inspect(traffic)
	check(scan.samples.observations == 0, "Exclude lot-only pairs")
	a.entering_lot = true
	scan.inspect(traffic)
	check(
		scan.samples.observations == 1 and scan.candidates == 1,
		"Count trailer against parked car once"
	)
	check(not scan.report(2), "Missing outbound traffic cannot pass coverage")
	b.pending_entry = true
	scan.inspect(traffic)
	b.pending_entry = false
	trailer.hide()
	scan.inspect(traffic)
	check(scan.samples.observations == 1, "Exclude deferred vehicles and hidden trailer")
	trailer.show()
	b.drive(PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT * 2]), b.finish_road_exit)
	scan.inspect(traffic)
	check(scan.report(5) and not scan.report(6), "Check both directions and exact frame count")
	check(
		scan.samples.observations == 2 and scan.samples.longest == 1,
		"Separate interrupted contacts"
	)
	scan.sweep = true
	trailer.position.x = 30.
	scan.inspect(traffic)
	trailer.position.x = 83.
	scan.inspect(traffic)
	check(scan.between == 1 and not scan.report(7), "Cross cells between two clear endpoints")
	scan.inventory = true
	check(scan.report(7) and not scan.report(8), "Inventory retains hits and requires coverage")
	scan.inventory = false
	trailer.hide()
	scan.inspect(traffic)
	trailer.position.x = 30.
	trailer.show()
	scan.inspect(traffic)
	check(scan.between == 1, "Never interpolate across a hidden frame")
	trailer.position.x = 64.
	trailer.position.z = -4.
	trailer.mesh = BoxMesh.new()
	trailer.mesh.size = Vector3(.4, .4, 10)
	trailer.rotation.y = -1.
	scan.inspect(traffic)
	trailer.rotation.y = 1.
	scan.inspect(traffic)
	check(scan.between == 2, "Rotation reaches outside both endpoint bounds")
	check(scan.samples.observations == 2, "Interior hits leave the frame baseline unchanged")
	traffic.free()
