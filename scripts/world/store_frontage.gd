extends RefCounted
## Optional driveway trial. Keep the authored routes and store footprint unchanged.
const DECK := .16  # Asphalt pad (.14) on the parking model offset (.02).
const HALF_LANDING := 5.0
const BLEND := 31.0
var _line: PackedVector3Array
var _style: RoadMesh.Style
var _show: Callable
var _start: float
var _stop: float


func _init(
	line: PackedVector3Array, style: RoadMesh.Style, show: Callable, start: float, stop: float
) -> void:
	_line = line
	_style = style
	_show = show
	_start = start
	_stop = stop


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
	var line := grade(lot, _line)
	var road := node.get_node("Road") as MeshInstance3D
	var strip := MeshBuilder.new()
	var depth := RoadMesh.SKIRT
	for i in line.size():
		depth = maxf(depth, RoadMesh.SKIRT + line[i].y - _line[i].y)
	var mesh := MeshBuilder.new()
	var wall := func(a: Vector3, b: Vector3, out: Vector3) -> void:
		var down := Vector3.DOWN * depth
		var cap := Vector3.DOWN * .12
		mesh.quad(a, b, b + cap, a + cap, Models.KIT_FOUNDATION.lightened(.18), out)
		mesh.quad(a + cap, b + cap, b + down, a + down, Models.KIT_FOUNDATION, out)
	RoadMesh.strip(strip, line, WorldBuilder.ROAD, _style, _show, _start, _stop, null, wall)
	road.mesh = strip.commit(road.mesh.surface_get_material(0))
	ground.surface.add(strip.verts)
	var patch := MeshInstance3D.new()
	landing(lot, mesh, ground)
	patch.mesh = mesh.commit()
	patch.name = "Join"
	node.add_child(patch)


static func grade(lot: MapData.TownLot, line: PackedVector3Array) -> PackedVector3Array:
	var result := line.duplicate()
	var turn := lot.store_drive[-3]
	var along := Vector3(cos(lot.yaw), 0, -sin(lot.yaw))
	for i in line.size():
		var p := line[i]
		var distance := absf((p - turn).dot(along))
		if p.distance_to(turn) > 40:
			continue
		var end := minf(p.distance_to(line[0]), p.distance_to(line[-1]))
		var weight := (1.0 - smoothstep(HALF_LANDING, BLEND, distance)) * smoothstep(6.0, 20.0, end)
		result[i].y = maxf(p.y, lerpf(p.y, lot.lot_y + DECK, weight))
	return result


static func landing(lot: MapData.TownLot, mesh: MeshBuilder, ground: RefCounted) -> void:
	var turn := lot.store_drive[-3]
	var along := Vector3(cos(lot.yaw), 0, sin(-lot.yaw))
	var fwd := Vector3(-along.z, 0, along.x)
	var center := turn + Vector3.UP * (lot.lot_y + DECK - turn.y)
	var a := center - along * HALF_LANDING
	var b := center + along * HALF_LANDING
	var end := fwd * (BigBoxes.ROAD_GAP + 1)
	var contact := MeshBuilder.new()
	contact.quad(a, b, b - end - fwd * 16, a - end - fwd * 16, RoadMesh.ASPHALT_COLOR, Vector3.UP)
	ground.surface.add(contact.verts)
	# The outer tyre on a right-hand drive exceeds the 3.15 m half aisle.
	var sign_x := signf((turn - lot.pos).dot(along))
	var outer := center + along * sign_x * BigBoxes.LANE * .5
	var far := outer + along * sign_x * 1.35
	var back := fwd * (BigBoxes.ROAD_GAP + 17.5)
	var lip := fwd * BigBoxes.ROAD_GAP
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
	mesh.quad(
		a - start,
		b - start,
		b - end - Vector3.UP * .015,
		a - end - Vector3.UP * .015,
		RoadMesh.ASPHALT_COLOR,
		Vector3.UP
	)
