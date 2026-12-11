class_name SaleTowSnapshot
extends RefCounted
## The sale was already paid. Recreate the two physical actors outside the fleet
## and let DeliveryTow retire them through its ordinary outbound departure.


static func capture(tow: DeliveryTow) -> Dictionary:
	var hull := tow.ferry
	if (
		not is_instance_valid(hull)
		or hull in tow.sim.ferries
		or hull.tow != tow
		or not tow.outbound
	):
		return {}
	var coupled := tow.phase == DeliveryTow.Phase.PULLING
	if (
		(
			tow.phase
			not in [
				DeliveryTow.Phase.FETCHING, DeliveryTow.Phase.TURNING, DeliveryTow.Phase.PULLING
			]
		)
		or (tow.consort == hull) != coupled
		or (hull.consort == tow) != coupled
	):
		return {}
	var town := hull.here().town
	if hull.tie_up >= town.slips.size():
		return {}
	var motion := tow.sale_motion()
	var row := {
		"hull": hull.fleet_key,
		"name": hull.ferry_name,
		"size": hull.fc.size,
		"town": town.key,
		"route": hull.route.key,
		"reversed": hull.voyage.reversed,
		"ramp_synced": hull.dock_service.ramp_synced,
		"condition": hull.condition,
		"hull_basis":
		[
			SnapshotVector3.encode(motion.hull_transform.basis.x),
			SnapshotVector3.encode(motion.hull_transform.basis.y),
			SnapshotVector3.encode(motion.hull_transform.basis.z),
		],
		"hull_position": SnapshotVector3.encode(motion.hull_transform.origin),
		"hull_speed": motion.hull_speed,
		"hull_lights": hull.room_seed,
		"tug": tow.vessel_name,
		"tug_lights": tow.room_seed,
		"phase": DeliveryTow.Phase.keys()[motion.phase],
		"path": DeliveryChannelSnapshot.capture(tow.path),
		"distance": motion.distance,
		"speed": motion.speed,
		"committed": motion.committed,
		"bob": motion.bob,
		"yaw": motion.yaw,
		"dock_yaw": motion.dock_yaw,
		"flip": motion.flip,
		"tug_position": SnapshotVector3.encode(motion.tug_position)
	}
	# A manually stopped hull can be sold partway through a shift to a reserved slip.
	if hull.tie_up < 0 or tow.pickup_point().distance_to(hull.slip_position(hull.tie_up)) > 0.5:
		row.pickup = SnapshotVector3.encode(tow.pickup_point())
	if hull.tie_up >= 0:
		row.offset = town.slip_offset(hull.tie_up)
		row.tie_up = town.slips[hull.tie_up].tie_up
	return row


static func restore(row: Variant, sim: Simulation) -> bool:
	if not _valid(row) or sim.fleet_market.key_in_use(row.hull):
		return false
	var original := sim.fleet_market.sold_opening.has(row.hull)
	if original and sim.fleet_market.sold_opening[row.hull] != row.size:
		return false
	if not original and not FleetMarket.is_purchase_key(row.hull):
		return false
	var town := sim.map.town_by_key(row.town)
	if town == null or not sim.terminals.has(town.id):
		return false
	var term: Terminal = sim.terminals[town.id]
	var route := _route(sim, term, row.route)
	var slot := _berth(term, row) if row.has("offset") else -1
	if route == null or (row.has("offset") and slot < 0):
		return false
	var hull := sim.create_ferry_actor(row.hull, route, row.name, int(row.size))
	hull.purchased = not original
	hull.voyage.reversed = row.reversed
	if slot >= 0:
		hull.start_delivery(term, slot)
	else:
		hull.at_a = term == hull.term_a
		hull.assigned = false
		hull.berth = FerryLayUp.Berth.DELIVERING
	if row.has("pickup"):
		hull.global_position = SnapshotVector3.decode(row.pickup)
	hull.dock_service.ramp_synced = row.ramp_synced
	hull.room_seed = row.hull_lights
	hull.condition = row.condition
	var path := DeliveryChannelSnapshot.read(row.path, hull, hull.global_position)
	if path.is_empty():
		return false
	# The launch and turning geometry refer to the actual pose at sale.
	hull.global_position = Vector3(path[-1].x, 0.0, path[-1].y)
	hull.global_basis = Basis(Vector3.UP, row.dock_yaw)
	var tow := DeliveryTow.new()
	sim.add_child(tow)
	tow.setup(sim, hull, path, true)
	if not tow.resume_sale(_read_motion(row)):
		return false
	tow.vessel_name = row.tug
	tow.name = row.tug
	tow.room_seed = row.tug_lights
	sim.tows.append(tow)
	sim.marine.register(tow, MarineTraffic.RANK_FERRY)
	return true


