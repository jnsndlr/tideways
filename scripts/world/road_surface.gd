extends RefCounted
## A local height query over upward road triangles. Store heights relative
## to a corner to avoid subtracting large world-space plane constants.
const CLEARANCE := .16
const CELL := 6.0
var cells: Dictionary[Vector2i,Array] = {}
var _owners := {}


## A changed junction replaces its old triangles without disturbing other
## roads in the same cell. Fixed geometry needs no owner or extra index.
func replace(owner: int, vertices: PackedVector3Array) -> void:
	if _owners.has(owner):
		for key: Vector2i in _owners[owner]:
			var bucket: Array = cells[key]
			for i in range(bucket.size() - 1, -1, -1):
				if bucket[i].size() == 4 and bucket[i][3] == owner:
					bucket.remove_at(i)
			if bucket.is_empty():
				cells.erase(key)
	_owners[owner] = {}
	add(vertices, 0, owner)


func add(vertices: PackedVector3Array, first := 0, owner := 0) -> void:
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
		if owner:
			tri.append(owner)
		var lo := a.min(b).min(c) / CELL
		var hi := a.max(b).max(c) / CELL
		for x in range(floori(lo.x), floori(hi.x) + 1):
			for z in range(floori(lo.z), floori(hi.z) + 1):
				var k := Vector2i(x, z)
				if not cells.has(k):
					cells[k] = []
				cells[k].append(tri)
				if owner:
					_owners[owner][k] = true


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


## A terrain vertex just outside a kerb can lift a whole triangle through the walk.
## Sample adjacent half cells but keep pads and the simulation grid intact.
func cut_ground(
	terrain: Terrain, caps: Dictionary[int,float], centre: Vector3, reach: float
) -> Rect2i:
	var changed := Rect2i()
	var mid := Vector2i(
		((Vector2(centre.x, centre.z) + Vector2.ONE * terrain.half_size) / Terrain.CELL).round()
	)
	var radius := ceili(reach / Terrain.CELL) + 2
	for j in range(maxi(0, mid.y - radius), mini(terrain.n, mid.y + radius) + 1):
		for i in range(maxi(0, mid.x - radius), mini(terrain.n, mid.x + radius) + 1):
			var index := j * (terrain.n + 1) + i
			if not terrain.pinned.is_empty() and terrain.pinned[index]:
				continue
			var p := Vector3(
				i * Terrain.CELL - terrain.half_size, 0, j * Terrain.CELL - terrain.half_size
			)
			var level := _kerb_height(p)
			var ceiling := level - CLEARANCE
			if is_finite(level) and ceiling < caps.get(index, terrain.h_grid[index]):
				caps[index] = ceiling
				var cell := Rect2i(i, j, 1, 1)
				changed = changed.merge(cell) if changed.has_area() else cell
	return changed


func _kerb_height(p: Vector3) -> float:
	var lowest := INF
	for x in [-1, 0, 1]:
		for z in [-1, 0, 1]:
			var h := height(p + Vector3(x, 0, z) * Terrain.CELL * .5)
			if is_finite(h):
				lowest = minf(lowest, h)
	return lowest
