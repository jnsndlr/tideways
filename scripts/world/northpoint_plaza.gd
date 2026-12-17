extends RefCounted
## Northpoint pilot. An open truss spans the apron, with weather protection
## only above entry. Keep foundations outside the trailer sweep.
const Y = Layout.LOT_Y
const CEDAR = Color("a36540")
const FIR = Color("234942")
const TRIM = Color("e4dbbf")

const Freight = preload("res://scripts/world/freight_entry_view.gd")
const Apron = preload("res://scripts/map/terminal_apron.gd")
const FOOT = Apron.FOOT
const SIGN_CENTER = Apron.SIGN_CENTER
const SIGN_HEIGHT = Apron.SIGN_HEIGHT


static func build_terminal(
	mb: MeshBuilder, glows: GlowBuilder, town: MapData.Town, surface: RefCounted
) -> ArrayMesh:
	var pavement := MeshBuilder.new()
	build(mb, glows, town.plaza, town, surface, pavement)
	return street_finish(pavement)


static func build(
	mb: MeshBuilder,
	glows: GlowBuilder,
	plan: RefCounted,
	town: MapData.Town = null,
	surface: RefCounted = null,
	pavement: MeshBuilder = null
) -> void:
	var apron: Apron = plan.apron
	var origin: float = Layout.LOT_BACK - plan.depth
	_pave(mb, plan, town, surface, pavement)
	if surface and town and town.name in ["Northpoint", "Bramble Bay"]:
		build_guides(mb, plan, surface)
	for i in range(1, apron.readers.size()):
		var x := (apron.readers[i - 1] + apron.readers[i]) * .5
		if apron.readers[i] - apron.readers[i - 1] > Layout.LANE_WIDTH + .1:
			continue
		for d in range(4, 17, 4):
			if plan.depth - d >= 8:
				mb.box(Vector3(x, Y + .11, Layout.LOT_BACK - d), Vector3(.16, .025, 2.3), TRIM)
	mb.box(Vector3(apron.exit, Y + .11, origin + apron.stop), Vector3(5, .025, .42), TRIM)
	if not apron.central:
		_divider(mb)
	_canopy(mb, glows, apron.readers, apron.posts, origin + apron.canopy, apron.central)


## The authored kiosks carry one lamp per lane and share a pool of light.
static func ticket_lights(mb: MeshBuilder, glows: GlowBuilder, plaza_y: float) -> void:
	var tu := Layout.TICKET_U
	for v: float in Layout.TICKET_LANES:
		mb.box(
			Vector3(v, plaza_y + 6.12, tu),
			Vector3(1.6, 0.12, 1.2),
			ModelLights.lamp_glass(GlowBuilder.LED)
		)
		glows.glow(
			Vector3(v, plaza_y + 6.0, tu),
			GlowBuilder.LED,
			0.48,
			4.0,
			false,
			0.0,
			Vector3.ZERO,
			ModelLights.LAMP_ON_AT
		)
	glows.pool(Vector3(-6, plaza_y + 0.15, tu), GlowBuilder.SODIUM, 16.5, 0.3)


## The existing ticket fan stays in place. Put the supports beyond both
## shoulders so the outside reader and the returning trucks have room.
static func ticket_canopy(glows: GlowBuilder) -> ArrayMesh:
	var mesh := MeshBuilder.new()
	var readers := PackedFloat32Array(Layout.TICKET_LANES)
	# Leave two vehicle slots outside the lane centres for swinging trailers.
	var swing := Layout.SLOT * 2.
	var posts := PackedFloat32Array([readers[0] - swing, Layout.EXIT_V + swing])
	_canopy(mesh, glows, readers, posts, Layout.TICKET_U - 4., false)
	return mesh.commit()


