extends RefCounted
## Dress each coastal shell once, before the town instances its mesh.
## Each row selects the awning, its wall mount and span, then the artwork,
## plaque center and width. Positions are in the shell's local Godot frame.
const FITTINGS_FILE := preload("res://assets/models/coastal_shops/fittings.json")
static var fittings: Dictionary = FITTINGS_FILE.data


## Pass an sRGB stripe colour when building a sailcloth storefront.
## Transparent uses the awning's authored vermilion.
static func finish(
	shell: MeshBuilder, model: String, stripe_color := Color.TRANSPARENT
) -> ArrayMesh:
	if not fittings.has(model):
		return shell.commit()
	var fit: Array = fittings[model]
	var paint := {}
	if fit[0] == "sailcloth_stripe" and stripe_color.a > 0.0:
		paint["Vermilion"] = stripe_color
	var awning := ModelParts.baked("res://assets/models/northwest_shop_kit/%s.glb" % fit[0], paint)
	# Standard Northwest awnings span 6.65 m at their native depth and height.
	var mount := Transform3D(
		Basis.from_scale(Vector3(fit[2] / 6.65, 1, 1)), Vector3(fit[1][0], fit[1][1], fit[1][2])
	)
	Models._append_part(shell, awning, mount)
	var center := Vector3(fit[4][0], fit[4][1], fit[4][2])
	var width: float = fit[5]
	var height := width / 3.5
	shell.box(center, Vector3(width + 0.09, height + 0.09, 0.12), Color("#39474a"))
	var mesh := shell.commit()
	var face := QuadMesh.new()
	face.size = Vector2(width, height)
	face.center_offset = center + Vector3(0, 0, 0.065)
	var ink := StandardMaterial3D.new()
	ink.albedo_texture = load("res://assets/textures/northwest_shop_signs/%s.png" % fit[3])
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	# The quad needs its UVs and material alongside the vertex-coloured building.
	mesh.shadow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, face.get_mesh_arrays())
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, face.get_mesh_arrays())
	mesh.surface_set_material(1, ink)
	return mesh
