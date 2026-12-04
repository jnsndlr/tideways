class_name ShopDressing
extends RefCounted
## Awnings and signs for town shops, drawn apart from the shared shop shell so that
## each shop can have its own sign and awning colour without a mesh of its own.
## A shop's picks come from where it stands, so a shop built later during growth
## gets the same sign and colour every time the map is loaded.
##
## Signs: every sign in one atlas, one quad drawn per shop (shop_sign.gdshader picks
## the cell). Awnings: one mesh per awning style, its main colour painted a marker
## that lit_vc_awning.gdshader swaps for each shop's colour.

const CoastalStorefront := preload("res://scripts/world/coastal_storefront.gd")
const SIGN_DIR := "res://assets/textures/northwest_shop_signs/"
const GRID := Vector2i(4, 10)
const CELL := Vector2i(448, 128)
const MARKER := Color(1, 0, 1)
## The awning material that takes each shop's colour, by awning style. Styles not
## listed (marquees) keep their modelled colours.
const TINTED := {
	"sailcloth_stripe": "Vermilion",
	"barrel_canvas": "Seafoam",
	"standing_seam": "Patina",
	"timber_brackets": "Slate",
	"studio_canopy": "Mint",
	"arcade_visor": "Aqua",
}
## Awning colours (sRGB).
const PALETTE: Array[Color] = [
	Color("#c8452f"),
	Color("#2f4f7f"),
	Color("#3f7a4a"),
	Color("#2f7f7a"),
	Color("#d0a03a"),
	Color("#2f6f8f"),
	Color("#7a3f5f"),
	Color("#5b6b74"),
]

static var _signs: Array[String] = []
static var _sign_material: ShaderMaterial
static var _sign_quad: QuadMesh
static var _awnings := {}


## Whether `shop` is dressed here (it has fittings).
static func has(shop: String) -> bool:
	return CoastalStorefront.fittings.has(shop)


## The bare shell: `shell` plus the sign's dark backing board, no awning or sign face.
static func finish_bare(shell: MeshBuilder, shop: String) -> ArrayMesh:
	if not has(shop):
		return shell.commit()
	var fit: Array = CoastalStorefront.fittings[shop]
	var center := Vector3(fit[4][0], fit[4][1], fit[4][2])
	var width: float = fit[5]
	var height := width / 3.5
	shell.box(center, Vector3(width + 0.09, height + 0.09, 0.12), Color("#39474a"))
	return shell.commit()


## Adds the awning and sign of the shop `shop` drawn at `xf` to `out` (see emit).
## `avoid` holds the last few signs and colours used nearby, so neighbours differ.
static func dress(shop: String, xf: Transform3D, out: Dictionary, avoid: Array = []) -> void:
	if not has(shop):
		return
	var fit: Array = CoastalStorefront.fittings[shop]
	var signs := sign_names()
	var h := _hash(xf.origin)
	var sign := floori(h * signs.size())
	var color := floori(fposmod(h * 97.0, 1.0) * PALETTE.size())
	for k in signs.size():
		if not avoid.has("s%d" % sign):
			break
		sign = (sign + 7) % signs.size()
	for k in PALETTE.size():
		if not avoid.has("c%d" % color):
			break
		color = (color + 3) % PALETTE.size()
	avoid.append("s%d" % sign)
	avoid.append("c%d" % color)
	while avoid.size() > 8:
		avoid.pop_front()

	var style: String = fit[0]
	var mount := Transform3D(
		Basis.from_scale(Vector3(fit[2] / 6.65, 1, 1)), Vector3(fit[1][0], fit[1][1], fit[1][2])
	)
	var awnings: Dictionary = out.get_or_add("awnings", {})
	var list: Array = awnings.get_or_add(style, [[] as Array[Transform3D], [] as Array[Color]])
	list[0].append(xf * mount)
	list[1].append(PALETTE[color] if TINTED.has(style) else MARKER)

	var center := Vector3(fit[4][0], fit[4][1], fit[4][2] + 0.065)
	var width: float = fit[5]
	var face := Transform3D(Basis.from_scale(Vector3(width, width / 3.5, 1)), center)
	var sign_list: Array = out.get_or_add("signs", [[] as Array[Transform3D], [] as Array[Color]])
	sign_list[0].append(xf * face)
	sign_list[1].append(Color(float(sign), 0, 0))


