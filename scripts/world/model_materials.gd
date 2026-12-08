class_name ModelMaterials
extends RefCounted
## Shared shaders for vertex-coloured mesh builders and their views.

static var _boulder_mat: ShaderMaterial
static var _vc_mat: ShaderMaterial
static var _rock_mat: ShaderMaterial
static var _hull_mat: ShaderMaterial


static func rock_material() -> ShaderMaterial:
	if _rock_mat == null:
		_rock_mat = ShaderMaterial.new()
		_rock_mat.shader = load("res://shaders/rock.gdshader")
	return _rock_mat


## The land boulders' (rock()): painted stone with a lit top edge.
static func boulder_material() -> ShaderMaterial:
	if _boulder_mat == null:
		_boulder_mat = ShaderMaterial.new()
		_boulder_mat.shader = load("res://shaders/boulder.gdshader")
	return _boulder_mat


static func vc_material() -> ShaderMaterial:
	if _vc_mat == null:
		_vc_mat = ShaderMaterial.new()
		_vc_mat.shader = load("res://shaders/lit_vc.gdshader")
	return _vc_mat


## The same for a vessel's or ferry's hull, as its material_override: this one takes
## the per-instance room_seed and nav_flip (which only hulls set; see lit_vc.gdshaderinc).
static func hull_material() -> ShaderMaterial:
	if _hull_mat == null:
		_hull_mat = ShaderMaterial.new()
		_hull_mat.shader = load("res://shaders/lit_vc_hull.gdshader")
	return _hull_mat


static func unshaded_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
