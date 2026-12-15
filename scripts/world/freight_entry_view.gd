extends RefCounted
## Join each apron strip at its actual height. Only the asphalt supports tyres.
const Entry = preload("res://scripts/map/freight_entry.gd")
const BASE = Layout.LOT_BACK
const Y = Entry.FLOOR
const FIR = Color("234942")
const TRIM = Color("e4dbbf")
const CEDAR = Color("a36540")


static func extend(mb: MeshBuilder, a: Vector3, b: Vector3, surface: RefCounted) -> bool:
	if a.z < BASE - Entry.JOIN - .01:
		return false
	var p := Vector3(Entry.MOUTH, Y, a.z)
	var q := Vector3(Entry.MOUTH, Y, b.z)
	var start := mb.verts.size()
	mb.quad(p, q, b, a, RoadMesh.ASPHALT_COLOR, Vector3.UP)
	if surface:
		surface.add(mb.verts, start)
	if a.z < BASE - Entry.JOIN + .01:
		_edge(mb, p, a)
	if b.z > BASE - .01:
		_edge(mb, b, q)
	return true


static func _edge(mb: MeshBuilder, p: Vector3, q: Vector3) -> void:
	var lift := Vector3.UP * .03
	var width := Vector3.BACK * .2 * signf(q.x - p.x)
	mb.quad(p + lift, q + lift, q + lift + width, p + lift + width, TRIM, Vector3.UP)
	mb.quad(p, q, q + Vector3.DOWN * 4, p + Vector3.DOWN * 4, Color("686a69"), -width.normalized())


static func shed(mb: MeshBuilder, surface: RefCounted) -> void:
	var z := BASE + Entry.DEPTH
	var x := (Entry.MOUTH + Entry.REAR) * .5
	var span := Entry.MOUTH - Entry.REAR
	var w := Entry.HALF
	var start := mb.verts.size()
	var a := Vector3(Entry.REAR, Y, z - w)
	var b := Vector3(Entry.MOUTH, Y, z - w)
	var side := Vector3.BACK * w * 2
	mb.quad(a, a + side, b + side, b, RoadMesh.ASPHALT_COLOR, Vector3.UP)
	if surface:
		surface.add(mb.verts, start)
	mb.box(Vector3(Entry.REAR, Y + 2, z), Vector3(.4, 10, w * 2), FIR)
	for s in [-1., 1.]:
		var edge: float = z + w * s
		mb.box(Vector3(x, Y + 1.8, edge), Vector3(span, 9, .35), CEDAR)
		mb.box(Vector3(x, Y + 5.15, edge), Vector3(span, .95, .42), Color("375259"))
		mb.box(Vector3(x, Y + 6.25, edge), Vector3(span + .4, .37, .55), TRIM)
		for i in 10:
			mb.box(Vector3(Entry.REAR + i * span / 9, Y + 2.0, edge), Vector3(.45, 8.4, .56), FIR)
		mb.box(Vector3(Entry.MOUTH + .36, Y + 1.0, edge), Vector3(.42, 2, .75), Color("edba4f"))
		mb.box(Vector3(Entry.MOUTH + 1.5, Y + .03, z + s * 3.), Vector3(3, .02, .16), TRIM)
	mb.box(Vector3(x, Y + 6.6, z), Vector3(span + 1.6, .45, 2 * (w + Entry.OVERHANG)), FIR)
	for i in ceili(span) + 1:
		mb.box(
			Vector3(Entry.REAR + i, Y + 6.85, z),
			Vector3(.075, .08, 2 * (w + Entry.OVERHANG)),
			Color("41635a")
		)
	mb.box(Vector3(Entry.MOUTH, Y + 6.1, z), Vector3(.48, .48, w * 2), TRIM)
