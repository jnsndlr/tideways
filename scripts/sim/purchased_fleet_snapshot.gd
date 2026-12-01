class_name PurchasedFleetSnapshot
extends RefCounted
## Recreate paid hulls directly in the staging simulation. Buying a hull here
## would dispatch a second delivery and post another charge to the ledger.


static func rebuild(
	fleet: Array[CompanyNetwork.Assignment],
	voyages: Dictionary,
	sim: Simulation,
	version: int,
	sold: Dictionary
) -> bool:
	var opening := {}
	for ferry in sim.ferries:
		opening[ferry.fleet_key] = ferry
	for key in sold:
		var removed: Ferry = opening.get(key)
		if (
			removed == null
			or not (sold[key] is int or sold[key] is float)
			or sold[key] != removed.fc.size
		):
			return false
		sim.fleet_market.sold_opening[key] = removed.fc.size
		opening.erase(key)
		sim.ferries.erase(removed)
		sim.marine.remove(removed)
		for car in removed.aboard:
			car.free()
		removed.free()
	var service_changed := not sold.is_empty()
	for hull in fleet:
		if not hull.purchased:
			var starter: Ferry = opening.get(hull.key)
			if not opening.erase(hull.key):
				return false
			var voyage = voyages.get(hull.key)
			if voyage is Dictionary and voyage.has("circuit"):
				if not FerryCircuitSnapshot.prepare(starter, hull.route, voyage):
					return false
				service_changed = true
			continue
		if version < 4 or not _restore_hull(hull, voyages.get(hull.key), sim, version):
			return false
		service_changed = true
	if not opening.is_empty():
		return false
	for ferry in sim.ferries:
		var voyage = voyages.get(ferry.fleet_key)
		if voyage is Dictionary and voyage.has("free_sailing"):
			if not FerryFreeSailingSnapshot.prepare(
				voyage.free_sailing, voyage.get("service"), ferry
			):
				return false
			service_changed = true
		elif voyage is Dictionary and voyage.has("lay_up"):
			if (
				voyage.get("phase") in ["delivery", "delivered"]
				or not FerryLayUpSnapshot.prepare(voyage.lay_up, voyage.get("service"), ferry)
			):
				return false
			service_changed = true
	if service_changed:
		for term: Terminal in sim.terminals.values():
			var destinations := sim._lane_destinations(term)
			var keys: Array[int] = destinations.duplicate()
			if keys.is_empty():
				keys.append(MapData.NO_ROUTE)
			if keys != term.lane_keys():
				TerminalHoldingSnapshot.discard_initial_traffic(term)
				term.build_lanes(destinations)
		sim._mark_routes_in_service()
		sim.marine.refresh_corridors()
	return true


static func _restore_hull(
	hull: CompanyNetwork.Assignment, voyage: Variant, sim: Simulation, version: int
) -> bool:
	if not FleetMarket.is_purchase_key(hull.key) or sim.fleet_market.sold_opening.has(hull.key):
		return false
	if sim.ferries.any(func(f): return f.fleet_key == hull.key):
		return false
	if not voyage is Dictionary or not voyage.get("service") is Dictionary:
		return false
	var stops = voyage.service.get("stops")
	var route := hull.route
	if not sim.terminals.has(route.a) or not sim.terminals.has(route.b):
		return false
	var a := sim.map.towns[route.a]
	var b := sim.map.towns[route.b]
	if not voyage.has("circuit") and stops != [a.key, b.key] and stops != [b.key, a.key]:
		return false
	var delivery: bool = voyage.get("phase") in ["delivery", "delivered"]
	if voyage.has("circuit") and delivery:
		return false
	if delivery and (version < 5 or not voyage.get("delivery") is Dictionary):
		return false
	for town in [a, b]:
		var index: int = town.slip_index(route.id)
		if (
			index < 0
			or (
				(not delivery or voyage.delivery.get("assigned") == true)
				and not town.slips[index].fits(hull.size)
			)
		):
			return false
	sim._spawn_ferry(hull.key, route, hull.display_name, hull.size)
	var ferry := sim.ferries[-1]
	ferry.purchased = true
	var ids: Array[int] = [a.id, b.id]
	if voyage.has("circuit"):
		if not FerryCircuitSnapshot.prepare(ferry, route, voyage):
			return false
	else:
		if stops[0] == b.key:
			ids.reverse()
		ferry.set_legs(ids, [route, route])
	sim.marine.register(ferry, MarineTraffic.RANK_FERRY)
	return (
		not delivery
		or InboundDeliverySnapshot.restore(voyage.delivery, ferry, ids, voyage.phase == "delivered")
	)
