extends SceneTree
## Run at 60 render frames per second against the 30 Hz service clock.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var ferry := Ferry.new()
	var ramp := SlipRamp.new(0)
	var car := Vehicle.new()
	var passenger := Passenger.new()
	var scenery := Node3D.new()
	var hud := Control.new()
	for node: Node in [ramp, car, passenger, scenery, hud]:
		root.add_child(node)
	var model := Node3D.new()
	passenger.add_child(model)
	expect(
		ferry.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_ON,
		"Service ferries opt into interpolation"
	)
	for node: Node in [ramp, car, passenger, model]:
		expect(node.is_physics_interpolated_and_enabled(), "Expected interpolation on %s" % node)
	for node: Node in [root, scenery, hud]:
		expect(
			not node.is_physics_interpolated_and_enabled(), "Unexpected interpolation on %s" % node
		)

	passenger.stand_facing(Vector3(10, 0, 0), 0)
	passenger.walk(PackedVector3Array([Vector3(100, 0, 0)]))
	for frame in 6:
		await process_frame
		model.get_global_transform_interpolated()
	var raw := passenger.global_position.x
	var shown := model.get_global_transform_interpolated().origin.x
	var between_ticks := 0
	for frame in 12:
		await process_frame
		var next_raw := passenger.global_position.x
		var next_shown := model.get_global_transform_interpolated().origin.x
		if is_equal_approx(next_raw, raw):
			between_ticks += 1
		expect(next_shown > shown, "The displayed walk must advance on each render frame")
		raw = next_raw
		shown = next_shown
	expect(between_ticks == 6, "The simulation updates only on alternating frames")

	# A newly parked vehicle must be displayed at its final deck pose immediately.
	car.get_global_transform_interpolated()
	car.reparent(scenery)
	ferry._set_parked(car, Transform3D(Basis.IDENTITY, Vector3(7, 0, 0)))
	expect(
		car.get_global_transform_interpolated().origin.is_equal_approx(car.global_position),
		"Parking starts at the new parent-relative pose"
	)
	for node: Node in [ferry, ramp, passenger, scenery, hud]:
		node.free()
	if failures == 0:
		print("TEST PASSED")
	quit(1 if failures else 0)


func expect(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		failures += 1
