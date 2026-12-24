class_name Models
extends RefCounted
## Procedural low-poly meshes, cached so every instance shares geometry.

# The code-built models (and the Blender ones made to match them) were built for the
# game's first, toy scale; those not yet remade at real size are drawn this many
# times their built size.
const LEGACY_SCALE := Units.LEGACY_SCALE

# Channel buoys' lanterns: height above the waterline and scale.
const BUOY_LAMP_Y := 4.95
const BUOY_LANTERN := 3.3

const ROCK_STONE := Color(0.64, 0.53, 0.43)
const ROCK_STONE_LIGHT := Color(0.8, 0.68, 0.55)
const ROCK_MOSS := Color(0.5, 0.58, 0.24)

const KIT_HOUSES_DIR := "res://assets/models/coastal_houses/"
## The coastal house kit (docs/coastal-house-kit.md), at scale 1, origin at ground
## level, +Z to the street.
const KIT_HOUSES := [
	"cottage_braced_stoop",
	"cottage_rain_porch",
	"craftsman_gable_porch",
	"craftsman_veranda",
	"craftsman_two_story_gable_porch",
	"craftsman_two_story_veranda",
	"cabin_lookout_deck",
	"cabin_mudroom",
	"contemporary_single_shed_view_terrace",
	"contemporary_single_shed_screened_entry",
	"contemporary_butterfly_view_terrace",
	"contemporary_butterfly_screened_entry",
	"contemporary_offset_gable_view_terrace",
	"contemporary_offset_gable_screened_entry",
	"contemporary_raised_clerestory_view_terrace",
	"contemporary_raised_clerestory_screened_entry",
]
const KIT_FOUNDATION := Color(0.46, 0.45, 0.42)
# How far the foundation runs below the floor, so houses on slopes never float.
const KIT_FOUNDATION_DEPTH := 6.0

## A bald eagle at life size, 2.1 m across (+Z forward, wings out along X), modelled
## in Blender (EAGLE_GLB, built by art/eagle_mid.py) to eagle.gdshader's conventions:
## wing vertices alpha 0.5 carrying their folded pose in UV / UV2.x, legs 0.93, tail
## 0.97. Null if the model is missing (then there are no eagles).
const EAGLE_GLB := "res://assets/models/eagle_mid.glb"

# Motor yacht (+Z is the bow), at the sailboats' scale: about 5.5 m long and
# 1.8 m in the beam, a saloon with a raked windscreen, a flybridge under a bimini,
# and a radar arch carrying its masthead (or, at anchor, anchor) light.
const YACHT_ARCH_TOP := Vector3(0, 2.1, -0.85)
const YACHT_LANTERN := 0.5
const YACHT_SIDELIGHT := Vector3(0.74, 1.4, 0.44)
const YACHT_HULLS := [Color(0.94, 0.95, 0.94), Color(0.1, 0.16, 0.3), Color(0.78, 0.8, 0.82)]
const YACHT_STRIPES := [Color(0.1, 0.2, 0.42), Color(0.94, 0.95, 0.94), Color(0.13, 0.13, 0.15)]
const YACHT_CANVAS := [Color(0.13, 0.22, 0.38), Color(0.82, 0.78, 0.68), Color(0.2, 0.2, 0.22)]
const TEAK := Color(0.62, 0.45, 0.28)
const CUSHION := Color(0.88, 0.85, 0.77)

const LIGHTHOUSE_KIT := "res://assets/models/lighthouse_kit.glb"
const LIGHTHOUSE_TOWERS := ["doubleband", "timber", "ironwork", "brick"]
const LIGHTHOUSE_ROOFS := ["oxblood", "copper", "graphite"]
const LIGHTHOUSE_HOUSES := ["keepershouse", "porchbungalow", "brickquarters"]
const LIGHTHOUSE_VARIANTS := 24
const LIGHTHOUSE_LENS_Y := 2.08
const LIGHTHOUSE_RAIL_Y := 1.53
const LIGHTHOUSE_RAIL_RADIUS := 3.07

static var _kit_markers := {}
static var _kit_footprints := {}


static func rock_material() -> ShaderMaterial:
	return ModelMaterials.rock_material()


static func boulder_material() -> ShaderMaterial:
	return ModelMaterials.boulder_material()


static func vc_material() -> ShaderMaterial:
	return ModelMaterials.vc_material()


static func hull_material() -> ShaderMaterial:
	return ModelMaterials.hull_material()


static func unshaded_material() -> StandardMaterial3D:
	return ModelMaterials.unshaded_material()


