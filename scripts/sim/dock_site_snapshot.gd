class_name DockSiteSnapshot
extends RefCounted
## Restore which towns have terminals and the clocks on sites already paid for.
## Install before restoring individual terminal queues, the ledger and company RNG.


static func capture(sim: Simulation) -> Dictionary:
	var sites := {}
	for town in sim.map.dock_towns():
		if town.built:
			sites[town.key] = 0.0
		elif sim.docks_building.has(town.id):
			sites[town.key] = sim.dock_building(town)
	return {"version": 1, "seed": str(sim.map.map_seed), "sites": sites}


## Before scenery and traffic are built, keep a newly free site closed when the
## saved company had no terminal there. Restore validates its network and timer
## independently, then open_terminal runs normally when construction finishes.
static func prepare_authored_opening(snapshot: Variant, map: MapData, scenario: Scenario) -> bool:
	if not snapshot is Dictionary or not snapshot.get("terminals") is Dictionary:
		return false
	for town in map.terminal_towns():
		var has_terminal: bool = snapshot.terminals.has(town.key)
		var sites := map.island_of(town).dock_sites
		var eligible := (
			town.site >= 0 and town.site < sites.size() and not town.route_ids().is_empty()
		)
		if eligible:
			eligible = sites[town.site].price() > 0
		for schedule in scenario.schedules:
			if town.key in schedule.stops:
				eligible = false
				break
		if not eligible:
			if not has_terminal:
				return false
			continue
		if has_terminal:
			# Old saves record the lanes themselves, not whether this was a paid site.
			# Holding restore still checks every offset and every paid addition.
			var terminal: Variant = snapshot.terminals[town.key]
			if (
				terminal is Dictionary
				and TerminalHoldingSnapshot.has_purchased_site_lanes(terminal.get("holding"))
			):
				town.open_lanes = MapData.Town.PURCHASED_SITE_LANES
		else:
			town.built = false
			town.open_lanes = MapData.Town.PURCHASED_SITE_LANES
			scenario.terminals.erase(town.key)
	return true


## A zero remaining time denotes an open terminal. Validate against the rebuilt
## region before creating any terminals or installing any pending timers.
static func restore(record: Variant, sim: Simulation) -> bool:
	if not record is Dictionary or not record.get("sites") is Dictionary:
		return false
	var version: Variant = record.get("version")
	if not (version is int or version is float) or version != 1:
		return false
	if record.get("seed") != str(sim.map.map_seed) or not sim.docks_building.is_empty():
		return false
	var waiting := {}
	var opened: Array[MapData.Town] = []
	for town in sim.map.terminal_towns():
		if not record.sites.has(town.key):
			return false
	for key in record.sites:
		if not key is String:
			return false
		var town := sim.map.town_by_key(key)
		var left: Variant = record.sites[key]
		if town == null or not (left is int or left is float) or not is_finite(left):
			return false
		if left < 0 or left > Simulation.DOCK_BUILD_MINUTES:
			return false
		if town.built:
			if left != 0 or not sim.terminals.has(town.id):
				return false
		elif sim.dock_price(town) <= 0:
			return false
		elif left > 0:
			waiting[town.id] = float(left)
		else:
			opened.append(town)
	for town in opened:
		sim.open_terminal(town)
	sim.docks_building = waiting
	return true
