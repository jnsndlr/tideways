extends RefCounted
## Preserve a wide paved inside shoulder for the trailer bogie.
const PAVING := Color(.28, .29, .31)
const EDGE := Color(.87, .86, .78)
const WALL := Color(.41, .42, .40)

var outline := PackedVector2Array()


func build(connector: RefCounted, surface: RefCounted) -> MeshBuilder:
	var mb := MeshBuilder.new()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	var line: PackedVector3Array = connector.line.duplicate()
	var merge := line.size() - 1
	var end := line[merge]
	_ease_grade(line)
	var direction: Vector3 = connector.direction
	for j in range(1, 18):
		var point := end + direction * (j * 2.)
		if connector.approach != Vector3.ZERO:
			point.y += .10 * smoothstep(14., 34., j * 2.)
		line.append(point)
	for i in line.size():
		var side: Vector3 = (
			(line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)])
			. cross(Vector3.UP)
			. normalized()
		)
		var t := float(i) / (line.size() - 1)
		var width := smoothstep(0., .21, t) * (1. - smoothstep(.60, .92, t))
		var center := line[i] + Vector3.UP * .009
		var apron := 0.
		if connector.approach != Vector3.ZERO:
			apron = 1. - smoothstep(0., .18, t)
		var outside := center - side * (2.45 + apron * 2.)
		if i <= 1:
			outside.y = line[0].y + .038
		if i >= merge:
			var run := float(i - merge) * 2.
			width = (1. - smoothstep(0., 17., run)) * .75 + .25 * (1. - smoothstep(15., 28., run))
		if i == 0 and apron > 0.:
			var lead: Vector3 = connector.approach
			var across := lead.cross(Vector3.UP)
			for distance: float in [12., 7., 3.]:
				var paving := center - lead * distance
				var depth := lerpf(4., 7.5, 1. - distance / 12.)
				left.append(paving - across * 2.5)
				right.append(paving + across * depth)
		elif i == 0:
			center -= (line[1] - line[0]).normalized() * 4.
		left.append(outside)
		right.append(
			center + side * (apron * 2.5 + 2.4 + 5.1 * width + 2.6 * (1. - smoothstep(.04, .18, t)))
		)
	for i in range(1, left.size()):
		mb.quad(left[i - 1], left[i], right[i], right[i - 1], PAVING, Vector3.UP)
	surface.add(mb.verts)
	for point in left:
		outline.append(Vector2(point.x, point.z))
	for j in range(right.size() - 1, -1, -1):
		outline.append(Vector2(right[j].x, right[j].z))
	var extra := left.size() - line.size()
	for i in range(1, left.size()):
		var side: Vector3 = (
			(line[i] - line[i - 1] if extra == 0 else left[i] - left[i - 1])
			. cross(Vector3.UP)
			. normalized()
		)
		for edge in [left, right]:
			var normal := side if edge == right else -side
			var a: Vector3 = edge[i - 1]
			var b: Vector3 = edge[i]
			mb.quad(a, b, b + Vector3.DOWN * 4, a + Vector3.DOWN * 4, WALL, normal)
			if i > 2 + extra and i < left.size() - 4 and (edge == right or i < merge + extra - 6):
				a += Vector3.UP * .018 - normal * .25
				b += Vector3.UP * .018 - normal * .25
				mb.quad(a, b, b - normal * .14, a - normal * .14, EDGE, Vector3.UP)
	return mb


## Spread grade changes over the tractor wheelbase while holding both joins fixed.
## This line belongs to the mesh. Vehicles keep the original driving path.
static func _ease_grade(line: PackedVector3Array) -> void:
	# Six local averages span the tandem and keep the first and last panels fixed.
	for _pass in 6:
		var previous := line.duplicate()
		for i in range(2, line.size() - 2):
			line[i].y = (previous[i - 1].y + 2. * previous[i].y + previous[i + 1].y) * .25


static func cut(line: PackedVector3Array, terrain: Terrain, caps: Dictionary[int,float]) -> void:
	var stride := terrain.n + 1
	for point in line:
		var mid := Vector2i(
			((Vector2(point.x, point.z) + Vector2.ONE * terrain.half_size) / Terrain.CELL).round()
		)
		var reach := ceili(8. / Terrain.CELL) + 1
		for j in range(maxi(0, mid.y - reach), mini(stride, mid.y + reach + 1)):
			for i in range(maxi(0, mid.x - reach), mini(stride, mid.x + reach + 1)):
				var index := j * stride + i
				var delta := (
					Vector2(i, j) * Terrain.CELL
					- Vector2.ONE * terrain.half_size
					- Vector2(point.x, point.z)
				)
				if delta.length() > 8. + Terrain.CELL:
					continue
				caps[index] = minf(caps.get(index, terrain.h_grid[index]), point.y - .24)


## Use the built pavement at hillside junctions. Keep the connector's own
## deeper cut and leave the traffic heights and pinned building pads alone.
static func prepare(
	town: MapData.Town,
	terrain: Terrain,
	caps: Dictionary[int,float],
	joins: Dictionary,
	streets: Dictionary
) -> void:
	cut(town.exit_connector.line, terrain, caps)
	for key: Vector2i in joins:
		if key.x != town.id:
			continue
		var entry: Array = joins[key]
		var crossing: MeshInstance3D = entry[0]
		if not crossing.visible:
			continue
		var surface := preload("res://scripts/world/road_surface.gd").new()
		surface.add(crossing.mesh.get_faces())
		for index: int in entry[1]:
			var street: Node3D = streets.get(Vector2i(town.id, index))
			if street and street.visible:
				var road: MeshInstance3D = street.get_node("Road")
				if road.mesh:
					surface.add(road.mesh.get_faces())
		surface.cut_ground(terrain, caps, town.street_plan.nodes[key.y], 12.)
