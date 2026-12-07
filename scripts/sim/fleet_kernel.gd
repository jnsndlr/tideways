class_name FleetKernel
extends RefCounted
## Native acceleration is optional. Unsupported platforms retain the scripted fleet rules.

static var available := _detect_backend()


static func _detect_backend() -> bool:
	if ClassDB.class_exists(&"FleetKernelNative"):
		return true
	print("Fleet simulation uses the scripted backend because the native extension is unavailable.")
	return false


static func candidates(rows: PackedVector2Array) -> PackedVector2Array:
	return ClassDB.class_call_static(&"FleetKernelNative", &"candidates", rows)


static func hull_gap(
	id: int, point: Vector2, heading: Vector2, half_length: float, radius: float
) -> float:
	return ClassDB.class_call_static(
		&"FleetKernelNative", &"hull_gap", id, point, heading, half_length, radius
	)


static func steer(
	config: PackedFloat64Array,
	hulls: PackedVector2Array,
	terrain: PackedFloat32Array,
	water: PackedByteArray
) -> PackedFloat64Array:
	return ClassDB.class_call_static(&"FleetKernelNative", &"steer", config, hulls, terrain, water)


static func step_berths(
	rows: PackedFloat64Array, delta: float, minutes: float
) -> PackedFloat64Array:
	return ClassDB.class_call_static(&"FleetKernelNative", &"step_berths", rows, delta, minutes)


static func move_berthed(id: int, bob: float, yaw: float, center: Vector2) -> void:
	ClassDB.class_call_static(&"FleetKernelNative", &"move_berthed", id, bob, yaw, center)


static func sleeping_heading(id: int) -> Vector2:
	return ClassDB.class_call_static(&"FleetKernelNative", &"sleeping_heading", id)


static func camera_planes(planes: PackedFloat64Array) -> void:
	ClassDB.class_call_static(&"FleetKernelNative", &"camera_planes", planes)


static func forget_boat(id: int) -> void:
	ClassDB.class_call_static(&"FleetKernelNative", &"forget_boat", id)
