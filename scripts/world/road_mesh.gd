class_name RoadMesh
extends RefCounted
## Town road strips for road.gdshader: asphalt between gravel shoulders, with short
## skirts down into the graded ground (MapGenerator lays the road a little above it).
## UV.x is metres across from the centreline (+ right), UV.y metres along; UV2.x how
## strongly the markings show there, UV2.y the marking Style (road_detail.gdshaderinc).

enum Style { NONE, DASHED, DASHED_EDGES, DOUBLE_EDGES, CORE_WALK, LANE }

const ASPHALT_COLOR := Color(0.3, 0.31, 0.33)
const SHADER_PATH := "res://shaders/road.gdshader"

## Half the asphalt's width (must match RD_ASPHALT_HALF in road_detail.gdshaderinc),
## and half the whole road's, shoulders and all.
const ASPHALT_HALF := 3.7
## 2.4 m lane offset plus 1.5 m tanker half-track and 25 cm clearance.
const PILOT_HALF := 4.15
const HALF := RoadGeometry.HALF_WIDTH
## The shoulders fall away this much to their outer edge.
const SHOULDER_DROP := 0.05
const SKIRT := 0.60
## Sample the gravel band on exposed vertical faces, inside the grassy fringe.
const BANK_U := ASPHALT_HALF + 0.1
const BANK_DETAIL := Vector2(1.0, Style.NONE)


