class_name TownOpening
extends RefCounted
## Owns starting buildings, vacant sites and street occupancy. Observers can draw
## each building as its ground is graded, before adjacent pads change the slope.

signal shop_placed(town_id: int, variant: int, pose: Transform3D, waterfront: bool)
signal house_placed(
	variant: int, pose: Transform3D, yaw: float, scale: float, yard: Vector2, waterfront: bool
)

const KIT_MAX_DROP := TownBuildingCatalog.KIT_MAX_DROP
## How far a back yard is eased toward its house's ground (0 = untouched, 1 = flat),
## and the soft edge around it in metres.
const YARD_LEVEL := 0.85
const YARD_BLEND := 4.0
## Place towns on TownLots (blocks + frontage lots from the StreetPlan) instead of the grid.
const USE_PLAN_LOTS := true
const RESERVE_LANDMARKS := 4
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

var ground: TownGround
var terrain: Terrain
var _lots_cache: TownLotCache


func _init(sites: TownGround) -> void:
	ground = sites
	terrain = sites.terrain


static func prepare_without_scenery(map: MapData, surface: Terrain) -> void:
	var frames := BuildFrameBudget.new()
	var sites := TownGround.new(surface)
	await sites.prepare(map, frames)
	var catalog := TownBuildingCatalog.new()
	await TownOpening.new(sites).prepare(map, catalog, frames)


func prepare(map: MapData, catalog: TownBuildingCatalog, frames: BuildFrameBudget) -> void:
	_lots_cache = TownLotCache.new(map.town_lots_cache_path)
	var town_rng := RandomNumberGenerator.new()
	town_rng.seed = map.map_seed * 41 + 19
	var survey := TownSiteSurvey.new(terrain, frames, town_rng)

	for isl in map.towns:
		isl.street_lots.clear()
		isl.street_built.clear()
		isl.growth_lots.clear()
		isl.initial_houses = 0
		isl.initial_commercial = 0
		var candidates := await survey.street_fronts(isl, ground.blocked_off_road)
		if frames.cancelled:
			return
		# Frontage lots from the street plan, in reveal-rank order, replace the grid.
		var plan_lots := isl.street_plan != null and USE_PLAN_LOTS
		if plan_lots:
			candidates = _plan_lot_candidates(isl)
		# Big boxes past the town's lots, at its edge; frontage lots under them dropped.
		BigBoxes.reserve(ground, isl)
		candidates = candidates.filter(
			func(c: Dictionary) -> bool: return not ground.blocked_off_road(c["p"].x, c["p"].z)
		)
		if not plan_lots:
			await survey.add_grid(isl, candidates, ground.blocked)
			if frames.cancelled:
				return
		candidates.sort_custom(
			func(x: Dictionary, y: Dictionary) -> bool:
				return float(x["sort_r"]) < float(y["sort_r"])
		)

		_place_town(isl, candidates, catalog, town_rng)

	var err := _lots_cache.save()
	if err != OK:
		push_warning(
			"Couldn't save town lots to %s: %s" % [map.town_lots_cache_path, error_string(err)]
		)
	# Search after every town has reserved and graded its ground.
	await RadioTowerSites.reserve(map, ground, frames)


