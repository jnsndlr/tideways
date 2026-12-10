class_name TownBuildingCatalog
extends RefCounted
## One variant order for initial placement, construction and saved lots.
## The placement pass needs only the measured footprints, even during replay.

const WALLS := [
	Color(0.93, 0.89, 0.8),
	Color(0.94, 0.94, 0.92),
	Color(0.62, 0.7, 0.78),
	Color(0.66, 0.74, 0.62),
	Color(0.66, 0.38, 0.3),
	Color(0.92, 0.82, 0.52)
]
const ROOFS := [
	Color(0.72, 0.26, 0.2),
	Color(0.28, 0.3, 0.34),
	Color(0.25, 0.36, 0.52),
	Color(0.45, 0.3, 0.22),
	Color(0.2, 0.45, 0.42)
]
## Small retail store (assets/models/retail_stores): only on core lots round the square,
## one per town. Ordered after the regular shops, before city hall.
const GROCERY := "saltwater_grocery"
const CITY_HALL := "city_hall"
## Shell size before awnings and decks. Pair each foundation with its authored model.
const SHOP_SHELLS := {
	"salt_and_rye": Vector2(8, 5.8),
	"sound_chandlery": Vector2(7, 6.6),
	"tideline_cafe": Vector2(8.4, 6),
	"harbor_inn": Vector2(11.6, 7),
	"glass_hall": Vector2(11.2, 7),
	"brick_mercantile": Vector2(9.8, 6.3),
	"sunset_terrace": Vector2(12, 6),
	"harbor_office": Vector2(10.5, 6),
	"seafoam_cafe": Vector2(9.1, 5.65),
	"tidetable_books": Vector2(6.4, 5.6),
	"post_office": Vector2(3.3, 5.4),
	"poppy_and_stem": Vector2(6.6, 5.8),
	"sound_fish_market": Vector2(6.2, 5.4),
	# Northwest shop kit shells, dressed in CoastalStorefront.
	"cedar_chandlery": Vector2(8.1, 6.6),
	"brick_exchange": Vector2(8.7, 6.5),
	"spruce_loft": Vector2(8.5, 6.6),
	"kiln_block": Vector2(8.1, 6.5),
	"fog_shingle_market": Vector2(9.1, 6.5),
	"cinema": Vector2(9.1, 6.4),
	"arcade": Vector2(8.3, 6.4),
	"pottery": Vector2(8.3, 6.4),
	# Civic buildings: one of each kind per town, from the start (CIVIC_KINDS).
	"beacon_post_hall": Vector2(13.3, 9.3),
	"cove_post_general": Vector2(11.0, 9.0),
	"harbor_post_cottage": Vector2(9.2, 7.1),
	"pier_post_shack": Vector2(7.1, 6.2),
	"cove_carnegie_library": Vector2(12.9, 9.1),
	"harbor_library_cottage": Vector2(9.6, 7.3),
	"island_cedar_library": Vector2(11.3, 8.4),
	"tidewater_pier_library": Vector2(7.7, 6.6),
	"fire_station": Vector2(13.4, 10.0),
	"police_station": Vector2(13.6, 9.6),
	"small_school": Vector2(19.2, 11.5),
	CITY_HALL: Vector2(11, 7),
	GROCERY: Vector2(15.4, 10.8),
}
## Models outside coastal_shops/, by folder under assets/models ("" = the root).
const SHOP_DIRS := {
	"cedar_chandlery": "northwest_shop_kit",
	"brick_exchange": "northwest_shop_kit",
	"spruce_loft": "northwest_shop_kit",
	"kiln_block": "northwest_shop_kit",
	"fog_shingle_market": "northwest_shop_kit",
	"cinema": "northwest_shop_kit",
	"arcade": "northwest_shop_kit",
	"pottery": "northwest_shop_kit",
	"beacon_post_hall": "post_offices",
	"cove_post_general": "post_offices",
	"harbor_post_cottage": "post_offices",
	"pier_post_shack": "post_offices",
	"cove_carnegie_library": "libraries",
	"harbor_library_cottage": "libraries",
	"island_cedar_library": "libraries",
	"tidewater_pier_library": "libraries",
	"fire_station": "fire_station_kit",
	"police_station": "police_station_kit",
	"small_school": "",
	GROCERY: "retail_stores",
}
## Every town gets one of each kind at map build, a random model of its kind.
## City hall is placed separately (CITY_HALL), also in every town.
const CIVIC_KINDS := [
	[
		"post_office",
		"beacon_post_hall",
		"cove_post_general",
		"harbor_post_cottage",
		"pier_post_shack"
	],
	[
		"cove_carnegie_library",
		"harbor_library_cottage",
		"island_cedar_library",
		"tidewater_pier_library"
	],
	["fire_station"],
	["police_station"],
	["small_school"],
]

