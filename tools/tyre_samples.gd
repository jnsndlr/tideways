extends RefCounted
## Unique mesh points within two centimetres of the tyre contact plane.


static func patches(mesh: Mesh) -> PackedVector3Array:
	var result := PackedVector3Array()
	var low := mesh.get_aabb().position.y
	for i in mesh.get_surface_count():
		for p: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			if p.y <= low + .02 and not result.has(p):
				result.append(p)
	return result
