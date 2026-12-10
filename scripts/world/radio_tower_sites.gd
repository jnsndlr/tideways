class_name RadioTowerSites
extends RefCounted
## Each inhabited island reserves its highest suitable pad before scenery is built.
## Only a starting tower grades the ground. Other pads wait for construction.

const STEP := 24.0
const PROBES := [Vector2(5, 0), Vector2(-5, 0), Vector2(0, 5), Vector2(0, -5)]


static func reserve(map: MapData, ground: TownGround, frames: BuildFrameBudget) -> void:
	for island in map.islands:
		if island.is_mainland or not island.inhabited:
			continue
		if not await frames.can_continue():
			return
		var lot := _hilltop(island, ground)
		island.radio_tower_lot = lot
		if lot == null:
			continue
		ground.reserve(lot.pos, 8.0)
		lot.occupied = island.radio_tower_built
		if lot.occupied:
			ground.terrain.level_now(
				Vector3(lot.pos.x, 0.0, lot.pos.z),
				Vector3.FORWARD,
				-6.5,
				6.5,
				-6.5,
				6.5,
				lot.lot_y,
				TownLotFit.PAD_BLEND
			)


static func _hilltop(island: MapData.Island, ground: TownGround) -> MapData.TownLot:
	var best_pos := Vector3.ZERO
	var best_h := -INF
	var span := minf(island.radius * 0.6, 360.0)
	var z := -span
	while z <= span:
		var x := -span
		while x <= span:
			var px := island.center.x + x
			var pz := island.center.y + z
			x += STEP
			if ground.blocked(px, pz):
				continue
			var h := ground.terrain.height_at(px, pz)
			if h <= best_h or h < 10.0:
				continue
			var pad_y := _pad_height(ground.terrain, px, pz, h)
			if pad_y != -INF:
				best_h = h
				best_pos = Vector3(px, pad_y, pz)
		z += STEP
	if best_h == -INF:
		return null
	var lot := MapData.TownLot.new()
	lot.pos = best_pos
	lot.lot_y = best_pos.y
	lot.kind = MapData.TownLot.Kind.RADIO_TOWER
	return lot


static func _pad_height(terrain: Terrain, x: float, z: float, height: float) -> float:
	var low := height
	var high := height
	for offset: Vector2 in PROBES:
		var sample := terrain.height_at(x + offset.x, z + offset.y)
		low = minf(low, sample)
		high = maxf(high, sample)
	if high - low > 4.5 or low < 6.0:
		return -INF
	return (low + high) * 0.5