static func rock() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"rock",
		func():
			var mb := MeshBuilder.new()
			# [centre of the top, its radius] per piece.
			var tops := [[Vector3(0, 0.8, 0), 0.55], [Vector3(0.6, 0.4, 0.3), 0.25]]
			mb.cylinder(
				Vector3(0, -0.6, 0),
				1.0,
				0.55,
				1.4,
				5,
				Color(0.56, 0.47, 0.46),
				Color(0.68, 0.58, 0.52),
				0.4
			)
			var first := mb.verts.size()
			mb.cylinder(
				Vector3(0.6, -0.5, 0.3),
				0.6,
				0.25,
				0.9,
				5,
				Color(0.5, 0.42, 0.42),
				Color(-1, 0, 0),
				1.1
			)
			# UV.y: how far in from the top's outline, down the sides or across the top,
			# for the lit edge the boulder shader draws there (lit_vc.gdshaderinc, BOULDER).
			for k in mb.verts.size():
				var t: Array = tops[0 if k < first else 1]
				var c: Vector3 = t[0]
				var p := mb.verts[k]
				var d := 0.0
				if mb.normals[k].y > 0.9:
					d = (
						float(t[1]) * cos(PI / 5.0)
						if Vector2(p.x - c.x, p.z - c.z).length() < 0.01
						else 0.0
					)
				else:
					d = maxf(c.y - p.y, 0.0)
				mb.uvs.append(Vector2(0.0, d))
			return mb.commit(boulder_material())
	)


## Shoreline rock kit: chunky, faceted pieces about 1 m across (scale them up) with
## the origin at the ground line. "cliff" pieces are blocky with a grassy cap, for
## stacking along steep shores; "boulder" pieces are bare and rounder, for the
## shallows at a cliff's foot.
static func rock_kit(kind: String) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for v in 4:
		out.append(
			ModelMeshCache.get_or_build(
				"rock_%s_%d" % [kind, v], func(): return _rock_piece(kind, v)
			)
		)
	return out


