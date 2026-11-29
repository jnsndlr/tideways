class_name OpeningScenery
extends Resource
## Identity of the fixed opening map's render data. The live terrain still drives
## navigation, grading and local rebuilds when a slip is dredged.
const DIRECTORY := "res://maps/scenery/"
const MANIFEST := DIRECTORY + "opening.res"
const FOREST := DIRECTORY + "forest.res"
const VERSION := 1

@export var version: int
@export var layout_key: String
@export var terrain_key: String
@export var forest_key: String


static func layout_signature(layout: MapLayout, plan: RegionPlan) -> String:
	var inputs := [
		layout.to_dict(), plan.terminals, plan.slips, plan.tie_ups, plan.lanes, plan.links
	]
	return JSON.stringify(inputs, "", true, true).sha256_text()


static func terrain_signature(terrain: Terrain) -> String:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(terrain.h_grid.to_byte_array())
	digest.update(terrain.owner_grid.to_byte_array())
	return digest.finish().hex_encode()


static func row_path(row: int) -> String:
	return DIRECTORY + "terrain_%02d.res" % row


static func for_layout(layout: MapLayout, plan: RegionPlan) -> OpeningScenery:
	if not plan or not ResourceLoader.exists(MANIFEST):
		return null
	var bake := load(MANIFEST) as OpeningScenery
	if bake and bake.version == VERSION and bake.layout_key == layout_signature(layout, plan):
		return bake
	return null
