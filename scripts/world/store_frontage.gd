extends RefCounted
## Optional driveway trial. Keep the authored routes and store footprint unchanged.
const DECK := .16  # Asphalt pad (.14) on the parking model offset (.02).
const HALF_LANDING := 5.0
const BLEND := 42.0
var _line: PackedVector3Array
var _style: RoadMesh.Style
var _show: Callable
var _start: float
var _stop: float
var _rise: float


func _init(
	line: PackedVector3Array,
	style: RoadMesh.Style,
	show: Callable,
	start: float,
	stop: float,
	rise := 0.0
) -> void:
	_line = line
	_style = style
	_show = show
	_start = start
	_stop = stop
	_rise = rise


static func accepts(lot: MapData.TownLot) -> bool:
	if (
		lot.kind != MapData.TownLot.Kind.BIG_BOX
		or lot.model != "mega_mart"
		or lot.store_drive.size() < 3
		or not lot.completed
	):
		return false
	var turn := lot.store_drive[-3]
	var right := Vector3(cos(lot.yaw), 0, -sin(lot.yaw))
	# Only the left end of this parking variant has an open aisle.
	return lot.lot_y - turn.y >= .5 and (turn - lot.pos).dot(right) < 0


func refresh(node: Node3D, lot: MapData.TownLot, ground: RefCounted) -> void:
	# Lots completed after startup still need the original local transition.
	var line := _line if _rise > 0 else _local_grade(lot)
	var road := node.get_node("Road") as MeshInstance3D
	var strip := MeshBuilder.new()
	var depth := RoadMesh.SKIRT + _rise
	for i in line.size():
		depth = maxf(depth, RoadMesh.SKIRT + line[i].y - _line[i].y)
	var mesh := MeshBuilder.new()
	var away := Vector3(sin(lot.yaw), 0, cos(lot.yaw))
	var turn := lot.store_drive[-3]
	var mouth := RoadGeometry.point_along(line, false, _start)
	var wall := func(a: Vector3, b: Vector3, out: Vector3) -> void:
		# Long trailers track outside the shoulder on the approach opposite the shop.
		if out.dot(away) > .5:
			var left := a + _shoulder(a, turn, away, line)
			var right := b + _shoulder(b, turn, away, line)
			mesh.quad(a, b, right, left, RoadMesh.ASPHALT_COLOR, Vector3.UP)
			# At a trimmed end, taper the outer strip back into the junction.
			if a.distance_to(mouth) < RoadMesh.HALF + .1 and not a.is_equal_approx(left):
				var tip := a - (b - a).normalized() * 2.0
				mesh.tri(a, left, tip, RoadMesh.ASPHALT_COLOR, Vector3.UP)
				var drop := Vector3.DOWN * depth
				mesh.quad(tip, left, left + drop, tip + drop, Models.KIT_FOUNDATION, out)
				mesh.quad(a, tip, tip + drop, a + drop, Models.KIT_FOUNDATION, -out)
			a = left
			b = right
		var down := Vector3.DOWN * depth
		var cap := Vector3.DOWN * .12
		mesh.quad(a, b, b + cap, a + cap, Models.KIT_FOUNDATION.lightened(.18), out)
		mesh.quad(a + cap, b + cap, b + down, a + down, Models.KIT_FOUNDATION, out)
	RoadMesh.strip(strip, line, WorldBuilder.ROAD, _style, _show, _start, _stop, null, wall)

	road.mesh = strip.commit(road.mesh.surface_get_material(0))
	ground.surface.add(strip.verts)
	ground.surface.add(mesh.verts)
	var patch := MeshInstance3D.new()
	landing(lot, mesh, ground)
	patch.mesh = mesh.commit()
	patch.name = "Join"
	node.add_child(patch)


## Preserve existing junction elevations when the street was already built.
func _local_grade(lot: MapData.TownLot) -> PackedVector3Array:
	var line := grade(lot, _line)
	for i in line.size():
		var end := minf(_line[i].distance_to(_line[0]), _line[i].distance_to(_line[-1]))
		line[i].y = lerpf(_line[i].y, line[i].y, smoothstep(6.0, 20.0, end))
	return line


static func _shoulder(
	p: Vector3, turn: Vector3, away: Vector3, line: PackedVector3Array
) -> Vector3:
	var taper := smoothstep(4.0, 8.0, minf(p.distance_to(line[0]), p.distance_to(line[-1])))
	return away * 2.0 * taper * (1.0 - smoothstep(34.0, 46.0, p.distance_to(turn)))


## Build the visual streets from a copy. Adjacent strips and junction mouths
## must use the same elevations, including on the approach to a short block.
static func graded_plan(town: MapData.Town, plan: StreetPlan) -> StreetPlan:
	var result := plan
	for lot in town.growth_lots:
		if not accepts(lot):
			continue
		if result == plan:
			result = StreetPlan.new()
			result.nodes = plan.nodes
			result.node_zone = plan.node_zone
			result.edges = plan.edges.duplicate()
		for i in result.edges.size():
			var edge := result.edges[i]
			var line: PackedVector3Array = edge.pts
			var graded := grade(lot, line)
			if line != graded:
				result.edges[i] = edge.duplicate()
				result.edges[i].pts = graded
				var rise := 0.0
				for k in line.size():
					rise = maxf(rise, graded[k].y - line[k].y)
				result.edges[i].raise_by = rise
	return result


