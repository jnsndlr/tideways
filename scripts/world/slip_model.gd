class_name SlipModel
extends RefCounted
## Selects the terminal slip models and fits deck geometry to the road profile.

## The mid-poly slip (art/slip_mid.py): lattice lift towers with their header, sheaves
## and ladders (`towers`, static scenery in the slip frame) and the moving parts SlipRamp
## works: the transfer span, the apron, counterweights, hoist cables and the apron's
## rams. The old boxes are the fallback: with `--classic-slip`, or if the model is missing.
const SPAN_GLB := "res://assets/models/slip_mid.glb"

## The slip's guide structures, modelled in metres with the water at y = 0 and their
## fendered faces looking +Z: a six-pile dolphin for the lit outer pair, a four-pile
## one for the inner pair (art/ferry_dolphin*.blend) and the splayed wing wall
## (art/wing_wall.blend, art/export_wing_wall.py), the wall running along X. Their
## material colours are baked in (ModelParts.baked). The procedural piles and boxes are
## the fallback: with `--classic-slip`, or if a model is missing.
const OUTER_DOLPHIN_GLB := "res://assets/models/ferry_dolphin_lod.glb"
const INNER_DOLPHIN_GLB := "res://assets/models/ferry_dolphin_small_lod.glb"
const WING_WALL_GLB := "res://assets/models/wing_wall_lod.glb"

## The terminal trestle (art/trestle_mid.py): deck `bay`s and the `landing` onto the
## span's hinge, both built level and lifted onto the road's profile vertex by vertex
## (append_on_profile), the pile `bent`s under their joints, the `abutment` at the
## lot's edge and the `lamp` poles on the barrier. Without it the old flat pier stands.
const TRESTLE_GLB := "res://assets/models/trestle_mid.glb"

static var authored_span := Scenes.launch_options.models.uses_asset("slip", SPAN_GLB)
static var authored_guides := (
	Scenes.launch_options.models.uses_asset("slip", OUTER_DOLPHIN_GLB)
	and ResourceLoader.exists(INNER_DOLPHIN_GLB)
	and ResourceLoader.exists(WING_WALL_GLB)
)
static var authored_trestle := authored_span and ResourceLoader.exists(TRESTLE_GLB)


## One part of the mid-poly slip, about its own pivot (see SlipRamp).
static func span_part(part: String) -> MeshBuilder:
	return ModelParts.library(SPAN_GLB)[part]


static func trestle_part(part: String) -> MeshBuilder:
	return ModelParts.library(TRESTLE_GLB)[part]


## Appends `part` at (v, 0, u) in the frame `xf` maps to the world, each vertex lifted by
## `height.call(u)` where it stands along u, so level-built deck parts follow a profile
## and neighbours meet exactly (verticals stay vertical; the grades are gentle enough
## to keep the normals).
static func append_on_profile(
	mb: MeshBuilder,
	part: MeshBuilder,
	xf: Transform3D,
	v: float,
	u: float,
	height: Callable,
	front: float,
	pilot := false
) -> void:
	var verts := PackedVector3Array()
	verts.resize(part.verts.size())
	for i in part.verts.size():
		var p := part.verts[i]
		p.z += u
		if p.z < front + Layout.TRESTLE_BAY:
			p.x = Layout.trestle_edge(v, p.x, p.z - front, pilot)
		p.x += v
		p.y += height.call(p.z)
		verts[i] = xf * p
	mb.verts.append_array(verts)
	mb.normals.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * part.normals)
	mb.colors.append_array(part.colors)


static func mouth(v: float, pilot := false) -> Vector2:
	return Vector2(
		v + Layout.trestle_edge(v, Layout.TRESTLE_V_WALK, 0.0, pilot),
		v + Layout.trestle_edge(v, Layout.TRESTLE_V_OUT, 0.0, pilot)
	)


static func append_abutment(mb: MeshBuilder, town: MapData.Town, v: float) -> void:
	var u := town.lot_front_u()
	append_on_profile(
		mb,
		trestle_part("abutment"),
		mb.xform,
		v,
		u,
		func(_z: float) -> float: return town.lot_y,
		u,
		town.plaza != null
	)


## When the authored deck is unavailable, the concrete deck still follows the
## same profile as the vehicles, including the join to the raised lot.
static func append_plain_trestle(
	mb: MeshBuilder, isl: MapData.Town, v: float, end: float, mid: bool
) -> void:
	const CONCRETE := Color(0.62, 0.62, 0.6)
	const LINE_YELLOW := Color(0.92, 0.78, 0.3)
	var front := isl.lot_front_u()
	var deck := MeshBuilder.new()
	var u := front
	while u < end:
		var next := minf(u + 4.0, end)
		var center := (u + next) * 0.5
		deck.box(Vector3(0, -0.6, center), Vector3(15.0, 1.2, next - u), CONCRETE)
		deck.box(Vector3(0, 0.03, center), Vector3(0.36, 0.06, next - u), LINE_YELLOW)
		u = next
	append_on_profile(mb, deck, mb.xform, v, 0.0, isl.road_y, front, isl.plaza != null)
	u = front + 3.0
	while u < end:
		for side: float in [-6.6, 6.6]:
			var top := isl.road_y(u) - 1.2
			mb.box(
				Vector3(v + side, (top - 10.5) * 0.5, u),
				Vector3(1.2, top + 10.5, 1.2),
				ModelPalette.WOOD
			)
		u += 9.0 if not mid else 4.5


## Paving along the front of the lot out to a slip at `v` beyond its edge (`hw`),
## where cars cross from the lanes to the pier and back.
static func append_forecourt(mb: MeshBuilder, town: MapData.Town, v: float) -> void:
	var hw := town.lot_half_width
	var pilot := town.plaza != null and absf(v) >= Layout.SLIP_SPACING
	var reach := absf(v) + (9.0 if pilot else 7.5) - hw
	if reach <= 0.0:
		return
	var mid := signf(v) * (hw + reach * 0.5)
	var u0 := Layout.LANE_HEAD - 2.0 if pilot else Layout.LANE_HEAD + 1.5
	var u1 := Layout.LOT_FRONT + 1.2
	mb.box(
		Vector3(mid, Layout.LOT_Y - 0.9, (u0 + u1) * 0.5),
		Vector3(reach + 0.6, 1.8, u1 - u0),
		Color(0.26, 0.27, 0.29)
	)
	mb.box(
		Vector3(mid, Layout.LOT_Y - 1.35, (u0 + u1) * 0.5),
		Vector3(reach + 2.4, 2.4, u1 - u0 + 1.8),
		Color(0.62, 0.62, 0.6)
	)