## A sphere cut down by a handful of random planes: every vertex that lands on the
## same plane shares one flat facet, which reads as split stone.
static func _rock_piece(kind: String, v: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = hash(kind) + v * 977
	var cliff := kind == "cliff"
	var planes: Array[Vector4] = []
	var cuts := 7 if cliff else 9
	for i in cuts:
		var n := (
			Vector3(r.randf_range(-1, 1), r.randf_range(-0.55, 0.75), r.randf_range(-1, 1))
			. normalized()
		)
		planes.append(Vector4(n.x, n.y, n.z, r.randf_range(0.72, 0.95)))
	# A flat-ish top, tipped a little.
	var top := Vector3(r.randf_range(-0.15, 0.15), 1.0, r.randf_range(-0.15, 0.15)).normalized()
	planes.append(
		Vector4(
			top.x, top.y, top.z, r.randf_range(0.55, 0.7) if cliff else r.randf_range(0.7, 0.85)
		)
	)
	var stretch := (
		Vector3(r.randf_range(1.1, 1.5), r.randf_range(0.8, 1.1), r.randf_range(0.8, 1.0))
		if cliff
		else Vector3(r.randf_range(1.0, 1.3), r.randf_range(0.6, 0.85), r.randf_range(0.85, 1.05))
	)
	var seg := 10
	var rings := 7
	var grid: Array[Vector3] = []
	for j in rings + 1:
		var lat := lerpf(-PI * 0.5, PI * 0.5, float(j) / rings)
		for i in seg:
			var lon := TAU * (i + 0.5 * (j % 2)) / seg
			var d := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			var rad := 1.25
			for p in planes:
				var dn := d.dot(Vector3(p.x, p.y, p.z))
				if dn > 1e-3:
					rad = minf(rad, p.w / dn)
			# Origin at the ground line: the bottom half is buried, so it only needs to exist.
			grid.append(d * rad * stretch + Vector3(0, 0.25, 0))
	var mb := MeshBuilder.new()
	# The grassy cap's triangles (local), for the grass blades to grow on.
	var caps: Array = []
	var add := func(a: Vector3, b: Vector3, c: Vector3) -> void:
		var n := (b - a).cross(c - a)
		if n.length_squared() < 1e-8:
			return
		n = n.normalized()
		var mid := (a + b + c) / 3.0
		if n.dot(mid) < 0.0:
			n = -n
		# One shade per facet: the plane this face lies on, not the triangle.
		var best := -1
		var best_d := 0.9
		for pi in planes.size():
			var pd := n.dot(Vector3(planes[pi].x, planes[pi].y, planes[pi].z))
			if pd > best_d:
				best_d = pd
				best = pi
		var shade := (
			fposmod(sin(float(best) * 12.9898 + v * 78.233) * 43758.5453, 1.0)
			if best >= 0
			else 0.35
		)
		var col := ROCK_STONE.lerp(ROCK_STONE_LIGHT, shade)
		# Undersides and overhangs go dark; the cap goes green on the cliff pieces.
		col = col.darkened(clampf(-n.y, 0.0, 1.0) * 0.3)
		if cliff and n.y > 0.86:
			col = ROCK_MOSS.lerp(ROCK_MOSS.lightened(0.12), shade)
			caps.append_array([a, b, c])
		elif n.y > 0.55:
			col = col.lerp(ROCK_MOSS, 0.25 * (n.y - 0.55) / 0.45)
		mb.tri(a, b, c, col, mid)
	for j in rings:
		for i in seg:
			var a := grid[j * seg + i]
			var b := grid[j * seg + (i + 1) % seg]
			var c := grid[(j + 1) * seg + i]
			var d := grid[(j + 1) * seg + (i + 1) % seg]
			add.call(a, b, d)
			add.call(a, d, c)
	var mesh := mb.commit(rock_material())
	mesh.set_meta("caps", PackedVector3Array(caps))
	return mesh


static func house(wall: Color, roof: Color, stories: int) -> ArrayMesh:
	var key := "house_%s_%s_%d" % [wall.to_html(), roof.to_html(), stories]
	return ModelMeshCache.get_or_build(
		key,
		func():
			var mb := MeshBuilder.new()
			var wh := 2.0 if stories == 1 else 3.4
			# Body extends below ground so houses on slopes never float.
			mb.box(Vector3(0, (wh - 1.2) * 0.5, 0), Vector3(2.8, wh + 1.2, 3.4), wall)
			mb.box(Vector3(0.6, 0.6, 1.71), Vector3(0.6, 1.2, 0.05), Color(0.35, 0.24, 0.18))
			mb.box(Vector3(-0.6, wh * 0.55, 1.71), Vector3(0.8, 0.6, 0.05), ModelPalette.WINDOW)
			mb.box(Vector3(1.41, wh * 0.55, 0.0), Vector3(0.05, 0.6, 1.2), ModelPalette.WINDOW)
			mb.box(Vector3(-1.41, wh * 0.55, 0.0), Vector3(0.05, 0.6, 1.2), ModelPalette.WINDOW)
			var y0 := wh
			var y1 := wh + 1.4
			var hx := 1.65
			var hz := 1.95
			var l0 := Vector3(-hx, y0, -hz)
			var l1 := Vector3(-hx, y0, hz)
			var r0 := Vector3(hx, y0, -hz)
			var r1 := Vector3(hx, y0, hz)
			var t0 := Vector3(0, y1, -hz)
			# Each slope is a slab with some thickness, so the roof still reads when
			# seen edge-on from the gable end.
			_roof_slope(mb, l0, t0, hz, roof)
			_roof_slope(mb, r0, t0, hz, roof)
			mb.quad(l0, r0, r1, l1, roof.darkened(0.4), Vector3.DOWN)
			mb.tri(
				Vector3(-1.4, y0, 1.7),
				Vector3(1.4, y0, 1.7),
				Vector3(0, y1 - 0.2, 1.7),
				wall,
				Vector3.BACK
			)
			mb.tri(
				Vector3(-1.4, y0, -1.7),
				Vector3(1.4, y0, -1.7),
				Vector3(0, y1 - 0.2, -1.7),
				wall,
				Vector3.FORWARD
			)
			mb.box(Vector3(0.8, y1 - 0.2, -0.7), Vector3(0.45, 1.2, 0.45), Color(0.55, 0.3, 0.24))
			ModelLights.add_bulkhead_lamp(
				mb,
				ModelLights.HOUSE_LAMP,
				Vector3.BACK,
				Color(1.0, 0.7, 0.4),
				ModelLights.HOUSE_LAMP_SCALE,
				ModelPalette.LAMP_DARK
			)
			return mb.commit()
	)


static func uses_authored_house_colors(kit_name: String) -> bool:
	return kit_name.begins_with("contemporary")


## A kit house flattened to one mesh. `wall` / `roof` (when given) repaint the
## Siding and RoofFinish surfaces, keeping each board's shade; the contemporary
## houses keep their authored two-tone cladding. A stone foundation runs down from
## under the shell.
static func kit_house(name: String, wall := Color(-1, 0, 0), roof := Color(-1, 0, 0)) -> ArrayMesh:
	var key := "kit_%s_%s_%s" % [name, wall.to_html(), roof.to_html()]
	return ModelMeshCache.get_or_build(
		key,
		func():
			var mb := MeshBuilder.new()
			var root := (load(KIT_HOUSES_DIR + name + ".tscn") as PackedScene).instantiate()
			# Placement later needs the same scene's bounds and porch markers.
			_cache_kit_placement(name, root)
			var repaint_walls := not uses_authored_house_colors(name)
			var shell := AABB()
			var have_shell := false
			for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
				var part := ModelParts.painted(node)
				var xf := ModelParts.relative_xform(node, root)
				var n := String(node.name)
				var paint := Color(-1, 0, 0)
				if n.ends_with("Siding") and repaint_walls:
					paint = wall
				elif n.ends_with("RoofFinish"):
					paint = roof
				if paint.r >= 0.0:
					part = _repainted(part, paint)
				_append_part(mb, part, xf)
				if n.ends_with("Siding") and node.get_parent().name == "Shell":
					var box := xf * node.mesh.get_aabb()
					shell = box if not have_shell else shell.merge(box)
					have_shell = true
			root.free()
			if have_shell:
				var c := shell.get_center()
				mb.box(
					Vector3(c.x, 0.45 - KIT_FOUNDATION_DEPTH * 0.5, c.z),
					Vector3(shell.size.x - 0.1, KIT_FOUNDATION_DEPTH, shell.size.z - 0.1),
					KIT_FOUNDATION
				)
			return mb.commit()
	)


## `part` with every colour replaced by `paint`, shaded by how far that vertex sat
## from the part's mean brightness.
static func _repainted(part: MeshBuilder, paint: Color) -> MeshBuilder:
	var out := MeshBuilder.new()
	out.verts = part.verts
	out.normals = part.normals
	var mean := 0.0
	for c in part.colors:
		mean += c.get_luminance()
	mean = maxf(mean / maxf(part.colors.size(), 1.0), 0.01)
	for c in part.colors:
		var k := clampf(c.get_luminance() / mean, 0.8, 1.2)
		out.colors.append(Color(paint.r * k, paint.g * k, paint.b * k))
	return out


## A kit house's marker (`PorchLight`, `Entry`) in its own frame.
static func kit_marker(name: String, marker: String) -> Vector3:
	var key := name + ":" + marker
	if not _kit_markers.has(key):
		var root := (load(KIT_HOUSES_DIR + name + ".tscn") as PackedScene).instantiate()
		var m := root.get_node_or_null(marker) as Node3D
		_kit_markers[key] = m.position if m else Vector3.ZERO
		root.free()
	return _kit_markers[key]


## A kit house's plan in its own frame (x, z), porch, deck and steps included, so
## placement can sit the floor above every bit of ground the house covers.
static func kit_footprint(name: String) -> Rect2:
	if not _kit_footprints.has(name):
		var root := (load(KIT_HOUSES_DIR + name + ".tscn") as PackedScene).instantiate()
		_cache_kit_placement(name, root)
		root.free()
	return _kit_footprints[name]


static func _cache_kit_placement(name: String, root: Node) -> void:
	if _kit_footprints.has(name):
		return
	var box := AABB()
	var first := true
	for node: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var bounds := ModelParts.relative_xform(node, root) * node.mesh.get_aabb()
		box = bounds if first else box.merge(bounds)
		first = false
	_kit_footprints[name] = Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
	for marker: String in ["PorchLight", "Entry"]:
		var point := root.get_node_or_null(marker) as Node3D
		_kit_markers[name + ":" + marker] = point.position if point else Vector3.ZERO


## One slope of a gable roof, eave to ridge (both at -z), running to +z and
## `thick` deep below its top face.
static func _roof_slope(
	mb: MeshBuilder, eave: Vector3, ridge: Vector3, hz: float, col: Color, thick := 0.15
) -> void:
	var n := (
		Vector3(eave.x - ridge.x, 0, 0).normalized() * (ridge.y - eave.y)
		+ Vector3(0, absf(eave.x - ridge.x), 0)
	)
	n = n.normalized()
	var z := Vector3(0, 0, hz * 2.0)
	var e := eave - n * thick
	var r := ridge - n * thick
	var under := col.darkened(0.4)
	mb.quad(eave, ridge, ridge + z, eave + z, col, n)
	mb.quad(e, r, r + z, e + z, under, -n)
	mb.quad(eave, eave + z, e + z, e, col.darkened(0.15), eave - ridge)
	mb.quad(eave, ridge, r, e, col.darkened(0.15), Vector3.FORWARD)
	mb.quad(eave + z, ridge + z, r + z, e + z, col.darkened(0.15), Vector3.BACK)


static func block(wall: Color) -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"block_" + wall.to_html(),
		func():
			var mb := MeshBuilder.new()
			var h := 6.6
			mb.box(Vector3(0, (h - 1.2) * 0.5, 0), Vector3(4.4, h + 1.2, 5.0), wall)
			for level in 3:
				var y := 1.3 + level * 2.1
				mb.box(Vector3(0, y, 0), Vector3(4.5, 0.7, 4.2), ModelPalette.WINDOW)
				mb.box(Vector3(0, y, 0), Vector3(3.6, 0.7, 5.1), ModelPalette.WINDOW)
			mb.box(Vector3(0, h + 0.15, 0), Vector3(4.6, 0.3, 5.2), Color(0.3, 0.31, 0.33))
			mb.box(Vector3(0.8, h + 0.6, -0.8), Vector3(1.2, 0.7, 1.2), Color(0.6, 0.6, 0.6))
			ModelLights.add_bulkhead_lamp(
				mb,
				ModelLights.BLOCK_LAMP,
				Vector3.BACK,
				Color(1.0, 0.7, 0.4),
				ModelLights.BLOCK_LAMP_SCALE,
				ModelPalette.LAMP_DARK
			)
			return mb.commit()
	)


