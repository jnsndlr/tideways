class_name TownBuildSnapshot
extends RefCounted
## Build history is bounded by the region's reserved sites. Match jobs to the
## regenerated native lot by its fixed horizontal coordinates and original kind.


static func capture(sim: Simulation) -> Array:
	var jobs := []
	var growth := sim.town_growth
	for finished in growth.completed_builds:
		jobs.append(_record(finished, sim.map, true))
	for town in sim.map.towns:
		for job in growth.state_for_town(town).active_builds:
			jobs.append(_record(job, sim.map, false))
	for island in sim.map.islands:
		if growth.island_builds.has(island.id):
			jobs.append(_record(growth.island_builds[island.id], sim.map, false))
	return jobs


static func _record(job: TownGrowth.BuildJob, map: MapData, completed: bool) -> Dictionary:
	return {
		"id": job.id,
		"town": map.towns[job.town_id].key if job.town_id >= 0 else "",
		"island": map.islands[job.island_id].key,
		"site": _site(job.lot),
		"kind": job.kind,
		"milestone": job.milestone_id,
		"duration": job.duration,
		"elapsed": minf(job.elapsed, job.duration),
		"completed": completed,
	}


static func _site(lot: MapData.TownLot) -> String:
	return "%d/%d/%d" % [lot.kind, roundi(lot.pos.x * 100), roundi(lot.pos.z * 100)]


static func restore(records: Variant, sim: Simulation, legacy_layout := false) -> bool:
	if not records is Array:
		return false
	var towns := {}
	var sites := {}
	var opening_stores := {}
	for town in sim.map.towns:
		towns[town.key] = town
		var town_state := sim.town_growth.state_for_town(town)
		var pads := {}
		for lot in town.growth_lots:
			var key := _site(lot)
			if pads.has(key):
				return false
			pads[key] = lot
			if lot.kind == MapData.TownLot.Kind.BIG_BOX and town_state.opening_sites.contains(lot):
				opening_stores[lot] = true
		sites[town.key] = pads
	if legacy_layout:
		records = _relocate_legacy_sites(records, sites, opening_stores)
		if records == null:
			return false
	var islands := {}
	for island in sim.map.islands:
		islands[island.key] = island
	var ids := {}
	var occupied := {}
	var growth := sim.town_growth
	var jobs: Array[TownGrowth.BuildJob] = []
	for record in records:
		var job := _read(record, towns, islands, sites, growth)
		if job == null or ids.has(job.id) or occupied.has(job.lot):
			return false
		ids[job.id] = true
		occupied[job.lot] = true
		# Older Continue could queue a second store on an opening pad. Validate
		# the entire record and uniqueness before folding it into the standing store.
		if not opening_stores.has(job.lot):
			jobs.append(job)

	# No site changes until the complete history has passed validation.
	_reset_sites(sim)
	for job in jobs:
		job.lot.occupied = true
		if job.elapsed == job.duration:
			growth.record_completion(job)
		elif job.kind == MapData.TownLot.Kind.RADIO_TOWER:
			growth.island_builds[job.island_id] = job
		else:
			growth.state_of(job.town_id).active_builds.append(job)
	# Rebuild once per terminal, in lot order rather than job completion order.
	for terminal: Terminal in sim.terminals.values():
		terminal.refresh_road_paths()
	return true


static func _reset_sites(sim: Simulation) -> void:
	var growth := sim.town_growth
	growth.completed_builds.clear()
	growth.island_builds.clear()
	for island in sim.map.islands:
		if island.radio_tower_lot != null:
			island.radio_tower_lot.occupied = island.radio_tower_built
	for town in sim.map.towns:
		var state := growth.state_for_town(town)
		state.active_builds.clear()
		state.build_check = Vector4i(-1, -1, -1, -1)
		state.opening_sites.restore(town)