func _place_town(
	isl: MapData.Town,
	candidates: Array[Dictionary],
	catalog: TownBuildingCatalog,
	town_rng: RandomNumberGenerator
) -> void:
	# Every lot the land gives is kept for growth: about one shop to three houses.
	var taken: Array[PackedVector2Array] = []  # footprints placed or reserved so far
	var streets := _street_hash(isl)
	var used_idx := {}

	# Reserve up to 4 flat landmark pads (1 near downtown, 3 on the outer apron for
	# Depot / Observatory) so milestones always have clean room.
	for idx in TownLots.landmark_indices(candidates, RESERVE_LANDMARKS):
		var c: Dictionary = candidates[idx]
		var p: Vector3 = c["p"]
		used_idx[idx] = true
		var llot := MapData.TownLot.new()
		llot.pos = Vector3(p.x, float(c["h"]), p.z)
		llot.yaw = float(c["yaw"])
		llot.lot_y = float(c["h"])
		llot.kind = MapData.TownLot.Kind.LANDMARK
		llot.street = _count_street(isl, c, false)
		llot.waterfront = float(c["h"]) < 15.0
		isl.growth_lots.append(llot)
		ground.reserve(p, 7.5)

	var commercial := TownCommercialPlacement.new(
		isl.population,
		candidates.size(),
		catalog.shop_plans,
		catalog.regular_shop_count,
		catalog.city_hall_index,
		catalog.civic_groups,
		town_rng
	)
	var displaced: Array[int] = []
	var reserves: Array[Dictionary] = []
	for idx in candidates.size():
		if used_idx.has(idx):
			continue
		if commercial.complete():
			break
		var candidate := candidates[idx]
		var fit := commercial.choose_fit(candidate)
		if fit == null:
			continue
		var plan := catalog.shop_plans[fit.variant]
		var gap := CITY_HALL_CLEAR if fit.variant == catalog.city_hall_index else BUILDING_GAP
		var lot := _accept(candidate, fit, plan, streets, taken, gap)
		if lot == null:
			continue
		used_idx[idx] = true
		lot.kind = MapData.TownLot.Kind.COMMERCIAL
		var built := commercial.claim_initial(fit.variant)
		if candidate.get("reserved_exit", false):
			if built:
				displaced.append(fit.variant)
			continue
		if not built and not displaced.is_empty():
			reserves.append(
				{"index": taken.size() - 1, "candidate": candidate, "lot": lot, "plan": plan}
			)
		else:
			_commit(isl, candidate, lot, plan, built)
	# Replacing a footprint during selection changes later rejections and
	# consumes different random draws in unrelated towns. Resolve it last.
	for reserve in reserves:
		var index: int = reserve.index
		var original := taken[index]
		taken.remove_at(index)
		var replacement := _relocate_shop(displaced, reserve.candidate, catalog, streets, taken)
		if replacement:
			var accepted := taken.pop_back() as PackedVector2Array
			taken.insert(index, accepted)
			_commit(
				isl, reserve.candidate, replacement, catalog.shop_plans[replacement.variant], true
			)
		else:
			taken.insert(index, original)
			_commit(isl, reserve.candidate, reserve.lot, reserve.plan, false)
	isl.initial_commercial = commercial.initial_count - displaced.size()

	var residential := TownHousePlacement.new(isl.population, catalog.house_plans, town_rng)
	for idx in candidates.size():
		if used_idx.has(idx):
			continue
		var candidate := candidates[idx]
		var fit := residential.choose_fit(candidate)
		if fit == null or candidate.get("reserved_exit", false):
			continue
		var plan := catalog.house_plans[fit.variant]
		var lot := _accept(candidate, fit, plan, streets, taken, BUILDING_GAP)
		if lot == null:
			continue
		var yard := TownHousePlacement.yard_extent(candidate, plan, fit.scale)
		lot.kind = MapData.TownLot.Kind.HOUSE
		lot.yard_half = yard.x
		lot.yard_back = yard.y
		_commit(isl, candidate, lot, plan, residential.claim_initial())
	isl.initial_houses = residential.initial_count


## Use already planned commercial reserves without rerolling choices for later towns.
func _relocate_shop(
	displaced: Array[int],
	candidate: Dictionary,
	catalog: TownBuildingCatalog,
	streets: Dictionary,
	taken: Array[PackedVector2Array]
) -> MapData.TownLot:
	for variant in displaced:
		var plans: Array[Rect2] = [catalog.shop_plans[variant]]
		var fit := TownLotFit.choose(candidate, plans, 0, 1, 1.)
		if not fit:
			continue
		fit.variant = variant
		var gap := CITY_HALL_CLEAR if variant == catalog.city_hall_index else BUILDING_GAP
		var lot := _accept(candidate, fit, plans[0], streets, taken, gap)
		if lot:
			lot.kind = MapData.TownLot.Kind.COMMERCIAL
			displaced.erase(variant)
			return lot
	return null