## Hull geometry is shared by all ferries of the same class.
static func ferry(fc: FerryClass) -> ArrayMesh:
	if fc.hiyu and not ModelMeshCache.has_mesh("ferry_2"):
		var baked := HiyuMeshes.current()
		if baked:
			ModelMeshCache.store("ferry_2", baked.hull)
			ModelMeshCache.store("ferry_thin_shadow_2", baked.thin_shadow)
			if FerryNetModel.authored:
				ModelMeshCache.store("ferry_net_mid_2", baked.net)
	var key := "ferry_%d" if fc.authored_hull else "classic_ferry_%d"
	if fc.wide_jumbo:
		key = "wide_ferry_%d"
	return ModelMeshCache.get_or_build(key % fc.size, func(): return FerryHullModel.build(fc))


## Moving spans and fixed towers share immutable meshes across installed slips.
static func slip_mesh(part: String) -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"slip_" + part, func(): return SlipModel.span_part(part).commit()
	)


## Car-deck nets at either end share their class mesh.
static func ferry_net(fc: FerryClass) -> ArrayMesh:
	var key := "ferry_net_mid_%d" if FerryNetModel.authored else "ferry_net_%d"
	if not fc.authored_hull:
		key = "classic_hull_" + key
	return ModelMeshCache.get_or_build(key % fc.size, func(): return FerryNetModel.build(fc))


