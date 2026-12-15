extends RefCounted
## The authored trailers use the same tandem axle assembly. Keep its
## rotation independent of the trailer floor without changing the hitch.
const MAX_TRAVEL := .18  # radians, about 11 cm at each end of the tandem
const TYRE_RADIUS := .5
var _parts: Dictionary[Mesh,Array] = {}


func follow(car: Vehicle, tow: MeshInstance3D, wheels: Vector3, slope: float, roll: float) -> void:
	var bogie := tow.get_node_or_null("Bogie") as MeshInstance3D
	var angle := (
		clampf(-atan(slope) - tow.rotation.x, -MAX_TRAVEL, MAX_TRAVEL) if is_finite(slope) else 0.0
	)
	if absf(angle) < .01 and absf(roll) < .01:
		if bogie:
			bogie.transform = Transform3D.IDENTITY
		return
	if not bogie:
		var source := tow.mesh
		bogie = _attach(car, tow, wheels)
		if not bogie:
			return
		car.road_pose_cleared.connect(_restore.bind(tow, source, bogie), CONNECT_ONE_SHOT)
	var centre := Vector3(0, wheels.z + TYRE_RADIUS, (wheels.x + wheels.y) * .5)
	bogie.rotation = Vector3(angle, 0, clampf(roll, -MAX_TRAVEL, MAX_TRAVEL))
	bogie.position = centre - bogie.basis * centre


## Parked and boarded trailers go back to a single draw with the original mesh.
static func _restore(tow: MeshInstance3D, source: Mesh, bogie: MeshInstance3D) -> void:
	tow.mesh = source
	bogie.free()


func _attach(car: Vehicle, tow: MeshInstance3D, wheels: Vector3) -> MeshInstance3D:
	if not _parts.has(tow.mesh):
		_parts[tow.mesh] = _split(
			tow.mesh, wheels, RoadVehicleModel.body_parts(car.trailer_model, car.trailer_paint)
		)
	var parts: Array = _parts[tow.mesh]
	if parts.is_empty():
		return null
	tow.mesh = parts[0]
	var bogie := MeshInstance3D.new()
	bogie.name = "Bogie"
	bogie.mesh = parts[1]
	tow.add_child(bogie)
	return bogie


static func _split(source: Mesh, wheels: Vector3, parts: MeshBuilder) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = parts.verts
	arrays[Mesh.ARRAY_NORMAL] = parts.normals
	arrays[Mesh.ARRAY_COLOR] = parts.colors
	var verts := parts.verts
	var body := PackedInt32Array()
	var bogie := PackedInt32Array()
	var middle := (wheels.x + wheels.y) * .5
	for i in range(0, verts.size(), 3):
		var axis := wheels.x if verts[i].z < middle else wheels.y
		var target := bogie
		for j in range(i, i + 3):
			var p := verts[j]
			# Outer tyres and hubs have a larger radius than the central differential.
			var radius := .51 if absf(p.x) > .68 else .29
			var r := Vector2(p.y - wheels.z - TYRE_RADIUS, p.z - axis)
			if r.length_squared() > radius * radius:
				target = body
				break
		target.append(i)
		target.append(i + 1)
		target.append(i + 2)
	if bogie.is_empty() or body.is_empty():
		return []
	return [_part(arrays, body, source), _part(arrays, bogie, source)]


static func _part(arrays: Array, indices: PackedInt32Array, source: Mesh) -> ArrayMesh:
	var part := ArrayMesh.new()
	arrays[Mesh.ARRAY_INDEX] = indices
	part.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	part.surface_set_material(0, source.surface_get_material(0))
	return part