static func material(soft_wear := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(SHADER_PATH)
	mat.set_shader_parameter("soft_wear", soft_wear)
	return mat


## Adds a strip along `points` (its centreline, at the road's surface) to `mb`,
## starting `start` metres along (a side street starts at the edge of the road it
## leaves). `show` maps metres along to how strongly the markings show (0..1).
static func strip(
	mb: MeshBuilder,
	points: PackedVector3Array,
	col: Color,
	style: Style,
	show: Callable,
	start := 0.0,
	stop := INF,
	plaza: RefCounted = null,
	retaining_wall: Callable = Callable(),
	skirt := SKIRT,
	graded_verge := false,
	apron_side := false,
	fork_width := 0.,
	reverse := false,
	fit_verge := Callable()
) -> void:
	# Stations: metres along, centre, and the right-hand unit vector (mitred).
	var along := PackedFloat32Array()
	var centres := PackedVector3Array()
	var s := 0.0
	for i in points.size():
		if i > 0:
			var seg := (
				Vector2(points[i].x - points[i - 1].x, points[i].z - points[i - 1].z).length()
			)
			if seg < 0.01:
				continue
			if s < start and s + seg > start:
				along.append(start)
				centres.append(points[i - 1].lerp(points[i], (start - s) / seg))
			if s < stop and s + seg >= stop:
				along.append(stop)
				centres.append(points[i - 1].lerp(points[i], (stop - s) / seg))
				break
			s += seg
		if s >= start:
			along.append(s)
			centres.append(points[i])
	if centres.size() < 2:
		return
	var rights := PackedVector3Array()
	for i in centres.size():
		var d := centres[mini(i + 1, centres.size() - 1)] - centres[maxi(i - 1, 0)]
		d.y = 0.0
		rights.append(d.normalized().cross(Vector3.UP))
	var xs: Array[float] = [-HALF, -ASPHALT_HALF, ASPHALT_HALF, HALF]
	var drops: Array[float] = [SHOULDER_DROP, 0.0, 0.0, SHOULDER_DROP]
	var flare := _approach_widths(points, centres, plaza, style)
	var side: int = plaza.truck_corner.shoulder_side(points) if plaza and plaza.truck_corner else 0
	var run := RoadGeometry.length_of(points) if side < 0 else 0.
	var width := fork_width * (-1. if reverse else 1.)
	for i in centres.size() - 1:
		var row0: Array[Vector3] = []
		var row1: Array[Vector3] = []
		for k in 4:
			var v0 := signf(xs[k]) * flare[i] if k == 1 or k == 2 else xs[k]
			var v1 := signf(xs[k]) * flare[i + 1] if k == 1 or k == 2 else xs[k]
			if width != 0. and (k < 2) == (width < 0.):
				v0 += width * _taper(stop - along[i] if reverse else along[i] - start)
				v1 += width * _taper(stop - along[i + 1] if reverse else along[i + 1] - start)
			elif side > 0 and k >= 2:
				v0 += plaza.truck_corner.shoulder(along[i])
				v1 += plaza.truck_corner.shoulder(along[i + 1])
			elif side < 0 and k < 2:
				v0 -= plaza.truck_corner.shoulder(run - along[i])
				v1 -= plaza.truck_corner.shoulder(run - along[i + 1])
			row0.append(centres[i] + rights[i] * v0 + Vector3(0, -drops[k], 0))
			row1.append(centres[i + 1] + rights[i + 1] * v1 + Vector3(0, -drops[k], 0))
		if fit_verge.is_valid():
			fit_verge.call(row0)
			fit_verge.call(row1)
		var d0 := Vector2(show.call(along[i]), style)
		var d1 := Vector2(show.call(along[i + 1]), style)
		for k in 3:
			var start_detail := d0
			var end_detail := d1
			if apron_side and k == 0:
				start_detail = Vector2.ZERO
				end_detail = Vector2.ZERO
			elif plaza and k == 1:
				# A negative show value fades the street's gutters and wheel tracks
				# into the continuous apron even where the far sidewalk remains.
				if plaza.apron.contains(plaza.square_frame * centres[i]):
					start_detail.x = -1
				if plaza.apron.contains(plaza.square_frame * centres[i + 1]):
					end_detail.x = -1
			elif plaza:
				var edge := 0 if k == 0 else 3
				if plaza.apron.contains(plaza.square_frame * row0[edge]):
					start_detail.x = 0
				if plaza.apron.contains(plaza.square_frame * row1[edge]):
					end_detail.x = 0
			_quad(
				mb,
				row0[k],
				row0[k + 1],
				row1[k + 1],
				row1[k],
				Vector2(xs[k], along[i]),
				Vector2(xs[k + 1], along[i]),
				Vector2(xs[k + 1], along[i + 1]),
				Vector2(xs[k], along[i + 1]),
				Vector2(0.5, style) if apron_side and k == 1 else start_detail,
				start_detail,
				end_detail,
				Vector2(0.5, style) if apron_side and k == 1 else end_detail,
				col,
				Vector3.UP
			)
		# Skirts down the outer edges.
		var down := Vector3(0, -skirt, 0)
		for k: int in [0, 3]:
			if plaza and plaza.apron.contains(plaza.square_frame * ((row0[k] + row1[k]) * .5)):
				continue
			var out := rights[i] * signf(xs[k])
			if retaining_wall.is_valid():
				retaining_wall.call(row0[k], row1[k], out)
				continue
			var u := BANK_U if graded_verge else xs[k]
			var bottom := BANK_U if graded_verge else xs[k] * 1.02
			var detail0 := BANK_DETAIL if graded_verge else (Vector2.ZERO if skirt > SKIRT else d0)
			var detail1 := BANK_DETAIL if graded_verge else (Vector2.ZERO if skirt > SKIRT else d1)
			_quad(
				mb,
				row0[k],
				row1[k],
				row1[k] + down,
				row0[k] + down,
				Vector2(u, along[i]),
				Vector2(u, along[i + 1]),
				Vector2(bottom, along[i + 1]),
				Vector2(bottom, along[i]),
				detail0,
				detail1,
				detail1,
				detail0,
				col,
				out
			)
	# And across the far end, where a street stops.
	var last := centres.size() - 1
	var end_d := Vector2(0.0, style)
	var fwd := -rights[last].cross(Vector3.UP)
	var down := Vector3(0, -skirt, 0)
	for k in 3:
		var a := centres[last] + rights[last] * xs[k] + Vector3(0, -drops[k], 0)
		var b := centres[last] + rights[last] * xs[k + 1] + Vector3(0, -drops[k + 1], 0)
		_quad(
			mb,
			a,
			b,
			b + down,
			a + down,
			Vector2(xs[k], along[last]),
			Vector2(xs[k + 1], along[last]),
			Vector2(xs[k + 1], along[last] + 0.4),
			Vector2(xs[k], along[last] + 0.4),
			end_d,
			end_d,
			end_d,
			end_d,
			col,
			fwd
		)


static func _quad(
	mb: MeshBuilder,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2,
	ud: Vector2,
	va: Vector2,
	vb: Vector2,
	vc: Vector2,
	vd: Vector2,
	col: Color,
	outward: Vector3
) -> void:
	_tri(mb, a, b, c, ua, ub, uc, va, vb, vc, col, outward)
	_tri(mb, a, c, d, ua, uc, ud, va, vc, vd, col, outward)


## As MeshBuilder.tri (untransformed), with both UV sets.
static func _tri(
	mb: MeshBuilder,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	ua: Vector2,
	ub: Vector2,
	uc: Vector2,
	va: Vector2,
	vb: Vector2,
	vc: Vector2,
	col: Color,
	outward: Vector3
) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if n.dot(outward) < 0.0:
		n = -n
		var tb := b
		b = c
		c = tb
		var tu := ub
		ub = uc
		uc = tu
		var tv := vb
		vb = vc
		vc = tv
	# Clockwise is front-facing in Godot: emit in reverse of the right-hand order.
	mb.verts.append_array([a, c, b])
	mb.normals.append_array([n, n, n])
	mb.colors.append_array([col, col, col])
	mb.uvs.append_array([ua, uc, ub])
	mb.uv2s.append_array([va, vc, vb])


## A joined junction: one plain-asphalt plate where streets meet, with the kerb and
## sidewalk curving round each corner from one street's to the next. Each arm's strip
## ends at `mouths[i]`, running out along `tangents[i]` (flat unit vectors, away from
## the junction); `styles[i]` is its Style (sidewalk corners only between two
## sidewalked streets, gravel verge otherwise).
static func junction(
	mb: MeshBuilder,
	centre: Vector3,
	mouths: PackedVector3Array,
	tangents: PackedVector3Array,
	styles: Array[int],
	col: Color,
	apron_arm := -1,
	plaza: RefCounted = null,
	skirt := SKIRT,
	flush := false,
	pave_both_sides := false,
	gravel := false,
	freight_turn := Vector2i(-1, -1),
	shoulder_widths := PackedFloat32Array(),
	round_edges := false
) -> void:
	var n := mouths.size()
	if n < 2:
		return
	var order: Array[int] = []
	for i in n:
		order.append(i)
	order.sort_custom(
		func(a: int, b: int) -> bool:
			var da := mouths[a] - centre
			var db := mouths[b] - centre
			return atan2(da.z, da.x) < atan2(db.z, db.x)
	)
	var lift := Vector3.ZERO if flush else Vector3(0, 0.03, 0)
	var street_bend := plaza != null and n == 2 and apron_arm < 0
	var asphalt := PILOT_HALF if plaza else ASPHALT_HALF
	var rim := PackedVector3Array()
	var openings: Dictionary[int, int] = {}
	var none := Vector2(0.0, Style.NONE)
	for oi in n:
		var i := order[oi]
		var j := order[(oi + 1) % n]
		var ri := tangents[i].cross(Vector3.UP)
		var rj := tangents[j].cross(Vector3.UP)
		var left := minf(0., shoulder_widths[i]) if not shoulder_widths.is_empty() else 0.
		var right := maxf(0., shoulder_widths[i]) if not shoulder_widths.is_empty() else 0.
		var next := minf(0., shoulder_widths[j]) if not shoulder_widths.is_empty() else 0.
		# The junction is visible when any one street opens. Seal the
		# exposed mouths of raised streets until their neighbours appear.
		if skirt > SKIRT:
			var down := Vector3.DOWN * skirt
			var a := mouths[i] - ri * HALF
			var b := mouths[i] + ri * HALF
			_quad(
				mb,
				a,
				b,
				b + down,
				a + down,
				Vector2.ZERO,
				Vector2.ZERO,
				Vector2.ZERO,
				Vector2.ZERO,
				none,
				none,
				none,
				none,
				col,
				tangents[i]
			)
		if (plaza or gravel) and apron_arm < 0:
			openings[rim.size()] = i + 1
		rim.append(mouths[i] - ri * (asphalt - left))
		rim.append(mouths[i] + ri * asphalt)
		# The corner from arm i's high side round to arm j's low side.
		var walk := _walked(styles[i]) and _walked(styles[j])
		var band_style: int = Style.CORE_WALK if walk else Style.DASHED
		# Long freight approaches need a swept inside corner. Round the
		# other kerbs back to their streets, clear of the neighbouring plots.
		var round_kerb := (
			round_edges
			or freight_turn.x >= 0
			or street_bend
			or right > 0.
			or next < 0.
			or (
				gravel
				and n == 4
				and minf(mouths[i].distance_to(centre), mouths[j].distance_to(centre)) < 10.
				and maxf(mouths[i].distance_to(centre), mouths[j].distance_to(centre)) > 12.
			)
		)
		var flare := not round_edges or right > 0. or next < 0.
		var inner := _corner(
			mouths[i] + ri * asphalt,
			tangents[i],
			mouths[j] - rj * asphalt,
			tangents[j],
			round_kerb,
			flare
		)
		var outer := _corner(
			mouths[i] + ri * HALF,
			tangents[i],
			mouths[j] - rj * HALF,
			tangents[j],
			round_kerb,
			flare
		)
		if right > 0. or next < 0.:
			_freight_shoulder(inner, outer, ri * right, rj * next)
			rim[-1] = inner[0]
		if (
			plaza
			and plaza.truck_corner
			and centre.is_equal_approx(plaza.truck_corner.center)
			and tangents[i].dot(plaza.truck_corner.outward) > .95
			and tangents[j].dot(plaza.truck_corner.inbound) > .95
		):
			for edge: PackedVector3Array in [inner, outer]:
				var first: Vector3 = edge[0]
				for k in edge.size():
					var u := float(k) / (edge.size() - 1)
					edge[k] = plaza.truck_corner.rounded_edge(
						first, tangents[i], edge[-1], tangents[j], u
					)
			rim[-1] = inner[0]
		if freight_turn == Vector2i(i, j):
			for edge: PackedVector3Array in [inner, outer]:
				var start := edge[0]
				var end := edge[-1]
				for k in range(1, edge.size() - 1):
					var f := float(k) / (edge.size() - 1)
					edge[k] = start.bezier_interpolate(
						start - tangents[i] * 3., end - tangents[j] * 3., end, f
					)
					edge[k] += (tangents[i] + tangents[j]).normalized() * 2. * pow(sin(PI * f), 2.)
					if not round_edges:
						edge[k].y += .6 * sin(PI * f)
		var s := 0.0
		# A pilot apron can also reach the opposite kerb. Do not leave
		# isolated triangles of sidewalk in the turning area.
		var paved := i == apron_arm or ((plaza != null or pave_both_sides) and j == apron_arm)
		if plaza and not paved:
			for point: Vector3 in outer:
				if plaza.apron.contains(plaza.square_frame * point):
					paved = true
					break
		var d := none if paved or skirt > SKIRT else Vector2(1.0, band_style)
		for k in inner.size():
			if k > 0:
				rim.append(inner[k])
			if k == inner.size() - 1:
				break
			var seg := Vector2(inner[k + 1].x - inner[k].x, inner[k + 1].z - inner[k].z).length()
			var drop := Vector3(0, -SHOULDER_DROP, 0)
			_quad(
				mb,
				inner[k] + lift,
				outer[k] + lift + drop,
				outer[k + 1] + lift + drop,
				inner[k + 1] + lift,
				Vector2(ASPHALT_HALF, s),
				Vector2(HALF, s),
				Vector2(HALF, s + seg),
				Vector2(ASPHALT_HALF, s + seg),
				d,
				d,
				d,
				d,
				col,
				Vector3.UP
			)
			var down := Vector3(0, -skirt, 0)
			var away := outer[k] - inner[k]
			away.y = 0.0
			var face := BANK_DETAIL if flush else d
			var u := BANK_U if flush else HALF
			var bottom := BANK_U if flush else HALF * 1.02
			_quad(
				mb,
				outer[k] + drop + (lift if skirt > SKIRT else Vector3.ZERO),
				outer[k + 1] + drop + (lift if skirt > SKIRT else Vector3.ZERO),
				outer[k + 1] + down,
				outer[k] + down,
				Vector2(u, s),
				Vector2(u, s + seg),
				Vector2(bottom, s + seg),
				Vector2(bottom, s),
				face,
				face,
				face,
				face,
				col,
				away
			)
			s += seg
	# UV2.x above 1 keeps junctions distinct from the negative apron fade.
	# Tracks fade from rim (3) to hub (2). UV2.y measures across
	# each road mouth. At the corners both ends are on the same verge.
	var hub := Vector2(2., 0.) if not openings.is_empty() else none
	var edge := Vector2(3., asphalt) if not openings.is_empty() else none
	for i in rim.size():
		# The street key stays constant across the triangle even at the hub.
		var arm := Vector2(0., openings.get(i, 0))
		_tri(
			mb,
			centre + lift,
			rim[i] + lift,
			rim[(i + 1) % rim.size()] + lift,
			arm,
			arm,
			arm,
			hub,
			Vector2(3., -asphalt) if i in openings else edge,
			edge,
			col,
			Vector3.UP
		)


## Taper the extra pavement back to the ordinary street before the next junction.
static func _taper(distance: float) -> float:
	return 1. - smoothstep(0., 34., distance)


## Carry the same offsets through the junction and its kerbs.
static func _freight_shoulder(
	inner: PackedVector3Array, outer: PackedVector3Array, start: Vector3, end: Vector3
) -> void:
	var sweep := (start + end).normalized() * 2.5 if not end.is_zero_approx() else Vector3.ZERO
	for k in inner.size():
		var t := float(k) / (inner.size() - 1)
		var offset := start.lerp(end, t) + sweep * sin(PI * t)
		inner[k] += offset
		outer[k] += offset


static func _walked(style: int) -> bool:
	return style >= Style.DASHED_EDGES and style <= Style.CORE_WALK


## A kerb line curving from `a` (on a street heading out along `da`) to `b` (heading
## out along `db`): a quadratic through where the two edges would meet, or straight
## across when they don't.
static func _corner(
	a: Vector3, da: Vector3, b: Vector3, db: Vector3, street_bend: bool, allow_flare := true
) -> PackedVector3Array:
	# Solve a - da*t = b - db*u on the ground plane.
	var den := -da.x * db.z + da.z * db.x
	var ctrl := a.lerp(b, 0.5)
	var flare := Vector3.ZERO
	if absf(den) > 0.05:
		var wx := b.x - a.x
		var wz := b.z - a.z
		# Pilot bends intersect the two inward rays. Keep the shipped join elsewhere.
		var t := (wx * db.z - wz * db.x) / den
		if not street_bend:
			t = -t
		var u := (-da.x * wz + da.z * wx) / den
		if t > 0.0 and u > 0.0 and t < 40.0 and u < 40.0:
			ctrl = a - da * t
			ctrl.y = lerpf(a.y, b.y, t / (t + u) if street_bend else .5)
			if street_bend and allow_flare and da.cross(db).y > 0.0:
				# Keep the same mouths and taper the outside shoulder back to
				# both street edges. Limit the flare on short, shallow bends.
				flare = (da + db).normalized() * minf(4.8, minf(t, u) * .36)
	var out := PackedVector3Array()
	const STEPS := 8
	for k in STEPS + 1:
		var f := float(k) / STEPS
		out.append(a.lerp(ctrl, f).lerp(ctrl.lerp(b, f), f) - flare * sin(PI * f))
	return out


## A high vertex across a cell can poke through the curved edge.
## Lower the rendered ground only, preserving reserved building pads.
static func cap_ticket_edge(
	vertices: PackedVector3Array, first: int, terrain: Terrain, caps: Dictionary[int,float]
) -> void:
	for k in range(first, vertices.size(), 3):
		var a := vertices[k]
		var b := vertices[k + 1]
		var c := vertices[k + 2]
		if absf((b - a).cross(c - a).y) < .0001:
			continue
		var low := (a.min(b).min(c) + Vector3.ONE * terrain.half_size) / Terrain.CELL
		var high := (a.max(b).max(c) + Vector3.ONE * terrain.half_size) / Terrain.CELL
		var limit := minf(a.y, minf(b.y, c.y)) - .08
		for j in range(maxi(0, floori(low.z)), mini(terrain.n, ceili(high.z)) + 1):
			for i in range(maxi(0, floori(low.x)), mini(terrain.n, ceili(high.x)) + 1):
				var index := j * (terrain.n + 1) + i
				if terrain.pinned.is_empty() or not terrain.pinned[index]:
					caps[index] = minf(caps.get(index, terrain.h_grid[index]), limit)


static func ticket_approach(
	mb: MeshBuilder,
	road: MeshBuilder,
	isl: MapData.Town,
	white: Color,
	mouths: RefCounted = null,
	lumber := false
) -> void:
	if isl.plaza:
		return
	# A rounded apron of plain road asphalt beside the inbound road: from the outer
	# booth corner it runs straight inland, then sweeps round to the road's kerb
	# where the road meets the square. `road` takes the road shader; `mb` the dividers.
	var lateral := isl.lateral()
	var entrance := isl.road_main_a[0]
	var length := (entrance - isl.road_main_a[-1]).dot(isl.dock_dir)
	if lumber:
		for side in [-1.0, 1.0]:
			_ticket_side(road, isl, length, side, _lumber_edge(isl, side))
		_lumber_taper(road, isl)
	elif mouths:
		_ticket_curve(road, isl, length, mouths)
	else:
		_ticket_side(road, isl, length, -1.0, TownGround.ticket_edge(isl))
	# Broken white dividers lead from the road into the booth lanes.
	for i in range(1, isl.road_main_a.size()):
		var a := isl.road_main_a[i - 1]
		var b := isl.road_main_a[i]
		var sa := Layout.ticket_spread((entrance - a).dot(isl.dock_dir), length)
		var sb := Layout.ticket_spread((entrance - b).dot(isl.dock_dir), length)
		if sa <= 0.0:
			break
		if sa > 0.4 and (entrance - b).dot(isl.dock_dir) > 10.0:
			for index in Layout.TICKET_LANES.size() - 1:
				var divider: float = (
					(Layout.TICKET_LANES[index] + Layout.TICKET_LANES[index + 1]) * 0.5
				)
				var p := a + lateral * lerpf(-Layout.EXIT_V, divider, sa) + Vector3.UP * 0.04
				var q := b + lateral * lerpf(-Layout.EXIT_V, divider, sb) + Vector3.UP * 0.04
				var tip := p.lerp(q, 0.55)
				mb.quad(
					p - lateral * 0.10,
					p + lateral * 0.10,
					tip + lateral * 0.10,
					tip - lateral * 0.10,
					white,
					Vector3.UP
				)


## Lateral limits of the seed 777 trailer sweep, in metres from the road
## centre. Sample both edges at equal intervals to match the inner kerb.
static func _lumber_edge(isl: MapData.Town, side: float) -> PackedVector3Array:
	const PROFILE := [
		Vector3(0, 58, 44),
		Vector3(4, 49, 35),
		Vector3(5, 33, 17),
		Vector3(6, 25, 10),
		Vector3(8, 21, 7),
		Vector3(10, 19, 4.5),
		Vector3(16, 16, PILOT_HALF),
		Vector3(20, 12.5, PILOT_HALF),
		Vector3(26, 10.5, PILOT_HALF)
	]
	var edge := PackedVector3Array()
	var row := 1
	for depth in range(27):
		if depth > PROFILE[row].x:
			row += 1
		var a: Vector3 = PROFILE[row - 1]
		var b: Vector3 = PROFILE[row]
		var widths := a.lerp(b, inverse_lerp(a.x, b.x, depth))
		var centre := isl.road_main_a[0].lerp(isl.road_main_a[-1], depth / 26.0)
		edge.append(
			centre + isl.lateral() * (-widths.y if side < 0 else widths.z) + Vector3.UP * 0.015
		)
	return edge


## Follow the uphill feeder grade. The inboard trailer wheels take another
## ten metres to straighten after crossing the end of the flat apron.
static func _lumber_taper(road: MeshBuilder, isl: MapData.Town) -> void:
	for line in isl.road_lanes:
		if line.size() < 2 or not line[0].is_equal_approx(isl.road_main_a[-1]):
			continue
		for side in [-1.0, 1.0]:
			var inner := PackedVector3Array()
			var outer := PackedVector3Array()
			var offset := isl.lateral() * float(side)
			for point in line:
				var run := (line[0] - point).dot(isl.dock_dir)
				var width := maxf(5.9, 10.5 - run * .5) if side < 0 else PILOT_HALF
				width = lerpf(width, ASPHALT_HALF, smoothstep(25., 37., run))
				var centre := point + Vector3.UP * .015
				inner.append(centre + offset * ASPHALT_HALF)
				outer.append(centre + offset * width)
				if run >= 37.:
					break
			_pave_side(road, inner, outer, RoadGeometry.length_of(inner))
		return


static func _ticket_curve(
	road: MeshBuilder, isl: MapData.Town, length: float, mouths: RefCounted
) -> void:
	const STEPS := TownGround.STEPS
	var entrance := isl.road_main_a[0]
	var edge := TownGround.ticket_edge(isl)
	var seam := PackedVector3Array()
	# Follow the actual shoulder around the bend instead of ending at the square.
	var heading: Vector3 = mouths.tangents[1]
	var lot: Vector3 = mouths.tangents[0]
	var start: Vector3 = mouths.points[0] + lot.cross(Vector3.UP) * HALF
	var finish: Vector3 = mouths.points[1] - heading.cross(Vector3.UP) * HALF
	var bend := _corner(start, lot, finish, heading, false)
	var corner := edge[0]
	var control := corner - isl.dock_dir * (length * .88)
	# Stay parallel to the incoming street for the longest rigid wheelbase.
	var throat := finish - heading * (2.0 * HALF)
	throat.y = entrance.y
	var turn := throat - heading * (1.65 * HALF)
	turn.y = entrance.y
	var kerb0 := entrance - isl.lateral() * HALF - Vector3.UP * SHOULDER_DROP
	var straight := STEPS + 1 - bend.size()
	const SPLIT := STEPS - 4
	for k in edge.size():
		if k <= SPLIT:
			edge[k] = corner.bezier_interpolate(control, turn, throat, float(k) / SPLIT)
		else:
			edge[k] = throat.lerp(finish, float(k - SPLIT) / (STEPS - SPLIT))
		if k < straight:
			seam.append(kerb0.lerp(start - Vector3.UP * SHOULDER_DROP, float(k) / straight))
		else:
			seam.append(bend[k - straight] + Vector3.UP * (.03 - SHOULDER_DROP))
	edge[-1] = seam[-1]
	_pave_side(road, seam, edge, length)


static func _ticket_side(
	road: MeshBuilder, isl: MapData.Town, length: float, side: float, edge: PackedVector3Array
) -> void:
	var offset := isl.lateral() * (side * ASPHALT_HALF)
	var kerb0 := isl.road_main_a[0] + offset
	var kerb1 := isl.road_main_a[-1] + offset
	var lift := Vector3.UP * 0.015
	var inner := PackedVector3Array()
	for k in edge.size():
		inner.append(kerb0.lerp(kerb1, float(k) / (edge.size() - 1)) + lift)
	_pave_side(road, inner, edge, length)


static func _pave_side(
	road: MeshBuilder, inner: PackedVector3Array, edge: PackedVector3Array, length: float
) -> void:
	var plain := Vector2(0.0, Style.NONE)
	var prev_o := edge[0]
	var prev_i := inner[0]
	for k in range(1, edge.size()):
		var t := float(k) / (edge.size() - 1)
		var o := edge[k]
		var i := inner[k]
		var ua := Vector2(0.0, (t - 1.0 / (edge.size() - 1)) * length)
		var ub := Vector2(0.0, t * length)
		_quad(
			road,
			prev_i,
			prev_o,
			o,
			i,
			ua,
			ua,
			ub,
			ub,
			plain,
			plain,
			plain,
			plain,
			ASPHALT_COLOR,
			Vector3.UP
		)
		# A skirt down the outer edge into the graded ground.
		var down := Vector3(0, -SKIRT * 2.5, 0)
		var out := (prev_o - prev_i).normalized()
		_quad(
			road,
			prev_o,
			o,
			o + down,
			prev_o + down,
			ua,
			ub,
			ub,
			ua,
			plain,
			plain,
			plain,
			plain,
			ASPHALT_COLOR,
			out
		)
		prev_o = o
		prev_i = i


## Widen pilot gravel bends and approaches to the square. Allow one
## truck length beyond the turn, then taper back before the next junction.
## UVs stay at the shader's asphalt boundary. The outer kerb never moves.
static func _approach_widths(
	points: PackedVector3Array, centres: PackedVector3Array, plaza: RefCounted, style: Style
) -> PackedFloat32Array:
	var widths := PackedFloat32Array()
	widths.resize(centres.size())
	widths.fill(ASPHALT_HALF)
	if not plaza:
		return widths
	widths.fill(PILOT_HALF)
	var frame: Transform3D = plaza.square_frame
	var square := frame.affine_inverse().origin
	if not (points[0].is_equal_approx(square) or points[-1].is_equal_approx(square)):
		if style == Style.DASHED:
			_widen_gravel_bends(centres, widths)
		return widths
	var reach: float = plaza.SETBACK + 17.0
	for i in range(1, centres.size() - 1):
		var local := frame * centres[i]
		var radius := Vector2(local.x, local.z).length()
		widths[i] = maxf(
			PILOT_HALF, ASPHALT_HALF + .6 * (1.0 - smoothstep(reach, reach + 15.0, radius))
		)
		# The cab leads the rear pivot past the street handoff. Give the
		# front axle another 30 cm of asphalt there, clear of the square.
		var overhang := smoothstep(plaza.SETBACK - 3.0, plaza.SETBACK + 1.0, radius)
		widths[i] += .3 * overhang * (1.0 - smoothstep(reach, reach + 15.0, radius))
	return widths


## Four stations span about eight metres on each side of the axle.
## Use the whole bend so the extra asphalt tapers onto the straight.
static func _widen_gravel_bends(centres: PackedVector3Array, widths: PackedFloat32Array) -> void:
	# At a bend the front axle swings wider than the steering path.
	# Keep the mouths fixed and borrow up to 75 cm from the shoulder.
	for i in range(1, centres.size() - 1):
		var incoming := centres[i] - centres[maxi(0, i - 4)]
		var outgoing := centres[mini(centres.size() - 1, i + 4)] - centres[i]
		incoming.y = 0.0
		outgoing.y = 0.0
		var turn := incoming.angle_to(outgoing)
		widths[i] = PILOT_HALF + .75 * smoothstep(.08, .18, turn)