static func _canopy(
	mb: MeshBuilder,
	glows: GlowBuilder,
	readers: PackedFloat32Array,
	posts: PackedFloat32Array,
	z: float,
	central: bool
) -> void:
	for x in posts:
		mb.box(Vector3(x, Y + .35, z), Vector3(FOOT, 1.6, FOOT), Color("a5a59e"))
		mb.box(Vector3(x, Y + 4, z), Vector3(.86, 6, .86), CEDAR)
	var span := posts[1] - posts[0]
	var center := posts[0] + span * .5
	var bays := 2 * ceili(span / 5.3)
	var step := span / bays
	for h in [6.85, 8.4]:
		mb.box(Vector3(center, Y + h, z), Vector3(span + .2, .4, .65), FIR)
	for i in bays:
		var x: float = posts[0] + i * step
		var p := Vector3(x, Y + 6.9, z)
		if i % 2:
			p.y += 1.5
		var v := Vector3(step, -1.5 if i % 2 else 1.5, 0)
		mb.quad(p, p + v, p + v + Vector3.UP * .28, p + Vector3.UP * .28, CEDAR, Vector3.BACK)
		mb.quad(p, p + Vector3.UP * .28, p + v + Vector3.UP * .28, p + v, CEDAR, Vector3.FORWARD)
	for side in [-1, 1]:
		var edge := 0.0
		for reader in readers:
			if reader * side > 0:
				edge = maxf(edge, absf(reader))
		if edge > 0:
			var width := minf(
				edge + 13.65, absf(posts[0 if side < 0 else 1]) - (3.0 if central else 1.0)
			)
			var x: float = side * (width * .5 + (2.8 if central else -.25))
			mb.box(Vector3(x, Y + 6.7, z), Vector3(width, .36, 6.6), CEDAR)
			mb.box(Vector3(x, Y + 6.97, z), Vector3(width + .4, .23, 7), FIR)
			for i in ceili(width / .78):
				mb.box(
					Vector3(x - width * .5 + .1 + i * .78, Y + 7.1, z),
					Vector3(.06, .07, 7),
					Color("41635a")
				)
	for x in readers:
		mb.box(
			Vector3(x, Y + SIGN_CENTER, z - 3.55), Vector3(2.4, SIGN_HEIGHT, .21), Color("112f35")
		)
		for k in range(-3, 4):
			mb.box(
				Vector3(x + .2 * k, Y + 6.58 + .17 * absi(k), z - 3.68),
				Vector3(.22, .34, .09),
				Color("59ff90")
			)
		mb.box(
			Vector3(x, Y + 6.45, z), Vector3(1.8, .14, 2), ModelLights.lamp_glass(GlowBuilder.WARM)
		)
		glows.pool(Vector3(x, Y + .18, z), GlowBuilder.WARM, 6, .35)


## The turn is shared by both streets. End the paint at the straight
## throat of each pair of adjacent booths, independent of approach order.
static func build_guides(mb: MeshBuilder, plan: RefCounted, surface: RefCounted) -> void:
	var readers: PackedFloat32Array = plan.apron.readers
	var inverse := mb.xform.affine_inverse()
	var z := Layout.LOT_BACK - (8. if plan.compact else 20.)
	for i in range(1, readers.size()):
		if readers[i] - readers[i - 1] > Layout.LANE_WIDTH + .1:
			continue
		var x := (readers[i] + readers[i - 1]) * .5
		var points := PackedVector3Array()
		for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var point := mb.xform * Vector3(x + .08 * corner.x, Y, z + .8 * corner.y)
			point.y = surface.height(point) + .035
			if not point.is_finite():
				break
			points.append(inverse * point)
		if points.size() == 4:
			mb.quad(points[0], points[1], points[2], points[3], TRIM, Vector3.UP)


## Match street asphalt, including world-space grain and wet weather.
static func street_finish(pavement: MeshBuilder) -> ArrayMesh:
	pavement.uvs.resize(pavement.verts.size())
	pavement.uv2s.resize(pavement.verts.size())
	pavement.uv2s.fill(Vector2(0, RoadMesh.Style.CORE_WALK))
	# Fade the last few metres to the holding lot under the canopy.
	var local := pavement.xform.affine_inverse() * pavement.verts
	const Lot = preload("res://scripts/world/terminal_pavement.gd")
	for i in local.size():
		var blend := smoothstep(Layout.LOT_BACK - 6., Layout.LOT_BACK, local[i].z)
		pavement.colors[i] = RoadMesh.ASPHALT_COLOR.lerp(Lot.ASPHALT, blend)
		pavement.uvs[i] = Vector2(0, -blend)
	return pavement.commit(RoadMesh.material(true))


