@tool
extends MeshInstance3D
## Optional artwork for the blank 3.5:1 storefront plaque.

@export var artwork: Texture2D:
	set(value):
		artwork = value
		if artwork == null:
			visible = false
			material_override = null
			return
		var ink := StandardMaterial3D.new()
		ink.albedo_texture = artwork
		ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material_override = ink
		visible = true


func _ready() -> void:
	visible = artwork != null
