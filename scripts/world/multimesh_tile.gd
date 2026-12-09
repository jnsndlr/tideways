class_name MultiMeshTile
extends RefCounted
## Instance data and visibility bounds shared by tiled MultiMesh scenery.


## Pack three transform rows and optional RGBA per instance for a single GPU upload.
static func pack_instances(
	xforms: Array[Transform3D], colors: Array[Color], idx: Array
) -> PackedFloat32Array:
	var use_colors := not colors.is_empty()
	var stride := 16 if use_colors else 12
	var buf := PackedFloat32Array()
	buf.resize(idx.size() * stride)
	for j in idx.size():
		var t: Transform3D = xforms[idx[j]]
		var o := j * stride
		buf[o] = t.basis.x.x
		buf[o + 1] = t.basis.y.x
		buf[o + 2] = t.basis.z.x
		buf[o + 3] = t.origin.x
		buf[o + 4] = t.basis.x.y
		buf[o + 5] = t.basis.y.y
		buf[o + 6] = t.basis.z.y
		buf[o + 7] = t.origin.y
		buf[o + 8] = t.basis.x.z
		buf[o + 9] = t.basis.y.z
		buf[o + 10] = t.basis.z.z
		buf[o + 11] = t.origin.z
		if use_colors:
			var c: Color = colors[idx[j]]
			buf[o + 12] = c.r
			buf[o + 13] = c.g
			buf[o + 14] = c.b
			buf[o + 15] = c.a
	return buf


## Distance from the merged bounds' center to the farthest instance origin. Compute
## it from mesh bounds and transforms so visibility setup needs no renderer readback.
static func visibility_slack(mesh: Mesh, idx: Array, xforms: Array[Transform3D]) -> float:
	var local := mesh.get_aabb()
	var box := xforms[idx[0]] * local
	for i: int in idx:
		box = box.merge(xforms[i] * local)
	var c := box.get_center()
	var r := 0.0
	for i: int in idx:
		r = maxf(r, xforms[i].origin.distance_to(c))
	return r
