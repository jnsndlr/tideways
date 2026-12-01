class_name WorldBuilder
extends RefCounted
## Turns MapData + Terrain into renderable nodes: terrain, water, terminals, roads,
## towns, forests, rocks, marinas, the route overlay and all of their night lights.
## Pure presentation — no sim state.

## The range of world assembly covered by the current batch.
signal progress_range(start: float, end: float)

## Measured shares of world assembly on the authored map.
const TERRAIN_START := 0.15
const VEGETATION_START := 0.60
const FOREST_UPLOAD_START := 0.85

## How far in from the map's edge on the mainland's shores the woods close up (edge_wood).
const EDGE_WOOD := 420.0
## On a shore with a mainland port the modelled woods give way to the Backdrop's
## flat tree cards (and its darker forest floor) across half this band, just past the
## map's edge, so the map itself is all modelled and neither style stops at a line.
const EDGE_MIX := 700.0
## The faceted shore rock meshes (_build_shore_rocks). Off for now: the painted
## cliff reads well on its own. TIDEWAYS_SHORE_ROCKS=1 turns them back on to tweak.
const SHORE_ROCKS := false
const ASPHALT := Color(0.26, 0.27, 0.29)
const CONCRETE := Color(0.62, 0.62, 0.6)
const ROAD := Color(0.3, 0.31, 0.33)
const LINE_WHITE := Color(0.9, 0.9, 0.86)
const LINE_YELLOW := Color(0.92, 0.78, 0.3)
const WALLS := [Color(0.93, 0.89, 0.8), Color(0.94, 0.94, 0.92), Color(0.62, 0.7, 0.78),
	Color(0.66, 0.74, 0.62), Color(0.66, 0.38, 0.3), Color(0.92, 0.82, 0.52)]
const ROOFS := [Color(0.72, 0.26, 0.2), Color(0.28, 0.3, 0.34), Color(0.25, 0.36, 0.52),
	Color(0.45, 0.3, 0.22), Color(0.2, 0.45, 0.42)]
# Alternatives: water_gem.gdshader, water_sharp.gdshader, water_fold.gdshader, water_reference.gdshader.
const WATER_SHADER := "res://shaders/water.gdshader"
const TERRAIN_SHADER := "res://shaders/terrain.gdshader"
const ROAD_SHADER := "res://shaders/road.gdshader"
## Towns this big get a double yellow line down the main road.
const DOUBLE_LINE_POP := 4000
# Cells per side of each terrain mesh, so the camera and shadows can cull them.
const TERRAIN_TILE := 50
# Scale of the caged lamps on the ramp lift towers.
const LIFT_LAMP := 4.8
# Scale of the 360° lanterns on top of the lift.
const LIFT_LANTERN := 3.9
# The modelled channel buoys (art/buoys.py) are life-size; the world is drawn a bit larger.
const BUOY_PORT_GLB := "res://assets/models/buoys/buoy_port_can.glb"
const BUOY_STARBOARD_GLB := "res://assets/models/buoys/buoy_starboard_nun.glb"
const BUOY_SCALE := 1.7
const SPAR_GLB := "res://assets/models/buoys/buoy_hazard_spar.glb"
const BELL_GLB := "res://assets/models/buoys/buoy_bell_tower.glb"
const MARKER_PORT_GLB := "res://assets/models/buoys/marker_channel_port.glb"
const MARKER_STARBOARD_GLB := "res://assets/models/buoys/marker_channel_starboard.glb"
const AMBER := Color(1.0, 0.65, 0.15)
# Side (m) of the tiles that trees, rocks and houses are batched in for culling.
const MULTIMESH_TILE := 192.0
# Eagle trees: within this of the water, the tallest one in each cell this size.
const EAGLE_SHORE := 45.0
const EAGLE_CELL := 27.0

const CoastalStorefront := preload("res://scripts/world/coastal_storefront.gd")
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

const PIER_RESTAURANTS := ["sea_glass_grill", "red_net_kitchen"]
## Sailcloth awning stripes by storefront (the rest keep the authored vermilion).
const STRIPE_COLORS := {
	"poppy_and_stem": Color("#2f6f8f"),
	"cedar_chandlery": Color("#3f7a4a"),
}

const TREE_CELL := 64.0
const LIFT_CELL := 2.0
# The most the ground may fall (m) across a building's plan; steeper lots are
# left empty rather than graded.
const KIT_MAX_DROP := 3.5
# A building's graded lot reaches this far past its plan, then eases back to the
# hillside over KIT_LOT_BLEND (m).
const KIT_LOT_MARGIN := 1.5
const KIT_LOT_BLEND := 6.0
## Street stages (road_detail's road_stage): a street shows once a building stands on
## it, as dirt, then gravel, then its zone's paving as its lots fill. The core is paved
## first: its streets get a head start on the share of lots built.
const STREET_GRAVEL_AT := 0.4
const STREET_PAVED_AT := 0.8
const STREET_ZONE_HEAD_START := [0.3, 0.1, 0.0, 0.3]  # by StreetPlan.Zone
## Sodium lamps every LAMP_GAP along a road, alternating sides, none in the
## junction at `crossing`.
const STREETLIGHT := "res://assets/models/streetlight.glb"
const LAMP_SCALE := 1.8
## Small retail store (assets/models/retail_stores): only on core lots round the square,
## one per town. Ordered after the regular shops, before city hall.
const GROCERY := "saltwater_grocery"
## Back gardens from the garden kit: a fenced yard behind each house, with a bed,
## border or orchard plot in it. Lots without room behind get no yard.
const GARDENS := [
	"res://assets/models/home_gardens/kitchen_garden.tscn",
	"res://assets/models/home_gardens/cottage_border.tscn",
	"res://assets/models/home_gardens/orchard_plot.tscn"
]
const FENCES := [
	"res://assets/models/home_gardens/parts/white_picket",
	"res://assets/models/home_gardens/parts/cedar"
]
# (chain link's diamond mesh is a texture, which baking loses: left out for now)
const FENCE_SPAN := 2.4
## How far a back yard is eased toward its house's ground (0 = untouched, 1 = flat),
## and the soft edge around it in metres.
const YARD_LEVEL := 0.85
const YARD_BLEND := 4.0
const YARD_MIN := 4.0
const YARD_MAX := 11.0
## Place towns on TownLots (blocks + frontage lots from the StreetPlan) instead of the grid.
const USE_PLAN_LOTS := true
## For a TownLots candidate: the variant (preferring `want`, then the rest of the
## first `count`) and scale whose footprint fits the lot's frontage and depth, and
## where to put it so its front sits LOT_SETBACK behind the street face, centred.
## Grid candidates (no lot size) pass straight through. Empty if nothing fits.
const LOT_SETBACK := 1.0
const LOT_SIDE_GAP := 0.6  # total, split between the two sides
const LOT_MIN_SCALE := 0.8
## Gap kept between neighbouring buildings, and the clear ground round city hall.
const BUILDING_GAP := 0.75
const CITY_HALL_CLEAR := 4.0
## Street centreline points bucketed by STREET_CELL, for _on_street.
const STREET_CELL := 12.0
## A building keeps this far from any street's centreline (past the sidewalk).
const STREET_CLEAR := RoadMesh.HALF + 0.6
## A StreetPlan lot already sits behind its street face (TownLots keeps it off the
## roads), so only the building itself, unpadded, is kept clear of the asphalt and
## kerb; grid lots keep the full STREET_CLEAR. Checking plan lots like grid lots threw
## out ~80% of them.
const PLAN_LOT_STREET_CLEAR := RoadMesh.ASPHALT_HALF + 0.7
## Grid lots fill in behind the streets only after every street-front lot.
const GRID_AFTER := 400.0
## Back lots stay within this of a street centreline (a second row behind the frontage).
const GRID_REACH := 90.0
## Street-front lots: centre this far from the road's centreline, and this far apart
## along it (closer near the square, where shops and terraces go).
const FRONTAGE_OFFSET := 13.0
const FRONTAGE_CORE := 120.0
const RUNWAY := "res://assets/models/airport_runway.glb"
const HANGAR := "res://assets/models/airplane_hangar.glb"
const HANGAR_AT := Vector3(-141.0, 0.0, -67.0)  # at the head of the taxiway, door onto the apron
const AIRFIELD := "res://assets/models/airfield_buildings/%s.glb"
const WINDSOCK := "res://assets/models/windsock.glb"
const CHAIN_LINK := "res://assets/models/home_gardens/fences/chain_link.tscn"
## Runway-model space: x along the runway, -z off to the apron side.
const APRON_X := Vector2(-212.0, -66.0)
const APRON_Z := Vector2(-56.0, -32.4)
## [model, x, z, yaw]: the row of airfield buildings facing the apron.
const AIRFIELD_ROW := [
	["control_tower", -201.0, -62.0, 0.0],
	["flight_office", -176.0, -61.0, 0.0],
	["open_gable_hangar", -110.0, -64.0, 0.0],
	["sawtooth_workshop_hangar", -85.0, -63.5, 0.0],
]
## Parking stands on the apron (x), planes nose-in toward the runway at z = STAND_Z.
const STANDS := [-196.0, -178.0, -110.0, -92.0]
const STAND_Z := -38.0
## Where the access road leaves the apron (its east end) for town.
const GATE := Vector2(-66.0, -44.0)
## Everything on the strip sits a touch proud of the graded ground, so the
## terrain's triangles don't poke through the verges.
const STRIP_LIFT := 0.12
const FENCE_Z := -80.0
const APRON_COLOR := Color(0.32, 0.36, 0.37)  # matches the runway asphalt
const APRON_LINE := Color(0.95, 0.59, 0.055)
const DockKit := preload("res://scripts/world/dock_kit.gd")
## How much further the tall ship's marina runs its head, and how far her centre
## lies off its face.
const TALL_SHIP_HEAD := 42.0
const TALL_SHIP_OFF := 3.6

## Where the pier meets the land: an archway over the deck (one of the two kit
## arches, at random) and the marina office on the shore beside it.
const MARINA_ARCHES := [
	"res://assets/models/dock_kit/dock_ramp_archway.glb",
	"res://assets/models/dock_kit/finger_ramp_archway.glb",
]
const MARINA_OFFICE := "res://assets/models/dock_kit/marina_office.glb"

const MARINA_HEAD_C := 50.0  # T-head float centre (u); fingers run out from its seaward edge
const MARINA_SLIP_BOATS := [
	"res://assets/models/powerboats/cuddy_runabout.glb",
	"res://assets/models/powerboats/picnic_launch.glb",
	"res://assets/models/powerboats/downeast_cruiser.glb",
	"res://assets/models/powerboats/alloy_pilothouse.glb",
]
## A seaplane float: the outermost seaward arm on one side runs on past its last
## finger as plain dock, and a floatplane ties up along its open outer face,
## nose in. Needs deep water beside it and a clear run out to sea for take-off.
const SEAPLANE_EXT := 4  # plain runs past the last finger
const SEAPLANE_RUN := 520.0  # open water needed ahead of the float for a take-off
const MARINA_PEDESTAL := "res://assets/models/dock_kit/power_pedestal.glb"
const MARINA_DOCK_BOX := "res://assets/models/dock_kit/dock_box.glb"
const MARINA_FENDER := "res://assets/models/dock_kit/fender.glb"
const MARINA_CRAB_POT := "res://assets/models/dock_kit/crab_pot.glb"
const MARINA_FISH_CRATE := "res://assets/models/dock_kit/fish_crate.glb"
## Where the marina pier meets a cliff, dock-kit gangways switch back up the
## face beside it, landing to landing, and a deck carries the last landing in
## onto the clifftop.
const STAIR_RISE := 1.4  # per 6 m gangway
const STAIR_FLIGHT := 3  # gangways between landings
var airfields: Array[AirTraffic.Field] = []
var seaplane_docks: Array[AirTraffic.WaterDock] = []
var junction_nodes := {}  # Vector2i(town id, plan node) -> [MeshInstance3D, plan edges]
var street_nodes := {}  # Vector2i(town id, plan edge) -> Node3D (see refresh_streets)

var scenery: OpeningScenery
var map: MapData
var terrain: Terrain
var rng := RandomNumberGenerator.new()
## Tree cards inside the map, on the mainland's shores (the Backdrop draws them).
var edge_cards: Array[Vector3] = []
## The terrain's material (its `facet` sets how faceted the ground looks).
var terrain_material: ShaderMaterial
var root: Node3D
## Where the bell buoys float (world, at the waterline), for Ambience to ring them.
var landmarks := LandmarkMeshes.new()
var bell_buoys: Array[Vector3] = []
var route_overlay: MeshInstance3D
var water_material: ShaderMaterial
var night_lights: MeshInstance3D
var glows := GlowBuilder.new()
## Cached town building meshes & names so runtime growth reuses exact variants.
var house_meshes: Array[Mesh] = []
var house_kit_names: Array[String] = []
var shop_meshes: Array[Mesh] = []
var shop_names_list: Array[String] = []
## Places seagulls can sit (where the feet go, in world space).
var gull_perches: Array[Seagulls.Perch] = []
## The shadow-only tree copies; the sandbox sets how far they reach by zoom.
var tree_shadows: Array[MultiMeshInstance3D] = []
## Every tree's foot, bucketed by TREE_CELL square, for how near the camera is to one.
var tree_cells := {}
## Eagles' lookouts: shoreline treetops, terminal dolphins, the tops of ramp lifts.
var eagle_perches: Array[Eagles.Perch] = []
## Per terrain grid vertex (row-major, terrain.n + 1 a side): the ground's colour
## in RGB and how much grass grows there in A (Grass reads it as a texture).
var ground_rgba := PackedByteArray()
## The tops of the shore rocks' grassy caps, for the grass blades (Grass.gd): one byte
## a LIFT_CELL square, 0 for none, else the cap's height as (h + 4) * 4.
var grass_lift := PackedByteArray()
var lift_side := 0
## Marina id -> where its cliff stair's top deck meets the clifftop (marina frame).
var _marina_stair_tops := {}

var _lots_cache := {}  # TownLots key -> baked lots (map.town_lots_cache_path)
var _lots_cache_dirty := false
var _lots_used: Array[String] = []
var _lane_glows: Array[MeshInstance3D] = []
var _road_cells := {}  # blocked cells that only a road blocks


var _frames := BuildFrameBudget.new()
var _tie_up_piers := {}  # town id -> TieUpPier node
# Card picks by the edge, kept apart from `rng` so the rest of the woods don't reshuffle.
var _edge_rng := RandomNumberGenerator.new()
var _forest_noise := FastNoiseLite.new()
var _pasture_noise := FastNoiseLite.new()
## Terminals not open yet: town id -> [hidden node, its lights (MeshInstance3D)].
var _sites := {}
var _highest_tree_crown := -INF
var _blocked := {}
var _nav_aid_scenes: Dictionary[String, PackedScene] = {}


func _init(m: MapData, t: Terrain, nav_aids: Dictionary[String, PackedScene] = {}) -> void:
	_nav_aid_scenes = nav_aids
	map = m
	terrain = t
	rng.seed = m.map_seed * 31 + 7


## Construct engine resources on the main thread. With a frame signal the build
## yields between batches and returns null if the loading scene exits.
func build(frame: Signal = Signal()) -> Node3D:
	_frames.start(frame)
	root = Node3D.new()
	root.name = "World"
	progress_range.emit(0.0, TERRAIN_START)
	# Towns grade their lots before terrain tiles read the heights.
	for part: Callable in [
		_build_water,
		_build_terminals,
		_build_marinas,
		_build_airstrips,
		_build_quays,
		_build_coast_guard,
		_build_roads,
		_build_towns,
		_build_radio_towers,
		_build_terrain,
		_build_lighthouses,
		_build_nav_aids,
		_build_haul_outs,
		_build_vegetation,
		_build_shore_rocks,
		_build_route_overlay,
		_clear_grass_where_blocked
	]:
		if not await _frames.can_continue():
			break
		await part.call()
	_frames.finish()
	if _frames.cancelled:
		root.free()
		root = null
		for gmi in _lane_glows:
			gmi.free()  # (not yet under the night lights)
		_lane_glows.clear()
		return null
	night_lights = _add_mesh(glows.commit(), "NightLights", false)
	night_lights.visible = false
	# Street lamps' light follows the day too, and each street's shows with it.
	for gmi in _lane_glows:
		night_lights.add_child(gmi)
	_lane_glows.clear()
	# Hidden sites' lights hang under the night lights, so they follow the day.
	for id in _sites:
		var site_glows: GlowBuilder = _sites[id][1]
		var mi := MeshInstance3D.new()
		mi.name = map.towns[id].name + " Lights"
		mi.mesh = site_glows.commit() if not site_glows.is_empty() else null
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		night_lights.add_child(mi)
		_sites[id][1] = mi
	return root


## Shows the terminal built hidden at `town`'s dock site, now it has opened.
func show_terminal(town: MapData.Town) -> void:
	if not _sites.has(town.id):
		return
	for node: Node3D in _sites[town.id]:
		node.visible = true
	_sites.erase(town.id)


## Builds slip `i` of `town`'s terminal, bought in play (stage 5), into the world
## as it opens: its pier (or a tie-up's catwalk), lift, lights and buoys, and for a
## working slip beyond the lot, a forecourt for cars to reach it. Nothing else moves.
func build_bought_slip(town: MapData.Town, i: int) -> void:
	var saved := glows
	glows = GlowBuilder.new()
	var mb := MeshBuilder.new()
	mb.xform = town.terminal_xform()
	glows.xform = mb.xform
	var v := town.slip_offset(i)
	if town.slips[i].tie_up:
		if TieUpPier.available():
			_rebuild_tie_up_pier(town, mb)
		else:
			_build_tie_up(mb, town, i)
	else:
		_build_slip(mb, town, v)
		mb.xform = town.lot_xform()
		_forecourt(mb, town.lot_half_width, v)
	if not mb.is_empty():
		_add_mesh(mb.commit(), "%s Slip %d" % [town.name, i])
	if not glows.is_empty() and night_lights:
		var mi := MeshInstance3D.new()
		mi.name = "%s Slip %d Lights" % [town.name, i]
		mi.mesh = glows.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		night_lights.add_child(mi)
	glows = saved


func _rebuild_tie_up_pier(town: MapData.Town, mb: MeshBuilder) -> void:
	var old: TieUpPier = _tie_up_piers.get(town.id)
	var existing_rows: Array[float] = []
	if is_instance_valid(old):
		existing_rows = old.rows
		old.get_parent().remove_child(old)
		old.queue_free()
		_tie_up_piers.erase(town.id)
	var centres: Array[float] = []
	for i in town.tie_ups():
		centres.append(town.slip_offset(i))
	if centres.is_empty():
		return
	centres.sort()
	var pier := TieUpPier.new(centres, town)
	pier.name = town.name + " Tie-up Pier"
	root.add_child(pier)
	pier.transform = town.terminal_xform()
	_tie_up_piers[town.id] = pier
	# Purchased slips retain their centres. Existing rows keep their navigation
	# lantern and eagle lookout when a neighbouring berth extends this pier.
	for v in pier.rows:
		if existing_rows.has(v):
			continue
		var lookout := TieUpPier.SMALL_CAP + Vector3.RIGHT * v
		eagle_perches.append(Eagles.Perch.new(mb.xform * lookout, Eagles.Kind.DOLPHIN))
		var cap := TieUpPier.LARGE_CAP + Vector3.RIGHT * v
		var mark := Models.slip_mark(v in pier.port_rows)
		Models.add_cage_lantern(mb, cap, mark, Models.DOLPHIN_LANTERN)
		_add_dolphin_glow(glows, cap, mark)


## Paving along the front of the lot out to a slip at `v` beyond its edge (`hw`),
## where cars cross from the lanes to the pier and back.
func _forecourt(mb: MeshBuilder, hw: float, v: float) -> void:
	var reach := absf(v) + 7.5 - hw
	if reach <= 0.0:
		return
	var mid := signf(v) * (hw + reach * 0.5)
	var u0 := Layout.LANE_HEAD + 1.5
	var u1 := Layout.LOT_FRONT + 1.2
	mb.box(Vector3(mid, Layout.LOT_Y - 0.9, (u0 + u1) * 0.5), Vector3(reach + 0.6, 1.8, u1 - u0), ASPHALT)
	mb.box(Vector3(mid, Layout.LOT_Y - 1.35, (u0 + u1) * 0.5), Vector3(reach + 2.4, 2.4, u1 - u0 + 1.8), CONCRETE)


func cancel_build() -> void:
	_frames.cancel()


func _add_mesh(mesh: Mesh, node_name: String, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = node_name
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


## Instances are split into MULTIMESH_TILE-sized tiles, one MultiMesh each, so the
## camera and every shadow cascade can cull the ones out of view (a single MultiMesh
## covering the map is drawn whole, everywhere).
## Trees shared out among TreeModel.variants by where they stand, one set of tiles
## per variant.
func _forest(variants: Array, xforms: Array[Transform3D], colors: Array[Color], node_name: String) -> void:
	if _frames.cancelled:
		return
	var xs: Array = []
	var cs: Array = []
	for v in variants:
		xs.append([] as Array[Transform3D])
		cs.append([] as Array[Color])
	for i in xforms.size():
		var v := TreeModel.variant_at(xforms[i].origin, variants.size())
		xs[v].append(xforms[i])
		cs[v].append(colors[i])
	for v in variants.size():
		await _multimesh(variants[v][0], xs[v], cs[v], "%s%d" % [node_name, v], variants[v])


## Instances batched in tiles for culling. With a tree `variant` (TreeModel.variants),
## each tile draws its levels of detail at their distances (TreeLod.lod_levels).
func _multimesh(mesh: Mesh, xforms: Array[Transform3D], colors: Array[Color], node_name: String, variant: Array = []) -> void:
	if _frames.cancelled or xforms.is_empty():
		return
	var tiles := {}
	for i in xforms.size():
		var o := xforms[i].origin
		var key := Vector2i(floori(o.x / MULTIMESH_TILE), floori(o.z / MULTIMESH_TILE))
		if not tiles.has(key):
			tiles[key] = []
		tiles[key].append(i)
	var group := Node3D.new()
	group.name = node_name
	root.add_child(group)
	var levels: Array = (
		TreeLod.lod_levels(variant) if not variant.is_empty() else [[mesh, 0.0, 0.0]]
	)
	for key: Vector2i in tiles:
		if not await _frames.can_continue():
			return
		var idx: Array = tiles[key]
		# Each level gets its own MultiMesh, filled afresh: duplicate() copies the
		# instance buffer, which the headless renderer hands back empty.
		var make := func(m: Mesh) -> MultiMesh:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = not colors.is_empty()
			mm.mesh = m
			mm.instance_count = idx.size()
			fill_multimesh(mm, xforms, colors, idx)
			return mm
		var base := "%s_%d_%d" % [node_name, key.x, key.y]
		for l in levels.size():
			var lv: Array = levels[l]
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = make.call(lv[0])
			TreeLod.dither_lod(
				mmi,
				lv[0],
				lv[1],
				lv[2],
				tile_slack(lv[0], idx, xforms),
				lv[3] if lv.size() > 3 else Vector3.ONE
			)
			mmi.name = base if l == 0 else "%s_lod%d" % [base, l]
			group.add_child(mmi)
			if not variant.is_empty() and (levels.size() > 1 or levels[0][0] != variant[0]):
				# Every level's shadow is cast by a shadow-only copy of the cheapest model:
				# nobody can tell them apart in a shadow, and they cost a fraction.
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if not variant.is_empty() and (levels.size() > 1 or levels[0][0] != variant[0]):
			var shade := MultiMeshInstance3D.new()
			shade.multimesh = make.call(TreeLod.shadow_mesh(variant))
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			# Far off, a tree's shadow is under a pixel but still costs a draw in every
			# cascade; the sandbox ends them where the shadow cascades end.
			shade.visibility_range_end = 1200.0
			shade.name = base + "_shadow"
			group.add_child(shade)
			tree_shadows.append(shade)



## How far from the middle of a tile's bounds (which its visibility range is measured
## from) any of its trees stands.
## Fills `mm` (instance_count already set) with xforms[idx[j]] (and colors[idx[j]]
## when it uses colours) in one buffer upload rather than a renderer call per
## instance: from the loading screen's worker thread each of those calls syncs
## with the renderer.
static func fill_multimesh(mm: MultiMesh, xforms: Array[Transform3D], colors: Array[Color], idx: Array) -> void:
	var stride := 16 if mm.use_colors else 12
	var buf := PackedFloat32Array()
	buf.resize(idx.size() * stride)
	for j in idx.size():
		var t: Transform3D = xforms[idx[j]]
		var o := j * stride
		buf[o] = t.basis.x.x; buf[o + 1] = t.basis.y.x; buf[o + 2] = t.basis.z.x; buf[o + 3] = t.origin.x
		buf[o + 4] = t.basis.x.y; buf[o + 5] = t.basis.y.y; buf[o + 6] = t.basis.z.y; buf[o + 7] = t.origin.y
		buf[o + 8] = t.basis.x.z; buf[o + 9] = t.basis.y.z; buf[o + 10] = t.basis.z.z; buf[o + 11] = t.origin.z
		if mm.use_colors:
			var c: Color = colors[idx[j]]
			buf[o + 12] = c.r; buf[o + 13] = c.g; buf[o + 14] = c.b; buf[o + 15] = c.a
	mm.buffer = buf


## Bounds are worked out here rather than asked of the MultiMesh: get_aabb() waits
## on the renderer, a frame at a time when called from a worker thread.
static func tile_slack(mesh: Mesh, idx: Array, xforms: Array[Transform3D]) -> float:
	var local := mesh.get_aabb()
	var box := xforms[idx[0]] * local
	for i: int in idx:
		box = box.merge(xforms[i] * local)
	var c := box.get_center()
	var r := 0.0
	for i: int in idx:
		r = maxf(r, xforms[i].origin.distance_to(c))
	return r

# --- Blocking grid so props don't overlap roads, lots and houses -------------------

func _block(p: Vector3, radius: float) -> void:
	var r := ceili(radius / 6.0)
	var cx := floori(p.x / 6.0)
	var cz := floori(p.z / 6.0)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			_blocked[Vector2i(cx + dx, cz + dz)] = true
			_road_cells.erase(Vector2i(cx + dx, cz + dz))


## Mount slip glows on the fitted caps and move them when the slip is refitted.
func add_slip_guide_lights(guide: SlipGuides) -> void:
	guide.fitted.connect(_build_slip_guide_lights.bind(guide))
	if not guide.outer_caps.is_empty():
		_build_slip_guide_lights(guide)


func _build_slip_guide_lights(guide: SlipGuides) -> void:
	var glows := GlowBuilder.new()
	glows.xform = guide.slip_to_world
	for i in guide.outer_caps.size():
		_add_dolphin_glow(glows, guide.outer_caps[i], Models.slip_mark(i == 0))
	var lights := guide.get_node_or_null(^"Lights") as MeshInstance3D
	if not lights:
		lights = MeshInstance3D.new()
		lights.name = "Lights"
		lights.material_override = GlowBuilder.material()
		lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lights.top_level = true  # GlowBuilder already positioned the vertices in world space.
		lights.layers = NightLights.LAYER
		guide.add_child(lights)
	lights.mesh = glows.commit()


func _add_dolphin_glow(glows: GlowBuilder, cap: Vector3, mark: Color) -> void:
	glows.glow(Models.cage_lantern_glow_at(cap, Models.DOLPHIN_LANTERN), mark, 0.42, 3.5, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)


## Fitted slip guides have room for three gulls across each deck. Only the inner
## dolphins have space for an eagle. The outer ones carry the slip lanterns.
func add_slip_perches(guide: SlipGuides) -> void:
	for cap in guide.inner_caps:
		_add_slip_gull_perches(guide.slip_to_world, cap)
		eagle_perches.append(Eagles.Perch.new(guide.slip_to_world * cap, Eagles.Kind.DOLPHIN))
	for cap in guide.outer_caps:
		_add_slip_gull_perches(guide.slip_to_world, cap)


func _add_slip_gull_perches(slip_to_world: Transform3D, cap: Vector3) -> void:
	for k in 3:
		var seat := slip_to_world * (cap + Vector3(0, 0, (k - 1) * 1.6))
		gull_perches.append(Seagulls.Perch.new(seat, seat, 0.0, Seagulls.Kind.DOLPHIN))


## A perch along a → b, `spread` either side of it (see Seagulls.Perch).
## None on a terminal not open yet (it's hidden).
func _perch(a: Vector3, b: Vector3, spread: float, kind: int) -> void:
	if root.visible:
		gull_perches.append(Seagulls.Perch.new(a, b, spread, kind))


## Road cells block trees and grid lots like anything else, but street-front lots
## (which face the road) only check for blockers that aren't roads.
func _block_road(p: Vector3, radius: float) -> void:
	var r := ceili(radius / 6.0)
	var cx := floori(p.x / 6.0)
	var cz := floori(p.z / 6.0)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := Vector2i(cx + dx, cz + dz)
			if not _blocked.has(c):
				_road_cells[c] = true
			_blocked[c] = true


func _is_blocked_off_road(x: float, z: float) -> bool:
	var c := Vector2i(floori(x / 6.0), floori(z / 6.0))
	return _blocked.has(c) and not _road_cells.has(c)


func _is_blocked(x: float, z: float) -> bool:
	return _blocked.has(Vector2i(floori(x / 6.0), floori(z / 6.0)))


static func _hash(x: float, z: float) -> float:
	return fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0)


