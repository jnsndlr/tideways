extends RefCounted
## Distances run from the town square toward the lot. The central aisle
## stays unobstructed when a reader is needed on either side.
const FOOT = 1.35
const SIGN_CENTER = 6.98
const SIGN_HEIGHT = 1.45
const LOWEST = SIGN_CENTER - SIGN_HEIGHT * .5
## Calibrated swept envelope of the three-reader approach, in metres.
const ROWS = [
	[-1, -36, 42],
	[3, -34, 43],
	[5, -33, 36],
	[6, -31, 33],
	[7, -29.7, 30],
	[9, -28, 23.6],
	[10, -27.5, 21],
	[12, -27, 17.6],
	[14, -27, 15.9],
	[16, -27.4, 15.6],
	[18, -28, 17],
	[20, -29, 20],
	[22, -30.6, 24.4],
	[24, -34.8, 29.5],
	[26, -36, 36]
]

var extensions: Array = []
var rows: Array[Vector3] = []
var posts := PackedFloat32Array()
var canopy: float
var stop: float
var exit: float
var readers: PackedFloat32Array
var central: bool


func _init(depth: float, half_width: float, gates: PackedFloat32Array, shared: bool) -> void:
	readers = gates.duplicate()
	readers.sort()
	central = shared
	exit = Layout.EXIT_V if central else 8.85
	stop = depth + 18.0 if central else depth - 8.0
	canopy = depth - 2.0
	# Preserve a clear span for future assignments, even with a lane closed.
	var left := -half_width + 2.3
	var right := half_width - 2.3 if central else maxf(19.1, half_width - 16.9)
	posts = PackedFloat32Array([left, right])
	var left_gate := minf(0, readers[0]) if not readers.is_empty() else 0.0
	var right_gate := maxf(0, readers[-1]) if not readers.is_empty() else 0.0
	# Leave a paved turning area on the street side of the square.
	# Taper back to the street instead of extending the full lot width.
	rows.append(Vector3(-7.5, -15, 15))
	rows.append(Vector3(-7, -16.5, 16.5))
	rows.append(Vector3(-5, -18, 18))
	rows.append(Vector3(-3, -21, 21))
	rows.append(Vector3(-1.5, -26, 26))
	for row: Array in ROWS:
		var d: float = row[0]
		var lo: float = row[1]
		var hi: float = row[2]
		if d > 0:
			d = d * depth / 26.0
		if central:
			lo = minf(lo, -half_width)
			hi = maxf(hi, half_width)
		else:
			lo = minf(lo, left_gate - 10.0)
			hi = maxf(hi, right_gate + 10.0)
		if d >= canopy - FOOT:
			lo = minf(lo, left - FOOT)
			hi = maxf(hi, right + FOOT)
		if row[0] == 26:
			lo = -half_width
			hi = half_width
		rows.append(Vector3(d, lo, hi))


## A street angled toward the lot leaves less room for an inbound trailer
## to straighten. Ease the inside edge into the canopy foot on that side.
func flare_arrival(arm: Vector3) -> void:
	if central or arm.x >= 0 or arm.z <= 0 or arm.z >= canopy:
		return
	var reach := minf(-rows[-1].y, absf(arm.x) + RoadGeometry.HALF_WIDTH + Layout.LANE_WIDTH)
	for i in rows.size():
		var row := rows[i]
		if row.x <= arm.z or row.x >= canopy:
			continue
		var blend := smoothstep(arm.z, canopy, row.x)
		rows[i].y = minf(row.y, lerpf(arm.x, -reach, blend))


func contains(point: Vector3) -> bool:
	for area: Rect2 in extensions:
		if area.has_point(Vector2(point.x, point.z)):
			return true
	if point.z < rows[0].x or point.z > rows[-1].x:
		return false
	for i in range(1, rows.size()):
		var a := rows[i - 1]
		var b := rows[i]
		if point.z <= b.x:
			return (
				point.x >= remap(point.z, a.x, b.x, a.y, b.y)
				and point.x <= remap(point.z, a.x, b.x, a.z, b.z)
			)
	return false


## Include side and corner contacts even when the centre is clear.
func overlaps_footprint(footprint: PackedVector2Array) -> bool:
	for area: Rect2 in extensions:
		var corners := PackedVector2Array(
			[
				area.position,
				Vector2(area.end.x, area.position.y),
				area.end,
				Vector2(area.position.x, area.end.y)
			]
		)
		if not Geometry2D.intersect_polygons(corners, footprint).is_empty():
			return true
	var outline := PackedVector2Array()
	for row in rows:
		outline.append(Vector2(row.y, row.x))
	for i in range(rows.size() - 1, -1, -1):
		outline.append(Vector2(rows[i].z, rows[i].x))
	return not Geometry2D.intersect_polygons(outline, footprint).is_empty()