static func retaining_face(mb: MeshBuilder, p: Vector3, q: Vector3, side: Vector3) -> void:
	var down := Vector3.DOWN * 3
	mb.quad(p, q, q + down, p + down, Color("686a69"), side)


static func _edge(mb: MeshBuilder, p: Vector3, q: Vector3, side: Vector3) -> void:
	retaining_face(mb, p, q, side)
	var lift := Vector3.UP * .025
	mb.quad(p + lift, q + lift, q + lift - side * .22, p + lift - side * .22, TRIM, Vector3.UP)


static func _divider(mb: MeshBuilder) -> void:
	for offset in [-.15, .15]:
		for d in range(-16, 10):
			var a := Vector3(
				5.8 * (1 - smoothstep(-8, 10, d)) + offset, Y + .11, Layout.LOT_BACK + d
			)
			var b := Vector3(
				5.8 * (1 - smoothstep(-8, 10, d + 1)) + offset, Y + .11, Layout.LOT_BACK + d + 1
			)
			var w := Vector3.RIGHT * .14
			mb.quad(a, b, b + w, a + w, Color("edba4f"), Vector3.UP)


## Cap only the visual terrain vertices supporting the apron triangles.
## Include the corners of each intersecting grid cell, even outside the kerb.
static func ground_caps(town: MapData.Town, terrain: Terrain, caps: Dictionary[int,float]) -> void:
	if town.plaza.trial_approach:
		var streets := StreetJunctionPlan.visible_plan(town)
		var stride := terrain.n + 1
		for index in town.plaza.setbacks:
			var line: PackedVector3Array = streets.edges[index].pts
			for k in range(1, line.size()):
				var a := line[k - 1]
				var b := line[k]
				var span := Vector2(b.x - a.x, b.z - a.z)
				if span.length_squared() < .0001:
					continue
				var mid := Vector2i(
					((Vector2(a.x, a.z) + Vector2.ONE * terrain.half_size) / Terrain.CELL).round()
				)
				for j in range(maxi(0, mid.y - 2), mini(stride, mid.y + 3)):
					for i in range(maxi(0, mid.x - 2), mini(stride, mid.x + 3)):
						var delta := (
							Vector2(i, j) * Terrain.CELL
							- Vector2.ONE * terrain.half_size
							- Vector2(a.x, a.z)
						)
						var t := delta.dot(span) / span.length_squared()
						if (
							t < 0
							or t > 1
							or (delta - span * t).length() > RoadMesh.HALF + Terrain.CELL * .75
						):
							continue
						var id := j * stride + i
						var ceiling := lerpf(a.y, b.y, t) - .12
						if terrain.h_grid[id] > ceiling:
							caps[id] = minf(caps.get(id, INF), ceiling)
	var origin := town.road_main_a[-1]
	var lateral := town.lateral()
	var apron: Apron = town.plaza.apron
	var limit := town.road_main_a[0].y - .02
	for i in range(1, apron.rows.size()):
		var a := apron.rows[i - 1]
		var b := apron.rows[i]
		# Extend the local copies only. Keep the existing seam for paving.
		if town.freight_entry and a.x >= Freight.Entry.RUN - Freight.Entry.JOIN - .01:
			a.y = Freight.Entry.REAR
			b.y = Freight.Entry.REAR
		var bounds := Rect2(Vector2(origin.x, origin.z), Vector2.ZERO)
		var first := true
		for row in [a, b]:
			for v in [row.y, row.z]:
				var point: Vector3 = origin + town.dock_dir * row.x + lateral * v
				var xz := Vector2(point.x, point.z)
				if first:
					bounds = Rect2(xz, Vector2.ZERO)
					first = false
				else:
					bounds = bounds.expand(xz)
		var start: Vector2i = Vector2i(
			((bounds.position + Vector2.ONE * terrain.half_size) / Terrain.CELL).floor()
		)
		var end: Vector2i = Vector2i(
			((bounds.end + Vector2.ONE * terrain.half_size) / Terrain.CELL).ceil()
		)
		for j in range(maxi(0, start.y), mini(terrain.n, end.y) + 1):
			for k in range(maxi(0, start.x), mini(terrain.n, end.x) + 1):
				var local := (
					Vector3(
						k * Terrain.CELL - terrain.half_size,
						0,
						j * Terrain.CELL - terrain.half_size
					)
					- origin
				)
				var u := local.dot(town.dock_dir)
				var v := local.dot(lateral)
				var pad := Terrain.CELL * 1.42
				if (
					u < a.x - pad
					or u > b.x + pad
					or v < minf(a.y, b.y) - pad
					or v > maxf(a.z, b.z) + pad
				):
					continue
				var index := j * (terrain.n + 1) + k
				caps[index] = minf(caps.get(index, terrain.h_grid[index]), limit)


