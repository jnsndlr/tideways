extends SceneTree
## Seed 123 at Lumber Bay and Bramble Bay, reduced to the deck decisions.
const Samples := preload("res://tests/traffic/vehicle_contact_samples.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_pickup_fit()
	_wing_turn()
	for direction: float in [-1.0, 1.0]:
		_exit_order(direction)
	if failures == 0:
		print("TEST PASSED")
	quit(int(failures > 0))


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _pickup_fit() -> void:
	var first := VehicleFactory.from_parts(false, "pickup_fullsize", 0)
	var second := VehicleFactory.from_parts(false, "pickup_fullsize", 2)
	root.add_child(first)
	root.add_child(second)
	first.position.z = -FerryClass.ROW_SPACING
	_check(first.slots == 1 and second.slots == 1, "Both pickups keep their single space")
	_check(not Samples.surfaces_intersect(first, second), "Parked pickup bumpers must clear")
	first.free()
	second.free()


func _wing_turn() -> void:
	var hull := FerryClass.new(1, true)
	var wing := hull.cols[0]
	_check(not hull.needs_wing_turn(Vector3(wing, 0, -15), -1), "Outer space has direct access")
	_check(hull.needs_wing_turn(Vector3(wing, 0, -7.5), -1), "Inner row needs its turn")
	_check(hull.needs_wing_turn(Vector3(wing, 0, -15), 1), "Opposite end clears the engine room")
	_check(not hull.needs_wing_turn(Vector3.ZERO, 1), "Centre lane stays straight")


func _exit_order(direction: float) -> void:
	var rig := VehicleFactory.from_parts(true, "tractor_day", 1, "trailer_van", 0)
	var truck := VehicleFactory.from_parts(true, "truck_step", 1)
	rig.position = Vector3(-6.426, Layout.DECK_Y, direction * 87.475)
	truck.position = Vector3(-2.142, Layout.DECK_Y, direction * 86.25)
	if direction < 0:
		rig.rotation.y = PI
		truck.rotation.y = PI
	var unloading := FerryUnloading.new()
	unloading.vehicles.assign([rig, truck])
	var hull := FerryClass.new(5, true)
	truck.position.x *= -1.0
	unloading.order_for_exit(hull, direction)
	_check(unloading.vehicles.front() == rig, "An opposite lane does not block the rig")
	truck.position.x *= -1.0
	var independent := VehicleFactory.from_parts(true, "truck_step", 0)
	independent.position = Vector3(2.142, Layout.DECK_Y, direction * 86.75)
	unloading.vehicles.append(independent)
	unloading.order_for_exit(hull, direction)
	_check(
		unloading.vehicles == [truck, rig, independent], "Only the blocking truck passes the rig"
	)
	independent.free()
	truck.free()
	rig.free()
