class_name TerrainBaseBake
extends Resource
## Fixed opening terrain immediately before towns and routes are laid out.
## Bump VERSION when mainland or island elevation and height rules change.
const VERSION := 1
const PATH := "res://maps/scenery/terrain_base.res"

@export var version: int
@export var layout_key: String
@export var cell_size: float
@export var elevation: PackedFloat32Array
@export var heights: PackedFloat32Array
@export var owners: PackedInt32Array


func matches(key: String, terrain: Terrain) -> bool:
	var size := (terrain.n + 1) * (terrain.n + 1)
	return (
		version == VERSION
		and layout_key == key
		and cell_size == Terrain.CELL
		and elevation.size() == size
		and heights.size() == size
		and owners.size() == size
	)
