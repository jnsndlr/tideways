extends RefCounted
## The pilot draws the wheel contacts on the road without moving the
## simulation root, collision hull, hitch path or saved trailer yaw.
const Surface = preload("res://scripts/world/road_surface.gd")
## Outboard sample on the shared tandem tyres (0.73–1.25 m from the centre).
const HALF_TRACK := 1.2
var surface := Surface.new()
var _bogies := preload("res://scripts/world/trailer_bogie.gd").new()
var _axles: Dictionary[String,Vector3] = {}


## Find tyre contact patches once per model, independent of paint.
func axles(key: String, mesh: Mesh) -> Vector3:
	if _axles.has(key):
		return _axles[key]
	var low := mesh.get_aabb().position.y
	var rear := INF
	var front := -INF
	for i in mesh.get_surface_count():
		for point: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			if point.y <= low + .02:
				rear = minf(rear, point.z)
				front = maxf(front, point.z)
	var result := Vector3(rear, front, low)
	_axles[key] = result
	return result


func fit(car: Vehicle, visual: Node3D) -> bool:
	var body := visual as MeshInstance3D
	if body == null:
		return false
	var frame := car.global_transform
	var scale := frame.basis.y.length()
	var wheels := axles(car.model, body.mesh)
	var rear := surface.height(frame.origin + frame.basis.z * wheels.x)
	var front := surface.height(frame.origin + frame.basis.z * wheels.y)
	if not is_finite(front) and not is_finite(rear):
		if not car.trailer:
			return false
		var data: Dictionary = VehicleData.VARIANTS[car.trailer_model]
		var axle := Vector3(0, 0, data.axle.z - data.pin.z)
		if not is_finite(surface.height(car.trailer.global_transform * axle)):
			return false
	if not is_finite(front):
		front = frame.origin.y
	if not is_finite(rear):
		rear = frame.origin.y
	var pitch := -atan2(front - rear, (wheels.y - wheels.x) * scale)
	body.rotation.x = pitch
	body.position.y = (
		(rear - frame.origin.y) / scale + sin(pitch) * wheels.x - cos(pitch) * wheels.z
	)
	if car.trailer:
		_fit_trailer(car, body)
	return true


func _fit_trailer(car: Vehicle, body: MeshInstance3D) -> void:
	var data: Dictionary = VehicleData.VARIANTS[car.trailer_model]
	var pin: Vector3 = data.pin
	var tow := car.trailer.get_child(0) as MeshInstance3D
	var hitch: Vector3 = VehicleData.VARIANTS[car.model].hitch
	var pivot := car.trailer.global_transform
	var origin := body.global_transform * hitch
	var wheels := axles(car.trailer_model, tow.mesh)
	var back_at := origin - pivot.basis.z * (pin.z - wheels.x)
	var front_at := origin - pivot.basis.z * (pin.z - wheels.y)
	# Average each axle for pitch and both left/right pairs for crossfall.
	var side := pivot.basis.x * HALF_TRACK
	var left_back := surface.height(back_at - side)
	var right_back := surface.height(back_at + side)
	var left_front := surface.height(front_at - side)
	var right_front := surface.height(front_at + side)
	var back := (left_back + right_back) * .5
	var forward := (left_front + right_front) * .5
	var roll := 0.0
	if is_finite(back) and is_finite(forward):
		roll = atan2(right_back + right_front - left_back - left_front, 4.0 * side.length())
	else:
		# A missing shoulder cannot tell us the crossfall. Use the centreline.
		back = surface.height(back_at)
		forward = surface.height(front_at)
	var span := wheels.y - wheels.x
	var scale := pivot.basis.y.length()
	var slope := 0.0
	var contact := maxf(back, forward)
	var depth := pin.y - wheels.z
	var reach: float = pin.z - data.axle.z
	if is_finite(back) and is_finite(forward) and span > .001:
		# Fit the wheel midpoint to the line through both pavement samples.
		slope = (forward - back) / (span * scale)
		contact = (back + forward) * .5
		reach = pin.z - (wheels.x + wheels.y) * .5
	elif is_finite(contact):
		# At a road edge only one tyre patch may be over pavement. Use
		# that patch, then resample where rotating about the pin puts it.
		reach = pin.z - (wheels.x if is_finite(back) else wheels.y)
		var angle := _pitch(reach, depth, (contact - origin.y) / scale, 0.0)
		var distance := reach * cos(angle) + depth * sin(angle)
		var adjusted := surface.height(origin - pivot.basis.z * distance)
		if is_finite(adjusted):
			contact = adjusted
	else:
		contact = car.global_position.y
	tow.rotation.x = _pitch(reach, depth, (contact - origin.y) / scale, slope)
	tow.position = pivot.affine_inverse() * origin - tow.basis * pin
	_bogies.follow(car, tow, wheels, slope if is_finite(back) and is_finite(forward) else NAN, roll)


## Resolve the height relative to the ground normal. Pitch changes both
## horizontal reach and height, even when the road has a constant grade.
static func _pitch(reach: float, depth: float, rise: float, slope: float) -> float:
	var normal_height := (rise + slope * reach) / sqrt(1.0 + slope * slope)
	var radius := Vector2(reach, depth).length()
	return asin(clampf(normal_height / radius, -1, 1)) + atan2(depth, reach) - atan(slope)