static func _read_motion(row: Dictionary) -> DeliveryTow.SaleMotion:
	var motion := DeliveryTow.SaleMotion.new()
	motion.phase = DeliveryTow.Phase[row.phase]
	motion.distance = row.distance
	motion.speed = row.speed
	motion.committed = row.committed
	motion.dock_yaw = row.dock_yaw
	motion.flip = row.flip
	motion.bob = row.bob
	motion.yaw = row.yaw
	motion.tug_position = SnapshotVector3.decode(row.tug_position)
	var axes: Array = row.hull_basis
	var basis := Basis(
		SnapshotVector3.decode(axes[0]),
		SnapshotVector3.decode(axes[1]),
		SnapshotVector3.decode(axes[2])
	)
	motion.hull_transform = Transform3D(basis, SnapshotVector3.decode(row.hull_position))
	motion.hull_speed = row.hull_speed
	return motion


static func _route(sim: Simulation, term: Terminal, key: String) -> MapData.Route:
	for id in term.town.route_ids():
		var route := sim.map.routes[id]
		if route.key == key and sim.terminals.has(route.a) and sim.terminals.has(route.b):
			return route
	return null


static func _berth(term: Terminal, row: Dictionary) -> int:
	for index in term.town.slips.size():
		var slip := term.town.slips[index]
		if not is_equal_approx(term.town.slip_offset(index), row.offset):
			continue
		if slip.building or slip.tie_up != row.tie_up or not slip.fits(int(row.size)):
			return -1
		if row.committed and term.sim.fleet_market.berth_reserved(term, index):
			return -1
		return index
	return -1


static func _valid(row: Variant) -> bool:
	if not row is Dictionary:
		return false
	for key in ["hull", "name", "town", "route", "tug", "phase"]:
		if not row.get(key) is String or row[key].is_empty():
			return false
	for key in [
		"size",
		"condition",
		"hull_speed",
		"hull_lights",
		"tug_lights",
		"distance",
		"speed",
		"bob",
		"yaw",
		"dock_yaw",
		"flip"
	]:
		var value = row.get(key)
		if not (value is int or value is float) or not is_finite(value):
			return false
	if row.has("pickup") and not SnapshotVector3.valid(row.pickup):
		return false
	if not row.has("offset") and not row.has("pickup"):
		return false
	if row.has("offset") != row.has("tie_up"):
		return false
	if (
		row.has("offset")
		and (
			not (row.get("offset") is float or row.get("offset") is int)
			or not is_finite(row.offset)
			or not row.get("tie_up") is bool
		)
	):
		return false
	return (
		row.size == floor(row.size)
		and row.size >= 1
		and row.size <= FerryClass.MAX_SIZE
		and row.tug in DeliveryTow.NAMES
		and row.phase in ["FETCHING", "TURNING", "PULLING"]
		and row.get("reversed") is bool
		and row.get("committed") is bool
		and row.get("ramp_synced") is bool
		and row.condition >= 0
		and row.condition <= 1
		and row.hull_speed >= 0
		and (is_zero_approx(row.flip) or is_equal_approx(row.flip, PI))
		and SnapshotVector3.valid(row.get("hull_position"))
		and _valid_basis(row.get("hull_basis"))
		and SnapshotVector3.valid(row.get("tug_position"))
		and row.get("path") is Array
	)


static func _valid_basis(axes: Variant) -> bool:
	if not axes is Array or axes.size() != 3:
		return false
	for axis in axes:
		if not SnapshotVector3.valid(axis):
			return false
	var basis := Basis(
		SnapshotVector3.decode(axes[0]),
		SnapshotVector3.decode(axes[1]),
		SnapshotVector3.decode(axes[2])
	)
	return (
		is_equal_approx(basis.determinant(), 1.0) and basis.is_equal_approx(basis.orthonormalized())
	)