# --- Terrain ------------------------------------------------------------------------

func _build_terrain() -> void:
	_setup_cover()
	var mat := ShaderMaterial.new()
	mat.shader = load(TERRAIN_SHADER)
	terrain_material = mat
	var n := terrain.n
	if scenery and scenery.terrain_key != OpeningScenery.terrain_signature(terrain):
		scenery = null
	# Append complete strips in row order. Live rows need writable pixel storage.
	ground_rgba.resize(0 if scenery else (n + 1) * (n + 1) * 4)
	for tj in range(0, n, TERRAIN_TILE):
		progress_range.emit(
			lerpf(TERRAIN_START, VEGETATION_START, float(tj) / n),
			lerpf(TERRAIN_START, VEGETATION_START, float(mini(tj + TERRAIN_TILE, n)) / n)
		)
		var row := tj / TERRAIN_TILE
		var end := mini(tj + TERRAIN_TILE, n)
		var end_byte := (end + 1) * (n + 1) * 4
		var cached: TerrainMeshRow
		if scenery and ResourceLoader.exists(OpeningScenery.row_path(row)):
			cached = load(OpeningScenery.row_path(row)) as TerrainMeshRow
		if (
			cached
			and cached.meshes.size() == ceili(float(n) / TERRAIN_TILE)
			and cached.ground.size() == end_byte - tj * (n + 1) * 4
		):
			ground_rgba.resize(tj * (n + 1) * 4)
			ground_rgba.append_array(cached.ground)
			for col in cached.meshes.size():
				if not await _frames.can_continue():
					return
				if cached.meshes[col]:
					var node := _add_mesh(cached.meshes[col], "Terrain_%d_%d" % [col, row])
					node.material_override = terrain_material
			continue
		# A live tile also paints the first vertex row of the following strip.
		if scenery:
			ground_rgba.resize(end_byte)
		for ti in range(0, n, TERRAIN_TILE):
			if not await _frames.can_continue():
				return
			_terrain_tile_node(ti / TERRAIN_TILE, tj / TERRAIN_TILE)

	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2.ONE * (Mainland.FAR * 2.0 + 3000.0)
	var floor_mat := StandardMaterial3D.new()
	# This deep floor continues beyond the terrain tiles, below the shadow fade.
	floor_mat.disable_receive_shadows = true
	floor_mat.albedo_color = Color(0.4, 0.45, 0.36)
	floor_mesh.material = floor_mat
	var fl := _add_mesh(floor_mesh, "SeaFloor", false)
	fl.position.y = -16.05


## Builds the terrain tiles again over `rect` (grid vertex indices), after the
## editor re-stamps an island, and the water's seabed with them.
func rebuild_terrain(rect: Rect2i) -> void:
	var g := rect.grow(1)
	for tj in range(maxi(g.position.y, 0) / TERRAIN_TILE, mini(g.end.y, terrain.n - 1) / TERRAIN_TILE + 1):
		for ti in range(maxi(g.position.x, 0) / TERRAIN_TILE, mini(g.end.x, terrain.n - 1) / TERRAIN_TILE + 1):
			var old := root.get_node_or_null("Terrain_%d_%d" % [ti, tj])
			if old:
				root.remove_child(old)
				old.queue_free()
			_terrain_tile_node(ti, tj)
	(water_material.get_shader_parameter("seabed_height") as ImageTexture).update(_seabed_image())


func _terrain_tile_node(ti: int, tj: int) -> void:
	var n := terrain.n
	var i0 := ti * TERRAIN_TILE
	var j0 := tj * TERRAIN_TILE
	var mesh := _terrain_tile(i0, j0, mini(i0 + TERRAIN_TILE, n), mini(j0 + TERRAIN_TILE, n))
	if mesh:
		mesh.surface_set_material(0, terrain_material)
		_add_mesh(mesh, "Terrain_%d_%d" % [ti, tj])


func _seabed_image() -> Image:
	return Image.create_from_data(terrain.n + 1, terrain.n + 1, false, Image.FORMAT_RF, terrain.h_grid.to_byte_array())


## One tile of the terrain grid, cells [i0, i1) x [j0, j1): shared vertices with
## smooth normals and their own colours (the terrain shader adds the facets back),
## split on the same alternating diagonals as Terrain.height_at. Null if it's all
## deep water.
func _terrain_tile(i0: int, j0: int, i1: int, j1: int) -> ArrayMesh:
	var n := terrain.n
	var vn := n + 1
	var hs := terrain.half_size
	var c := Terrain.CELL
	var h := terrain.h_grid
	var w := i1 - i0 + 1
	var local := PackedInt32Array()
	local.resize(w * (j1 - j0 + 1))
	local.fill(-1)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	var q := PackedInt32Array([0, 0, 0, 0])  # 00, 10, 01, 11
	for j in range(j0, j1):
		for i in range(i0, i1):
			var k := j * vn + i
			if maxf(maxf(h[k], h[k + 1]), maxf(h[k + vn], h[k + vn + 1])) < -15.6:
				continue
			for corner in 4:
				var ci := i + (corner & 1)
				var cj := j + (corner >> 1)
				var li := (cj - j0) * w + (ci - i0)
				if local[li] < 0:
					local[li] = verts.size()
					var y := h[cj * vn + ci]
					var x := -hs + ci * c
					var z := -hs + cj * c
					verts.append(Vector3(x, y, z))
					var nrm := Vector3(h[cj * vn + maxi(ci - 1, 0)] - h[cj * vn + mini(ci + 1, n)], 2.0 * c,
						h[maxi(cj - 1, 0) * vn + ci] - h[mini(cj + 1, n) * vn + ci]).normalized()
					normals.append(nrm)
					var col := ground_color(y, nrm.y, x, z)
					colors.append(col)
					_record_ground(cj * vn + ci, col, y, nrm.y, x, z)
				q[corner] = local[li]
			idx.append(q[0])
			idx.append(q[1])
			if (i + j) % 2 == 0:
				idx.append(q[3])
				idx.append(q[0])
			else:
				idx.append(q[2])
				idx.append(q[1])
			idx.append(q[3])
			idx.append(q[2])
	if idx.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var sarr := []
	sarr.resize(Mesh.ARRAY_MAX)
	sarr[Mesh.ARRAY_VERTEX] = verts
	sarr[Mesh.ARRAY_INDEX] = idx
	var shadow := ArrayMesh.new()
	shadow.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sarr)
	mesh.shadow_mesh = shadow
	return mesh


func _record_ground(k: int, col: Color, h: float, ny: float, x: float, z: float) -> void:
	var o := k * 4
	ground_rgba[o] = col.r8
	ground_rgba[o + 1] = col.g8
	ground_rgba[o + 2] = col.b8
	# Grass on gentle ground above the beach, thinning into the edge's woods.
	var g := smoothstep(3.9, 5.2, h) * smoothstep(0.72, 0.8, ny) * (1.0 - _edge_wood(x, z))
	ground_rgba[o + 3] = roundi(g * 255.0)


