extends RefCounted
## A local height query over upward road triangles. Store heights relative
## to a corner to avoid subtracting large world-space plane constants.
const CELL := 6.0
var cells: Dictionary[Vector2i,Array] = {}


func add(vertices: PackedVector3Array, first := 0) -> void:
	for i in range(first, vertices.size(), 3):
		var a := vertices[i]
		var b := vertices[i + 1]
		var c := vertices[i + 2]
		var u := b - a
		var v := c - a
		var det := u.x * v.z - u.z * v.x
		if absf(det) < .0001:
			continue
		var tri := [a, Vector3(v.z / det, -v.x / det, u.y), Vector3(-u.z / det, u.x / det, v.y)]
		var lo := a.min(b).min(c) / CELL
		var hi := a.max(b).max(c) / CELL
		for x in range(floori(lo.x), floori(hi.x) + 1):
			for z in range(floori(lo.z), floori(hi.z) + 1):
				var k := Vector2i(x, z)
				if not cells.has(k):
					cells[k] = []
				cells[k].append(tri)


func height(p: Vector3) -> float:
	var k := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	var result := -INF
	if not cells.has(k):
		return result
	for tri: Array in cells[k]:
		var a: Vector3 = tri[0]
		var u: Vector3 = tri[1]
		var v: Vector3 = tri[2]
		var d := p - a
		var s := u.x * d.x + u.y * d.z
		var t := v.x * d.x + v.y * d.z
		if s >= -.0001 and t >= -.0001 and s + t <= 1.0001:
			result = maxf(result, a.y + s * u.z + t * v.z)
	return result