## Match the grade on each approach, fading into the level holding lot.
static func _pave(
	mb: MeshBuilder,
	plan: RefCounted,
	town: MapData.Town,
	surface: RefCounted,
	pavement: MeshBuilder = null
) -> void:
	if not pavement:
		pavement = mb
	pavement.xform = mb.xform
	var roads: Array[PackedVector3Array] = []
	if town:
		var streets := StreetJunctionPlan.visible_plan(town)
		if streets:
			for index in plan.setbacks:
				if index < streets.edges.size():
					roads.append(streets.edges[index].pts)
	var freight := town != null and town.freight_entry != null
	if freight:
		Freight.shed(mb, surface)
	var prev := PackedVector3Array()
	var origin: float = Layout.LOT_BACK - plan.depth
	const STEPS = 48
	for row: Vector3 in plan.apron.rows:
		var points := PackedVector3Array()
		for j in STEPS + 1:
			var p := Vector3(lerpf(row.y, row.z, float(j) / STEPS), Y + .09, origin + row.x)
			if town and plan.trial_approach:
				p.y -= .09 * smoothstep(plan.depth - 4., plan.depth, row.x)
			if row.x < plan.depth - 5:
				if town and plan.trial_approach:
					p.y -= .055 * (1. - smoothstep(2., plan.depth - 6., row.x))
				p.y += _rise(mb.xform * p, roads, plan.trial_approach)
			points.append(p)
		if not prev.is_empty():
			var start := pavement.verts.size()
			for j in STEPS:
				pavement.quad(
					prev[j],
					points[j],
					points[j + 1],
					prev[j + 1],
					RoadMesh.ASPHALT_COLOR,
					Vector3.UP
				)
			if surface:
				surface.add(pavement.verts, start)
			# Close the exposed cut below the uphill apron. A vertical face
			# ends at the pavement so it cannot obstruct a joining street.
			if plan.trial_approach and prev[0].z - origin < 6.99:
				retaining_face(mb, prev[0], points[0], Vector3.LEFT)
				retaining_face(mb, prev[-1], points[-1], Vector3.RIGHT)
				if prev[0].z - origin < plan.apron.rows[0].x + .01:
					for j in STEPS:
						retaining_face(mb, prev[j], prev[j + 1], Vector3.FORWARD)
			if prev[0].z - origin >= 6.99:
				if not freight or not Freight.extend(mb, prev[0], points[0], surface):
					_edge(mb, prev[0], points[0], Vector3.LEFT)
				_edge(mb, prev[-1], points[-1], Vector3.RIGHT)
		prev = points


static func _rise(p: Vector3, roads: Array[PackedVector3Array], uphill := false) -> float:
	var nearest := 14.0
	var rise := 0.0
	for line in roads:
		for i in range(1, line.size()):
			var a := line[i - 1]
			var d := line[i] - a
			var len2 := d.x * d.x + d.z * d.z
			if len2 < .0001:
				continue
			var q := a + d * clampf(((p.x - a.x) * d.x + (p.z - a.z) * d.z) / len2, 0, 1)
			var dist := Vector2(p.x - q.x, p.z - q.z).length()
			if dist < nearest:
				nearest = dist
				rise = maxf(0, q.y - p.y + (.022 if uphill else -.07))
	return rise * (1.0 - smoothstep(4. if uphill else 5.1, 14, nearest))