## No grass through roads, lots, houses, quays and the like.
func _clear_grass_where_blocked() -> void:
	var vn := terrain.n + 1
	var hs := terrain.half_size
	var c := Terrain.CELL
	for key: Vector2i in _blocked:
		var i0 := maxi(floori((key.x * 6.0 - 1.5 + hs) / c), 0)
		var i1 := mini(ceili(((key.x + 1) * 6.0 + 1.5 + hs) / c), vn - 1)
		var j0 := maxi(floori((key.y * 6.0 - 1.5 + hs) / c), 0)
		var j1 := mini(ceili(((key.y + 1) * 6.0 + 1.5 + hs) / c), vn - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				ground_rgba[(j * vn + i) * 4 + 3] = 0


func ground_image() -> Image:
	var vn := terrain.n + 1
	return Image.create_from_data(vn, vn, false, Image.FORMAT_RGBA8, ground_rgba)


## The islands' ground colour (the Backdrop blends the mainland's edge into it too).
func ground_color(h: float, ny: float, x: float, z: float) -> Color:
	var r := _hash(x, z)
	var col: Color
	if h < -0.9:
		col = Color(0.66, 0.63, 0.47).darkened(clampf(-h * 0.023333, 0.0, 0.45))
	elif ny < 0.72:
		col = Color(0.5, 0.43, 0.42).lerp(Color(0.63, 0.54, 0.49), r)
	elif h < 3.45:
		col = Color(0.8, 0.73, 0.54)
	else:
		var g := clampf((h - 3.6) / 60.0, 0.0, 1.0)
		col = Color(0.52, 0.6, 0.25).lerp(Color(0.33, 0.46, 0.2), g)
		# Open fields read lighter and warmer than the woods' floor.
		var f := field_at(x, z)
		if f > 0.0:
			col = col.lerp(Color(0.68, 0.7, 0.36), f * 0.55 * (1.0 - g * 0.6))
		# Into the mainland's forest floor where its woods close up at the map's edge.
		var w := _edge_wood(x, z)
		if w > 0.0:
			col = col.lerp(Backdrop.FOREST.lerp(Backdrop.FOREST_LIGHT, r), w)
	return col.darkened(r * 0.08)


# --- Cover: forest and fields ------------------------------------------------------

func _setup_cover() -> void:
	_forest_noise.seed = map.map_seed + 5
	_edge_rng.seed = map.map_seed + 7
	_forest_noise.frequency = 0.0033333
	_pasture_noise.seed = map.map_seed + 6
	_pasture_noise.frequency = 0.0014
	_pasture_noise.fractal_octaves = 3


## How open the ground is at x, z: 0 under woods, 1 in the middle of a field. The
## island's `fields` sets how much of it is open (0.4: the old default).
func field_at(x: float, z: float) -> float:
	var id := terrain.island_at(x, z)
	var amount := map.islands[id].fields if id >= 0 else 0.4
	var t := lerpf(0.6, -0.5, amount)
	return smoothstep(t, t + 0.12, _pasture_noise.get_noise_2d(x, z)) * (1.0 - _edge_wood(x, z))


## 1 where the ground runs into the mainland's unbroken forest at the map's edge
## (on the channel's shores), easing to 0 a few hundred metres in: no fields or
## clearings there, so the woods carry on past the edge without a seam.
func _edge_wood(x: float, z: float) -> float:
	var v := absf(x) if terrain.mainland.axis == 1 else absf(z)
	return smoothstep(terrain.half_size - EDGE_WOOD, terrain.half_size - 40.0, v)


## The mainland's side of the channel that x, z lies on has no port: nothing there
## is played on, so it is all Backdrop (Mainland.port_side).
func backdrop_side(x: float, z: float) -> bool:
	return not terrain.mainland.has_port(x, z)


## Share of the woods at x, z drawn as the Backdrop's flat cards rather than
## modelled trees: 1 on a side with no port, and on a port's side easing from 0
## 0 at the map's edge to 1 EDGE_MIX / 2 outside it.
func card_share(x: float, z: float) -> float:
	var v := absf(x) if terrain.mainland.axis == 1 else absf(z)
	if backdrop_side(x, z):
		return 1.0 if v > terrain.half_size else 0.0
	return smoothstep(0.0, EDGE_MIX * 0.5, v - terrain.half_size)


## Chance of a tree on each 8.1 m step of gentle ground at x, z (height h), before
## towns thin it: the woods' patches, the island's `forest`, its open fields, and
## taller, thinner stands up on the hills. Past the map the Backdrop starts from it.
func tree_density(x: float, z: float, h: float) -> float:
	var density := (0.85 + _forest_noise.get_noise_2d(x, z) * 1.2) * forest_at(x, z)
	density *= 1.0 - field_at(x, z)
	density *= 1.0 - smoothstep(12.0, 36.0, h) * 0.45
	return lerpf(density, 0.7, _edge_wood(x, z))


## The island's woods density multiplier at x, z.
func forest_at(x: float, z: float) -> float:
	var id := terrain.island_at(x, z)
	return map.islands[id].forest if id >= 0 else 1.0


# --- Water --------------------------------------------------------------------------

func _build_water() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load(WATER_SHADER)
	# Float heights retain negative seabed elevations. The shader interpolates the
	# same triangles as Terrain, so shallow colours stay attached to the shore.
	mat.set_shader_parameter("seabed_height", ImageTexture.create_from_image(_seabed_image()))
	mat.set_shader_parameter("terrain_half_size", terrain.half_size)
	mat.set_shader_parameter("terrain_cell", Terrain.CELL)
	var inner := map.half_size + 300.0
	mat.set_shader_parameter("swell_extent", inner)
	water_material = mat
	if RenderingServer.get_rendering_device() != null:
		root.add_child(WindWaveCache.new(mat))
	var plane := PlaneMesh.new()
	plane.size = Vector2(inner * 2.0, inner * 2.0)
	plane.subdivide_width = 300
	plane.subdivide_depth = 300
	var water := _add_mesh(plane, "Water", false)
	water.material_override = mat

	# Flat ring out to the horizon around the detailed plane.
	var o := Mainland.FAR + 900.0
	var w := inner
	var mb := MeshBuilder.new()
	var col := Color.WHITE
	mb.quad(Vector3(-o, 0, -o), Vector3(o, 0, -o), Vector3(o, 0, -w), Vector3(-o, 0, -w), col, Vector3.UP)
	mb.quad(Vector3(-o, 0, w), Vector3(o, 0, w), Vector3(o, 0, o), Vector3(-o, 0, o), col, Vector3.UP)
	mb.quad(Vector3(-o, 0, -w), Vector3(-w, 0, -w), Vector3(-w, 0, w), Vector3(-o, 0, w), col, Vector3.UP)
	mb.quad(Vector3(w, 0, -w), Vector3(o, 0, -w), Vector3(o, 0, w), Vector3(w, 0, w), col, Vector3.UP)
	var ring := _add_mesh(mb.commit(), "WaterRing", false)
	ring.material_override = mat


# --- Terminals ----------------------------------------------------------------------

## Every dock site's terminal is built with the map (TID-319). One the company
## doesn't own yet is built into its own hidden node, its lights hidden under
## the night lights, so buying it only has to show them (show_terminal).
func _build_terminals() -> void:
	var main_root := root
	var main_glows := glows
	for isl in map.towns:
		if not await _frames.can_continue():
			return
		if not isl.has_dock:
			continue
		var site: Node3D = null
		if not isl.built:
			site = Node3D.new()
			site.name = isl.name + " Terminal (site)"
			site.visible = false
			main_root.add_child(site)
			root = site
			glows = GlowBuilder.new()
		_terminal_for(isl)
		if site:
			_sites[isl.id] = [site, glows]
		root = main_root
		glows = main_glows


func _terminal_for(isl: MapData.Town) -> void:
	var mb := MeshBuilder.new()
	# The lot and everything on it in the lot's frame (raised and set back behind
	# the trestle); the slips in the terminal's.
	mb.xform = isl.lot_xform()
	glows.xform = mb.xform
	var hw := isl.lot_half_width
	var ly := Layout.LOT_Y
	var mid_u := (Layout.LOT_FRONT + Layout.LOT_BACK) * 0.5
	_build_lot_foundation(mb, hw)
	var open := Layout.open_lanes(hw, isl.open_lanes)
	if isl.open_lanes > 0:
		# Only the lanes in use are paved; the rest of the site is graded gravel.
		mb.box(Vector3(0, ly - 0.95, mid_u), Vector3(hw * 2.0, 1.8, Layout.LOT_LENGTH), PavingCrew.GRAVEL.darkened(0.1))
		var lo := minf(open.front() - Layout.LANE_WIDTH * 0.5, -Layout.EXIT_CLEAR + Layout.LANE_WIDTH * 0.5)
		var hi := maxf(open.back() + Layout.LANE_WIDTH * 0.5, Layout.EXIT_CLEAR - Layout.LANE_WIDTH * 0.5)
		mb.box(Vector3((lo + hi) * 0.5, ly - 0.9, mid_u), Vector3(hi - lo, 1.8, Layout.LOT_LENGTH), ASPHALT)
	else:
		mb.box(Vector3(0, ly - 0.9, mid_u), Vector3(hw * 2.0, 1.8, Layout.LOT_LENGTH), ASPHALT)

	# Lane markings
	var mark_len := Layout.LANE_HEAD - (Layout.LOT_BACK + 7.5) + 3.0
	var mark_u := (Layout.LANE_HEAD + 3.0 + Layout.LOT_BACK + 7.5) * 0.5
	var marked: Array[float] = open
	if isl.open_lanes == 0:
		marked = []
		for lane_set in Layout.lane_positions(hw, maxi(isl.route_ids().size(), 1)):
			for v in lane_set:
				marked.append(v)
	for v in marked:
		for side: float in [-3.6, 3.6]:
			mb.box(Vector3(v + side, ly + 0.03, mark_u), Vector3(0.36, 0.06, mark_len), LINE_WHITE)
	var u := Layout.LOT_BACK + 4.5
	while u < Layout.LOT_FRONT - 3.0:
		mb.box(Vector3(0, ly + 0.03, u), Vector3(0.42, 0.06, 3.6), LINE_YELLOW)
		u += 7.2

	if SlipModel.authored_trestle:
		_lot_edge(mb, isl)
	mb.xform = isl.terminal_xform()
	glows.xform = mb.xform
	var timber_pier := not isl.tie_ups().is_empty() and TieUpPier.available()
	for i in isl.slips.size():
		if not isl.slips[i].tie_up:
			_build_slip(mb, isl, isl.slip_offset(i))
		elif not timber_pier:
			_build_tie_up(mb, isl, i)
	if timber_pier:
		_rebuild_tie_up_pier(isl, mb)
	mb.xform = isl.lot_xform()
	glows.xform = mb.xform

	# The entry porch faces the holding lanes. The gulls sit along the hall ridge.
	var bv := hw + 15.0
	var hall := _terminal_model(preload("res://assets/models/ferry_passenger_terminal.glb"),
		mb.xform.translated_local(Vector3(bv, ly, -36)))
	_perch(hall.transform * Vector3(1, 10.59, -8.0),
		hall.transform * Vector3(1, 10.59, 14.5), 0.0, Seagulls.Kind.ROOF)
	glows.pool(Vector3(bv - 11, ly + 0.15, -34), GlowBuilder.WARM, 13.5, 0.3)

	var tu := Layout.TICKET_U
	var plaza_y := ly
	if isl.road_main_a.size() >= 2:
		var near := mb.xform.affine_inverse() * isl.road_main_a[0]
		for i in range(1, isl.road_main_a.size()):
			var far := mb.xform.affine_inverse() * isl.road_main_a[i]
			if far.z <= tu:
				plaza_y = remap(tu, near.z, far.z, near.y, far.y)
				break
			near = far
	_terminal_model(preload("res://assets/models/ferry_ticket_plaza.glb"),
		mb.xform.translated_local(Vector3(0, plaza_y, tu)))
	for v: float in Layout.TICKET_LANES:
		mb.box(Vector3(v, plaza_y + 6.12, tu), Vector3(1.6, 0.12, 1.2), Models.lamp_glass(GlowBuilder.LED))
		glows.glow(Vector3(v, plaza_y + 6.0, tu), GlowBuilder.LED, 0.48, 4.0, false, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
	glows.pool(Vector3(-6, plaza_y + 0.15, tu), GlowBuilder.SODIUM, 16.5, 0.3)

	# Light poles
	for v: float in [-hw + 1.2, hw - 1.2]:
		for pu: float in [Layout.LOT_FRONT - 3.0, Layout.LOT_BACK + 3.0]:
			mb.box(Vector3(v, ly + 7.5, pu), Vector3(0.54, 15.0, 0.54), Color(0.35, 0.36, 0.38))
			mb.box(Vector3(v, ly + 15.0, pu), Vector3(1.8, 0.54, 1.8), Color(0.95, 0.95, 0.8))
			mb.box(Vector3(v, ly + 14.61, pu), Vector3(1.44, 0.24, 1.44), Models.lamp_glass(GlowBuilder.SODIUM))
			glows.glow(Vector3(v, ly + 14.55, pu), GlowBuilder.SODIUM, 0.9, 6.0, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
			glows.pool(Vector3(v * 0.7, ly + 0.15, pu), GlowBuilder.SODIUM, 24.0, 0.22)
			var top := mb.xform * Vector3(v, ly + 15.27, pu)
			_perch(top, top, 0.0, Seagulls.Kind.LAMP)

	_add_mesh(mb.commit(), isl.name + " Terminal")

	# Keep trees and houses off the lot, piers and building, and off the shore either
	# side where more slips may be bought (Terminal.new_slip_v).
	var t := isl.lateral()
	var spare := (Terminal.MAX_WORKING_SLIPS + Terminal.MAX_TIE_UPS - 1) * Layout.SLIP_SPACING + 12.0
	var bu := Layout.LOT_BACK - isl.lot_shift() - 18.0
	while bu < Layout.PIER_END:
		var bvv := -hw - 9.0
		var far := hw + 36.0
		if bu > Layout.LANE_HEAD:
			bvv = minf(bvv, -spare)
			far = maxf(far, spare)
		while bvv < far:
			_block(isl.shore + isl.dock_dir * bu + t * bvv, 3.0)
			bvv += 4.5
		bu += 4.5


func _terminal_model(scene: PackedScene, pose: Transform3D) -> Node3D:
	var model: Node3D = scene.instantiate()
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for surface in part.mesh.get_surface_count():
			var material := part.mesh.surface_get_material(surface)
			if material.resource_name.ends_with("glazing"):
				part.set_surface_override_material(surface, Models.vc_material())
	root.add_child(model)
	model.transform = pose
	return model


func _build_slip(mb: MeshBuilder, isl: MapData.Town, v: float) -> void:
	var ly := Layout.LOT_Y
	var pe := Layout.PIER_END
	# With the mid-poly slip a trestle runs out from the lot to the transfer span's hinge
	# (the span, apron and counterweights are SlipRampView's, the towers are scenery here).
	var mid := SlipModel.authored_span
	var deck_end := Layout.RAMP_HINGE_U if mid else pe
	if SlipModel.authored_trestle:
		_build_trestle(mb, isl, v)
	else:
		_build_plain_trestle(mb, isl, v, deck_end, mid)
	# Tower lateral offset (the eagles sit over it) and how far the header's top runs.
	var tower_x := 8.7
	var beam_x := 8.7
	if mid:
		if not SlipModel.authored_trestle:
			# The hinge bent: a concrete cap on piles carrying the span's hinge pin.
			mb.box(Vector3(v, ly - 1.9, deck_end), Vector3(15.6, 1.4, 1.5), CONCRETE)
			for side: float in [-6.0, -2.0, 2.0, 6.0]:
				mb.box(
					Vector3(v + side, -4.5, deck_end),
					Vector3(1.0, 9.0, 1.0),
					CONCRETE.darkened(0.2)
				)
		Models._append_part(
			mb,
			SlipModel.span_part("towers"),
			mb.xform * Transform3D(Basis.IDENTITY, Vector3(v, 0, 0))
		)
		tower_x = SlipRampView.TOWER_X
		beam_x = 8.0
	else:
		mb.box(Vector3(v, ly - 0.36, pe - 4.5), Vector3(15.6, 1.08, 9.0), Color(0.4, 0.42, 0.45))
		for side: float in [-8.7, 8.7]:
			mb.box(Vector3(v + side, 8.4, pe - 3.0), Vector3(1.5, 16.8, 1.5), Models.WSF_GREEN)
		mb.box(Vector3(v, 16.2, pe - 3.0), Vector3(18.9, 1.5, 1.5), Models.WSF_GREEN)
	# Steady red 360° light on top of the lift, for ferries lining up at night.
	var top := Vector3(v, 16.95, pe - 3.0)
	Models.add_cage_lantern(mb, top, GlowBuilder.RED, LIFT_LANTERN)
	glows.glow(Models.cage_lantern_glow_at(top, LIFT_LANTERN), GlowBuilder.RED, 0.6, 7.0, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
	# Along the lift's cross beam, either side of the lantern.
	for side: float in [-1.0, 1.0]:
		_perch(mb.xform * Vector3(v + side * 1.35, 16.95, pe - 3.0), mb.xform * Vector3(v + side * beam_x, 16.95, pe - 3.0),
			0.0, Seagulls.Kind.LIFT)
		# An eagle on top of each tower.
		eagle_perches.append(Eagles.Perch.new(mb.xform * Vector3(v + side * tower_x, 16.95, pe - 3.0), Eagles.Kind.LIFT))
	for side: float in [-1.0, 1.0]:
		var mark := Models.slip_mark(side < 0)
		# The modelled wing walls and dolphins are the slip's own live part (SlipGuides).
		if not SlipModel.authored_guides:
			var ww: Array = Layout.WING_WALL
			for k in ww.size() - 1:
				var w0: Vector2 = ww[k]
				var w1: Vector2 = ww[k + 1]
				_wing_wall(mb, Vector2(w0.x, v + side * w0.y), Vector2(w1.x, v + side * w1.y), side)
			var inner := Layout.DOLPHIN_INNER
			var inner_cap := _dolphin(mb, Vector3(v + side * inner.y, 0, inner.x), inner.z, 6)
			# (The outer ones' lanterns leave no room for an eagle.)
			eagle_perches.append(Eagles.Perch.new(mb.xform * inner_cap, Eagles.Kind.DOLPHIN))
			# The outer dolphins carry the slip's lanterns.
			var outer := Layout.DOLPHIN_OUTER
			var cap := _dolphin(mb, Vector3(v + side * outer.y, 0, outer.x), outer.z, 8)
			Models.add_cage_lantern(mb, cap, mark, Models.DOLPHIN_LANTERN)
			_add_dolphin_glow(glows, cap, mark)
		# Channel buoy, flashing.
		var buoy := Vector3(v + side * 25.5, 0.0, Layout.CHANNEL_BUOY_U)
		var phase := Models.blink_phase_at(mb.xform * buoy)
		var glow_at := _buoy_model(
			mb.xform, buoy, side < 0, "%s Buoy %d %s" % [isl.name, int(v), "G" if side < 0 else "R"]
		)
		if glow_at == Vector3.INF:
			Models.add_buoy(
				mb, buoy, Color(0.2, 0.55, 0.3) if side < 0 else Color(0.8, 0.2, 0.15), mark, phase
			)
			glow_at = Models.buoy_glow_at(buoy)
		glows.glow(
			glow_at, mark, 0.66, 7.0, true, Models.blink_of(phase), Vector3.ZERO, Models.LAMP_ON_AT
		)
		# A caged lamp on the inside of each lift tower, lighting the ramp.
		var lamp := Vector3(v + side * 7.95, 13.8, pe - 3.0)
		var out := Vector3(-side, 0, 0)
		Models.add_bulkhead_lamp(mb, lamp, out, GlowBuilder.WARM, LIFT_LAMP)
		glows.glow(Models.bulkhead_glow_at(lamp, out, LIFT_LAMP), GlowBuilder.WARM,
			Models.bulkhead_glow_size(LIFT_LAMP), 5.0, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
	glows.pool(Vector3(v, ly + 0.15, pe - 9.0), GlowBuilder.SODIUM, 10.5, 0.3)


## Places the modelled can (port, green) or nun (starboard, red) buoy at `base` in
## the frame `xf`, and returns where its lantern's glow goes in that frame, or
## Vector3.INF if the model isn't there (the caller draws the plain one).
func _buoy_model(xf: Transform3D, base: Vector3, port: bool, node_name: String) -> Vector3:
	return _nav_aid(BUOY_PORT_GLB if port else BUOY_STARBOARD_GLB, xf, base, 0.0, node_name)


## Load the opening's six navigation models while the generation worker is active.
## Instances are created on the main thread during world construction.
static func prepare_nav_aids(scenes: Dictionary[String, PackedScene], cancelled: Callable) -> void:
	for path: String in [
		BUOY_PORT_GLB, BUOY_STARBOARD_GLB, SPAR_GLB, BELL_GLB, MARKER_PORT_GLB, MARKER_STARBOARD_GLB
	]:
		if cancelled.call():
			return
		_nav_aid_scene(path, scenes)


static func _nav_aid_scene(path: String, scenes: Dictionary[String, PackedScene]) -> PackedScene:
	if not scenes.has(path) and ResourceLoader.exists(path):
		scenes[path] = load(path) as PackedScene
	return scenes.get(path)


## Instances the nav-aid model at `path` at `base` (turned by `yaw`) in the frame
## `xf`; returns its lantern's glow point in that frame, or Vector3.INF if missing.
func _nav_aid(
	path: String, xf: Transform3D, base: Vector3, yaw: float, node_name: String
) -> Vector3:
	if root == null:
		return Vector3.INF
	var scene := _nav_aid_scene(path, _nav_aid_scenes)
	if not scene:
		return Vector3.INF
	var aid := scene.instantiate() as Node3D
	aid.name = node_name
	root.add_child(aid)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * BUOY_SCALE)
	aid.transform = xf * Transform3D(b, base)
	var beacon := aid.find_child("BeaconLight", true, false) as Node3D
	var lamp := beacon.position if beacon else Vector3(0, 2.9, 0)
	return base + b * (lamp + Vector3(0, 0.35, 0))


## Open-water marks: a hazard spar off the shoal edge of most islands, a bell
## buoy out in deep water off each inhabited one, and a pair of channel markers
## further out on each terminal's approach. All flash at night.
func _build_nav_aids() -> void:
	glows.xform = Transform3D.IDENTITY
	var n := 0
	for isl in map.islands:
		if not await _frames.can_continue():
			return
		if isl.is_mainland:
			continue
		var c := Vector3(isl.center.x, 0, isl.center.y)
		# Spar on the shoal's edge, bell further out in deep water.
		for kind in ["spar", "bell"]:
			if kind == "bell" and not isl.inhabited:
				continue
			if kind == "spar" and rng.randf() > 0.7:
				continue
			var depth := -2.5 if kind == "spar" else -14.0
			for _try in 6:
				var ang := rng.randf() * TAU
				var dir := Vector3(cos(ang), 0, sin(ang))
				var r := 0.0
				while r < isl.radius * 3.0 and terrain.height_v(c + dir * r) > depth:
					r += 2.0
				var p := c + dir * (r + (6.0 if kind == "spar" else 40.0))
				if terrain.height_v(p) > depth or _is_blocked(p.x, p.z):
					continue
				var path := SPAR_GLB if kind == "spar" else BELL_GLB
				var col := AMBER if kind == "spar" else GlowBuilder.LED
				var at := _nav_aid(
					path, Transform3D.IDENTITY, p, rng.randf() * TAU, "Nav %s %d" % [kind, n]
				)
				if at != Vector3.INF:
					if kind == "bell":
						bell_buoys.append(p)
					var phase := Models.blink_phase_at(p)
					glows.glow(
						at,
						col,
						0.6,
						7.0,
						true,
						Models.blink_of(phase),
						Vector3.ZERO,
						Models.LAMP_ON_AT
					)
					_block(p, 12.0)
					n += 1
				break
	# Channel markers out on each terminal's approach, wider than the slip buoys.
	for town in map.towns:
		if town.slips.is_empty():
			continue
		var xf := town.terminal_xform()
		for side: float in [-1.0, 1.0]:
			var base := Vector3(side * 48.0, 0.0, Layout.CHANNEL_BUOY_U + 70.0)
			var w := xf * base
			if terrain.height_v(w) > -1.5 or _is_blocked(w.x, w.z):
				continue
			var path := MARKER_PORT_GLB if side < 0 else MARKER_STARBOARD_GLB
			var at := _nav_aid(
				path, xf, base, 0.0, "%s Channel Marker %s" % [town.name, "G" if side < 0 else "R"]
			)
			if at != Vector3.INF:
				var phase := Models.blink_phase_at(w)
				glows.glow(
					xf * at,
					GlowBuilder.GREEN if side < 0 else GlowBuilder.RED,
					0.6,
					7.0,
					true,
					Models.blink_of(phase),
					Vector3.ZERO,
					Models.LAMP_ON_AT
				)
				_block(w, 10.0)


## The concrete rim meets the gravel 10 cm above the graded ground. Leave its
## center open: the gravel and asphalt already supply the surface there.
static func _build_lot_foundation(mb: MeshBuilder, half_width: float) -> void:
	var center := Vector3(0, Layout.LOT_Y - 0.05, (Layout.LOT_FRONT + Layout.LOT_BACK) * 0.5)
	var inner := PackedVector3Array()
	var outer := PackedVector3Array()
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var offset: Vector3 = corner * Vector3(half_width, 0, Layout.LOT_LENGTH * 0.5)
		inner.append(center + offset)
		outer.append(center + offset + corner * 1.8)
	var down := Vector3.DOWN * 2.5
	for i in 4:
		var j := (i + 1) % 4
		mb.quad(inner[i], inner[j], outer[j], outer[i], CONCRETE, Vector3.UP)
		var outward := (outer[i] + outer[j]) * 0.5 - center
		mb.quad(outer[i], outer[j], outer[j] + down, outer[i] + down, CONCRETE, outward)


## When the authored deck is unavailable, the concrete deck still follows the
## same profile as the vehicles, including the join to the raised lot.
static func _build_plain_trestle(mb: MeshBuilder, isl: MapData.Town, v: float, end: float, mid: bool) -> void:
	var front := isl.lot_front_u()
	var deck := MeshBuilder.new()
	var u := front
	while u < end:
		var next := minf(u + 4.0, end)
		var center := (u + next) * 0.5
		deck.box(Vector3(0, -0.6, center), Vector3(15.0, 1.2, next - u), CONCRETE)
		deck.box(Vector3(0, 0.03, center), Vector3(0.36, 0.06, next - u), LINE_YELLOW)
		u = next
	SlipModel.append_on_profile(mb, deck, mb.xform, v, 0.0, isl.road_y)
	u = front + 3.0
	while u < end:
		for side: float in [-6.6, 6.6]:
			var top := isl.road_y(u) - 1.2
			mb.box(Vector3(v + side, (top - 10.5) * 0.5, u), Vector3(1.2, top + 10.5, 1.2), Models.WOOD)
		u += 9.0 if not mid else 4.5


## The trestle from the lot's edge out to slip `v`'s span hinge (SlipModel.trestle_part):
## the abutment at the lot, deck bays lifted onto the road's profile (Island.road_y),
## the landing onto the hinge last, pile bents under the joints and light poles on the
## barrier every other bay. Terminal frame.
func _build_trestle(mb: MeshBuilder, isl: MapData.Town, v: float) -> void:
	var n := isl.approach_bays
	var u0 := isl.lot_front_u()
	var road := isl.road_y
	Models._append_part(
		mb,
		SlipModel.trestle_part("abutment"),
		mb.xform * Transform3D(Basis.IDENTITY, Vector3(v, isl.lot_y, u0))
	)
	var lamp := SlipModel.trestle_part("lamp")
	for i in n:
		var u := u0 + i * Layout.TRESTLE_BAY
		var part := SlipModel.trestle_part("landing" if i == n - 1 else "bay")
		SlipModel.append_on_profile(mb, part, mb.xform, v, u, road)
		if i > 0:
			Models._append_part(
				mb,
				SlipModel.trestle_part("bent"),
				(
					mb.xform
					* Transform3D(
						Basis.IDENTITY, Vector3(v, isl.road_y(u) - Layout.TRESTLE_SLAB, u)
					)
				)
			)
		if i % 2 == 1 or n == 1:
			var lu := u + Layout.TRESTLE_BAY * 0.5
			var foot := Vector3(v + Layout.TRESTLE_LAMP_V, isl.road_y(lu) + Layout.TRESTLE_LAMP_Y, lu)
			Models._append_part(mb, lamp, mb.xform * Transform3D(Basis.IDENTITY, foot))
			var head := foot + Vector3(-3.75, 9.8, 0.0)
			glows.glow(head, GlowBuilder.SODIUM, 0.6, 5.0, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
			glows.pool(Vector3(head.x, isl.road_y(lu) + 0.15, lu), GlowBuilder.SODIUM, 12.0, 0.22)
			_perch(mb.xform * (head + Vector3(0, 0.4, 0)), mb.xform * (head + Vector3(0, 0.4, 0)), 0.0, Seagulls.Kind.LAMP)


## Along the lot's seaward edge, where it stands over the bank: a low concrete wall
## with a pipe rail, open where each trestle (or tie-up catwalk) leaves. Lot frame.
func _lot_edge(mb: MeshBuilder, isl: MapData.Town) -> void:
	var hw := isl.lot_half_width
	var ly := Layout.LOT_Y
	var u := Layout.LOT_FRONT + 0.3
	var gaps: Array[Vector2] = []
	for i in isl.slips.size():
		var sv := isl.slip_offset(i)
		if isl.slips[i].tie_up:
			gaps.append(Vector2(sv - 1.5, sv + 1.5))
		else:
			gaps.append(Vector2(sv + Layout.TRESTLE_V_WALK, sv + Layout.TRESTLE_V_OUT))
	gaps.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	var runs: Array[Vector2] = []
	var from := -hw - 1.8
	for g in gaps:
		if g.x > from:
			runs.append(Vector2(from, minf(g.x, hw + 1.8)))
		from = maxf(from, g.y)
	if from < hw + 1.8:
		runs.append(Vector2(from, hw + 1.8))
	for r in runs:
		if r.y - r.x < 0.5:
			continue
		var mid := (r.x + r.y) * 0.5
		var w := r.y - r.x
		mb.box(Vector3(mid, ly - 0.6, u), Vector3(w, 2.1, 0.6), CONCRETE)
		mb.box(Vector3(mid, ly + 1.1, u), Vector3(w, 0.08, 0.08), Color(0.68, 0.69, 0.68))
		mb.box(Vector3(mid, ly + 0.75, u), Vector3(w, 0.06, 0.06), Color(0.68, 0.69, 0.68))
		var x := r.x + 0.2
		while x <= r.y:
			mb.box(Vector3(x, ly + 0.75, u), Vector3(0.08, 0.7, 0.08), Color(0.68, 0.69, 0.68))
			x += 2.0


## A tie-up slip: a catwalk out from the shore for the crew, and a pair of dolphins
## either side to lie against, but no transfer span (it loads no cars). Tie-ups lie
## side by side (Layout.TIE_UP_SPACING, as at Eagle Harbor), so neighbours share the
## dolphins between them: tie-up `i` leaves out a side an earlier one has built.
func _build_tie_up(mb: MeshBuilder, isl: MapData.Town, i: int) -> void:
	var v := isl.slip_offset(i)
	var ly := Layout.LOT_Y
	var pe := Layout.PIER_END
	var lf := isl.lot_front_u()
	# The catwalk follows the road's profile down from the lot, then runs level.
	var cu := lf
	while cu < pe - 0.01:
		var cu1 := minf(cu + 6.0, pe)
		var y0 := isl.road_y(cu)
		var y1 := isl.road_y(cu1)
		var a := Vector3(v, (y0 + y1) * 0.5 - 0.3, (cu + cu1) * 0.5)
		var saved := mb.xform
		mb.xform = saved * Transform3D(Basis(Vector3.RIGHT, atan2(y0 - y1, cu1 - cu)), a)
		mb.box(Vector3.ZERO, Vector3(2.4, 0.3, Vector2(cu1 - cu, y1 - y0).length() + 0.05), Models.WOOD)
		mb.xform = saved
		cu = cu1
	var u := lf + 3.0
	while u < pe:
		for side: float in [-1.2, 1.2]:
			var pile_top := isl.road_y(u) - 0.45
			mb.box(Vector3(v + side, (pile_top - 10.5) * 0.5, u), Vector3(0.6, pile_top + 10.5, 0.6), Models.WOOD)
		u += 6.0
	# A fendered head across the catwalk's end, where her end lies.
	mb.box(Vector3(v, ly - 0.6, pe), Vector3(12.0, 1.2, 2.4), CONCRETE)
	mb.box(Vector3(v, ly - 1.8, pe + 1.4), Vector3(10.0, 3.0, 0.5), Models.HULL_DARK)
	for side: float in [-1.0, 1.0]:
		var dv := v + side * Layout.TIE_UP_SPACING * 0.5
		var shared := false
		for j in i:
			if isl.slips[j].tie_up and absf(isl.slip_offset(j) - side * Layout.TIE_UP_SPACING * 0.5 - dv) < 1.0:
				shared = true
		if shared:
			continue
		var inner_cap := _dolphin(mb, Vector3(dv, 0, pe + 22.0), 2.4, 6)
		eagle_perches.append(Eagles.Perch.new(mb.xform * inner_cap, Eagles.Kind.DOLPHIN))
		var cap := _dolphin(mb, Vector3(dv, 0, pe + 62.0), 3.15, 8)
		var mark := Models.slip_mark(side < 0)
		Models.add_cage_lantern(mb, cap, mark, Models.DOLPHIN_LANTERN)
		_add_dolphin_glow(glows, cap, mark)


## A wing wall from `a` to `b` (u, v in the terminal frame), its fendered face on
## the line, towards the slip, and its piles and bracing behind on the `side` (±1)
## away from it.
func _wing_wall(mb: MeshBuilder, a: Vector2, b: Vector2, side: float) -> void:
	var p0 := Vector3(a.y, 0, a.x)
	var p1 := Vector3(b.y, 0, b.x)
	var along := (p1 - p0).normalized()
	var out := Vector3(along.z, 0, -along.x)
	if out.x * side < 0.0:
		# (Keeping the frame right-handed.)
		out = -out
		along = -along
	var length := p0.distance_to(p1)
	var saved := mb.xform
	mb.xform = saved * Transform3D(Basis(out, Vector3.UP, along), (p0 + p1) * 0.5)
	# Fender panel, the timber wall behind it and a cap along the top.
	mb.box(Vector3(0.36, 1.8, 0), Vector3(0.72, 10.8, length + 0.6), Models.HULL_DARK)
	mb.box(Vector3(1.5, 1.2, 0), Vector3(1.65, 13.2, length), Models.WOOD)
	mb.box(Vector3(1.35, 7.65, 0), Vector3(2.7, 0.54, length + 0.9), Color(0.72, 0.72, 0.7))
	var n := maxi(2, ceili(length / 5.1))
	for i in n + 1:
		var z := -length * 0.5 + length * i / n
		mb.cylinder(Vector3(3.0, -6.0, z), 0.72, 0.66, 13.8, 6, Models.WOOD, Color(0.62, 0.6, 0.56))
	mb.xform = saved


## A dolphin: a cluster of piles round one at `c` (on the waterline, terminal
## frame), `r` across, under a concrete cap. Returns the top of the cap.
func _dolphin(mb: MeshBuilder, c: Vector3, r: float, piles: int) -> Vector3:
	var top := 10.2
	mb.cylinder(c + Vector3(0, -6.0, 0), 0.9, 0.84, top + 6.0, 6, Models.WOOD)
	for i in piles:
		var ang := TAU * i / piles
		var d := Vector3(cos(ang), 0, sin(ang))
		var foot := c + d * (r - 0.15) + Vector3(0, -6.0, 0)
		mb.cylinder(foot, 0.78, 0.66, top + 5.4, 6, Models.WOOD)
	mb.cylinder(c + Vector3(0, top - 0.6, 0), r + 0.3, r, 1.65, piles, Color(0.74, 0.74, 0.71), Color(0.8, 0.8, 0.77))
	var cap := c + Vector3(0, top + 1.05, 0)
	for k in 3:
		var ang := TAU * (k + 0.25) / 3.0
		var seat := mb.xform * (cap + Vector3(cos(ang), 0, sin(ang)) * r * 0.55)
		_perch(seat, seat, 0.0, Seagulls.Kind.DOLPHIN)
	return cap


func _add_tree_cell(p: Vector3) -> void:
	var k := Vector2i(floori(p.x / TREE_CELL), floori(p.z / TREE_CELL))
	if not tree_cells.has(k):
		tree_cells[k] = PackedVector3Array()
	var crown := p + Vector3(0.0, 4.0, 0.0)
	tree_cells[k].append(crown)
	_highest_tree_crown = maxf(_highest_tree_crown, crown.y)


## How far the nearest tree is from `p`, looking no further than `reach` (INF past it).
func nearest_tree_distance(p: Vector3, reach: float) -> float:
	if p.y > _highest_tree_crown + reach:
		return INF
	var r := ceili(reach / TREE_CELL)
	var c := Vector2i(floori(p.x / TREE_CELL), floori(p.z / TREE_CELL))
	var best := reach * reach
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var pts: Variant = tree_cells.get(c + Vector2i(dx, dz))
			if pts == null:
				continue
			for t: Vector3 in pts:
				best = minf(best, t.distance_squared_to(p))
	return sqrt(best) if best < reach * reach else INF


## Eagle lookouts: the tallest conifer in each EAGLE_CELL along the shore, its top
## (the variant's highest point) facing out over the nearest water.
func _eagle_trees(pines: Array[Transform3D]) -> void:
	var variants := TreeModel.variants(false)
	var tops: Array[Vector3] = []
	for vr: Array in variants:
		var mesh: Mesh = vr[0]
		var top := Vector3.ZERO
		for si in mesh.get_surface_count():
			for p: Vector3 in mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				if p.y > top.y:
					top = p
		tops.append(top)
	var best := {}
	for xf in pines:
		if not await _frames.can_continue():
			return
		var o := xf.origin
		var lowest := INF
		var away := 0.0
		for i in 8:
			var a := TAU * i / 8.0
			var h := terrain.height_at(o.x + cos(a) * EAGLE_SHORE, o.z + sin(a) * EAGLE_SHORE)
			if h < lowest:
				lowest = h
				away = a
		if lowest > -1.0:
			continue
		var top := xf * tops[TreeModel.variant_at(o, variants.size())]
		var key := Vector2i(floori(o.x / EAGLE_CELL), floori(o.z / EAGLE_CELL))
		if not best.has(key) or top.y > (best[key][0] as Vector3).y:
			best[key] = [top, atan2(cos(away), sin(away))]
	for key: Vector2i in best:
		eagle_perches.append(Eagles.Perch.new(best[key][0], Eagles.Kind.TREE, best[key][1]))


# --- Roads & towns ------------------------------------------------------------------



## Shows and paves each plan street for how many of its lots are built.
func refresh_streets(isl: MapData.Town) -> void:
	if isl.street_plan == null:
		return
	var stages := street_stages(isl)
	for li in isl.street_plan.edges.size():
		var node: Node3D = street_nodes.get(Vector2i(isl.id, li))
		if node == null:
			continue
		var stage := stages[li]
		node.visible = stage >= 0
		(node.get_node("Road") as GeometryInstance3D).set_instance_shader_parameter(
			"road_stage", float(maxi(stage, 0))
		)
		(node.get_node("Lamps") as Node3D).visible = stage >= 2
		if node.has_meta("glow"):
			(node.get_meta("glow") as Node3D).visible = stage >= 2
	for key: Vector2i in junction_nodes:
		if key.x != isl.id:
			continue
		var j: Array = junction_nodes[key]
		var best := -1
		for li: int in j[1]:
			best = maxi(best, stages[li])
		(j[0] as MeshInstance3D).visible = best >= 0
		(j[0] as MeshInstance3D).set_instance_shader_parameter("road_stage", float(maxi(best, 0)))


## Each plan street's stage, grown outward from the square: a street's own stage
## comes from its lots (street_stage), but every street shown also shows the way back
## to the square, at least as good a surface as anything beyond it. So no street sits
## cut off, and paving only ever joins paving. Streets the square can't reach stay hidden.
static func street_stages(isl: MapData.Town) -> PackedInt32Array:
	var plan := isl.street_plan
	var ne := plan.edges.size()
	var out := PackedInt32Array()
	out.resize(ne)
	out.fill(-1)
	if ne == 0 or plan.nodes.is_empty():
		return out
	# The square: the plan node nearest where the lot road ends (as _junctions finds it).
	var root := 0
	if isl.road_main_a.size() > 0:
		var end := isl.road_main_a[isl.road_main_a.size() - 1]
		for i in plan.nodes.size():
			if plan.nodes[i].distance_to(end) < plan.nodes[root].distance_to(end):
				root = i
	var at := {}  # node → edges meeting there
	for li in ne:
		for n: int in [plan.edges[li].a, plan.edges[li].b]:
			if n >= 0:
				(at.get_or_add(n, []) as Array).append(li)
	# Breadth-first from the square: each street's parent is the one it's reached by.
	var parent := PackedInt32Array()
	parent.resize(ne)
	parent.fill(-2)  # -2 unreached, -1 leaves the square
	var order: Array[int] = []
	var queue: Array = [[root, -1]]
	var seen := {root: true}
	while not queue.is_empty():
		var q: Array = queue.pop_front()
		for li: int in at.get(q[0], []):
			if parent[li] != -2:
				continue
			parent[li] = q[1]
			order.append(li)
			for n: int in [plan.edges[li].a, plan.edges[li].b]:
				if n >= 0 and not seen.has(n):
					seen[n] = true
					queue.append([n, li])
	# Leaves first: a street needs at least what anything beyond it needs.
	for li in order:
		out[li] = 2 if isl.street_pinned.has(li) else street_stage(isl, li)
	for i in range(order.size() - 1, -1, -1):
		var li := order[i]
		if parent[li] >= 0:
			out[parent[li]] = maxi(out[parent[li]], out[li])
	return out


## This street's own stage from its lots alone: -1 hidden, 0 dirt, 1 gravel, 2 paved.
static func street_stage(isl: MapData.Town, edge: int) -> int:
	var built := int(isl.street_built.get(edge, 0))
	if built <= 0:
		return -1
	var total := maxi(int(isl.street_lots.get(edge, 0)), 1)
	var zone: int = isl.street_plan.edges[edge].zone
	var k := float(built) / float(total) + float(STREET_ZONE_HEAD_START[zone])
	return 2 if k >= STREET_PAVED_AT else (1 if k >= STREET_GRAVEL_AT else 0)


## A building finished on `lot`: count it on its street and repave.
func lot_built(isl: MapData.Town, lot: MapData.TownLot) -> void:
	if lot.street < 0:
		return
	isl.street_built[lot.street] = int(isl.street_built.get(lot.street, 0)) + 1
	refresh_streets(isl)


func _build_roads() -> void:
	var road_mat := ShaderMaterial.new()
	road_mat.shader = load(ROAD_SHADER)
	var mb := MeshBuilder.new()
	var lamps := MeshBuilder.new()
	var aprons := MeshBuilder.new()
	for isl in map.towns:
		if isl.road_main_a.is_empty():
			continue
		_ticket_approach(aprons, mb, isl)
		var plan := isl.street_plan
		var by_plan := plan != null and plan.edges.size() == isl.road_lanes.size()
		# Where plan streets (and the lot road into the square) meet: one plate each,
		# and how far back each street stops for it.
		var style := (
			RoadMesh.Style.DOUBLE_EDGES
			if isl.population >= DOUBLE_LINE_POP
			else RoadMesh.Style.DASHED_EDGES
		)
		# road_lanes holds the plan's edges in order: each street's zone picks its look.
		var zone_style := [
			RoadMesh.Style.CORE_WALK,
			RoadMesh.Style.CORE_WALK,
			RoadMesh.Style.DASHED,
			RoadMesh.Style.CORE_WALK
		]
		var trims := (
			_junctions(mb, plan, isl.road_main_a, style, zone_style, isl.id, road_mat)
			if by_plan
			else {}
		)
		var main := isl.road_main_a.duplicate()
		var centre := RoadGeometry.length_of(isl.road_main_a)
		if isl.road_main_b.size() > 1:
			main.append_array(isl.road_main_b.slice(1))
		var total := RoadGeometry.length_of(main)
		var crossed := not isl.road_cross.is_empty()
		var main_stop: float = total - float(trims.get("lot", 0.0))
		# No markings over the lot's apron, through the junction or right at the end.
		var show_main := func(s: float) -> float:
			var k := smoothstep(3.0, 9.0, s) * smoothstep(0.0, 4.0, main_stop - s)
			k = k * smoothstep(6.0, 11.0, absf(s - centre)) if crossed else k
			return 0.5 + 0.5 * k  # the sidewalk runs right up to the lot and the junction
		RoadMesh.strip(
			mb, main, ROAD, style, show_main, 0.0, main_stop if trims.has("lot") else INF
		)
		var lines: Array[PackedVector3Array] = [main]
		for line in isl.road_cross:
			var length := RoadGeometry.length_of(line)
			var show := func(s: float) -> float:
				return smoothstep(RoadMesh.HALF, RoadMesh.HALF + 5.0, s) * smoothstep(0.0, 4.0, length - s)
			RoadMesh.strip(mb, line, ROAD, RoadMesh.Style.DASHED, show, RoadMesh.HALF)
			lines.append(line)
		for li in isl.road_lanes.size():
			var line := isl.road_lanes[li]
			var length := RoadGeometry.length_of(line)
			var t0: float = trims.get("%d_0" % li, RoadMesh.HALF)
			var t1: float = trims.get("%d_1" % li, RoadMesh.HALF)
			var show := func(s: float) -> float:
				return (
					0.5 + 0.5 * smoothstep(t0, t0 + 5.0, s) * smoothstep(t1, t1 + 5.0, length - s)
				)
			var lane_style: RoadMesh.Style = (
				zone_style[plan.edges[li].zone] if by_plan else RoadMesh.Style.DASHED
			)
			# Plan streets are their own nodes, hidden until a lot along them builds and
			# paved by stages as it fills (refresh_streets).
			var lane_mb := MeshBuilder.new()
			RoadMesh.strip(lane_mb, line, ROAD, lane_style, show, t0, length - t1)
			var lane_lamps := MeshBuilder.new()
			var main_glows := glows
			glows = GlowBuilder.new()
			_street_lamps(lane_lamps, line, isl.road_main_a[isl.road_main_a.size() - 1])
			var lane_glows := glows
			glows = main_glows
			for i in range(0, line.size(), 3):
				_block_road(line[i], 9.0)
			var node := Node3D.new()
			node.name = "Street_%d_%d" % [isl.id, li]
			node.visible = false
			var rmi := MeshInstance3D.new()
			rmi.name = "Road"
			rmi.mesh = lane_mb.commit(road_mat)
			rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(rmi)
			var lmi := MeshInstance3D.new()
			lmi.name = "Lamps"
			lmi.mesh = lane_lamps.commit()
			lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if not lane_glows.is_empty():
				var gmi := MeshInstance3D.new()
				gmi.name = "Glow"
				gmi.mesh = lane_glows.commit()
				gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.set_meta("glow", gmi)
				_lane_glows.append(gmi)
			node.add_child(lmi)
			root.add_child(node)
			street_nodes[Vector2i(isl.id, li)] = node
		for line in lines:
			for i in range(0, line.size(), 3):
				_block_road(line[i], 9.0)
			_street_lamps(lamps, line, isl.road_main_a[isl.road_main_a.size() - 1])
	_add_mesh(mb.commit(road_mat), "Roads", false)
	_add_mesh(lamps.commit(), "StreetLamps", false)
	_add_mesh(aprons.commit(), "TicketApproaches", false)


## Join plan streets where two or more meet (see RoadMesh.junction).
func _junctions(
	mb: MeshBuilder,
	plan: StreetPlan,
	lot_road: PackedVector3Array,
	lot_style: int,
	zone_style: Array,
	tid := -1,
	mat: Material = null
) -> Dictionary:
	# node → [centre, arms, keys]: key "li_end" names which street end each arm is.
	var at := {}
	if lot_road.size() > 2:
		var sqn := 0
		var end := lot_road[lot_road.size() - 1]
		for i in plan.nodes.size():
			if plan.nodes[i].distance_to(end) < plan.nodes[sqn].distance_to(end):
				sqn = i
		at[sqn] = [
			end,
			[_heading(lot_road, true)] as Array[Vector3],
			["lot"],
			[[lot_road, true, lot_style]]
		]
	for li in plan.edges.size():
		var e: Dictionary = plan.edges[li]
		var pts: PackedVector3Array = e.pts
		if pts.size() < 2:
			continue
		for end: int in [0, 1]:
			var n: int = e.a if end == 0 else e.b
			if n < 0:
				continue
			if not at.has(n):
				at[n] = [pts[0] if end == 0 else pts[pts.size() - 1], [] as Array[Vector3], [], []]
			at[n][1].append(_heading(pts, end == 1))
			at[n][3].append([pts, end == 1, zone_style[e.zone]])
			at[n][2].append("%d_%d" % [li, end])
	var trims := {}
	for n: int in at:
		var arms: Array[Vector3] = at[n][1]
		if arms.size() < 2 or (arms.size() == 2 and arms[0].dot(arms[1]) < -0.9):
			for k: String in at[n][2]:
				trims[k] = 0.0  # a dead end or a street running straight on
			continue
		var reach := RoadMesh.junction_reach(arms)
		var mouths := PackedVector3Array()
		var tangents := PackedVector3Array()
		var styles: Array[int] = []
		for i in arms.size():
			styles.append(at[n][3][i][2])
			var pts: PackedVector3Array = at[n][3][i][0]
			var from_end: bool = at[n][3][i][1]
			var m := _point_along(pts, from_end, reach[i])
			mouths.append(m)
			var t := _point_along(pts, from_end, reach[i] + 1.0) - m
			t.y = 0.0
			tangents.append(t.normalized() if t.length() > 0.01 else arms[i])
		var keys: Array = at[n][2]
		if tid < 0 or keys.has("lot"):
			RoadMesh.junction(mb, at[n][0], mouths, tangents, styles, ROAD)
		else:
			# Off the square, a junction shows (and paves) with the streets it joins.
			var jmb := MeshBuilder.new()
			RoadMesh.junction(jmb, at[n][0], mouths, tangents, styles, ROAD)
			var jmi := MeshInstance3D.new()
			jmi.name = "Junction_%d_%d" % [tid, n]
			jmi.mesh = jmb.commit(mat)
			jmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			jmi.visible = false
			root.add_child(jmi)
			var lanes: Array[int] = []
			for k: String in keys:
				lanes.append(int(k.get_slice("_", 0)))
			junction_nodes[Vector2i(tid, n)] = [jmi, lanes]
		for i in arms.size():
			trims[at[n][2][i]] = reach[i]
	return trims


## Point on a line `dist` metres in from its start (or end).
func _point_along(pts: PackedVector3Array, from_end: bool, dist: float) -> Vector3:
	var s := 0.0
	for k in pts.size() - 1:
		var a := pts[pts.size() - 1 - k] if from_end else pts[k]
		var b := pts[pts.size() - 2 - k] if from_end else pts[k + 1]
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		if s + seg >= dist:
			return a.lerp(b, (dist - s) / maxf(seg, 0.001))
		s += seg
	return pts[0] if from_end else pts[pts.size() - 1]


## Flat heading out of a line's start (or, with `from_end`, back out of its end),
## taken ~8 m along so a curving street points the way it actually leaves.
func _heading(pts: PackedVector3Array, from_end: bool) -> Vector3:
	var p0 := pts[pts.size() - 1] if from_end else pts[0]
	var p1 := p0
	for i in pts.size():
		p1 = pts[pts.size() - 1 - i] if from_end else pts[i]
		if Vector2(p1.x - p0.x, p1.z - p0.z).length() > 8.0:
			break
	return Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()


func _ticket_approach(mb: MeshBuilder, road: MeshBuilder, isl: MapData.Town) -> void:
	# A rounded apron of plain road asphalt beside the inbound road: from the outer
	# booth corner it runs straight inland, then sweeps round to the road's kerb
	# where the road meets the square. `road` takes the road shader; `mb` the dividers.
	var lateral := isl.lateral()
	var entrance := isl.road_main_a[0]
	var length := (entrance - isl.road_main_a[-1]).dot(isl.dock_dir)
	var kerb0 := entrance - lateral * RoadMesh.ASPHALT_HALF
	var kerb1 := isl.road_main_a[-1] - lateral * RoadMesh.ASPHALT_HALF
	var corner := kerb0 - lateral * Layout.TICKET_EXTRA_WIDTH
	var bend := corner - isl.dock_dir * length * 0.75
	const STEPS := 20
	var lift := Vector3.UP * 0.015
	var plain := Vector2(0.0, RoadMesh.Style.NONE)
	var prev_o := corner + lift
	var prev_i := kerb0 + lift
	for k in range(1, STEPS + 1):
		var t := float(k) / STEPS
		var o := corner.lerp(bend, t).lerp(bend.lerp(kerb1, t), t)
		var i := kerb0.lerp(kerb1, t)
		o.y = i.y
		o += lift
		i += lift
		var ua := Vector2(0.0, (t - 1.0 / STEPS) * length)
		var ub := Vector2(0.0, t * length)
		RoadMesh._quad(
			road, prev_i, prev_o, o, i, ua, ua, ub, ub, plain, plain, plain, plain, ROAD, Vector3.UP
		)
		# A skirt down the outer edge into the graded ground.
		var down := Vector3(0, -RoadMesh.SKIRT * 2.5, 0)
		var out := (prev_o - prev_i).normalized()
		RoadMesh._quad(
			road,
			prev_o,
			o,
			o + down,
			prev_o + down,
			ua,
			ub,
			ub,
			ua,
			plain,
			plain,
			plain,
			plain,
			ROAD,
			out
		)
		_block(o, 4)
		prev_o = o
		prev_i = i
	# Broken white dividers lead from the road into the booth lanes.
	for i in range(1, isl.road_main_a.size()):
		var a := isl.road_main_a[i - 1]
		var b := isl.road_main_a[i]
		var sa := Layout.ticket_spread((entrance - a).dot(isl.dock_dir), length)
		var sb := Layout.ticket_spread((entrance - b).dot(isl.dock_dir), length)
		if sa <= 0.0:
			break
		if sa > 0.4 and (entrance - b).dot(isl.dock_dir) > 10.0:
			for index in Layout.TICKET_LANES.size() - 1:
				var divider: float = (Layout.TICKET_LANES[index] + Layout.TICKET_LANES[index + 1]) * 0.5
				var p := a + lateral * lerpf(-Layout.EXIT_V, divider, sa) + Vector3.UP * 0.04
				var q := b + lateral * lerpf(-Layout.EXIT_V, divider, sb) + Vector3.UP * 0.04
				var tip := p.lerp(q, 0.55)
				mb.quad(p - lateral * 0.10, p + lateral * 0.10, tip + lateral * 0.10, tip - lateral * 0.10, LINE_WHITE, Vector3.UP)




func _street_lamps(mb: MeshBuilder, line: PackedVector3Array, crossing: Vector3) -> void:
	glows.xform = Transform3D.IDENTITY
	for spot: Array in street_lamp_spots(line, crossing):
		var p: Vector3 = spot[0]
		var out: Vector3 = spot[1]
		var xf := Transform3D(
			Basis(Vector3.UP, atan2(-out.z, out.x)).scaled(Vector3.ONE * LAMP_SCALE), p
		)
		Models._append_part(mb, ModelParts.baked(STREETLIGHT), xf)
		var head := xf * Vector3(1.55, 5.18, 0.0)
		glows.glow(
			head, GlowBuilder.SODIUM, 0.66, 5.0, p.y < 12.0, 0.0, Vector3.ZERO, Models.LAMP_ON_AT
		)
		glows.pool(Vector3(head.x, p.y + 0.36, head.z) + out * 1.5, GlowBuilder.SODIUM, 15.0, 0.22)
		var cap := xf * Vector3(1.55, 5.4, 0.0)
		_perch(cap, cap, 0.0, Seagulls.Kind.LAMP)


## Where a street's lamps stand: [post, arm direction out over the street], every
## LAMP_GAP, alternating sides, none near the crossing.
static func street_lamp_spots(line: PackedVector3Array, crossing: Vector3) -> Array:
	const LAMP_GAP := 48.0
	var spots: Array = []
	var next := LAMP_GAP * 0.5
	var walked := 0.0
	var side := 1.0
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var lat := (b - a).cross(Vector3.UP)
		lat.y = 0.0
		var seg := Vector3(b.x - a.x, 0.0, b.z - a.z).length()
		if seg < 0.03:
			continue
		lat = lat.normalized()
		while next <= walked + seg:
			var p := a.lerp(b, (next - walked) / seg) + lat * 6.6 * side
			if Vector2(p.x - crossing.x, p.z - crossing.z).length() < 14.0:
				next += LAMP_GAP * 0.25
				continue
			spots.append([p, -lat * side])
			side = -side
			next += LAMP_GAP
		walked += seg
	return spots


static func shop_path(shop_name: String) -> String:
	var dir: String = SHOP_DIRS.get(shop_name, "coastal_shops")
	if dir.is_empty():
		return "res://assets/models/%s.glb" % shop_name
	return "res://assets/models/%s/%s.glb" % [dir, shop_name]


func _build_towns() -> void:
	# The kit houses: the painted families twice each in different colours, the
	# contemporary ones as authored. Then the downtown storefronts.
	house_meshes.clear()
	house_kit_names.clear()
	shop_meshes.clear()
	shop_names_list.clear()
	var variants: Array[Mesh] = []
	var kit_names: Array[String] = []
	for k in Models.KIT_HOUSES.size():
		var kit_name: String = Models.KIT_HOUSES[k]
		var coats := 1 if Models.uses_authored_house_colors(kit_name) else 2
		for c in coats:
			if not await _frames.can_continue():
				return
			var n := kit_names.size()
			var mesh: Mesh
			if coats == 1:
				mesh = Models.kit_house(kit_name)
			else:
				mesh = Models.kit_house(
					kit_name, WALLS[n % WALLS.size()], ROOFS[(n * 3 + 1) % ROOFS.size()]
				)
			variants.append(mesh)
			house_meshes.append(mesh)
			kit_names.append(kit_name)
			house_kit_names.append(kit_name)
	var houses := kit_names.size()
	var shop_names := SHOP_SHELLS.keys()
	shop_names.erase(CITY_HALL)
	shop_names.erase(GROCERY)
	var civic_names: Array[String] = []
	for kind: Array in CIVIC_KINDS:
		for civic: String in kind:
			civic_names.append(civic)
			shop_names.erase(civic)
	var regular_shop_count := shop_names.size()
	shop_names.append(GROCERY)
	var civic_first := shop_names.size()
	shop_names.append_array(civic_names)
	var city_hall_variant := houses + shop_names.size()
	shop_names.append(CITY_HALL)
	var shop_plans: Array[Rect2] = []
	for shop_name: String in shop_names:
		if not await _frames.can_continue():
			return
		var path := shop_path(shop_name)
		var mb := MeshBuilder.new()
		Models._append_part(mb, ModelParts.baked(path), Transform3D.IDENTITY)
		var shell: Vector2 = SHOP_SHELLS[shop_name]
		mb.box(Vector3(0, -KIT_MAX_DROP / 2, 0), Vector3(shell.x, KIT_MAX_DROP, shell.y), Models.KIT_FOUNDATION)
		# Awning and sign are drawn per shop by ShopDressing.
		var mesh := ShopDressing.finish_bare(mb, shop_name)
		var bounds := mesh.get_aabb()
		shop_plans.append(Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z))
		variants.append(mesh)
		shop_meshes.append(mesh)
		shop_names_list.append(shop_name)
	var per_variant: Array = []
	var yards := MeshBuilder.new()
	for v in variants:
		var list: Array[Transform3D] = []
		per_variant.append(list)

	_load_lots_cache()
	var town_rng := RandomNumberGenerator.new()
	town_rng.seed = map.map_seed * 41 + 19
	const RESERVE_LANDMARKS := 4
	var dressing := {}  # town id -> ShopDressing.dress() output

	for isl in map.towns:
		var town_dressing := {}
		var recent_dress := []
		dressing[isl.id] = town_dressing
		isl.growth_lots.clear()
		isl.initial_houses = 0
		isl.initial_commercial = 0
		var tc := isl.town_center
		var t := isl.town_axis
		var inland := Vector3.UP.cross(t)  # perpendicular to the cross street
		if isl.has_dock:
			inland = -isl.dock_dir
		var spacing := 16.5
		var candidates: Array[Dictionary] = await _frontage_candidates(isl, town_rng)
		var town_lines: Array[PackedVector3Array] = [isl.road_main_a, isl.road_main_b]
		town_lines.append_array(isl.road_cross)
		town_lines.append_array(isl.road_lanes)
		# Frontage lots from the street plan, in reveal-rank order, replace the grid.
		var plan_lots := isl.street_plan != null and USE_PLAN_LOTS
		if plan_lots:
			candidates = _plan_lot_candidates(isl)
		# Big boxes past the town's lots, at its edge; frontage lots under them dropped.
		BigBoxes.reserve(self, isl)
		candidates = candidates.filter(
			func(c: Dictionary) -> bool: return not _is_blocked_off_road(c["p"].x, c["p"].z)
		)
		var grid_n := 0 if plan_lots else 13
		for b in range(1 - grid_n, grid_n):
			if not await _frames.can_continue():
				return
			for a in range(-12, 13):
				var p := tc + t * (a * spacing) + inland * (b * spacing)
				p += Vector3(town_rng.randf_range(-2.2, 2.2), 0, town_rng.randf_range(-2.2, 2.2))
				if isl.has_dock and (p - isl.shore).dot(isl.dock_dir) > Layout.LOT_BACK - isl.lot_shift() - 12.0:
					continue
				if _is_blocked(p.x, p.z):
					continue
				var h := terrain.height_v(p)
				if h < 4.2 or h > 55.0:
					continue
				var hmin := h
				var hmax := h
				for o: Vector3 in [t * 4.8, -t * 4.8, inland * 5.7, -inland * 5.7]:
					var hh := terrain.height_v(p + o)
					hmin = minf(hmin, hh)
					hmax = maxf(hmax, hh)
				if hmax - hmin > 4.2 or hmin < 2.4:
					continue
				var front := -inland * signf(b) if absi(b) <= absi(a) or a == 0 else -t * signf(a)
				if not isl.has_dock:
					front = -inland
				var yaw := atan2(front.x, front.z) + town_rng.randf_range(-0.05, 0.05)
				var r := Vector2(a, b).length() * spacing
				if isl.has_dock and _near_candidate(candidates, p, 11.0):
					continue  # a frontage lot already
				if isl.has_dock and not _near_road(town_lines, p, GRID_REACH):
					continue  # back lots stay within a short walk of a street
				(
					candidates
					. append(
						{
							"p": p,
							"yaw": yaw,
							"r": r,
							"sort_r":
							(
								r
								+ town_rng.randf_range(-9.0, 9.0)
								+ (GRID_AFTER if isl.has_dock else 0.0)
							),
							"drop": hmax - hmin,
							"h": h,
						}
					)
				)
		candidates.sort_custom(
			func(x: Dictionary, y: Dictionary) -> bool:
				return float(x["sort_r"]) < float(y["sort_r"])
		)

		# Every lot the land gives is kept for growth: about one shop to three houses.
		var want_houses := TownGrowth.target_houses_for(isl.population)
		var want_commercial := TownGrowth.target_commercial_for(isl.population)
		var reserve_commercial := maxi(0, ceili(candidates.size() * 0.24) - want_commercial)
		var reserve_houses := candidates.size()
		var has_city_hall := false
		var taken: Array[PackedVector2Array] = []  # footprints placed or reserved so far
		var streets := _street_hash(isl)
		var placed_comm := 0
		var placed_houses := 0
		var reserved_landmarks := 0
		var reserved_comm := 0
		var reserved_houses := 0
		var used_idx := {}

		# 1. Reserve up to 4 flat landmark pads (1 near downtown, 3 on the outer apron for
		# Depot / Observatory) so milestones always have clean room.
		for idx in candidates.size():
			if reserved_landmarks >= RESERVE_LANDMARKS:
				break
			var c: Dictionary = candidates[idx]
			if float(c["drop"]) > 2.6:
				continue
			var r: float = float(c["r"])
			if reserved_landmarks == 0 and r > 70.0:
				continue
			if reserved_landmarks >= 1 and r < 52.0:
				continue
			var p: Vector3 = c["p"]
			var too_close := false
			for existing in isl.growth_lots:
				if existing.pos.distance_to(p) < 28.0:
					too_close = true
					break
			if too_close:
				continue
			used_idx[idx] = true
			var llot := MapData.TownLot.new()
			llot.pos = Vector3(p.x, float(c["h"]), p.z)
			llot.yaw = float(c["yaw"])
			llot.lot_y = float(c["h"])
			llot.kind = MapData.TownLot.Kind.LANDMARK
			llot.street = _count_street(isl, c, false)
			llot.waterfront = float(c["h"]) < 15.0
			isl.growth_lots.append(llot)
			_block(p, 7.5)
			reserved_landmarks += 1

		var house_plans: Array[Rect2] = []
		for kn in kit_names:
			house_plans.append(Models.kit_footprint(kn))

		# 2. Place initial commercial buildings (1 per 333 pop) and reserve commercial growth lots.
		var grocery_idx := regular_shop_count
		var has_grocery := false
		# Civic buildings still to place here: city hall, then one model of each kind.
		var civics: Array[int] = [city_hall_variant - houses]
		for kind: Array in CIVIC_KINDS:
			var pick: String = kind[town_rng.randi_range(0, kind.size() - 1)]
			civics.append(civic_first + civic_names.find(pick))
		for idx in candidates.size():
			if used_idx.has(idx):
				continue
			if (
				placed_comm >= want_commercial
				and reserved_comm >= reserve_commercial
				and civics.is_empty()
			):
				break
			var c: Dictionary = candidates[idx]
			var p: Vector3 = c["p"]
			var yaw: float = float(c["yaw"])
			var sc := town_rng.randf_range(0.92, 1.08)
			var fit := []
			var civic := false
			for ci in civics:
				var one: Array[Rect2] = [shop_plans[ci]]
				fit = _fit_lot(c, one, 0, 1, 1.0)
				if not fit.is_empty():
					fit[0] = ci
					civic = true
					break
			if fit.is_empty():
				var shop_idx := town_rng.randi_range(0, regular_shop_count - 1)
				if not has_grocery and int(c.get("zone", -1)) == StreetPlan.Zone.CORE:
					shop_idx = grocery_idx
				fit = _fit_lot(c, shop_plans, shop_idx, regular_shop_count, sc)
			if fit.is_empty():
				continue
			var shop_idx: int = fit[0]
			sc = fit[1]
			p = fit[2]
			if shop_idx == grocery_idx:
				has_grocery = true
			var vi := houses + shop_idx
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc)
			var plan: Rect2 = shop_plans[shop_idx]
			var lot := _kit_lot_heights(p, basis, plan)
			if lot.x - lot.y > KIT_MAX_DROP or lot.y < 2.4:
				continue
			var foot := _footprint(
				p, yaw, plan, sc, CITY_HALL_CLEAR if vi == city_hall_variant else BUILDING_GAP
			)
			if _hits(taken, foot) or _lot_on_street(streets, c, p, yaw, plan, sc, foot):
				continue
			taken.append(foot)
			used_idx[idx] = true
			if civic:
				civics.erase(shop_idx)
			if civic or placed_comm < want_commercial:
				var pad := _lot_pad(c, plan, sc)
				terrain.level_now(
					Vector3(p.x, 0, p.z),
					basis.z.normalized(),
					pad.position.y,
					pad.end.y,
					pad.position.x,
					pad.end.x,
					lot.z,
					_lot_blend(c)
				)
				var xf := Transform3D(basis, Vector3(p.x, lot.z, p.z))
				(per_variant[vi] as Array[Transform3D]).append(xf)
				if vi == city_hall_variant:
					has_city_hall = true
				var shop_name: String = shop_names[shop_idx]
				ShopDressing.dress(shop_name, xf, town_dressing, recent_dress)
				var front_z: float = SHOP_SHELLS[shop_name].y / 2
				if shop_name == "glass_hall":
					front_z += 0.46
				_entry_light(
					xf,
					Vector3(.83, 2.59, front_z + .30),
					Vector3(0, .34, front_z + .64),
					float(c["h"]) < 15.0
				)
				_block(p, 7.8)
				_count_street(isl, c, true)
				if not civic:
					placed_comm += 1
			else:
				var clot := MapData.TownLot.new()
				clot.pos = Vector3(p.x, lot.z, p.z)
				clot.yaw = yaw
				clot.scale = sc
				clot.lot_y = lot.z
				clot.kind = MapData.TownLot.Kind.COMMERCIAL
				clot.street = _count_street(isl, c, false)
				clot.variant = shop_idx
				clot.waterfront = float(c["h"]) < 15.0
				isl.growth_lots.append(clot)
				_block(p, 5.5)
				reserved_comm += 1

		# 3. Place initial houses (1 per 100 pop) and reserve residential expansion lots.
		for idx in candidates.size():
			if used_idx.has(idx):
				continue
			if placed_houses >= want_houses and reserved_houses >= reserve_houses:
				break
			var c: Dictionary = candidates[idx]
			var p: Vector3 = c["p"]
			var yaw: float = float(c["yaw"])
			var vi := town_rng.randi_range(0, houses - 1)
			var fit := _fit_lot(c, house_plans, vi, houses, 1.0)
			if fit.is_empty():
				continue
			vi = fit[0]
			var hsc: float = fit[1]
			p = fit[2]
			var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * hsc)
			var plan: Rect2 = Models.kit_footprint(kit_names[vi])
			var lot := _kit_lot_heights(p, basis, plan)
			if lot.x - lot.y > KIT_MAX_DROP or lot.y < 2.4:
				continue
			var foot := _footprint(p, yaw, plan, hsc, BUILDING_GAP)
			if _hits(taken, foot) or _lot_on_street(streets, c, p, yaw, plan, hsc, foot):
				continue
			taken.append(foot)
			used_idx[idx] = true
			if placed_houses < want_houses:
				var pad := _lot_pad(c, plan, hsc)
				terrain.level_now(
					Vector3(p.x, 0, p.z),
					basis.z.normalized(),
					pad.position.y,
					pad.end.y,
					pad.position.x,
					pad.end.x,
					lot.z,
					_lot_blend(c)
				)
				var xf := Transform3D(basis, Vector3(p.x, lot.z, p.z))
				(per_variant[vi] as Array[Transform3D]).append(xf)
				var yd := _yard_extent(c, plan, hsc)
				if yd.y != 0.0:
					# Ease the back yard partway toward the house's ground so the fence
					# isn't swallowed by bumps; still keeps some of the hill.
					terrain.level_now(
						Vector3(p.x, 0, p.z),
						basis.z.normalized(),
						yd.y,
						plan.position.y * hsc,
						-yd.x,
						yd.x,
						lot.z,
						YARD_BLEND,
						YARD_LEVEL
					)
				add_yard(yards, Vector3(p.x, lot.z, p.z), yaw, plan, hsc, yd.x, yd.y)
				_entry_light(
					xf,
					Models.kit_marker(kit_names[vi], "PorchLight"),
					Models.kit_marker(kit_names[vi], "Entry"),
					float(c["h"]) < 15.0
				)
				_block(p, 7.8)
				_count_street(isl, c, true)
				placed_houses += 1
			else:
				var hlot := MapData.TownLot.new()
				hlot.pos = Vector3(p.x, lot.z, p.z)
				hlot.yaw = yaw
				hlot.scale = hsc
				hlot.lot_y = lot.z
				hlot.kind = MapData.TownLot.Kind.HOUSE
				hlot.street = _count_street(isl, c, false)
				hlot.variant = vi
				var hyd := _yard_extent(c, plan, hsc)
				hlot.yard_half = hyd.x
				hlot.yard_back = hyd.y
				hlot.waterfront = float(c["h"]) < 15.0
				isl.growth_lots.append(hlot)
				_block(p, 5.5)
				reserved_houses += 1

		isl.initial_houses = placed_houses
		isl.initial_commercial = placed_comm

	_save_lots_cache()
	for isl in map.towns:
		refresh_streets(isl)
	_add_mesh(yards.commit(), "Yards")
	var no_colors: Array[Color] = []
	for i in variants.size():
		var xforms: Array[Transform3D] = per_variant[i]
		var group_name: String = "Houses%d" % i if i < houses else shop_names[i - houses]
		await _multimesh(variants[i], xforms, no_colors, group_name)
	for id in dressing:
		ShopDressing.emit(root, dressing[id], "ShopDressing%d" % id)


## [half width, back z] of a house's yard in its own frame (+Z toward the street);
## back z is 0 when there's no yard.
func _yard_extent(c: Dictionary, plan: Rect2, sc: float) -> Vector2:
	if not c.has("lot_w"):
		return Vector2.ZERO
	var front_z := plan.end.y * sc + LOT_SETBACK
	var lot_back := front_z - float(c["lot_d"]) + 0.6
	var house_back := plan.position.y * sc
	if house_back - lot_back < YARD_MIN:
		return Vector2.ZERO
	var half := maxf(float(c["lot_w"]) * 0.5 - 0.4, plan.size.x * sc * 0.5)
	return Vector2(half, maxf(lot_back, house_back - YARD_MAX))


## Fence and garden for the house at `at`/`yaw` (see _yard_extent) into `mb`.
func add_yard(
	mb: MeshBuilder, at: Vector3, yaw: float, plan: Rect2, sc: float, half: float, back: float
) -> void:
	if back == 0.0:
		return
	var b := Basis(Vector3.UP, yaw)
	var pick := _hash(at.x, at.z)
	var house_back := plan.position.y * sc - 0.3
	var fence: String = FENCES[floori(pick * 7.0) % FENCES.size()]
	var post := ModelParts.baked(fence + "_post.glb")
	var span := ModelParts.baked(fence + "_span.glb")
	var ground := func(l: Vector3) -> Transform3D:
		var w := at + b * l
		return Transform3D(b, Vector3(w.x, terrain.height_v(w), w.z))
	# Fence: down one side, across the back, up the other side, in even spans. Each
	# post stands on the ground and each span is sheared to run post top to post top,
	# so the fence follows the slope instead of floating level.
	var corners := [
		Vector3(-half, 0, house_back),
		Vector3(-half, 0, back),
		Vector3(half, 0, back),
		Vector3(half, 0, house_back)
	]
	for k in 3:
		var a: Vector3 = corners[k]
		var e: Vector3 = corners[k + 1]
		var n := maxi(1, roundi(a.distance_to(e) / FENCE_SPAN))
		var step := (e - a) / n
		var ang := atan2(-step.z, step.x)
		for i in n:
			var xf: Transform3D = ground.call(a + step * i)
			var nxt: Transform3D = ground.call(a + step * (i + 1))
			var rise := nxt.origin.y - xf.origin.y
			Models._append_part(mb, post, xf * Transform3D(Basis(Vector3.UP, ang), Vector3.ZERO))
			var shear := Basis(
				Vector3(step.length() / FENCE_SPAN, rise / FENCE_SPAN, 0), Vector3.UP, Vector3.BACK
			)
			Models._append_part(
				mb, span, xf * Transform3D(Basis(Vector3.UP, ang) * shear, Vector3.ZERO)
			)
		Models._append_part(mb, post, ground.call(e))
	# The garden itself, in the middle of the yard.
	var garden := ModelParts.baked(GARDENS[floori(pick * 13.0) % GARDENS.size()])
	var mid := Vector3(-half * 0.3 if pick > 0.5 else half * 0.3, 0, (house_back + back) * 0.5)
	Models._append_part(
		mb, garden, ground.call(mid) * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
	)


## Tallies a lot against the plan street it fronts (built: a building stands there
## now); returns that street's edge, or -1 for a grid lot.
func _count_street(isl: MapData.Town, c: Dictionary, built: bool) -> int:
	var e := int(c.get("edge", -1))
	if e < 0:
		return -1
	isl.street_lots[e] = int(isl.street_lots.get(e, 0)) + 1
	if built:
		isl.street_built[e] = int(isl.street_built.get(e, 0)) + 1
	return e


## Baked lots for the authored map: towns whose plan and ground haven't changed skip
## TownLots' raster. Written from the editor only, like the route caches.
func _load_lots_cache() -> void:
	_lots_cache = {}
	_lots_cache_dirty = false
	_lots_used.clear()
	var path := map.town_lots_cache_path
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var data = f.get_var() if f else null
	if data is Dictionary:
		_lots_cache = data


func _save_lots_cache() -> void:
	var path := map.town_lots_cache_path
	if path.is_empty() or not _lots_cache_dirty or not OS.has_feature("editor"):
		return
	# Keep only this build's towns, so stale plans don't pile up in the file.
	var keep := {}
	for k in _lots_used:
		keep[k] = _lots_cache[k]
	var target := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var f := FileAccess.open_compressed(target, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("Couldn't save town lots to " + path)
		return
	f.store_var(keep)
	_lots_cache_dirty = false


## One candidate per TownLots lot, set back from its street, facing it; sort_r is the
## lot's reveal rank so towns fill out in rank order.
func _plan_lot_candidates(isl: MapData.Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tl: TownLots
	if map.town_lots_cache_path.is_empty():
		tl = TownLots.build(isl.street_plan, terrain, isl.street_plan._sq)
	else:
		var got := TownLots.build_cached(isl.street_plan, terrain, isl.street_plan._sq, _lots_cache)
		tl = got[0]
		_lots_used.append(got[1])
		_lots_cache_dirty = _lots_cache_dirty or got[2]
	isl.town_lots = tl
	for lot in tl.lots:
		var facing: Vector2 = lot.facing
		var c: Vector2 = lot.front - facing * minf(lot.depth * 0.5, 7.0)
		var p := Vector3(c.x, 0.0, c.y)
		if _is_blocked_off_road(p.x, p.z):
			continue
		var h := terrain.height_v(p)
		if h < 4.2 or h > 55.0:
			continue
		var hmin := h
		var hmax := h
		for o: Vector3 in [
			Vector3(4.8, 0, 0), Vector3(-4.8, 0, 0), Vector3(0, 0, 5.7), Vector3(0, 0, -5.7)
		]:
			var hh := terrain.height_v(p + o)
			hmin = minf(hmin, hh)
			hmax = maxf(hmax, hh)
		if hmax - hmin > 4.2 or hmin < 2.4:
			continue
		out.append(
			{
				"p": p,
				"yaw": atan2(facing.x, facing.y),
				"r": float(lot.along),
				"front": lot.front,
				"facing": facing,
				"lot_w": float(lot.width),
				"lot_d": float(lot.depth),
				"sort_r": float(lot.rank),
				"drop": hmax - hmin,
				"h": h,
				"edge": int(lot.edge),
				"zone": int(lot.zone)
			}
		)
	return out


## A building's footprint corners in XZ, grown by `grow` each side.
func _footprint(p: Vector3, yaw: float, plan: Rect2, sc: float, grow: float) -> PackedVector2Array:
	var r := Rect2(plan.position * sc, plan.size * sc).grow(grow)
	var b := Basis(Vector3.UP, yaw)
	var out := PackedVector2Array()
	for c: Vector2 in [
		r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)
	]:
		var w := p + b * Vector3(c.x, 0.0, c.y)
		out.append(Vector2(w.x, w.z))
	return out


func _street_hash(isl: MapData.Town) -> Dictionary:
	var lines: Array[PackedVector3Array] = [isl.road_main_a, isl.road_main_b]
	lines.append_array(isl.road_cross)
	lines.append_array(isl.road_lanes)
	var h := {}
	for line in lines:
		for i in line.size() - 1:
			var a := Vector2(line[i].x, line[i].z)
			var b := Vector2(line[i + 1].x, line[i + 1].z)
			var n := maxi(1, ceili(a.distance_to(b) / 2.0))
			for k in n + 1:
				var q := a.lerp(b, float(k) / n)
				var key := Vector2i(floori(q.x / STREET_CELL), floori(q.y / STREET_CELL))
				if not h.has(key):
					h[key] = PackedVector2Array()
				h[key].append(q)
	return h


func _lot_on_street(
	h: Dictionary,
	c: Dictionary,
	p: Vector3,
	yaw: float,
	plan: Rect2,
	sc: float,
	padded: PackedVector2Array
) -> bool:
	if int(c.get("edge", -1)) < 0:
		return _on_street(h, padded)
	return _on_street(h, _footprint(p, yaw, plan, sc, 0.0), PLAN_LOT_STREET_CLEAR)


## Whether any part of the footprint (edges sampled every ~1.5 m) is on a street.
func _on_street(h: Dictionary, foot: PackedVector2Array, clear := STREET_CLEAR) -> bool:
	for i in foot.size():
		var a := foot[i]
		var b := foot[(i + 1) % foot.size()]
		var n := maxi(1, ceili(a.distance_to(b) / 1.5))
		for k in n:
			var q := a.lerp(b, float(k) / n)
			var c := Vector2i(floori(q.x / STREET_CELL), floori(q.y / STREET_CELL))
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					for r: Vector2 in h.get(c + Vector2i(dx, dy), PackedVector2Array()):
						if r.distance_to(q) < clear:
							return true
	return false


func _hits(taken: Array[PackedVector2Array], foot: PackedVector2Array) -> bool:
	for t in taken:
		if not Geometry2D.intersect_polygons(t, foot).is_empty():
			return true
	return false


func _fit_lot(c: Dictionary, plans: Array[Rect2], want: int, count: int, sc: float) -> Array:
	if not c.has("lot_w"):
		return [want, sc, c["p"]]
	var lot_w: float = c["lot_w"]
	var lot_d: float = c["lot_d"]
	# The wanted model if it fits; otherwise spread over every model that does, so
	# narrow lots don't all fall to whichever small shop follows a run of wide ones.
	var fits: Array[int] = []
	for i in count:
		var pl: Rect2 = plans[i]
		var fs := minf(
			sc, minf((lot_w - LOT_SIDE_GAP) / pl.size.x, (lot_d - LOT_SETBACK) / pl.size.y)
		)
		if fs >= LOT_MIN_SCALE:
			fits.append(i)
	if fits.is_empty():
		return []
	var order: Array[int] = [want if want in fits else fits[want % fits.size()]]
	for vi in order:
		var plan: Rect2 = plans[vi]
		var s := minf(
			sc, minf((lot_w - LOT_SIDE_GAP) / plan.size.x, (lot_d - LOT_SETBACK) / plan.size.y)
		)
		var facing: Vector2 = c["facing"]
		var front: Vector2 = c["front"]
		var right := Vector2(facing.y, -facing.x)  # Basis(UP, yaw).x in XZ
		var at := (
			front - facing * (LOT_SETBACK + plan.end.y * s) - right * (plan.get_center().x * s)
		)
		return [vi, s, Vector3(at.x, 0.0, at.y)]
	return []


## A building's levelled pad. On a street lot the pad stops at the building's front
## and blends out within the setback + verge, so it never lifts ground over the road.
func _lot_pad(c: Dictionary, plan: Rect2, sc: float) -> Rect2:
	var pad := Rect2(plan.position * sc, plan.size * sc).grow(KIT_LOT_MARGIN)
	if c.has("lot_w"):
		pad.size.y = plan.end.y * sc - pad.position.y
	return pad


func _lot_blend(c: Dictionary) -> float:
	return LOT_SETBACK + 0.5 if c.has("lot_w") else KIT_LOT_BLEND


## Lots facing each street both sides, ranked by how far along the streets they are
## from the square, so a town fills out from its square along the front street,
## then up the main street and the lanes.
func _frontage_candidates(isl: MapData.Town, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not isl.has_dock or isl.road_main_a.is_empty():
		return out
	var all_lines: Array[PackedVector3Array] = [isl.road_main_a]
	var streets: Array = []  # [line, metres from the square at its start]
	if isl.road_main_b.size() > 1:
		streets.append([isl.road_main_b, 0.0])
	for line in isl.road_cross:
		streets.append([line, 0.0])
	for line in isl.road_lanes:
		# A lane starts where it leaves the front street: rank it by that distance.
		var base := 0.0
		for front in isl.road_cross:
			for i in front.size():
				if front[i].distance_to(line[0]) < 0.5:
					base = i * MapGenerator.ROAD_STEP
		streets.append([line, base + 40.0])
	for st: Array in streets:
		all_lines.append(st[0])
	for st: Array in streets:
		if not await _frames.can_continue():
			return out
		var line: PackedVector3Array = st[0]
		var base: float = st[1]
		var s := 10.0
		var total := RoadGeometry.length_of(line)
		while s < total - 4.0:
			var i := clampi(int(s / MapGenerator.ROAD_STEP), 1, line.size() - 2)
			var d := line[i + 1] - line[i - 1]
			d.y = 0.0
			var lat := d.normalized().cross(Vector3.UP)
			var core := base + s < FRONTAGE_CORE
			for side: float in [-1.0, 1.0]:
				var p := line[i] + lat * side * (FRONTAGE_OFFSET + rng.randf_range(-0.8, 1.2))
				var away := lat * side
				if (
					_is_blocked_off_road(p.x + away.x * 6.0, p.z + away.z * 6.0)
					or _is_blocked_off_road(p.x, p.z)
				):
					continue
				var h := terrain.height_v(p)
				if h < 3.0 or h > 55.0:
					continue
				var hmin := h
				var hmax := h
				for o: Vector3 in [
					away * 5.0, -away * 4.0, d.normalized() * 4.8, -d.normalized() * 4.8
				]:
					var hh := terrain.height_v(p + o)
					hmin = minf(hmin, hh)
					hmax = maxf(hmax, hh)
				if hmax - hmin > 4.2 or hmin < 2.4:
					continue
				if _near_road(all_lines, p, FRONTAGE_OFFSET - 2.5) or _near_candidate(out, p, 9.0):
					continue
				var front := -away
				var r := base + s
				(
					out
					. append(
						{
							"p": p,
							"yaw": atan2(front.x, front.z) + rng.randf_range(-0.04, 0.04),
							"r": r,
							"sort_r": r + rng.randf_range(-6.0, 6.0),
							"drop": hmax - hmin,
							"h": h,
						}
					)
				)
			s += 10.0 if core else 14.0
	return out


static func _near_road(lines: Array[PackedVector3Array], p: Vector3, r: float) -> bool:
	var r2 := r * r
	for line in lines:
		for i in range(0, line.size(), 2):
			var q := line[i]
			if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < r2:
				return true
	return false


static func _near_candidate(list: Array[Dictionary], p: Vector3, r: float) -> bool:
	var r2 := r * r
	for c in list:
		var q: Vector3 = c["p"]
		if (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z) < r2:
			return true
	return false


## Reserves a hilltop radio tower pad on each inhabited island and builds the
## starting tower on Madrona Island immediately (other islands build at 6k pop).
func _build_radio_towers() -> void:
	for isl in map.islands:
		if isl.is_mainland or not isl.inhabited:
			continue
		if not await _frames.can_continue():
			return
		var best_pos := Vector3.ZERO
		var best_h := -INF
		var span := minf(isl.radius * 0.6, 360.0)
		var step := 24.0
		var z := -span
		while z <= span:
			var x := -span
			while x <= span:
				var px := isl.center.x + x
				var pz := isl.center.y + z
				if not _is_blocked(px, pz):
					var h := terrain.height_at(px, pz)
					if h > best_h and h >= 10.0:
						var hmin := h
						var hmax := h
						for o: Vector2 in [
							Vector2(5, 0), Vector2(-5, 0), Vector2(0, 5), Vector2(0, -5)
						]:
							var hh := terrain.height_at(px + o.x, pz + o.y)
							hmin = minf(hmin, hh)
							hmax = maxf(hmax, hh)
						if hmax - hmin <= 4.5 and hmin >= 6.0:
							best_h = h
							best_pos = Vector3(px, (hmin + hmax) * 0.5, pz)
				x += step
			z += step
		if best_h <= -INF:
			continue
		var rlot := MapData.TownLot.new()
		rlot.pos = best_pos
		rlot.lot_y = best_pos.y
		rlot.yaw = 0.0
		rlot.kind = MapData.TownLot.Kind.RADIO_TOWER
		isl.radio_tower_lot = rlot
		_block(best_pos, 8.0)
		if isl.radio_tower_built:
			rlot.occupied = true
			terrain.level_now(
				Vector3(best_pos.x, 0.0, best_pos.z),
				Vector3.FORWARD,
				-6.5,
				6.5,
				-6.5,
				6.5,
				best_pos.y,
				KIT_LOT_BLEND
			)
			var mesh := landmarks.mesh_for("radio_tower")
			if mesh != null:
				var mi := _add_mesh(mesh, "RadioTower_%s" % isl.name)
				mi.position = best_pos
			glows.xform = Transform3D(Basis.IDENTITY, best_pos)
			glows.glow(
				Vector3(0.0, 55.2, 0.0),
				Color(1.0, 0.22, 0.16),
				0.75,
				18.0,
				false,
				0.0,
				Vector3.ZERO,
				Models.LAMP_ON_AT
			)


## The highest (x), lowest (y) and mean (z) ground under `plan` (house frame x, z)
## placed at `p` turned by `basis`, sampled on a 5 x 5 grid.
func _kit_lot_heights(p: Vector3, basis: Basis, plan: Rect2) -> Vector3:
	var hi := -INF
	var lo := INF
	var sum := 0.0
	for i in 5:
		for j in 5:
			var local := Vector3(plan.position.x + plan.size.x * i / 4.0, 0,
				plan.position.y + plan.size.y * j / 4.0)
			var h := terrain.height_v(p + basis * local)
			hi = maxf(hi, h)
			lo = minf(lo, h)
			sum += h
	return Vector3(hi, lo, sum / 25.0)


## A lamp by the door and the light it throws on the path.
func _entry_light(xf: Transform3D, lamp: Vector3, entry: Vector3, waterfront: bool) -> void:
	glows.xform = xf
	glows.glow(lamp + Vector3(0, 0, 0.08), GlowBuilder.WARM, 0.22, 3.5, waterfront, 0.0, Vector3(0, 0, 1), Models.LAMP_ON_AT)
	glows.pool(Vector3(lamp.x, entry.y + 0.05, entry.z - 0.6), GlowBuilder.WARM, 4.5, 0.3)


func _build_lighthouses() -> void:
	var mb := MeshBuilder.new()
	for isl in map.islands:
		if isl.is_mainland or not isl.inhabited or rng.randf() > 0.5:
			continue
		var ang := rng.randf() * TAU
		var dir := Vector3(cos(ang), 0, sin(ang))
		var c := Vector3(isl.center.x, 0, isl.center.y)
		var r := 0.0
		while r < isl.radius * 1.6 and terrain.height_v(c + dir * r) > 4.8:
			r += 1.5
		# Never reached the water (the island runs into the hills): no lighthouse inland.
		if r >= isl.radius * 1.6:
			continue
		var p := c + dir * maxf(r - 9.0, 0.0)
		var h := terrain.height_v(p)
		if h < 3.6 or _is_blocked(p.x, p.z):
			continue
		var variant := floori(_hash(p.x, p.z) * Models.LIGHTHOUSE_VARIANTS)
		var gallery := Models.add_lighthouse(mb, Vector3(p.x, h - 0.3, p.z), variant, PI - ang)
		if variant < Models.LIGHTHOUSE_VARIANTS / 2:
			_place_keepers_house(mb, p, gallery.basis)
		for k in 3:
			var rail_angle := (k - 1) * TAU / 16.0
			var seat := gallery * Vector3(cos(rail_angle) * Models.LIGHTHOUSE_RAIL_RADIUS,
					Models.LIGHTHOUSE_RAIL_Y, sin(rail_angle) * Models.LIGHTHOUSE_RAIL_RADIUS)
			_perch(seat, seat, 0.0, Seagulls.Kind.LIGHTHOUSE)
		var lamp := gallery * (Vector3.UP * Models.LIGHTHOUSE_LENS_Y)
		var beacon := Color(1.0, 0.92, 0.75)
		glows.xform = Transform3D.IDENTITY
		glows.glow(lamp, beacon, 2.4, 9.0, true, 0.0, Vector3.ZERO, 0.0)
		glows.beam(lamp, beacon, 6.6, 225.0, 0.5, 0.3, _hash(p.x, p.z) * TAU)
		_block(p, 18.0)
	_add_mesh(mb.commit(), "Lighthouses")


## Sample the house's own footprint so rising ground cannot swallow its windows.
func _place_keepers_house(mb: MeshBuilder, tower: Vector3, basis: Basis) -> void:
	var style := floori(_hash(tower.z, tower.x) * Models.LIGHTHOUSE_HOUSES.size())
	for offset in [Vector3(10, 0, 3), Vector3(7, 0, 10), Vector3(7, 0, -10)]:
		var center: Vector3 = tower + basis * offset
		var high := terrain.height_v(center)
		var low := high
		var clear := true
		# Include the widest eaves and the front porch in the site check.
		for x in [-4.2, 0.0, 4.2]:
			for z in [-2.9, 0.0, 4.4]:
				var point := center + basis * Vector3(x, 0, z)
				var ground := terrain.height_v(point)
				high = maxf(high, ground)
				low = minf(low, ground)
				if _is_blocked(point.x, point.z):
					clear = false
		if clear and low > 2.0 and high - low < 2.1:
			center.y = high - 0.25
			Models.add_keepers_house(mb, Transform3D(basis, center), style)
			return


# --- Haul-outs -----------------------------------------------------------------------

## The seals' rock ledges: a low flat slab off the shore, dark and wet along the
## waterline, its top whitened by the birds, with a boulder or two about. Beaches
## and ledges are kept clear of trees and scattered rocks so there's room to lie.
func _build_haul_outs() -> void:
	var mb := MeshBuilder.new()
	var r := RandomNumberGenerator.new()
	for h in map.haul_outs:
		match h.kind:
			MapData.HaulOut.Kind.ROCK:
				r.seed = map.map_seed * 41 + h.id
				mb.xform = h.ledge
				var hx := h.ledge_size.x * 0.5
				var hz := h.ledge_size.z * 0.5
				var outline := PackedVector2Array()
				for k in 12:
					var a := TAU * k / 12.0
					var j := r.randf_range(0.8, 1.0)
					outline.append(Vector2(cos(a) * hx * j, sin(a) * hz * j))
				var wet := PackedVector2Array()
				for p in outline:
					wet.append(p * 1.02 + p.normalized() * 0.04)
				var grey := Color(0.44, 0.41, 0.4).lerp(Color(0.52, 0.47, 0.45), r.randf())
				mb.extrude(outline, -13.8 - h.top, 0.0, grey, grey.lerp(Color(0.8, 0.79, 0.74), 0.18), 1.3)
				mb.extrude(wet, -13.8 - h.top, -h.top + 0.22, Color(0.2, 0.2, 0.19), Color(0, 0, 0, 0), 1.3)
				for k in r.randi_range(1, 3):
					var at := Vector3(r.randf_range(-hx, hx) * 1.1, 0.0, r.randf_range(-hz, -hz * 0.3))
					var s := r.randf_range(0.6, 1.1)
					mb.cylinder(at + Vector3(0, -0.4, 0), s * 1.0, s * 0.35, s * 0.55 + 0.4, 5, grey.darkened(0.1),
						grey.lerp(Color(0.8, 0.79, 0.74), 0.15), r.randf() * TAU)
				_block(h.ledge.origin, maxf(hx, hz) + 1.5)
			MapData.HaulOut.Kind.BEACH:
				for sp in h.spots:
					_block(sp.at, 2.0)
					_block(sp.edge, 1.0)
	mb.xform = Transform3D.IDENTITY
	if not mb.is_empty():
		_add_mesh(mb.commit(), "HaulOutRocks")


# --- Vegetation ---------------------------------------------------------------------


func _forest_signature() -> String:
	return var_to_bytes([rng.state, _edge_rng.state, _blocked.keys()]).hex_encode().sha256_text()


func _build_vegetation() -> void:
	var forest: ForestPlacements
	if (
		scenery
		and scenery.forest_key == _forest_signature()
		and ResourceLoader.exists(OpeningScenery.FOREST)
	):
		forest = load(OpeningScenery.FOREST) as ForestPlacements
	if not forest:
		forest = await _scatter_vegetation()
	if _frames.cancelled:
		return
	edge_cards = forest.edge_cards
	rng.state = forest.rng_state
	_edge_rng.state = forest.edge_rng_state
	progress_range.emit(FOREST_UPLOAD_START, 1.0)
	await _eagle_trees(forest.pines)
	for list: Array[Transform3D] in [forest.pines, forest.rounds]:
		for xf in list:
			if not await _frames.can_continue():
				return
			_add_tree_cell(xf.origin)
	for c in edge_cards:
		_add_tree_cell(c)
	TreeModel.card_material().set_shader_parameter("map_half", terrain.half_size)
	TreeModel.card_material(true).set_shader_parameter("map_half", terrain.half_size)
	await _forest(TreeModel.variants(false), forest.pines, forest.pine_cols, "Pines")
	await _forest(TreeModel.variants(true), forest.rounds, forest.round_cols, "RoundTrees")
	var no_colors: Array[Color] = []
	await _multimesh(Models.rock(), forest.rocks, no_colors, "Rocks")


func _scatter_vegetation() -> ForestPlacements:
	var forest := ForestPlacements.new()
	var towns := map.towns

	var step := 8.1
	var hs := terrain.half_size - 9.0
	var z := -hs
	while z < hs:
		progress_range.emit(
			lerpf(VEGETATION_START, FOREST_UPLOAD_START, inverse_lerp(-hs, hs, z)),
			lerpf(VEGETATION_START, FOREST_UPLOAD_START, inverse_lerp(-hs, hs, minf(z + step, hs)))
		)
		if not await _frames.can_continue():
			return forest
		var x := -hs
		while x < hs:
			var px := x + rng.randf_range(-4.2, 4.2)
			var pz := z + rng.randf_range(-4.2, 4.2)
			x += step
			var h := terrain.height_at(px, pz)
			# Open water gets nothing (and draws no random numbers), so skip the slope.
			if h <= -3.0 or _is_blocked(px, pz):
				continue
			var slope := Vector2(terrain.height_at(px + 3.0, pz) - terrain.height_at(px - 3.0, pz),
				terrain.height_at(px, pz + 3.0) - terrain.height_at(px, pz - 3.0)).length() / 6.0
			if h > 3.9 and slope < 1.0:
				var density := tree_density(px, pz, h)
				var upland := smoothstep(12.0, 36.0, h)
				var near_town := false
				for isl in towns:
					var town_r := sqrt(isl.population / 90.0) * 9.0 + 18.0
					if Vector2(px - isl.town_center.x, pz - isl.town_center.z).length() < town_r:
						near_town = true
						break
				if near_town:
					density *= 0.2
				if rng.randf() > density:
					continue
				var cs := card_share(px, pz)
				if cs > 0.0 and _edge_rng.randf() < cs:
					# A card stands for the ~7 trees around it (Backdrop: one per 420 m²).
					if _edge_rng.randf() < 81.0 / 420.0:
						forest.edge_cards.append(Vector3(px, h, pz))
					continue
				var s := rng.randf_range(0.75, 1.35) * (1.0 + upland * 0.25)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.2), s) * Models.LEGACY_SCALE)
				var xf := Transform3D(basis, Vector3(px, h - 0.3, pz))
				var tint := Color(rng.randf_range(0.8, 1.0), rng.randf_range(0.85, 1.0), rng.randf_range(0.8, 0.95))
				# Darkening toward the cards' shade where they mix in.
				tint = tint.darkened(cs * 0.15)
				if rng.randf() < (0.45 if near_town else 0.2):
					forest.rounds.append(xf)
					forest.round_cols.append(tint)
				else:
					forest.pines.append(xf)
					forest.pine_cols.append(tint)
			elif (h > -3.0 and h < 2.1 and rng.randf() < 0.14) or (h > 2.1 and slope >= 1.0 and rng.randf() < 0.1):
				var s := rng.randf_range(0.5, 1.7)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(0.8, 1.4), s, s) * Models.LEGACY_SCALE)
				forest.rocks.append(Transform3D(basis, Vector3(px, h, pz)))
		z += step
	forest.rng_state = rng.state
	forest.edge_rng_state = _edge_rng.state
	return forest