## MultiMeshes for everything dress() gathered into `out`, under `parent`.
static func emit(parent: Node, out: Dictionary, node_name := "ShopDressing") -> void:
	if out.is_empty():
		return
	var group := Node3D.new()
	group.name = node_name
	parent.add_child(group)
	var awnings: Dictionary = out.get("awnings", {})
	for style: String in awnings:
		var list: Array = awnings[style]
		group.add_child(_instances(awning_mesh(style), list[0], list[1], true))
	if out.has("signs"):
		var signs: Array = out["signs"]
		var mmi := _instances(sign_quad(), signs[0], signs[1], false)
		mmi.material_override = sign_material()
		group.add_child(mmi)


static func _instances(
	mesh: Mesh, xforms: Array[Transform3D], customs: Array[Color], shadows: bool
) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	var buf := PackedFloat32Array()
	buf.resize(xforms.size() * 16)
	for j in xforms.size():
		var t := xforms[j]
		var o := j * 16
		buf[o] = t.basis.x.x
		buf[o + 1] = t.basis.y.x
		buf[o + 2] = t.basis.z.x
		buf[o + 3] = t.origin.x
		buf[o + 4] = t.basis.x.y
		buf[o + 5] = t.basis.y.y
		buf[o + 6] = t.basis.z.y
		buf[o + 7] = t.origin.y
		buf[o + 8] = t.basis.x.z
		buf[o + 9] = t.basis.y.z
		buf[o + 10] = t.basis.z.z
		buf[o + 11] = t.origin.z
		var c := customs[j]
		buf[o + 12] = c.r
		buf[o + 13] = c.g
		buf[o + 14] = c.b
		buf[o + 15] = c.a
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if not shadows:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


## Every sign, in atlas order.
static func sign_names() -> Array[String]:
	if _signs.is_empty():
		for f in DirAccess.get_files_at(SIGN_DIR):
			f = f.trim_suffix(".import").trim_suffix(".remap")
			if f.ends_with(".png") and not _signs.has(f.get_basename()):
				_signs.append(f.get_basename())
		_signs.sort()
		_signs.resize(mini(_signs.size(), GRID.x * GRID.y))
	return _signs


static func sign_material() -> ShaderMaterial:
	if _sign_material == null:
		var atlas := Image.create_empty(GRID.x * CELL.x, GRID.y * CELL.y, false, Image.FORMAT_RGBA8)
		var names := sign_names()
		for i in names.size():
			var img: Image = (load(SIGN_DIR + names[i] + ".png") as Texture2D).get_image()
			if img.is_compressed():
				img.decompress()
			img.convert(Image.FORMAT_RGBA8)
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			atlas.blit_rect(
				img, Rect2i(Vector2i.ZERO, CELL), Vector2i(i % GRID.x, i / GRID.x) * CELL
			)
		atlas.generate_mipmaps()
		_sign_material = ShaderMaterial.new()
		_sign_material.shader = load("res://shaders/shop_sign.gdshader")
		_sign_material.set_shader_parameter("atlas", ImageTexture.create_from_image(atlas))
		_sign_material.set_shader_parameter("grid", Vector2(GRID))
	return _sign_material


## A unit quad facing +Z, its UVs the whole of one atlas cell.
static func sign_quad() -> QuadMesh:
	if _sign_quad == null:
		_sign_quad = QuadMesh.new()
		_sign_quad.size = Vector2.ONE
	return _sign_quad


static func awning_mesh(style: String) -> ArrayMesh:
	if not _awnings.has(style):
		var paint := {}
		if TINTED.has(style):
			paint[TINTED[style]] = MARKER
		var mb := MeshBuilder.new()
		Models._append_part(
			mb,
			ModelParts.baked("res://assets/models/northwest_shop_kit/%s.glb" % style, paint),
			Transform3D.IDENTITY
		)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/lit_vc_awning.gdshader")
		_awnings[style] = mb.commit(mat)
	return _awnings[style]


static func _hash(p: Vector3) -> float:
	return fposmod(sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453, 1.0)