static func ferry_thin_shadow(fc: FerryClass) -> ArrayMesh:
	if not fc.authored_hull:
		return null
	return ModelMeshCache.get_or_build(
		("wide_shadow_%d" if fc.wide_jumbo else "ferry_thin_shadow_%d") % fc.size,
		func(): return FerryHullModel.shadow(fc)
	)


static func seagull() -> ArrayMesh:
	var key := "seagull_mid" if SeagullModel.baked_fold else "seagull"
	return ModelMeshCache.get_or_build(key, func(): return SeagullModel.build(vc_material()))


static func eagle() -> ArrayMesh:
	if not ResourceLoader.exists(EAGLE_GLB):
		return null
	return ModelMeshCache.get_or_build(
		"eagle_mid", func(): return ModelParts.shader_mesh(EAGLE_GLB, "eagle", vc_material())
	)


static func orca() -> ArrayMesh:
	var key := "orca_mid" if OrcaModel.uv_markings else "orca"
	return ModelMeshCache.get_or_build(key, func(): return OrcaModel.build(vc_material()))


static func humpback() -> ArrayMesh:
	var key := "humpback_mid" if WhaleModel.authored else "humpback"
	return ModelMeshCache.get_or_build(key, func(): return WhaleModel.humpback(vc_material()))


static func gray_whale() -> ArrayMesh:
	var key := "gray_whale_mid" if WhaleModel.authored else "gray_whale"
	return ModelMeshCache.get_or_build(key, func(): return WhaleModel.gray_whale(vc_material()))


static func dalls_porpoise() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"dalls_porpoise", func(): return PorpoiseModel.dalls_porpoise(vc_material())
	)


static func harbor_porpoise() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"harbor_porpoise", func(): return PorpoiseModel.harbor_porpoise(vc_material())
	)


static func harbor_seal() -> ArrayMesh:
	var key := "harbor_seal_mid" if PinnipedModel.authored else "harbor_seal"
	return ModelMeshCache.get_or_build(key, func(): return PinnipedModel.harbor_seal(vc_material()))


static func sea_lion() -> ArrayMesh:
	var key := "sea_lion_mid" if PinnipedModel.authored else "sea_lion"
	return ModelMeshCache.get_or_build(key, func(): return PinnipedModel.sea_lion(vc_material()))


## A blow or a splash: a white plume one unit tall, drawn per puff by Cetaceans.
static func spout() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"spout",
		func():
			var mb := MeshBuilder.new()
			mb.cylinder(Vector3.ZERO, 0.12, 0.45, 0.6, 6, Color(0.95, 0.97, 1.0, 0.85))
			mb.cylinder(Vector3(0, 0.6, 0), 0.45, 0.2, 0.4, 6, Color(0.95, 0.97, 1.0, 0.6))
			return mb.commit(unshaded_material())
	)


static func ferry_lights(fc: FerryClass) -> ArrayMesh:
	var key := "ferry_lights_%d" if fc.authored_hull else "classic_ferry_lights_%d"
	return ModelMeshCache.get_or_build(key % fc.size, func(): return FerryHullModel.lights(fc))


static func sailboat() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"sailboat_mid" if SailboatModel.authored else "sailboat", SailboatModel.hull
	)


static func sailboat_main() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"sailboat_main_mid" if SailboatModel.authored else "sailboat_main", SailboatModel.mainsail
	)


static func sailboat_jib() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"sailboat_jib_mid" if SailboatModel.authored else "sailboat_jib", SailboatModel.jib
	)


static func sailboat_furled() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"sailboat_furled_mid" if SailboatModel.authored else "sailboat_furled",
		func(): return SailboatModel.hull(true)
	)


static func sailboat_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("sailboat_lights", SailboatModel.anchor_light)


static func cargo_ship(variant: int) -> ArrayMesh:
	var key := "cargo_mid_%d" if CargoShipModel.authored_container else "cargo_%d"
	return ModelMeshCache.get_or_build(
		key % variant, func(): return CargoShipModel.container(variant)
	)


static func tanker(variant: int) -> ArrayMesh:
	var key := "tanker_mid_%d" if CargoShipModel.authored_tanker else "tanker_%d"
	return ModelMeshCache.get_or_build(key % variant, func(): return CargoShipModel.tanker(variant))