## Rock along the shores: big faceted blocks stacked into the steep faces, turned
## along the shore and half-buried, and boulders and stacks in the shallows at their
## foot. The terrain's painted cliff stays behind them and takes over far away.
func _build_shore_rocks() -> void:
	if not (SHORE_ROCKS or OS.has_environment("TIDEWAYS_SHORE_ROCKS")) \
			or OS.has_environment("TIDEWAYS_NO_SHORE_ROCKS"):
		return
	var t0 := Time.get_ticks_msec()
	var r := RandomNumberGenerator.new()
	r.seed = map.map_seed * 53 + 11
	var cliff_kit := Models.rock_kit("cliff")
	var boulder_kit := Models.rock_kit("boulder")
	var cliffs: Array = []
	var boulders: Array = []
	for i in cliff_kit.size():
		cliffs.append([] as Array[Transform3D])
		boulders.append([] as Array[Transform3D])
	var vn := terrain.n + 1
	var cell := Terrain.CELL
	var hs := terrain.half_size
	lift_side = ceili(hs * 2.0 / LIFT_CELL)
	grass_lift.resize(lift_side * lift_side)
	for j in range(4, vn - 4):
		if not await _frames.can_continue():
			return
		for i in range(4, vn - 4):
			var h := terrain.h_grid[j * vn + i]
			if h < -4.0 or h > 45.0:
				continue
			var gx := (terrain.h_grid[j * vn + i + 1] - terrain.h_grid[j * vn + i - 1]) / (2.0 * cell)
			var gz := (terrain.h_grid[(j + 1) * vn + i] - terrain.h_grid[(j - 1) * vn + i]) / (2.0 * cell)
			var slope := sqrt(gx * gx + gz * gz)
			var cliff := slope > 0.75 and h > -1.5
			var shallows := h > -3.2 and h < 1.0
			if not cliff and not shallows:
				continue
			var x := -hs + i * cell + r.randf_range(-0.5, 0.5) * cell
			var z := -hs + j * cell + r.randf_range(-0.5, 0.5) * cell
			if _is_blocked(x, z):
				continue
			# Downhill, i.e. out to sea for a shore.
			var out := Vector3(-gx, 0.0, -gz).normalized() if slope > 0.01 else Vector3(1, 0, 0)
			var side := Vector3(-out.z, 0, out.x)
			var along := atan2(out.x, out.z) + PI * 0.5
			if cliff and r.randf() < 0.5:
				# Stand a block at the foot of the face, tall enough to reach its lip.
				var p := Vector3(x, 0.0, z)
				var top := maxf(terrain.height_at(p.x - out.x * 5.0, p.z - out.z * 5.0), h)
				var foot := maxf(minf(terrain.height_at(p.x + out.x * 5.0, p.z + out.z * 5.0), h), -2.0)
				# Only faces that come down to the water: inland slopes keep their painted
				# crags, and a low step stays grass.
				if foot > 2.5 or top - foot < 1.5:
					continue
				var tall := clampf(top - foot, 2.0, 12.0) * r.randf_range(0.95, 1.15)
				var wide := clampf(tall * r.randf_range(0.7, 1.2), 3.0, 9.0)
				p += out * r.randf_range(0.5, 2.0) + side * r.randf_range(-1.0, 1.0)
				p.y = foot - tall * 0.15
				var b := Basis(Vector3.UP, along + r.randf_range(-0.3, 0.3))
				# Leaning back into the hill a little.
				b = Basis(side, r.randf_range(0.0, 0.15)) * b
				b = b.scaled(Vector3(wide, tall, maxf(wide * 0.7, 3.0)))
				var vi := r.randi() % cliff_kit.size()
				var xf := Transform3D(b, p)
				cliffs[vi].append(xf)
				_lift_cap(xf, cliff_kit[vi].get_meta("caps"))
			if shallows and r.randf() < (0.18 if slope > 0.5 else 0.03):
				for k in r.randi_range(1, 3):
					var s := r.randf_range(0.8, 3.0) if r.randf() < 0.8 else r.randf_range(3.5, 6.0)
					var p := Vector3(x, 0.0, z) + out * r.randf_range(0.0, 6.0) + side * r.randf_range(-4.0, 4.0)
					var gh := terrain.height_at(p.x, p.z)
					if gh < -4.0:
						continue
					p.y = gh - s * 0.2
					var b := Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s, s * r.randf_range(0.7, 1.3), s * r.randf_range(0.8, 1.1)))
					boulders[r.randi() % boulder_kit.size()].append(Transform3D(b, p))
	var no_colors: Array[Color] = []
	var count := 0
	for i in cliff_kit.size():
		var c: Array[Transform3D] = cliffs[i]
		var bo: Array[Transform3D] = boulders[i]
		count += c.size() + bo.size()
		await _multimesh(cliff_kit[i], c, no_colors, "ShoreCliffs%d" % i)
		await _multimesh(boulder_kit[i], bo, no_colors, "ShoreBoulders%d" % i)
	print("Shore rocks: %d pieces (%d ms)" % [count, Time.get_ticks_msec() - t0])


