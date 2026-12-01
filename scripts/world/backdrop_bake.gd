class_name BackdropBake
extends Resource
## Static mainland geometry and placements. Tree variants, LOD and visibility
## remain live. Bump VERSION when the horizon geometry or scatter rules change.
const VERSION := 1
const PATH := "res://maps/scenery/backdrop.res"

@export var version: int
@export var layout_key: String
@export var terrain_key: String
@export var edges: String
@export var land: ArrayMesh
@export var detail_seed: int
@export var trees: Array[Transform3D] = []
@export var tree_colors: Array[Color] = []
@export var cards: Array[Transform3D] = []
@export var card_colors: Array[Color] = []


func matches(builder: WorldBuilder) -> bool:
	return (
		builder
		and builder.scenery
		and version == VERSION
		and land
		and layout_key == builder.scenery.layout_key
		and terrain_key == builder.scenery.terrain_key
		and edges == edge_key(builder.edge_cards)
		and trees.size() == tree_colors.size()
		and cards.size() == card_colors.size()
	)


static func edge_key(positions: Array[Vector3]) -> String:
	return var_to_bytes(positions).hex_encode().sha256_text()
