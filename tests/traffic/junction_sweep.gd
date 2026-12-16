extends RefCounted
## Conservative clearance between moving mesh boxes. Interpolate each part's
## translation and shortest rotation independently, at constant scale. A separating
## projection at the midpoint must outlast both parts' possible travel.
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")
const SUBDIVISIONS := 64
const TOLERANCE := .02
var contacts := 0
var check_meshes := false
var intervals := 0
var pairs := 0
var candidates := 0
var last_frame := -1
var _previous := {}


class Motion:
	var start: Transform3D
	var end: Transform3D
	var mesh: Mesh
	var box: AABB
	var travel: float
	var envelope: AABB

	func _init(from: Transform3D, to: Transform3D, shape: Mesh) -> void:
		start = from
		end = to
		mesh = shape
		box = mesh.get_aabb()
		var rotation := (
			from.basis.get_rotation_quaternion().inverse() * to.basis.get_rotation_quaternion()
		)
		var angle := (
			2.0 * atan2(Vector3(rotation.x, rotation.y, rotation.z).length(), absf(rotation.w))
		)
		var radius := (box.get_center().abs() + box.size * .5).length()
		# Enclose the arc beyond the chord joining corresponding corners.
		var scaled_radius := radius * from.basis.get_scale().length()
		envelope = (from * box).merge(to * box).grow(scaled_radius * angle * angle / 8.)
		travel = (from.origin.distance_to(to.origin) + angle * scaled_radius)


## Frame boundaries are checked by JunctionWindows. Only sample the interior
## when the moving boxes could not be separated for the whole interval.
static func first_contact(a: Motion, b: Motion) -> int:
	for i in range(1, SUBDIVISIONS):
		var fraction := float(i) / SUBDIVISIONS
		var left := a.start.interpolate_with(a.end, fraction)
		var right := b.start.interpolate_with(b.end, fraction)
		if Samples.meshes_intersect(a.mesh, right.affine_inverse() * left, b.mesh):
			return i
	return 0


static func gap(a: Motion, b: Motion, time := .5, span := .5) -> float:
	var left := a.start.interpolate_with(a.end, time)
	var right := b.start.interpolate_with(b.end, time)
	var delta := left * a.box.get_center() - right * b.box.get_center()
	var distance := -INF
	for axis: Vector3 in [left.basis.x, left.basis.z, right.basis.x, right.basis.z, Vector3.UP]:
		axis = axis.normalized()
		var r := (
			(axis * left.basis).abs().dot(a.box.size) + (axis * right.basis).abs().dot(b.box.size)
		)
		distance = maxf(distance, absf(delta.dot(axis)) - r * .5)
	var movement := span * (a.travel + b.travel)
	var lower := distance - movement
	if lower > 0 or movement <= TOLERANCE:
		return lower
	var half := span * .5
	return minf(gap(a, b, time - half, half), gap(a, b, time + half, half))


func inspect(frame: int, cars: Array[Vehicle], site: Callable, state: Callable) -> void:
	var next := {}
	var motions := {}
	var consecutive := frame == last_frame + 1
	if consecutive:
		intervals += 1
	for car in cars:
		var parts: Array[Motion] = []
		for part: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
			if not part.mesh or not part.is_visible_in_tree():
				continue
			var id := part.get_instance_id()
			next[id] = part.global_transform
			if consecutive and _previous.has(id):
				parts.append(Motion.new(_previous[id], next[id], part.mesh))
		if not parts.is_empty():
			motions[car] = parts
	_previous = next
	last_frame = frame
	var vehicles := motions.keys()
	for i in vehicles.size():
		var a: Vehicle = vehicles[i]
		for j in i:
			var b: Vehicle = vehicles[j]
			var minimum := INF
			for left: Motion in motions[a]:
				for right: Motion in motions[b]:
					pairs += 1
					var clearance := gap(left, right)
					minimum = minf(minimum, clearance)
					if check_meshes and clearance <= 0:
						var hit := first_contact(left, right)
						if hit:
							contacts += 1
							print(
								"INTERPOLATED|",
								frame,
								"|",
								hit,
								"/",
								SUBDIVISIONS,
								"|",
								a.model,
								"|",
								b.model
							)
			if minimum <= 0:
				candidates += 1
				var center := (a.global_position + b.global_position) * .5
				var location: String = site.call(center)
				if location.is_empty():
					location = site.call(a.global_position)
				print(
					"SWEEP|123|",
					frame - 1,
					"-",
					frame,
					"|",
					location,
					"|",
					center,
					"|",
					_description(a, state),
					"|",
					_description(b, state),
					"|",
					"%.3f" % minimum,
					"|--cam=%.2f,%.2f,58,0,65" % [center.x, center.z]
				)


static func _description(car: Vehicle, state: Callable) -> String:
	var label: String = state.call(car)
	if not car.trailer_model.is_empty():
		label = label.replace(car.model + ",", car.model + "+" + car.trailer_model + ",")
	return label
