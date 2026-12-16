extends RefCounted
## The freight shed feeds the existing readers from the landward side of the lot.
## Distances are relative to the holding lane entrance, in the terminal frame.
const START := -43.
const REAR := -71.
const MOUTH := -37.
const DEPTH := -6.3
const HALF := 3.6
const FLOOR := Layout.LOT_Y + .18
const WIDTH := 36.
const RUN := 26.
const JOIN := 14.
const OVERHANG := .7
const TURN := Vector3(-1803.528, 26.54619, 56.914)
var frame: Transform3D
var turn: Vector3


## Surveyed for the seed 123 Northpoint frontage only. If its footprint changes,
## keep the shared approach until the building and turning sweep is rerun.
static func install(town: MapData.Town) -> void:
	var plan: RefCounted = town.plaza
	if (
		town.name != "Northpoint"
		or plan.compact
		or not is_equal_approx(plan.depth, RUN)
		or not is_equal_approx(town.lot_half_width, WIDTH)
	):
		return
	town.freight_entry = new(town, TURN)
	plan.apron.extensions = [
		Rect2(REAR - .8, RUN + DEPTH - HALF - OVERHANG, MOUTH - REAR + 1.6, 2 * (HALF + OVERHANG)),
		Rect2(MOUTH, RUN - JOIN, -MOUTH, JOIN)
	]


func _init(town: MapData.Town, tight: Vector3) -> void:
	frame = town.lot_xform().translated_local(Vector3.BACK * Layout.LOT_BACK)
	turn = tight


func route(line: PackedVector3Array) -> PackedVector3Array:
	if not _tight_return(line):
		return line
	var dest := (frame.affine_inverse() * line[-1]).x
	var run := PackedVector3Array()
	var start := Vector3(START, FLOOR, DEPTH)
	var end := Vector3(dest, Layout.LOT_Y, 0)
	run.append(frame * start)
	var gate := Vector3(dest, Layout.LOT_Y, -3.)
	var begin := Vector3(MOUTH + 3., FLOOR, DEPTH)
	for i in 33:
		var p := begin.bezier_interpolate(
			Vector3(-25., FLOOR, DEPTH), Vector3(dest, Layout.LOT_Y, -17.), gate, i / 32.
		)
		run.append(frame * p)
	run.append(frame * end)
	return run


## A through street also reaches the marked junction. Only redirect the
## tight change of heading beside the houses.
func _tight_return(line: PackedVector3Array) -> bool:
	var first := -1
	var last := -1
	for i in line.size():
		if line[i].distance_squared_to(turn) < 144.:
			if first < 0:
				first = i
			last = i
	if first < 1 or last <= first or last + 1 >= line.size():
		return false
	var approach := (line[first] - line[first - 1]).normalized()
	var departure := (line[last + 1] - line[last]).normalized()
	return approach.dot(departure) <= .5