static func bulk_carrier(variant: int) -> ArrayMesh:
	var key := "bulker_mid_%d" if CargoShipModel.authored_bulker else "bulker_%d"
	return ModelMeshCache.get_or_build(key % variant, func(): return CargoShipModel.bulker(variant))


static func cargo_name_plate(ship_name: String) -> ArrayMesh:
	if not CargoShipModel.authored_container:
		return null
	return ModelMeshCache.get_or_build(
		"cargo_name_" + ship_name, func(): return CargoHullLettering.build(ship_name)
	)


static func cargo_ship_lights(mid := CargoShipModel.authored_container) -> ArrayMesh:
	var key := "cargo_mid_lights" if mid else "cargo_lights"
	return ModelMeshCache.get_or_build(key, func(): return CargoShipModel.lights(mid))


## Appends `part` to `mb` moved by `xf` (rigid, or uniformly scaled), its colours multiplied by
## `tint`, or all painted `paint` if that is given.
static func _append_part(
	mb: MeshBuilder,
	part: MeshBuilder,
	xf: Transform3D,
	tint := Color.WHITE,
	paint := Color(-1, 0, 0)
) -> void:
	mb.append_part(part, xf, tint, paint)


static func trawler(variant: int) -> ArrayMesh:
	var key := "trawler_mid_%d" if TrawlerModel.authored else "trawler_%d"
	return ModelMeshCache.get_or_build(key % variant, func(): return TrawlerModel.hull(variant))


static func trawler_warps() -> ArrayMesh:
	return ModelMeshCache.get_or_build("trawler_warps", TrawlerModel.warps)


static func trawler_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("trawler_lights", TrawlerModel.wheelhouse_lights)


static func trawler_nav_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("trawler_nav", TrawlerModel.navigation_lights)


static func trawler_steaming_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("trawler_steaming", TrawlerModel.steaming_lights)


static func trawler_working_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("trawler_working", TrawlerModel.working_lights)