## A rejected footprint must leave both the quota and the candidate available.
func _accept(
	candidate: Dictionary,
	fit: TownLotFit,
	plan: Rect2,
	streets: Dictionary,
	taken: Array[PackedVector2Array],
	gap: float
) -> MapData.TownLot:
	var yaw := float(candidate.yaw)
	var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * fit.scale)
	var p := fit.position
	var heights := _kit_lot_heights(p, basis, plan)
	if heights.x - heights.y > KIT_MAX_DROP or heights.y < 2.4:
		return null
	var foot := _footprint(p, yaw, plan, fit.scale, gap)
	if _hits(taken, foot) or _lot_on_street(streets, candidate, p, yaw, plan, fit.scale, foot):
		return null
	taken.append(foot)
	var lot := MapData.TownLot.new()
	lot.pos = Vector3(p.x, heights.z, p.z)
	lot.yaw = yaw
	lot.scale = fit.scale
	lot.lot_y = heights.z
	lot.variant = fit.variant
	lot.waterfront = float(candidate.h) < 15.0
	return lot


func _commit(
	town: MapData.Town, candidate: Dictionary, lot: MapData.TownLot, plan: Rect2, built: bool
) -> void:
	lot.street = _count_street(town, candidate, built)
	ground.reserve(lot.pos, 7.8 if built else 5.5)
	if not built:
		town.growth_lots.append(lot)
		return
	var basis := Basis(Vector3.UP, lot.yaw).scaled(Vector3.ONE * lot.scale)
	var pose := Transform3D(basis, lot.pos)
	var pad := TownLotFit.pad(candidate, plan, lot.scale)
	var center := Vector3(lot.pos.x, 0, lot.pos.z)
	var forward := basis.z.normalized()
	terrain.level_now(
		center,
		forward,
		pad.position.y,
		pad.end.y,
		pad.position.x,
		pad.end.x,
		lot.lot_y,
		TownLotFit.blend(candidate)
	)
	if lot.kind == MapData.TownLot.Kind.COMMERCIAL:
		shop_placed.emit(town.id, lot.variant, pose, lot.waterfront)
		return
	var yard := Vector2(lot.yard_half, lot.yard_back)
	if yard.y != 0.0:
		# Ease the fence toward the house's ground while retaining some slope.
		terrain.level_now(
			center,
			forward,
			yard.y,
			plan.position.y * lot.scale,
			-yard.x,
			yard.x,
			lot.lot_y,
			YARD_BLEND,
			YARD_LEVEL
		)
	house_placed.emit(lot.variant, pose, lot.yaw, lot.scale, yard, lot.waterfront)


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


## One candidate per TownLots lot, set back from its street, facing it; sort_r is the
## lot's reveal rank so towns fill out in rank order.
func _plan_lot_candidates(isl: MapData.Town) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tl := _lots_cache.lots_for(isl.street_plan, terrain, isl.street_plan.square_position())
	isl.town_lots = tl
	for lot in tl.lots:
		var facing: Vector2 = lot.facing
		var c: Vector2 = lot.front - facing * minf(lot.depth * 0.5, 7.0)
		var p := Vector3(c.x, 0.0, c.y)
		if ground.blocked_off_road(p.x, p.z):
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
				"reserved_exit":
				isl.exit_connector != null and isl.exit_connector.overlaps(lot.quad),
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


## The highest (x), lowest (y) and mean (z) ground under `plan` (house frame x, z)
## placed at `p` turned by `basis`, sampled on a 5 x 5 grid.
func _kit_lot_heights(p: Vector3, basis: Basis, plan: Rect2) -> Vector3:
	var hi := -INF
	var lo := INF
	var sum := 0.0
	for i in 5:
		for j in 5:
			var local := Vector3(
				plan.position.x + plan.size.x * i / 4.0, 0, plan.position.y + plan.size.y * j / 4.0
			)
			var h := terrain.height_v(p + basis * local)
			hi = maxf(hi, h)
			lo = minf(lo, h)
			sum += h
	return Vector3(hi, lo, sum / 25.0)