## Marks the grass lift cells whose middle lies on a rock's cap (pulled in a metre
## from its edge, so blades don't hang over it) with the cap's height there.
func _lift_cap(xf: Transform3D, caps: PackedVector3Array) -> void:
	if caps.is_empty():
		return
	var w := PackedVector3Array()
	w.resize(caps.size())
	var mid := Vector3.ZERO
	for k in caps.size():
		w[k] = xf * caps[k]
		mid += w[k]
	mid /= caps.size()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var reach := 0.0
	for k in w.size():
		reach = maxf(reach, Vector2(w[k].x - mid.x, w[k].z - mid.z).length())
	if reach < 1.6:
		return
	var pull := 1.0 / reach
	for k in w.size():
		w[k] = w[k].lerp(Vector3(mid.x, w[k].y, mid.z), pull)
		lo = Vector2(minf(lo.x, w[k].x), minf(lo.y, w[k].z))
		hi = Vector2(maxf(hi.x, w[k].x), maxf(hi.y, w[k].z))
	var hs := terrain.half_size
	for cj in range(maxi(floori((lo.y + hs) / LIFT_CELL), 0), mini(ceili((hi.y + hs) / LIFT_CELL), lift_side)):
		for ci in range(maxi(floori((lo.x + hs) / LIFT_CELL), 0), mini(ceili((hi.x + hs) / LIFT_CELL), lift_side)):
			var q := Vector2(-hs + (ci + 0.5) * LIFT_CELL, -hs + (cj + 0.5) * LIFT_CELL)
			for k in range(0, w.size(), 3):
				var a := w[k]
				var b := w[k + 1]
				var c := w[k + 2]
				var d := (b.z - c.z) * (a.x - c.x) + (c.x - b.x) * (a.z - c.z)
				if absf(d) < 1e-6:
					continue
				var l1 := ((b.z - c.z) * (q.x - c.x) + (c.x - b.x) * (q.y - c.z)) / d
				var l2 := ((c.z - a.z) * (q.x - c.x) + (a.x - c.x) * (q.y - c.z)) / d
				if l1 < 0.0 or l2 < 0.0 or l1 + l2 > 1.0:
					continue
				var h := a.y * l1 + b.y * l2 + c.y * (1.0 - l1 - l2)
				var v := clampi(roundi((h + 4.0) * 4.0), 1, 255)
				var o := cj * lift_side + ci
				grass_lift[o] = maxi(grass_lift[o], v)
				break