const KIT_MAX_DROP := 3.5

var kit_names: Array[String] = []
var shop_names: Array[String] = []
var house_meshes: Array[Mesh] = []
var shop_meshes: Array[Mesh] = []
var house_plans: Array[Rect2] = []
var shop_plans: Array[Rect2] = []
var civic_groups := []
var regular_shop_count: int
var city_hall_index: int


static func shop_path(shop_name: String) -> String:
	var dir: String = SHOP_DIRS.get(shop_name, "coastal_shops")
	if dir.is_empty():
		return "res://assets/models/%s.glb" % shop_name
	return "res://assets/models/%s/%s.glb" % [dir, shop_name]


func _init(measure_from_models := false) -> void:
	for kit_name: String in Models.KIT_HOUSES:
		var coats := 1 if Models.uses_authored_house_colors(kit_name) else 2
		for coat in coats:
			kit_names.append(kit_name)
	shop_names.assign(SHOP_SHELLS.keys())
	shop_names.erase(CITY_HALL)
	shop_names.erase(GROCERY)
	for kind: Array in CIVIC_KINDS:
		for civic: String in kind:
			shop_names.erase(civic)
	regular_shop_count = shop_names.size()
	shop_names.append(GROCERY)
	for kind: Array in CIVIC_KINDS:
		var indices: Array[int] = []
		for civic: String in kind:
			indices.append(shop_names.size())
			shop_names.append(civic)
		civic_groups.append(indices)
	city_hall_index = shop_names.size()
	shop_names.append(CITY_HALL)
	if measure_from_models:
		return
	for name in kit_names:
		house_plans.append(TownFootprints.HOUSES[name])
	for shop: String in shop_names:
		shop_plans.append(TownFootprints.SHOPS[shop])


func build_meshes(frames: BuildFrameBudget) -> void:
	for n in kit_names.size():
		if not await frames.can_continue():
			return
		var kit_name := kit_names[n]
		var mesh: Mesh
		if Models.uses_authored_house_colors(kit_name):
			mesh = Models.kit_house(kit_name)
		else:
			mesh = Models.kit_house(
				kit_name, WALLS[n % WALLS.size()], ROOFS[(n * 3 + 1) % ROOFS.size()]
			)
		house_meshes.append(mesh)
	for shop_name: String in shop_names:
		if not await frames.can_continue():
			return
		var path := shop_path(shop_name)
		var mb := MeshBuilder.new()
		mb.append_part(ModelParts.baked(path), Transform3D.IDENTITY)
		var shell: Vector2 = SHOP_SHELLS[shop_name]
		mb.box(
			Vector3(0, -KIT_MAX_DROP / 2, 0),
			Vector3(shell.x, KIT_MAX_DROP, shell.y),
			Models.KIT_FOUNDATION
		)
		# Awning and sign are drawn per shop by ShopDressing.
		var mesh := ShopDressing.finish_bare(mb, shop_name)
		shop_meshes.append(mesh)