static func grade(lot: MapData.TownLot, line: PackedVector3Array) -> PackedVector3Array:
	var result := line.duplicate()
	var turn := lot.store_drive[-3]
	for i in result.size():
		var delta := line[i] - turn
		delta.y = 0
		var weight := 1.0 - smoothstep(HALF_LANDING, BLEND, delta.length())
		result[i].y = maxf(line[i].y, lerpf(line[i].y, lot.lot_y + DECK, weight))
	return result


static func landing(lot: MapData.TownLot, mesh: MeshBuilder, ground: RefCounted) -> void:
	var turn := lot.store_drive[-3]
	var along := Vector3(cos(lot.yaw), 0, sin(-lot.yaw))
	var fwd := Vector3(-along.z, 0, along.x)
	var center := turn + Vector3.UP * (lot.lot_y + DECK - turn.y)
	var a := center - along * HALF_LANDING
	var b := center + along * HALF_LANDING
	var end := fwd * (BigBoxes.ROAD_GAP + 1)
	var lip := fwd * BigBoxes.ROAD_GAP
	var contact := MeshBuilder.new()
	contact.quad(
		a - lip, b - lip, b - end - fwd * 16, a - end - fwd * 16, RoadMesh.ASPHALT_COLOR, Vector3.UP
	)
	ground.surface.add(contact.verts)
	# The outer tyre on a right-hand drive exceeds the 3.15 m half aisle.
	var sign_x := signf((turn - lot.pos).dot(along))
	var outer := center + along * sign_x * BigBoxes.LANE * .5
	var far := outer + along * sign_x * 1.35
	var back := fwd * (BigBoxes.ROAD_GAP + 17.5)
	mesh.quad(outer - lip, far - lip, far - back, outer - back, RoadMesh.ASPHALT_COLOR, Vector3.UP)
	var down := Vector3.DOWN * (lot.lot_y - turn.y + 1.0)
	mesh.quad(
		far - lip,
		far - back,
		far - back + down,
		far - lip + down,
		Models.KIT_FOUNDATION,
		along * sign_x
	)
	var start := fwd * 3.8
	var first := mesh.verts.size()
	mesh.quad(
		a - start,
		b - start,
		b - end - Vector3.UP * .015,
		a - end - Vector3.UP * .015,
		RoadMesh.ASPHALT_COLOR,
		Vector3.UP
	)
	ground.surface.add(mesh.verts, first)


static func needs_lots(map: MapData, store_grades: bool) -> bool:
	return store_grades or map.towns.any(func(t): return t.street_fork != null)


static func open_aisle(town: MapData.Town, lot: MapData.TownLot, store_grades: bool) -> bool:
	return fork_drive(town, lot) or (store_grades and accepts(lot))


static func fork_drive(town: MapData.Town, lot: MapData.TownLot) -> bool:
	return (
		town.street_fork != null
		and lot.street == town.street_fork.feed_edge
		and lot.model == "tideline_builders_supply"
		and lot.completed
		and lot.store_drive.size() >= 3
		and (lot.store_drive[-3] - lot.pos).dot(Vector3(cos(lot.yaw), 0, -sin(lot.yaw))) > 0
	)


## Extend the outside of the right-hand aisle for the wide pickup tyres. Join
## the verge to the same edge before building skirts, normals and road contacts.
static func drive_verge(lot: MapData.TownLot, surface: RefCounted, root: Node3D) -> Callable:
	var xf := Transform3D(Basis(Vector3.UP, lot.yaw), Vector3(lot.pos.x, lot.lot_y, lot.pos.z))
	var inv := xf.affine_inverse()
	var at: Vector3 = TownFootprints.PARKING[lot.model]
	var half_width := (
		BigBoxes.LANE + BigBoxes.PITCH * int(BigBoxes.PARKING["parking_medium"][0]) / 2.
	)
	var lip: float = TownFootprints.STORES[lot.model].end.y
	var back := 2. * at.z - lip
	var edge := at.x + half_width
	var left := at.x - half_width
	var right := edge + 1.
	var shoulder := MeshBuilder.new()
	shoulder.xform = xf
	var a := Vector3(right, DECK, back)
	var b := Vector3(right, DECK, lip)
	var low := Vector3.DOWN * RoadMesh.SKIRT
	shoulder.quad(
		a,
		b,
		Vector3(edge, DECK, lip),
		Vector3(edge, DECK, back),
		RoadMesh.ASPHALT_COLOR,
		Vector3.UP
	)
	shoulder.quad(a, b, b + low, a + low, Models.KIT_FOUNDATION, Vector3.RIGHT)
	var join := MeshInstance3D.new()
	join.name = "DriveShoulder"
	join.mesh = shoulder.commit()
	root.add_child(join)
	surface.add(
		(
			xf
			* PackedVector3Array(
				[
					Vector3(left, DECK, lip),
					b,
					a,
					a,
					Vector3(left, DECK, back),
					Vector3(left, DECK, lip)
				]
			)
		)
	)
	return func(row: Array[Vector3]) -> void:
		var verge: Vector3 = inv * row[3]
		var outside := maxf(left - verge.x, verge.x - right)
		var weight := 1. - smoothstep(2., 14., outside)
		if weight <= 0.:
			return
		for k in row.size():
			var p: Vector3 = inv * row[k]
			if k == 3:
				p.z = lerpf(p.z, lip, 1. - smoothstep(2., 6., outside))
			p.y = lerpf(p.y, DECK, weight)
			row[k] = xf * p