## Exact matches reserve their sites before any missing site gets reassigned.
## Keep the source records untouched so a rejected load can be retried.
static func _relocate_legacy_sites(
	records: Array, sites: Dictionary, opening_stores: Dictionary
) -> Variant:
	var available := sites.duplicate(true)
	var relocated := records.duplicate()
	var missing: Array[int] = []
	var sources := {}
	for i in records.size():
		var record: Variant = records[i]
		if not record is Dictionary or not record.get("site") is String:
			return null
		if record.get("kind") == MapData.TownLot.Kind.RADIO_TOWER:
			continue
		if not record.get("town") is String or not available.has(record.town):
			return null
		if not _integer(record.get("id"), 1, CompanyClockSnapshot.MAX_JSON_INTEGER):
			return null
		var source := [record.town, record.site]
		if sources.has(source):
			return null
		sources[source] = true
		if not available[record.town].erase(record.site):
			missing.append(i)
	missing.sort_custom(func(a: int, b: int) -> bool: return records[a].id < records[b].id)
	for i in missing:
		var record: Dictionary = records[i]
		var fields := str(record.site).split("/")
		if fields.size() != 3:
			return null
		for field in fields:
			if not field.is_valid_int() or str(field.to_int()) != field:
				return null
		var kind := fields[0].to_int()
		var from := Vector2(fields[1].to_int(), fields[2].to_int()) / 100.0
		var nearest := ""
		var distance := INF
		var pads: Dictionary = available[record.town]
		for key: String in pads:
			var lot: MapData.TownLot = pads[key]
			if lot.kind != kind or opening_stores.has(lot):
				continue
			var d := from.distance_squared_to(Vector2(lot.pos.x, lot.pos.z))
			if d < distance or (d == distance and key < nearest):
				nearest = key
				distance = d
		if nearest.is_empty():
			return null
		pads.erase(nearest)
		relocated[i] = record.duplicate()
		relocated[i].site = nearest
	return relocated


static func _read(
	data: Variant, towns: Dictionary, islands: Dictionary, sites: Dictionary, growth: TownGrowth
) -> TownGrowth.BuildJob:
	if not data is Dictionary or not data.get("completed") is bool:
		return null
	if (
		not _integer(data.get("id"), 1, growth._next_job_id - 1)
		or not _integer(
			data.get("kind"), MapData.TownLot.Kind.HOUSE, MapData.TownLot.Kind.size() - 1
		)
	):
		return null
	if not _time(data.get("duration")) or not _time(data.get("elapsed")):
		return null
	if (
		data.duration <= 0
		or data.elapsed > data.duration
		or (data.elapsed == data.duration) != data.completed
	):
		return null
	if (
		not data.get("milestone") is String
		or not data.get("site") is String
		or not data.get("town") is String
	):
		return null
	var island: MapData.Island = islands.get(data.get("island"))
	var town: MapData.Town = towns.get(data.town)
	if (
		island == null
		or (not data.town.is_empty() and town == null)
		or (town != null and town.island != island.id)
	):
		return null
	var job := TownGrowth.BuildJob.new()
	job.id = int(data.id)
	job.island_id = island.id
	job.town_id = town.id if town != null else -1
	job.kind = int(data.kind)
	job.duration = data.duration
	job.elapsed = data.elapsed
	job.milestone_id = data.milestone
	if job.kind == MapData.TownLot.Kind.RADIO_TOWER:
		if not island.radio_tower_built or job.milestone_id != "radio_tower_6000":
			return null
		if job.town_id != (island.towns[0] if not island.towns.is_empty() else -1):
			return null
		job.lot = island.radio_tower_lot
		job.landmark_model = "radio_tower"
	else:
		if town == null:
			return null
		job.lot = sites[town.key].get(data.site)
		if job.lot == null:
			return null
		if job.kind == MapData.TownLot.Kind.LANDMARK:
			if (
				job.lot.kind not in [MapData.TownLot.Kind.LANDMARK, MapData.TownLot.Kind.COMMERCIAL]
				or job.milestone_id not in growth.state_for_town(town).milestones
			):
				return null
			if job.milestone_id == "airfield_4000":
				job.landmark_model = "airplane_hangar_low"
			for definition in growth._town_milestone_defs(town.community_type):
				if definition.id == job.milestone_id:
					job.landmark_model = definition.model
					break
		elif job.lot.kind != job.kind or not job.milestone_id.is_empty():
			return null
	if job.lot == null or _site(job.lot) != data.site:
		return null
	return job


static func _integer(n: Variant, low: int, high: int) -> bool:
	return (n is int or n is float) and n >= low and n <= high and floor(n) == n


static func _time(n: Variant) -> bool:
	return (
		(n is int or n is float)
		and is_finite(n)
		and n >= 0
		and n <= CompanyClockSnapshot.MAX_JSON_INTEGER
	)