static func _yacht_outline(grow := 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array(
		[
			Vector2(-0.82, -2.75),
			Vector2(0.82, -2.75),
			Vector2(0.9, -1.8),
			Vector2(0.9, 0.4),
			Vector2(0.78, 1.5),
			Vector2(0.45, 2.3),
			Vector2(0, 2.75),
			Vector2(-0.45, 2.3),
			Vector2(-0.78, 1.5),
			Vector2(-0.9, 0.4),
			Vector2(-0.9, -1.8)
		]
	)
	if grow != 0.0:
		for i in pts.size():
			pts[i] = pts[i] * Vector2((0.9 + grow) / 0.9, (2.75 + grow) / 2.75)
	return pts


## A flybridge motor yacht; `variant` picks its colours.
static func motor_yacht(variant: int) -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"yacht_%d" % variant,
		func():
			var mb := MeshBuilder.new()
			var hull: Color = YACHT_HULLS[variant % YACHT_HULLS.size()]
			var stripe: Color = YACHT_STRIPES[variant % YACHT_STRIPES.size()]
			var canvas: Color = YACHT_CANVAS[variant % YACHT_CANVAS.size()]
			var deck := Color(0.92, 0.91, 0.87)
			var outline := _yacht_outline()
			mb.extrude(outline, -0.4, 0.05, Color(0.12, 0.14, 0.2), Color(0, 0, 0, 0), 0.5)
			mb.extrude(outline, 0.05, 0.62, hull, deck)
			mb.extrude(_yacht_outline(0.03), 0.12, 0.2, stripe, Color(0, 0, 0, 0))
			# Hull ports for the cabins below, a teak cockpit and swim platform aft.
			for x: float in [-1.0, 1.0]:
				mb.box(Vector3(x * 0.88, 0.4, 0.55), Vector3(0.05, 0.1, 0.8), ModelPalette.WINDOW)
			mb.box(Vector3(0, 0.632, -2.15), Vector3(1.5, 0.02, 1.1), TEAK)
			mb.box(Vector3(0, 0.12, -2.95), Vector3(1.55, 0.07, 0.42), TEAK)
			mb.box(Vector3(0, 0.76, -2.58), Vector3(1.4, 0.28, 0.26), CUSHION)
			# The saloon, windows down its sides and glass doors aft, and its raked
			# windscreen.
			mb.box(Vector3(0, 0.91, -0.45), Vector3(1.5, 0.58, 2.1), ModelPalette.WHITE)
			for x: float in [-1.0, 1.0]:
				mb.box(Vector3(x * 0.755, 0.95, -0.5), Vector3(0.02, 0.3, 1.8), ModelPalette.WINDOW)
				mb.tri(
					Vector3(x * 0.75, 1.2, 0.6),
					Vector3(x * 0.75, 0.62, 0.6),
					Vector3(x * 0.75, 0.62, 1.2),
					ModelPalette.WHITE,
					Vector3(x, 0, 0)
				)
			mb.box(Vector3(0, 0.92, -1.505), Vector3(1.1, 0.44, 0.02), ModelPalette.WINDOW)
			mb.quad(
				Vector3(-0.75, 1.2, 0.6),
				Vector3(0.75, 1.2, 0.6),
				Vector3(0.75, 0.62, 1.2),
				Vector3(-0.75, 0.62, 1.2),
				ModelPalette.GLASS,
				Vector3(0, 1, 1)
			)
			# The flybridge: deck, screen, helm and seats.
			mb.box(Vector3(0, 1.25, -0.55), Vector3(1.56, 0.1, 2.0), ModelPalette.WHITE)
			mb.box(Vector3(0, 1.4, 0.36), Vector3(1.5, 0.22, 0.18), ModelPalette.WHITE)
			mb.box(Vector3(0.38, 1.46, 0.12), Vector3(0.42, 0.3, 0.24), ModelPalette.WHITE)
			mb.box(Vector3(0.38, 1.62, 0.18), Vector3(0.36, 0.04, 0.14), ModelPalette.GLASS)
			mb.box(Vector3(0.38, 1.42, -0.32), Vector3(0.44, 0.24, 0.4), CUSHION)
			mb.box(Vector3(0, 1.4, -1.25), Vector3(1.25, 0.2, 0.42), CUSHION)
			# Sidelights in the screen's corners.
			for x: float in [-1.0, 1.0]:
				mb.box(
					Vector3(x * YACHT_SIDELIGHT.x, YACHT_SIDELIGHT.y, YACHT_SIDELIGHT.z),
					Vector3(0.06, 0.08, 0.12),
					ModelPalette.LENS_RED if x > 0.0 else ModelPalette.LENS_GREEN
				)
			# The radar arch, leaning aft, with the radome and the lantern on top;
			# the bimini forward of it.
			var a_y := YACHT_ARCH_TOP.y - 0.22
			var a_z := YACHT_ARCH_TOP.z
			for x: float in [-1.0, 1.0]:
				var lo := Vector3(x * 0.68, 1.3, a_z + 0.2)
				var hi := Vector3(x * 0.5, a_y, a_z)
				mb.xform = Transform3D(Basis.looking_at(hi - lo), (lo + hi) * 0.5)
				mb.box(Vector3.ZERO, Vector3(0.09, 0.12, lo.distance_to(hi)), ModelPalette.WHITE)
				mb.xform = Transform3D.IDENTITY
			mb.box(Vector3(0, a_y, a_z), Vector3(1.1, 0.1, 0.2), ModelPalette.WHITE)
			mb.cylinder(Vector3(0, a_y + 0.05, a_z), 0.16, 0.16, 0.12, 8, ModelPalette.WHITE)
			ModelLights.add_lantern(mb, YACHT_ARCH_TOP, GlowBuilder.LED, YACHT_LANTERN)
			mb.box(Vector3(0, 1.9, -0.3), Vector3(1.4, 0.04, 1.1), canvas)
			for x: float in [-1.0, 1.0]:
				mb.box(
					Vector3(x * 0.66, 1.62, 0.2), Vector3(0.03, 0.56, 0.03), Color(0.8, 0.8, 0.8)
				)
			# Foredeck: a sunpad, the bow rail and the anchor in its roller.
			mb.box(Vector3(0, 0.67, 1.55), Vector3(0.9, 0.08, 0.6), CUSHION)
			for x: float in [-1.0, 1.0]:
				mb.box(
					Vector3(x * 0.6, 0.85, 1.7), Vector3(0.03, 0.03, 1.5), Color(0.82, 0.82, 0.82)
				)
			mb.box(Vector3(0, 0.66, 2.55), Vector3(0.12, 0.06, 0.34), Color(0.5, 0.52, 0.54))
			mb.box(
				Vector3(0, 0.45, -2.76),
				Vector3(0.1, 0.06, 0.03),
				ModelLights.lamp_glass(GlowBuilder.LED)
			)
			return mb.commit()
	)


## The anchor's rode, out from the bow roller and down into the water ahead
## (shown at anchor).
static func motor_yacht_rode() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"yacht_rode",
		func():
			var mb := MeshBuilder.new()
			var a := Vector3(0, 0.62, 2.72)
			var b := Vector3(0, -0.5, 4.3)
			mb.xform = Transform3D(Basis.looking_at(b - a), (a + b) * 0.5)
			mb.box(Vector3.ZERO, Vector3(0.04, 0.04, a.distance_to(b)), Color(0.3, 0.3, 0.32))
			return mb.commit()
	)


## The lit saloon's reflection, drawn by NightLights on each motor yacht.
static func motor_yacht_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"yacht_lights",
		func():
			var gb := GlowBuilder.new()
			var window := Color(1.0, 0.74, 0.42)
			for x: float in [-0.78, 0.78]:
				for i in 2:
					gb.reflection(
						Vector3(x, 0.95, -1.0 + i * 0.8), window, 0.12, 1.2, Vector3(signf(x), 0, 0)
					)
			return gb.commit()
	)