func lift_image() -> Image:
	return Image.create_from_data(lift_side, lift_side, false, Image.FORMAT_R8, grass_lift)




func _marina_gate(m: MapData.Marina) -> void:
	var xf := m.xform()
	var face := -12.0
	var u := 4.0
	while u > -20.0:
		if terrain.height_v(xf * Vector3(0, 0, u)) > DockKit.HIGH:
			face = u
			break
		u -= 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = map.map_seed * 97 + m.id * 13 + 5
	var arch_path: String = MARINA_ARCHES[rng.randi_range(0, MARINA_ARCHES.size() - 1)]
	var arch := Models._cached(arch_path, func(): return ModelParts.baked(arch_path).commit())
	# Over the pier's foot, or over the top of its cliff stair where it has one.
	var at := Vector3(
		0, maxf(DockKit.HIGH, terrain.height_v(xf * Vector3(0, 0, face + 1.0))), face + 1.0
	)
	if _marina_stair_tops.has(m.id):
		at = _marina_stair_tops[m.id]
	_add_mesh(arch, "MarinaArch_" + str(m.id)).transform = (xf * Transform3D(Basis.IDENTITY, at))
	# The office stands on the land to one side, its front to the walkway.
	var off_u := minf(at.z, face) - 7.0
	var off_c := at.x
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	for s2: float in [side, -side]:
		var off_v := off_c + s2 * (DockKit.MAIN_WIDTH * 0.5 + 6.0)
		var c := xf * Vector3(off_v, 0, off_u)
		var h := terrain.height_v(c)
		var lo := h
		var hi := h
		for o: Vector3 in [
			Vector3(4, 0, 4), Vector3(-4, 0, 4), Vector3(4, 0, -4), Vector3(-4, 0, -4)
		]:
			var hh := terrain.height_v(xf * (Vector3(off_v, 0, off_u) + o))
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
		if lo < 1.0 or hi - lo > KIT_MAX_DROP:
			continue
		var yaw := -s2 * PI * 0.5  # front (+Z) turned to face the pier
		var basis := xf.basis * Basis(Vector3.UP, yaw)
		terrain.level_now(c, basis.z, -4.5, 4.5, -4.5, 4.5, h, KIT_LOT_BLEND)
		var office := Models._cached(
			MARINA_OFFICE,
			func():
				var mb := MeshBuilder.new()
				Models._append_part(mb, ModelParts.baked(MARINA_OFFICE), Transform3D.IDENTITY)
				mb.box(
					Vector3(0, -KIT_MAX_DROP / 2, 0),
					Vector3(7.6, KIT_MAX_DROP, 6.8),
					Models.KIT_FOUNDATION
				)
				return mb.commit()
		)
		_add_mesh(office, "MarinaOffice_" + str(m.id)).transform = (Transform3D(
			basis, Vector3(c.x, h, c.z)
		))
		_block(c, 7.0)
		return


## Fit the authored 2.8 m gangway against the jetty between two mooring cleats.
## The deck surface is local Y=0 and the opening in its railing is on the -X side.
func _marina_restaurant(m: MapData.Marina) -> void:
	var center := Vector3(DockKit.MAIN_WIDTH * 0.5 + 2.8 + 7.0, DockKit.HIGH + 0.645, 30.0 - 4.7)
	for x: float in [-7.0, 0.0, 7.0]:
		for z: float in [-4.0, 1.0, 6.0]:
			if terrain.height_v(m.at(center.z + z, center.x + x)) >= 0.0:
				return
	var model: String = PIER_RESTAURANTS[m.id % PIER_RESTAURANTS.size()]
	var path := "res://assets/models/coastal_shops/%s.glb" % model
	var mesh := Models._cached(
		path,
		func():
			var shell := MeshBuilder.new()
			Models._append_part(shell, ModelParts.baked(path), Transform3D.IDENTITY)
			return CoastalStorefront.finish(shell, model)
	)
	var dining := _add_mesh(mesh, model + "_" + str(m.id))
	dining.transform = m.xform() * Transform3D(Basis.IDENTITY, center)