## Sidelights and stern light, shown under way.
static func motor_yacht_nav_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"yacht_nav",
		func():
			var gb := GlowBuilder.new()
			gb.glow(
				YACHT_SIDELIGHT + Vector3(0.02, 0, 0.04),
				GlowBuilder.RED,
				0.1,
				4.0,
				true,
				0.0,
				Vector3(1, 0, 0.8),
				0.0
			)
			gb.glow(
				Vector3(-YACHT_SIDELIGHT.x - 0.02, YACHT_SIDELIGHT.y, YACHT_SIDELIGHT.z + 0.04),
				GlowBuilder.GREEN,
				0.1,
				4.0,
				true,
				0.0,
				Vector3(-1, 0, 0.8),
				0.0
			)
			gb.glow(
				Vector3(0, 0.45, -2.8),
				GlowBuilder.LED,
				0.08,
				3.0,
				true,
				0.0,
				Vector3(0, 0, -1),
				0.0
			)
			return gb.commit()
	)


## The light on the arch: the masthead light under way, the anchor light at anchor.
static func motor_yacht_mast_light() -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"yacht_mast",
		func():
			var gb := GlowBuilder.new()
			gb.glow(
				ModelLights.lantern_glow_at(YACHT_ARCH_TOP, YACHT_LANTERN),
				GlowBuilder.LED,
				0.12,
				4.5,
				true,
				0.0,
				Vector3.ZERO,
				0.0
			)
			return gb.commit()
	)


static func pilot_boat(variant: int) -> ArrayMesh:
	var key := "pilot_mid_%d" if PilotBoatModel.authored else "pilot_%d"
	return ModelMeshCache.get_or_build(key % variant, func(): return PilotBoatModel.hull(variant))


static func pilot_ladder(out: float, deck: float) -> ArrayMesh:
	return ModelMeshCache.get_or_build(
		"pilot_ladder_%.2f_%.2f" % [out, deck], func(): return PilotBoatModel.ladder(out, deck)
	)


static func pilot_boat_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("pilot_lights", PilotBoatModel.lights)


static func pilot_boat_nav_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("pilot_nav", PilotBoatModel.navigation_lights)


static func pilot_boat_duty_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("pilot_duty", PilotBoatModel.duty_lights)


static func tug(variant: int) -> ArrayMesh:
	var key := "tug_mid_%d" if TugModel.authored else "tug_%d"
	return ModelMeshCache.get_or_build(key % variant, func(): return TugModel.hull(variant))


static func tug_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("tug_lights", TugModel.lights)


static func tug_nav_lights() -> ArrayMesh:
	return ModelMeshCache.get_or_build("tug_nav", TugModel.navigation_lights)


static func tug_mast_light() -> ArrayMesh:
	return ModelMeshCache.get_or_build("tug_mast", TugModel.mast_light)


## Four shafts and three caps. Returns the gallery's
## frame so birds and the sweeping light share the same mounting point as the art.
static func add_lighthouse(mb: MeshBuilder, base: Vector3, variant := 0, yaw := 0.0) -> Transform3D:
	var lib := ModelParts.library(LIGHTHOUSE_KIT)
	var tower: String = LIGHTHOUSE_TOWERS[variant % LIGHTHOUSE_TOWERS.size()]
	var roof: String = LIGHTHOUSE_ROOFS[
		(variant / LIGHTHOUSE_TOWERS.size()) % LIGHTHOUSE_ROOFS.size()
	]
	var foot := Transform3D(Basis(Vector3.UP, yaw), base)
	var shaft: MeshBuilder = lib[tower]
	_append_part(mb, shaft, foot)
	var gallery := foot.translated_local(Vector3.UP * _lighthouse_gallery_height(shaft))
	_append_part(mb, lib["gallery"], gallery)
	_append_part(mb, lib[roof], gallery.translated_local(Vector3.UP * 3.23))
	return gallery


static func add_keepers_house(mb: MeshBuilder, foot: Transform3D, style: int) -> void:
	var lib := ModelParts.library(LIGHTHOUSE_KIT)
	_append_part(mb, lib[LIGHTHOUSE_HOUSES[style]], foot)


static func _lighthouse_gallery_height(shaft: MeshBuilder) -> float:
	var height := 0.0
	for vertex in shaft.verts:
		height = maxf(height, vertex.y)
	return height


## A channel buoy with its flashing lantern on a short post at the top (see
## buoy_glow_at for where its glow goes).
static func add_buoy(
	mb: MeshBuilder, base: Vector3, col: Color, light: Color, blink_phase: float
) -> void:
	mb.cylinder(base + Vector3(0, -1.5, 0), 1.5, 1.35, 3.9, 6, col)
	mb.cylinder(base + Vector3(0, 2.4, 0), 0.9, 0.0, 2.1, 6, col.darkened(0.2))
	mb.cylinder(base + Vector3(0, 3.6, 0), 0.18, 0.18, 1.35, 6, ModelPalette.LAMP_DARK)
	ModelLights.add_cage_lantern(
		mb, base + Vector3(0, BUOY_LAMP_Y, 0), light, BUOY_LANTERN, blink_phase
	)


static func buoy_glow_at(base: Vector3) -> Vector3:
	return ModelLights.cage_lantern_glow_at(base + Vector3(0, BUOY_LAMP_Y, 0), BUOY_LANTERN)

# --- Lamp fixtures --------------------------------------------------------------------