## The authored airstrips: the runway on its graded strip (MapGenerator._grade_airstrips),
## an apron at the head of its taxiway exit lined with the airfield kit (tower, flight
## office, hangars), planes parked on it, a windsock and a chain-link fence round the
## back. The runway's edge lights glow at night. Trees and houses keep off.
func _build_airstrips() -> void:
	for isl in map.islands:
		if not isl.airstrip:
			continue
		var d := isl.airstrip_dir
		var xf := Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), isl.airstrip_at)
		# Tipped to the strip's grade, as a shear so it stays plumb.
		var tilted := xf
		tilted.basis.x = d + Vector3.UP * isl.airstrip_slope
		tilted.origin += Vector3.UP * STRIP_LIFT
		var slope := isl.airstrip_slope
		var on_strip := func(x: float, z: float, yaw := 0.0) -> Transform3D:
			return xf * Transform3D(Basis(Vector3.UP, yaw), Vector3(x, slope * x + STRIP_LIFT, z))
		var runway := Models._cached(RUNWAY, func(): return ModelParts.baked(RUNWAY).commit())
		_add_mesh(runway, isl.name + " Runway", false).transform = tilted
		# The apron: asphalt from the taxiway mouth to the building row, a yellow lead-in line.
		var mb := MeshBuilder.new()
		mb.xform = tilted
		var ac := Vector3((APRON_X.x + APRON_X.y) * 0.5, 0.035, (APRON_Z.x + APRON_Z.y) * 0.5)
		mb.box(ac, Vector3(APRON_X.y - APRON_X.x, 0.07, APRON_Z.y - APRON_Z.x), APRON_COLOR)
		mb.box(
			Vector3(ac.x, -0.41, ac.z),
			Vector3(APRON_X.y - APRON_X.x + 3.0, 0.8, APRON_Z.y - APRON_Z.x + 3.0),
			Color(0.28, 0.27, 0.215)
		)
		mb.box(Vector3(-141.0, 0.07, -44.0), Vector3(0.25, 0.02, 24.0), APRON_LINE)
		mb.box(
			Vector3(ac.x, 0.07, -50.0), Vector3(APRON_X.y - APRON_X.x - 8.0, 0.02, 0.25), APRON_LINE
		)
		for px: float in STANDS:
			mb.box(Vector3(px, 0.07, STAND_Z), Vector3(0.25, 0.02, 10.0), APRON_LINE)
		_add_mesh(mb.commit(), isl.name + " Apron", false)
		var hangar := Models._cached(HANGAR, func(): return ModelParts.baked(HANGAR).commit())
		var hxf: Transform3D = on_strip.call(HANGAR_AT.x, HANGAR_AT.z)
		_add_mesh(hangar, isl.name + " Hangar").transform = hxf
		_entry_light(hxf, Vector3(0.0, 9.2, 7.8), Vector3(0.0, 0.3, 9.0), false)
		for b: Array in AIRFIELD_ROW:
			var path: String = AIRFIELD % b[0]
			var m := Models._cached(path, func(): return ModelParts.baked(path).commit())
			var bxf: Transform3D = on_strip.call(b[1], b[2], b[3])
			_add_mesh(m, "%s %s" % [isl.name, b[0]]).transform = bxf
			_entry_light(bxf, Vector3(0.0, 3.2, 5.0), Vector3(0.0, 0.1, 6.0), false)
		# Planes are AirTraffic's: it parks, lands and launches them (see air_traffic.gd).
		airfields.append(AirTraffic.Field.new(isl.name, xf, slope, STRIP_LIFT, STANDS, STAND_Z))
		_airfield_road(isl, on_strip)
		_airfield_windsock(on_strip.call(-56.0, -27.0), isl.name)
		_airfield_fence(on_strip, isl.name)
		# Edge lights (runway model: every 46 m, 11.8 m off the centreline).
		glows.xform = tilted
		var lx := -230.0
		while lx <= 230.0:
			for side: float in [-11.8, 11.8]:
				glows.glow(
					Vector3(lx, 0.45, side),
					GlowBuilder.WARM,
					0.9,
					4.0,
					false,
					0.0,
					Vector3.ZERO,
					Models.LAMP_ON_AT
				)
			lx += 46.0
		for end: float in [-241.0, 241.0]:
			for side: float in [-9.0, -4.5, 0.0, 4.5, 9.0]:
				glows.glow(
					Vector3(end, 0.3, side),
					GlowBuilder.GREEN,
					0.8,
					4.0,
					false,
					0.0,
					Vector3.ZERO,
					Models.LAMP_ON_AT
				)
		var u := -250.0
		while u <= 250.0:
			for v: float in [-30.0, -18.0, -6.0, 6.0, 18.0, 30.0]:
				_block(xf * Vector3(u, 0, v), 9.0)
			u += 9.0
		var bu := APRON_X.x - 6.0
		while bu <= APRON_X.y + 6.0:
			for v: float in [36.0, 48.0, 60.0, 72.0, 82.0]:
				_block(xf * Vector3(bu, 0, -v), 9.0)
			bu += 9.0


## A road from the apron's gate to the nearest street of a town on the same island:
## out along the apron's line, then straight across the land. None if it would
## have to cross water or run too far.
func _airfield_road(isl: MapData.Island, on_strip: Callable) -> void:
	var gate: Vector3 = (on_strip.call(GATE.x, GATE.y) as Transform3D).origin
	var out: Vector3 = (on_strip.call(GATE.x + 30.0, GATE.y) as Transform3D).origin
	var best := Vector3.ZERO
	var best_d := INF
	var best_town: MapData.Town = null
	var best_lane := -1  # plan street (road_lanes index) the road joins, if any
	for t in map.towns:
		if t.island != map.islands.find(isl):
			continue
		var lines: Array[PackedVector3Array] = [t.road_main_a, t.road_main_b]
		lines.append_array(t.road_cross)
		lines.append_array(t.road_lanes)
		for li in lines.size():
			for q in lines[li]:
				var dd := Vector2(q.x - out.x, q.z - out.z).length()
				if dd < best_d:
					best_d = dd
					best = q
					best_town = t
					best_lane = li - (lines.size() - t.road_lanes.size())
	if best_d > 1600.0:
		print("airport road: no town street near ", isl.name)
		return
	var pts := PackedVector3Array([gate])
	var n := maxi(2, ceili(best_d / 6.0))
	for i in range(0, n + 1):
		var q := out.lerp(best, float(i) / n)
		var h := terrain.height_at(q.x, q.z)
		if h < 0.6:
			print("airport road: water in the way on ", isl.name)
			return
		pts.append(Vector3(q.x, h + 0.15, q.z) if i < n else best)
	pts[1].y = out.y
	# The street it joins is paved from the start, and so the way back to the square.
	if best_town != null and best_lane >= 0:
		best_town.street_pinned[best_lane] = true
	var mb := MeshBuilder.new()
	RoadMesh.strip(mb, pts, ROAD, RoadMesh.Style.DASHED, func(_s: float) -> float: return 1.0)
	var mat := ShaderMaterial.new()
	mat.shader = load(ROAD_SHADER)
	_add_mesh(mb.commit(mat), isl.name + " AirportRoad", false)
	for i in range(0, pts.size(), 2):
		_block_road(pts[i], 9.0)


## The windsock, its streaming animation looped.
func _airfield_windsock(at: Transform3D, isl_name: String) -> void:
	var scene := load(WINDSOCK) as PackedScene
	if scene == null:
		return
	var ws := scene.instantiate() as Node3D
	ws.name = isl_name + " Windsock"
	ws.transform = at
	root.add_child(ws)
	var anim := ws.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null and not anim.get_animation_list().is_empty():
		var a := anim.get_animation(anim.get_animation_list()[0])
		a.loop_mode = Animation.LOOP_LINEAR
		anim.play(anim.get_animation_list()[0])


## Chain-link fence round the back of the airfield: along FENCE_Z behind the
## building row and down both sides to the runway's shoulder.
func _airfield_fence(on_strip: Callable, isl_name: String) -> void:
	var scene := load(CHAIN_LINK) as PackedScene
	if scene == null:
		return
	var fence := Node3D.new()
	fence.name = isl_name + " AirfieldFence"
	root.add_child(fence)
	var span := 2.4
	var x0 := APRON_X.x - 6.0
	var x1 := APRON_X.y + 6.0
	var runs := [
		[Vector2(x0, FENCE_Z), Vector2(x1, FENCE_Z)],
		[Vector2(x0, -22.0), Vector2(x0, FENCE_Z)],
		[Vector2(x1, FENCE_Z), Vector2(x1, GATE.y - 6.0)],
		[Vector2(x1, GATE.y + 6.0), Vector2(x1, -22.0)]
	]
	for r: Array in runs:
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		var n := ceili(a.distance_to(b) / span)
		var dir := (b - a).normalized()
		var yaw := atan2(-dir.y, dir.x)
		for i in n:
			var p := a + dir * span * i
			var f := scene.instantiate() as Node3D
			f.transform = on_strip.call(p.x, p.y, yaw)
			fence.add_child(f)


## The marina from the dock kit: a fixed pier on piles from the shore, a ramp down
## to the T-head float, and finger floats between the berths.
func _marina_docks(m: MapData.Marina) -> void:
	if not DockKit.available():
		return
	var kit := DockKit.new()
	kit.name = map.islands[m.island].name + " MarinaDocks" + str(m.id)
	root.add_child(kit)
	kit.transform = m.xform()
	var p := Vector3(0, DockKit.HIGH, -12.0)
	while p.z < MARINA_HEAD_C - DockKit.MAIN_WIDTH * 0.5 - DockKit.RUN * 2.0 - 0.01:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.PILES)
	p = kit.add_ramp(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.LOW)
	kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.FLOATS)
	var plan := _marina_plan(m)
	# The head reaches just past the outermost branch on each side; drop branches
	# until it (and the water either side of it) stays clear of the island.
	var reach: Array[float] = []
	for si in 2:
		var sp: Dictionary = plan[si]
		var side := -1.0 if si == 0 else 1.0
		var at := 21.0
		while true:
			var outer: float = (
				21.0 + sp.shift + sp.pitch * (sp.count - 0.5) + DockKit.MAIN_WIDTH * 0.5
				if sp.count > 0
				else 21.0
			)
			at = ceilf((outer - 21.0) / DockKit.RUN) * DockKit.RUN + 21.0
			if sp.count == 0 or _marina_head_clear(m, side, at):
				break
			sp.count -= 1
		reach.append(at)
	_place_marina_branches(m, plan, reach)
	var extension := m.extra_arm
	if extension != Vector3i.ZERO:
		var end := int(extension.x > 0)
		if _extension_clear(m, extension, reach[end]):
			reach[end] = _head_reach(extension.x)
		else:
			extension = Vector3i.ZERO
	# The tall ship's marina runs its head on past the branches on whichever side
	# stays clear, and she lies along its seaward face out there.
	m.tall_ship = false
	if map.tall_ship_candidate(m) and map.tall_ship_marina() == null:
		for si: int in [1, 0]:
			var side := -1.0 if si == 0 else 1.0
			var longer := reach[si] + TALL_SHIP_HEAD
			if _marina_head_clear(m, side, longer):
				m.tall_ship = true
				m.tall_ship_yaw = (
					atan2(m.lateral().x, m.lateral().z)
					if side > 0.0
					else atan2(-m.lateral().x, -m.lateral().z)
				)
				var c := Vector3(
					side * (reach[si] + TALL_SHIP_HEAD * 0.5 + 2.0),
					0,
					MARINA_HEAD_C + DockKit.MAIN_WIDTH * 0.5 + TALL_SHIP_OFF
				)
				m.tall_ship_at = m.xform() * c
				m.tall_ship_at.y = 0.0
				reach[si] = longer
				break
	var h := Vector3(-reach[0], DockKit.LOW, MARINA_HEAD_C)
	for k in roundi((reach[0] + reach[1]) / DockKit.RUN):
		h = kit.add_deck(DockKit.Width.MAIN, h, Vector2(1, 0), DockKit.Support.FLOATS)
	var edge := MARINA_HEAD_C + DockKit.MAIN_WIDTH * 0.5
	for b in Layout.MARINA_BERTHS + 1:
		var v := m.berth_v(b) - Layout.MARINA_BERTH_SPACING * 0.5
		var fp := kit.add_deck(
			DockKit.Width.FINGER,
			Vector3(v, DockKit.LOW, edge),
			Vector2(0, 1),
			DockKit.Support.FLOATS
		)
		kit.add_deck(DockKit.Width.FINGER, fp, Vector2(0, 1), DockKit.Support.FLOATS)
	_marina_branches(m, kit, plan, edge, extension)
	_marina_cliff_stair(m, kit)
	if not OS.has_environment("TW_NO_DOCK_BAKE"):
		kit.bake()


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


## Keep the occupied fingers out of ferry berths. When the opposite end of
## the head has room, move the whole branch with its slips and fairway.
func _place_marina_branches(
	m: MapData.Marina, plan: Array[Dictionary], reach: Array[float]
) -> void:
	var xf := m.xform().affine_inverse()
	var berths: Array[PackedVector2Array] = []
	for town in map.dock_towns():
		for i in town.slips.size():
			var centre := xf * town.berth_center(i)
			var half := xf.basis * town.dock_dir * Layout.FERRY_HALF
			berths.append(PackedVector2Array([_xz(centre - half), _xz(centre + half)]))
	for si in 2:
		var side := -1.0 if si == 0 else 1.0
		var sp: Dictionary = plan[si]
		sp.positions = []
		for k in sp.count:
			var bv: float = side * (21.0 + sp.shift + sp.pitch * (k + 0.5))
			if _branch_at_terminal(bv, berths):
				var other := 1 - si
				var alternative: float = -side * (reach[other] + sp.pitch)
				if (
					not _branch_at_terminal(alternative, berths)
					and _marina_head_clear(m, -side, absf(alternative))
				):
					bv = alternative
					reach[other] = _head_reach(bv)
			sp.positions.append(bv)
	reach.fill(21.0)
	for sp in plan:
		for bv: float in sp.positions:
			var si := int(bv > 0.0)
			reach[si] = maxf(reach[si], _head_reach(bv))


func _head_reach(bv: float) -> float:
	var span := absf(bv) + DockKit.MAIN_WIDTH * 0.5 - 21.0
	return 21.0 + ceilf(span / DockKit.RUN) * DockKit.RUN


func _branch_at_terminal(bv: float, berths: Array[PackedVector2Array]) -> bool:
	# At most 13 six-metre runs plus the finger at the tip. Allow the 14 m
	# occupied finger and the beam of the widest ferry at the berth.
	var start := Vector2(bv, MARINA_HEAD_C)
	var end := start + Vector2.DOWN * (14.0 * DockKit.RUN)
	for berth in berths:
		var closest := Geometry2D.get_closest_points_between_segments(
			start, end, berth[0], berth[1]
		)
		if closest[0].distance_to(closest[1]) < 36.0:
			return true
	return false


## Both hulls and their exit lanes need open water, including the last 24 m
## past the arm. Leave a full fairway between the arm and the previous docks.
func _extension_clear(m: MapData.Marina, arm: Vector3i, previous: float) -> bool:
	if absf(arm.x) - previous < 42.0 or not _marina_head_clear(m, signf(arm.x), _head_reach(arm.x)):
		return false
	var xf := m.xform()
	var runs := ceili((arm.y + arm.z) * 0.5) + 1
	var end := MARINA_HEAD_C + DockKit.MAIN_WIDTH * 0.5 + runs * DockKit.RUN + 24.0
	for u in range(int(MARINA_HEAD_C), ceili(end) + 4, 3):
		for v in range(-27, 28, 3):
			var p := xf * Vector3(arm.x + v, 0, u)
			if terrain.height_v(p) > -3.0 or Layout.in_slip_approach(map, p):
				return false
	return true


## Deep water all along the head out to `to` on one side, with room for slips
## on its shoreward and seaward faces.
func _marina_head_clear(m: MapData.Marina, side: float, to: float) -> bool:
	var xf := m.xform()
	var v := 21.0
	while v <= to + 14.0:
		for u: float in [MARINA_HEAD_C - 14.0, MARINA_HEAD_C, MARINA_HEAD_C + 14.0]:
			if terrain.height_v(xf * Vector3(side * v, 0, u)) > -2.0:
				return false
		v += 3.0
	# Branches run well off the head both ways; keep all of that out of any
	# ferry slip's approach, or the ferries can never get in.
	var bv := 21.0
	while bv <= to + 14.0:
		var u := MARINA_HEAD_C - 60.0
		while u <= MARINA_HEAD_C + 100.0:
			if _in_slip_approach(xf * Vector3(side * bv, 0, u)):
				return false
			u += 10.0
		bv += 10.0
	return true


## Inside the water a ferry needs to reach one of the island's terminals or dock sites.
func _in_slip_approach(p: Vector3) -> bool:
	return Layout.in_slip_approach(map, p)


## Each side of the head gets a run of branch docks, packed close like a real
## marina: a few metres out past the visitor berths, a fairway apart. Bigger
## towns get more branches.
func _marina_plan(m: MapData.Marina) -> Array[Dictionary]:
	var lots := 0
	for t in map.towns:
		if t.island == m.island:
			lots = maxi(lots, t.growth_lots.size())
	var most := 2 if lots < 80 else (3 if lots < 160 else 4)
	var r := RandomNumberGenerator.new()
	r.seed = m.id * 977 + m.island * 31 + 5
	var plan: Array[Dictionary] = []
	for side in 2:
		(
			plan
			. append(
				{
					shift = 6.0 * r.randi_range(1, 2),
					pitch = 50.0 + 2.0 * r.randi_range(0, 2),  # fingers + hulls both sides leave a ~22 m fairway
					count = r.randi_range(maxi(most - 1, 1), most),
					seed = r.randi(),
				}
			)
		)
	return plan


## Branch docks cross the head (the spine) like the ribs of a fish, long runs of
## 12 m finger slips down both sides, seaward and, where it is deep enough,
## shoreward too. About one slip in five is under a boathouse, kept together at
## a branch's outer end; nearly every open slip holds a boat.
func _marina_branches(
	m: MapData.Marina, kit: Node3D, plan: Array[Dictionary], edge: float, extension: Vector3i
) -> void:
	var xf := m.xform()
	var mb := MeshBuilder.new()
	mb.xform = xf
	glows.xform = xf
	var outer: Array = [[], []]
	for si in 2:
		var sp: Dictionary = plan[si]
		var r := RandomNumberGenerator.new()
		r.seed = sp.seed
		for bv: float in sp.positions:
			# Retain this branch's original occupied and covered slips when moved.
			var side := -1.0 if si == 0 else 1.0
			var sea: int = 5 + r.randi_range(0, 4) + sp.count
			var land := r.randi_range(1, 4)
			var reach_n := _marina_branch(m, kit, r, bv, 1.0, sea, side, mb, sp.pitch)
			_marina_branch(m, kit, r, bv, -1.0, land, side, mb, sp.pitch)
			var end := int(bv > 0.0)
			if reach_n > 0 and (outer[end].is_empty() or absf(bv) > absf(outer[end][0])):
				outer[end] = [bv, signf(bv), reach_n]
	if extension != Vector3i.ZERO:
		var r := RandomNumberGenerator.new()
		r.seed = map.map_seed + m.id
		var fleet := Vector2i(extension.y, extension.z)
		var runs := ceili((fleet.x + fleet.y) * 0.5) + 1
		var side := signf(extension.x)
		var n := _marina_branch(m, kit, r, extension.x, 1.0, runs, side, mb, 54.0, fleet)
		outer[int(side > 0.0)] = [float(extension.x), side, n]
	outer = outer.filter(func(arm: Array): return not arm.is_empty())
	_marina_seaplane_dock(m, kit, outer, edge, mb)
	if not mb.is_empty():
		_add_mesh(mb.commit(), map.islands[m.island].name + " MarinaFurniture")


## One arm of a branch from the head's face at `u0`, `runs` long toward `dir`
## (+1 seaward), cut short of shallow water.
## Boats in the seaward arms' slips are real vessels (MarineTraffic spawns them
## from m.slips); the shoreward arms, boxed in by the head, keep still props.
func _marina_branch(
	m: MapData.Marina,
	kit: Node3D,
	r: RandomNumberGenerator,
	bv: float,
	dir: float,
	runs: int,
	side: float,
	mb: MeshBuilder,
	pitch: float,
	resident_fleet := Vector2i.ZERO
) -> int:
	var u0 := MARINA_HEAD_C + dir * DockKit.MAIN_WIDTH * 0.5
	var xf := m.xform()
	var n := 0
	while n < runs:
		var ok := true
		for dv: float in [-14.0, 0.0, 14.0]:
			if terrain.height_v(xf * Vector3(bv + dv, 0, u0 + dir * DockKit.RUN * (n + 1))) > -2.0:
				ok = false
		if not ok:
			break
		n += 1
	if n < 2:
		return 0
	var p := Vector3(bv, DockKit.LOW, u0)
	for i in n:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, dir), DockKit.Support.FLOATS)
	_marina_furniture(kit, mb, r, bv, u0, dir, n)
	var fingers := n
	var covered := maxi(1 if dir > 0 else 0, roundi((fingers - 1) * 2 / 5.0))
	for fs: float in [-1.0, 1.0]:
		var x0 := bv + fs * DockKit.MAIN_WIDTH * 0.5
		for j in fingers:
			var fp := Vector3(x0, DockKit.LOW, u0 + dir * DockKit.RUN * (j + 0.5))
			for q in 2:
				fp = kit.add_deck(DockKit.Width.FINGER, fp, Vector2(fs, 0), DockKit.Support.FLOATS)
		for j in fingers - 1:
			var su := u0 + dir * DockKit.RUN * (j + 1.0)
			var from_end := fingers - 2 - j
			var is_cov := (
				resident_fleet == Vector2i.ZERO
				and from_end * 2 + (0 if fs == side else 1) < covered
			)
			if is_cov:
				kit.add_boathouse(
					DockKit.Boathouse.OPEN if r.randf() < 0.6 else DockKit.Boathouse.ENCLOSED,
					Vector3(x0, DockKit.LOW, su),
					Vector2(fs, 0)
				)
			if resident_fleet == Vector2i.ZERO and r.randf() < (0.3 if is_cov else 0.12):
				continue
			var sail := not is_cov and r.randf() < 0.35
			if resident_fleet != Vector2i.ZERO:
				var index := j * 2 + int(fs > 0.0)
				var total := resident_fleet.x + resident_fleet.y
				if index >= total:
					continue
				sail = (
					floori(float(index + 1) * resident_fleet.x / total)
					> floori(float(index) * resident_fleet.x / total)
				)
			var model: String = (
				"" if sail else MARINA_SLIP_BOATS[r.randi() % MARINA_SLIP_BOATS.size()]
			)
			var yaw := 0.0 if r.randf() < 0.5 else PI
			if dir > 0.0:
				var fair := bv + fs * pitch * 0.5
				var bow := m.lateral() * -fs
				var hull_bounds := AABB() if sail else VesselAppearance.art_mesh(model).get_aabb()
				(
					m
					. slips
					. append(
						{
							hull_bounds = hull_bounds,
							at = _xz(m.at(su, x0 + fs * 6.5)),
							out = _xz(m.at(su, fair)),
							mouth = _xz(m.at(u0 + dir * (DockKit.RUN * n + 24.0), fair)),
							yaw = atan2(bow.x, bow.z),
							sail = sail,
							model = model,
						}
					)
				)
			else:
				var boat: Node3D
				if sail:
					var mi := MeshInstance3D.new()
					mi.mesh = Models.sailboat_furled()
					boat = mi
				else:
					boat = (load(model) as PackedScene).instantiate() as Node3D
				kit.add_child(boat)
				boat.transform = Transform3D(
					Basis(Vector3.UP, fs * PI * 0.5 + yaw), Vector3(x0 + fs * 6.5, 0.0, su)
				)
				if sail:
					# (After the transform, which would reset it: the sloop is built a third size.)
					boat.scale = Vector3.ONE * Models.LEGACY_SCALE
			# Fenders over the finger edges either side of the hull.
			for e: float in [-1.0, 1.0]:
				for along: float in [4.0, 8.5]:
					_marina_prop(
						kit,
						MARINA_FENDER,
						Vector3(
							x0 + fs * along,
							DockKit.LOW,
							su + e * (DockKit.RUN - DockKit.FINGER_WIDTH) * 0.5
						),
						0.0 if e < 0 else PI
					)
	return n


func _marina_seaplane_dock(
	m: MapData.Marina, kit: Node3D, outer: Array, edge: float, mb: MeshBuilder
) -> void:
	var xf := m.xform()
	var order := outer.duplicate()
	if order.size() == 2 and (m.id % 2) == 1:
		order.reverse()
	for o: Array in order:
		var bv: float = o[0]
		var side: float = o[1]
		var u_end: float = edge + DockKit.RUN * o[2]
		var moor_v := bv + side * (DockKit.MAIN_WIDTH * 0.5 + 3.2)
		var ok := true
		for i in SEAPLANE_EXT + 1:
			for dv: float in [0.0, side * 12.0]:
				if (
					terrain.height_v(xf * Vector3(bv + dv, 0, u_end + DockKit.RUN * (i + 0.5)))
					> -2.0
				):
					ok = false
		var d := 0.0
		while ok and d < SEAPLANE_RUN:
			for dv: float in [-10.0, 10.0]:
				if terrain.height_v(xf * Vector3(moor_v + side * 14.0 + dv, 0, u_end + d)) > -2.0:
					ok = false
			d += 20.0
		if not ok:
			continue
		var p := Vector3(bv, DockKit.LOW, u_end)
		for i in SEAPLANE_EXT:
			p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.FLOATS)
		for along: float in [3.0, 9.0, 15.0, 21.0]:
			_marina_prop(
				kit,
				MARINA_FENDER,
				Vector3(bv + side * DockKit.MAIN_WIDTH * 0.5, DockKit.LOW, u_end + along),
				PI * 0.5 * side
			)
		# A windsock-orange post at the end, lit at night.
		var tip := Vector3(bv, DockKit.LOW, p.z - 0.8)
		mb.box(tip + Vector3(0, 1.5, 0), Vector3(0.2, 3.0, 0.2), Color(0.95, 0.45, 0.1))
		glows.glow(
			tip + Vector3(0, 3.1, 0),
			GlowBuilder.RED,
			0.18,
			2.5,
			true,
			0.0,
			Vector3.ZERO,
			Models.LAMP_ON_AT
		)
		# Moored nose in, so it heads back out to sea when it leaves.
		var moor := xf * Vector3(moor_v, 0.0, u_end + DockKit.RUN * SEAPLANE_EXT * 0.5 + 1.0)
		seaplane_docks.append(
			AirTraffic.WaterDock.new(
				map.islands[m.island].name + " Marina", moor, m.dir, m.lateral() * side
			)
		)
		return


func _marina_prop(kit: Node3D, path: String, at: Vector3, yaw: float) -> void:
	var n := (load(path) as PackedScene).instantiate() as Node3D
	kit.add_child(n)
	n.transform = Transform3D(Basis(Vector3.UP, yaw), at)


## Along a branch: a power pedestal at every other finger (a little light on
## top at night), white dock boxes here and there, and a lamp at the outer end.
func _marina_furniture(
	kit: Node3D, mb: MeshBuilder, r: RandomNumberGenerator, bv: float, u0: float, dir: float, n: int
) -> void:
	var hw := DockKit.MAIN_WIDTH * 0.5
	for j in n:
		var u := u0 + dir * DockKit.RUN * (j + 0.5)
		for e: float in [-1.0, 1.0]:
			var x := bv + e * (hw - 0.35)
			var yaw := -e * PI * 0.5  # face across the branch
			if j % 2 == 0:
				_marina_prop(kit, MARINA_PEDESTAL, Vector3(x, DockKit.LOW, u), yaw)
				glows.glow(
					Vector3(x, DockKit.LOW + 1.1, u),  # glows.xform already places it
					GlowBuilder.LED,
					0.12,
					1.2,
					true,
					0.0,
					Vector3.ZERO,
					Models.LAMP_ON_AT
				)
			elif r.randf() < 0.45:
				_marina_prop(kit, MARINA_DOCK_BOX, Vector3(x, DockKit.LOW, u + 1.6 * e), yaw)
	# Gear left out near the head: a stack of crab pots, a crate or two.
	if r.randf() < 0.45:
		var g := Vector3(
			bv + (0.9 if r.randf() < 0.5 else -0.9),
			DockKit.LOW,
			u0 + dir * (DockKit.RUN * 1.0 + r.randf() * DockKit.RUN)
		)
		for i in r.randi_range(1, 3):
			_marina_prop(kit, MARINA_CRAB_POT, g + Vector3(0, 0.43 * i - 0.43, 0), r.randf() * 0.5)
		for i in r.randi_range(0, 2):
			_marina_prop(
				kit,
				MARINA_FISH_CRATE,
				g + Vector3(0, 0, dir * (1.3 + 0.7 * i)),
				r.randf() * 0.4 - 0.2
			)
	var end := Vector3(bv, DockKit.LOW, u0 + dir * (DockKit.RUN * n - 0.8))
	mb.box(end + Vector3(0, 2.0, 0), Vector3(0.22, 4.0, 0.22), Color(0.25, 0.26, 0.28))
	var lamp := end + Vector3(0, 4.0, 0)
	Models.add_lantern(mb, lamp, GlowBuilder.WARM, 2.2)
	glows.glow(
		Models.lantern_glow_at(lamp, 2.2),
		GlowBuilder.WARM,
		0.4,
		3.5,
		true,
		0.0,
		Vector3.ZERO,
		Models.LAMP_ON_AT
	)
	glows.pool(end + Vector3(0, 0.1, -dir * 2.5), GlowBuilder.WARM, 7.0, 0.22)


func _marina_cliff_stair(m: MapData.Marina, kit: Node3D) -> void:
	var xf := m.xform()
	var face := 0.0
	var u := 4.0
	while u > -20.0:
		if terrain.height_v(xf * Vector3(0, 0, u)) > DockKit.HIGH + 0.3:
			face = u
			break
		u -= 1.0
	if face == 0.0:
		return
	var v0 := DockKit.MAIN_WIDTH * 0.5
	var top := 0.0
	for du in range(2, 20, 2):
		top = maxf(top, terrain.height_v(xf * Vector3(0, 0, face - du)))
	if top < DockKit.HIGH + 2.5:
		return
	# Run along whichever side keeps the stair closest in to the face: its
	# length follows the height, and the lane stands just off the rock.
	var best := INF
	var sv := 1.0
	var su := face
	var ramps := 1
	for side: float in [1.0, -1.0]:
		var t := top
		var rp := 1
		var length := 0.0
		var lane := face
		# The clifftop never drops below what stands behind the face: sampling
		# the stair's far end can land off the island, in the sea.
		for it in 3:
			rp = maxi(1, ceili((t - DockKit.HIGH) / STAIR_RISE))
			length = DockKit.RUN * (1 + mini(rp, STAIR_FLIGHT))
			var g := 0.0
			for du in range(2, 14, 2):
				g = maxf(g, terrain.height_v(xf * Vector3(side * (v0 + DockKit.RUN), 0, face - du)))
			t = maxf(g, top)
		rp = maxi(1, ceili((t - DockKit.HIGH) / STAIR_RISE))
		length = DockKit.RUN * (1 + mini(rp, STAIR_FLIGHT))
		var v := 0.0
		while v <= length + DockKit.MAIN_WIDTH:
			var uu := face + 12.0
			while (
				uu > face - 6.0
				and terrain.height_v(xf * Vector3(side * (v0 + v), 0, uu)) < DockKit.HIGH
			):
				uu -= 0.5
			lane = maxf(lane, uu)
			v += 1.0
		if lane < best:
			best = lane
			sv = side
			su = lane
			ramps = rp
			top = t
	su += DockKit.MAIN_WIDTH * 0.5 + 0.4
	var rise := (top - DockKit.HIGH) / ramps
	var mb := MeshBuilder.new()
	mb.xform = xf
	var post := Color(0.3, 0.25, 0.2)
	# Flights switch back toward the face, each lane LANE seaward of the next,
	# so the last flight ends against the rock. A level deck off the pier keeps
	# the returning flights and the deck in clear of the pier itself.
	const LANE := 8.0
	var lanes := ceili(float(ramps) / STAIR_FLIGHT)
	var p: Vector3 = kit.add_deck(
		DockKit.Width.MAIN,
		Vector3(sv * v0, DockKit.HIGH, su + (lanes - 1) * LANE),
		Vector2(sv, 0),
		DockKit.Support.PILES
	)
	var dir := sv
	var done := 0
	while true:
		for k in mini(STAIR_FLIGHT, ramps - done):
			p = kit.add_ramp(DockKit.Width.MAIN, p, Vector2(dir, 0), p.y + rise)
			done += 1
			for e: float in [-1.0, 1.0]:
				mb.box(
					Vector3(
						p.x, (p.y - 0.25) * 0.5 - 0.5, p.z + e * (DockKit.MAIN_WIDTH * 0.5 - 0.2)
					),
					Vector3(0.25, p.y + 0.75, 0.25),
					post
				)
		if done >= ramps:
			break
		# A landing two decks long carries the turn shoreward to the next lane.
		var l := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
		for i in 2:
			l = kit.add_deck(DockKit.Width.MAIN, l, Vector2(0, -1), DockKit.Support.PILES)
		p = Vector3(p.x, p.y, p.z - LANE)
		dir = -dir
	# Deck in from the top of the run until it meets the clifftop, starting
	# level with the last ramp's far edge so the turn has no missing corner.
	var b := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
	# Once over the clifftop, a deck is landing enough: `top` can be a rise well
	# back from the edge, and chasing it would carry the deck over the road.
	for i in 6:
		var g := terrain.height_v(xf * Vector3(b.x, 0, b.z))
		if g >= p.y - 0.6 or (i >= 1 and g > DockKit.HIGH + 1.5):
			break
		b = kit.add_deck(DockKit.Width.MAIN, b, Vector2(0, -1), DockKit.Support.PILES)
	_marina_stair_tops[m.id] = b
	_add_mesh(mb.commit(), map.islands[m.island].name + " MarinaStair")


## A pier out to a T-head float with berths along its seaward face (the
## sailboats themselves are MarineTraffic's), a lamp at each end of the head.
func _build_marinas() -> void:
	for m in map.marinas:
		if not await _frames.can_continue():
			return
		var mb := MeshBuilder.new()
		mb.xform = m.xform()
		glows.xform = mb.xform
		var hh := Layout.MARINA_HEAD_HALF
		_marina_docks(m)
		for side: float in [-1.0, 1.0]:
			var post := Vector3(side * (hh - 0.9), DockKit.LOW, MARINA_HEAD_C)
			mb.box(post + Vector3(0, 2.4, 0), Vector3(0.3, 4.8, 0.3), Color(0.25, 0.26, 0.28))
			var lamp := post + Vector3(0, 4.8, 0)
			Models.add_lantern(mb, lamp, GlowBuilder.WARM, 2.7)
			glows.glow(
				Models.lantern_glow_at(lamp, 2.7),
				GlowBuilder.WARM,
				0.48,
				4.0,
				true,
				0.0,
				Vector3.ZERO,
				Models.LAMP_ON_AT
			)
			glows.pool(
				Vector3(side * (hh - 3.6), DockKit.LOW + 0.03, MARINA_HEAD_C),
				GlowBuilder.WARM,
				9.0,
				0.25
			)
			var top := mb.xform * (lamp + Vector3(0, 1.08, 0))
			_perch(top, top, 0.0, Seagulls.Kind.LAMP)
		_add_mesh(mb.commit(), map.islands[m.island].name + " Marina")
		_marina_restaurant(m)
		_marina_gate(m)
		# Keep trees and houses off the pier's landing.
		var bu := -24.0
		while bu < 6.0:
			for bv: float in [-9.0, -4.5, 0.0, 4.5, 9.0]:
				_block(m.at(bu, bv), 3.0)
			bu += 4.5


## A timber jetty out to a wharf the boats lie alongside (the boats themselves
## are MarineTraffic's): bollards and tyre fenders along its face, and
## floodlights for working in the dark. A fish quay has a fish shed and stacked
## totes on it and a hoist over the water; the pilot station its pilot house,
## with a lookout and radar mast.
func _build_coast_guard() -> void:
	CoastGuardStation.build(self)


func _build_quays() -> void:
	var plank := Color(0.5, 0.42, 0.33)
	var cap := Color(0.6, 0.6, 0.57)
	var tyre := Color(0.1, 0.1, 0.11)
	var steel := Color(0.35, 0.36, 0.38)
	var r := RandomNumberGenerator.new()
	for q in map.wharves():
		if not await _frames.can_continue():
			return
		var fish := q is MapData.FishQuay
		r.seed = map.map_seed * 13 + q.id + (0 if fish else 7919)
		var mb := MeshBuilder.new()
		mb.xform = q.xform()
		glows.xform = mb.xform
		var deck := 3.6
		var face := Layout.QUAY_FACE_U
		var back := Layout.QUAY_JETTY_END - 6.0
		var hh := Layout.QUAY_HALF
		# The jetty, on its pilings.
		mb.box(Vector3(0, deck - 0.45, (back - 6.0) * 0.5), Vector3(12.0, 0.9, back + 6.0), plank)
		var u := 0.0
		while u < back:
			for side: float in [-5.4, 5.4]:
				mb.box(Vector3(side, -4.8, u), Vector3(0.9, 16.2, 0.9), Models.WOOD)
			u += 9.0
		# The wharf: a heavy timber deck with a concrete cap along its face.
		var mid := (back + face) * 0.5
		mb.box(Vector3(0, deck - 0.6, mid), Vector3(hh * 2.0, 1.2, face - back), plank)
		# The cap starts on the deck and the lower facing ends at its underside.
		# All three fronts share a plane, so their height bands must meet edge to edge.
		mb.box(Vector3(0, deck + 0.135, face - 1.05), Vector3(hh * 2.0, 0.27, 2.1), cap)
		mb.box(Vector3(0, deck - 2.85, face - 0.24), Vector3(hh * 2.0, 3.3, 0.48), Models.WOOD)
		var v := -hh + 1.2
		while v <= hh - 0.9:
			mb.box(Vector3(v, -5.4, face - 0.6), Vector3(1.08, 16.8, 1.08), Models.WOOD)
			mb.box(Vector3(v, -4.8, back + 0.9), Vector3(0.96, 16.2, 0.96), Models.WOOD)
			v += 9.6
		# Tyre fenders hung along the face, and bollards for the boats' lines.
		v = -hh + 4.5
		while v < hh - 3.0:
			mb.box(Vector3(v, 0.9, face + 0.36), Vector3(2.25, 2.25, 0.78), tyre)
			mb.box(Vector3(v, 0.9, face + 0.78), Vector3(1.2, 1.2, 0.12), Color(0.03, 0.03, 0.03))
			v += 10.8 + r.randf() * 3.6
		var spread := (Layout.QUAY_BERTH_SPACING if fish else Layout.STATION_BERTH_SPACING) * 0.37
		for b in q.berths():
			for o: float in [-spread, 0.0, spread]:
				var bp := Vector3(q.berth_v(b) + o, deck + 0.27, face - 1.35)
				mb.cylinder(bp, 0.51, 0.45, 1.2, 8, Color(0.16, 0.17, 0.18))
				mb.cylinder(bp + Vector3(0, 1.2, 0), 0.72, 0.72, 0.21, 8, Color(0.16, 0.17, 0.18))
		if fish:
			_fish_quay_props(mb, q, r, deck, back, face, hh)
		else:
			_pilot_station_props(mb, q, r, deck, back, face, hh)
		# Floodlights on poles, lighting the wharf and the boats alongside (at the
		# pilot station, only at the end away from the pilot house).
		for fv: float in [-hh + 12.0, hh - 12.0]:
			if not fish and signf(fv) == -q.side:
				continue
			var pole := Vector3(fv, deck, back + 1.8)
			mb.box(pole + Vector3(0, 10.5, 0), Vector3(0.6, 21.0, 0.6), steel)
			mb.box(pole + Vector3(0, 21.0, 0.9), Vector3(2.7, 1.05, 1.5), Color(0.25, 0.26, 0.27))
			mb.box(pole + Vector3(0, 20.58, 1.26), Vector3(2.25, 0.24, 0.9), Models.lamp_glass(GlowBuilder.LED))
			glows.glow(pole + Vector3(0, 20.55, 1.35), GlowBuilder.LED, 0.96, 7.0, true, 0.0, Vector3(0, 0, 1), Models.LAMP_ON_AT)
			glows.pool(Vector3(fv * 0.85, deck + 0.15, (back + face) * 0.5 + 3.0), GlowBuilder.LED, 22.5, 0.22)
			var top := mb.xform * (pole + Vector3(0, 21.6, 0.9))
			_perch(top, top, 0.0, Seagulls.Kind.LAMP)
		_perch(mb.xform * Vector3(-hh + 3.0, deck + 0.48, face - 1.05), mb.xform * Vector3(hh - 3.0, deck + 0.48, face - 1.05),
			0.0, Seagulls.Kind.DOLPHIN)
		_add_mesh(mb.commit(), q.title(map).capitalize())
		# Keep trees and houses off the wharf and the jetty's landing.
		var bu := -30.0
		while bu < face:
			var half := hh + 4.5 if bu >= back - 3.0 else 13.5
			var bv := -half
			while bv <= half:
				_block(q.at(bu, bv), 3.0)
				bv += 4.5
			bu += 4.5


## The fish shed at one end, its big door onto the wharf, totes stacked about,
## and a hoist for landing the catch.
func _fish_quay_props(mb: MeshBuilder, q: MapData.Wharf, r: RandomNumberGenerator, deck: float, back: float,
		face: float, hh: float) -> void:
	var shed_wall := Color(0.6, 0.24, 0.19)
	var trim := Color(0.9, 0.89, 0.84)
	var totes := [Color(0.18, 0.38, 0.66), Color(0.9, 0.48, 0.14), Color(0.86, 0.86, 0.82)]
	# The fish shed at one end, its big door onto the wharf.
	var sv := -q.side * (hh - 24.0)
	var sz := Vector3(33.0, 9.0, 13.8)
	var sc := Vector3(sv, deck + sz.y * 0.5, back + sz.z * 0.5 + 0.9)
	mb.box(sc, sz, shed_wall)
	mb.box(sc + Vector3(0, -1.05, sz.z * 0.5 + 0.03), Vector3(9.6, 6.9, 0.12), shed_wall.darkened(0.45))
	for wv: float in [-11.4, 11.4]:
		mb.box(sc + Vector3(wv, 1.2, sz.z * 0.5 + 0.03), Vector3(3.0, 2.1, 0.12), Models.WINDOW)
	mb.box(sc + Vector3(0, sz.y * 0.5 - 0.18, 0), Vector3(sz.x + 0.3, 0.36, sz.z + 0.3), trim)
	var ry := deck + sz.y
	var rx := sz.x * 0.5 + 0.75
	var rz := sz.z * 0.5 + 1.05
	var roof := Color(0.3, 0.31, 0.33)
	var l0 := sc + Vector3(-rx, ry - sc.y, -rz)
	var l1 := sc + Vector3(rx, ry - sc.y, -rz)
	var f0 := sc + Vector3(-rx, ry - sc.y, rz)
	var f1 := sc + Vector3(rx, ry - sc.y, rz)
	var t0 := sc + Vector3(-rx, ry - sc.y + 4.5, 0)
	var t1 := sc + Vector3(rx, ry - sc.y + 4.5, 0)
	mb.quad(l0, t0, t1, l1, roof, Vector3(0, 1, -1))
	mb.quad(f0, f1, t1, t0, roof, Vector3(0, 1, 1))
	mb.quad(l0, l1, f1, f0, roof.darkened(0.4), Vector3.DOWN)
	for e: float in [-1.0, 1.0]:
		var ex := sc.x + e * sz.x * 0.5
		mb.tri(Vector3(ex, ry, sc.z - sz.z * 0.5), Vector3(ex, ry, sc.z + sz.z * 0.5),
			Vector3(ex, ry + 4.2, sc.z), shed_wall, Vector3(e, 0, 0))
	_perch(mb.xform * Vector3(sc.x - rx + 1.8, ry + 4.5, sc.z), mb.xform * Vector3(sc.x + rx - 1.8, ry + 4.5, sc.z), 0.0, Seagulls.Kind.ROOF)
	# Fish totes stacked about the wharf.
	for k in 9:
		var tv := r.randf_range(-hh + 9.0, hh - 9.0)
		if absf(tv - sv) < sz.x * 0.5 + 4.5:
			continue
		var tu := r.randf_range(back + 3.0, face - 6.6)
		var high := r.randi_range(1, 4)
		var col: Color = totes[r.randi_range(0, totes.size() - 1)]
		for t in high:
			mb.box(Vector3(tv, deck + 0.9 + t * 1.65, tu), Vector3(3.6, 1.56, 2.4), col.darkened(r.randf() * 0.15))
	# A hoist for landing the catch, its boom out over the berths.
	var hv := q.side * 6.0
	mb.box(Vector3(hv, deck + 7.8, face - 3.6), Vector3(1.05, 15.6, 1.05), Color(0.85, 0.72, 0.18))
	var saved := mb.xform
	mb.xform = saved * Transform3D(Basis(Vector3.RIGHT, -0.55), Vector3(hv, deck + 1.0, face - 1.2))
	mb.box(Vector3(0, 0, 9.0), Vector3(0.72, 0.72, 19.2), Color(0.85, 0.72, 0.18))
	mb.xform = saved
	mb.box(Vector3(hv, deck + 8.4, face + 12.0), Vector3(0.09, 4.2, 0.09), Color(0.2, 0.2, 0.2))
	var hook := mb.xform * Vector3(hv, deck + 15.6, face - 3.6)
	_perch(hook, hook, 0.0, Seagulls.Kind.LAMP)


## The pilot house at one end of the wharf (where the pilots wait between ships
## and the boats' crews keep watch), a lookout mast with the radar and a
## windsock, a liferaft and lifebuoys.
func _pilot_station_props(mb: MeshBuilder, q: MapData.Wharf, _r: RandomNumberGenerator, deck: float, back: float,
		face: float, hh: float) -> void:
	var wall := Color(0.92, 0.91, 0.87)
	var band := Color(0.86, 0.33, 0.1)
	var roof := Color(0.22, 0.24, 0.27)
	var sv := -q.side * (hh - 21.0)
	var sz := Vector3(27.0, 16.8, 14.4)
	var sc := Vector3(sv, deck + sz.y * 0.5, back + sz.z * 0.5 + 0.9)
	mb.box(sc, sz, wall)
	# An orange band at the eaves and round the ground floor, windows all round,
	# the upper floor's the watch room.
	mb.box(sc + Vector3(0, sz.y * 0.5 - 0.9, 0), Vector3(sz.x + 0.18, 1.8, sz.z + 0.18), band)
	mb.box(sc + Vector3(0, -sz.y * 0.5 + 0.75, 0), Vector3(sz.x + 0.18, 1.5, sz.z + 0.18), band.darkened(0.2))
	mb.box(sc + Vector3(0, 3.6, 0), Vector3(sz.x + 0.12, 3.3, sz.z - 2.4), Models.WINDOW_LIT)
	mb.box(sc + Vector3(0, 3.6, 0), Vector3(sz.x - 2.4, 3.3, sz.z + 0.12), Models.WINDOW_LIT)
	for wv: float in [-7.8, 7.8]:
		mb.box(sc + Vector3(wv, -3.6, sz.z * 0.5 + 0.03), Vector3(4.2, 2.7, 0.12), Models.WINDOW)
	# Seat the door on the projecting ground-floor band.
	mb.box(sc + Vector3(0, -5.25, sz.z * 0.5 + 0.15), Vector3(3.3, 6.3, 0.12), band.darkened(0.45))
	# A flat roof with a rail, the mast on it.
	var ry := deck + sz.y
	mb.box(Vector3(sc.x, ry + 0.24, sc.z), Vector3(sz.x + 1.5, 0.48, sz.z + 1.5), roof)
	for e: float in [-1.0, 1.0]:
		mb.box(Vector3(sc.x, ry + 1.8, sc.z + e * (sz.z * 0.5 + 0.6)), Vector3(sz.x + 1.2, 0.18, 0.18), wall)
		mb.box(Vector3(sc.x + e * (sz.x * 0.5 + 0.6), ry + 1.8, sc.z), Vector3(0.18, 0.18, sz.z + 1.2), wall)
	var mast := Vector3(sc.x + q.side * 7.5, ry, sc.z)
	mb.box(mast + Vector3(0, 9.0, 0), Vector3(0.6, 18.0, 0.6), wall)
	mb.box(mast + Vector3(0, 13.8, 0), Vector3(4.8, 0.24, 0.24), wall)
	mb.box(mast + Vector3(0, 15.9, 0), Vector3(0.9, 0.9, 0.9), roof)
	mb.box(mast + Vector3(0, 16.65, 0), Vector3(7.2, 0.36, 1.05), wall)
	Models.add_lantern(mb, mast + Vector3(0, 18.0, 0), GlowBuilder.RED, 2.7)
	glows.glow(Models.lantern_glow_at(mast + Vector3(0, 18.0, 0), 2.7), GlowBuilder.RED, 0.48, 5.0, true, 0.0, Vector3.ZERO, Models.LAMP_ON_AT)
	# The windsock, streaming off the yard.
	var sock := mast + Vector3(2.4, 13.8, 0)
	mb.box(sock + Vector3(1.35, -0.3, 0), Vector3(2.7, 0.9, 0.9), band)
	mb.box(sock + Vector3(3.3, -0.54, 0), Vector3(1.5, 0.6, 0.6), wall)
	var top := mb.xform * (mast + Vector3(0, 19.2, 0))
	_perch(top, top, 0.0, Seagulls.Kind.LAMP)
	_perch(mb.xform * Vector3(sc.x - sz.x * 0.5 + 1.5, ry + 0.6, sc.z), mb.xform * Vector3(sc.x + sz.x * 0.5 - 1.5, ry + 0.6, sc.z),
		0.0, Seagulls.Kind.ROOF)
	# A liferaft canister in its cradle and lifebuoys on posts along the face.
	var lr := Vector3(-sv * 0.35, deck + 1.2, back + 4.2)
	mb.box(lr, Vector3(4.8, 1.5, 2.7), Color(0.3, 0.32, 0.34))
	mb.cylinder(lr + Vector3(0, 0.75, 0), 1.2, 1.2, 1.5, 8, Color(0.95, 0.95, 0.93))
	for lv: float in [-hh * 0.5, hh * 0.5]:
		mb.box(Vector3(lv, deck + 1.8, face - 3.0), Vector3(0.36, 3.6, 0.36), Color(0.2, 0.2, 0.22))
		mb.box(Vector3(lv, deck + 3.0, face - 2.76), Vector3(2.1, 2.1, 0.3), band)
		mb.box(Vector3(lv, deck + 3.0, face - 2.7), Vector3(1.05, 1.05, 0.36), Color(0.2, 0.2, 0.22))


func _build_route_overlay() -> void:
	route_overlay = _add_mesh(_route_overlay_mesh(), "RouteOverlay", false)


## Redraws the dashes after a schedule change, for the routes now in service.
func rebuild_route_overlay() -> void:
	if route_overlay:
		route_overlay.mesh = _route_overlay_mesh()


func _route_overlay_mesh() -> Mesh:
	var mb := MeshBuilder.new()
	var col := Color(0.92, 0.96, 1.0, 0.1)
	for r in map.routes:
		if not r.in_service:
			continue
		var s := 42.0
		while s < r.length - 48.0:
			var a := r.curve.sample_baked(s)
			var b := r.curve.sample_baked(s + 7.2)
			var lat := (b - a).normalized().cross(Vector3.UP) * 0.75
			# High enough to clear the swell so waves don't swallow dashes.
			a.y = 2.4
			b.y = 2.4
			mb.quad(a - lat, a + lat, b + lat, b - lat, col, Vector3.UP)
			s += 16.5
	# Water is also transparent and both meshes sit centred on the origin, so depth
	# sorting between them flips with the camera. Force the overlay to draw after it.
	var mat := Models.unshaded_material()
	mat.render_priority = 5
	return mb.commit(mat)
