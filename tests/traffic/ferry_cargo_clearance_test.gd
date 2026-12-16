extends "res://tests/rule_test_case.gd"
## Seed 37380 no longer brings these hulls together. Force the blocked pose
## on a straight stretch, keeping real ferry arrivals and cargo retirement.

const STEP := 1.0 / FerryServiceClock.HZ
const CHANNEL_Z := -570.0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	check_encounter(0.0)
	check_encounter(0.5)
	finish()


func check_encounter(offset: float) -> void:
	seed(TinyRegion.SEED)
	var region := TinyRegion.build()
	var route := region.map.routes[0]
	var a := route.curve.sample_baked(0.0)
	var b := route.curve.sample_baked(route.length)
	route.curve = Curve3D.new()
	for point in [a, Vector3(-600, 0, CHANNEL_Z), Vector3(600, 0, CHANNEL_Z), b]:
		route.curve.add_point(point)
	route.length = route.curve.get_baked_length()
	var sim := region.start(root)
	var traffic := sim.marine
	for other in traffic.cargo_ships.duplicate():
		traffic.remove(other)
		other.free()
	var ferry := sim.ferries[0]
	ferry.vessel_name = "Cedar Star"
	ferry.state = FerryVoyage.State.SAILING
	ferry.traveled = (
		ferry.dock_inset() + route.curve.get_closest_offset(Vector3(-120, 0, CHANNEL_Z))
	)
	ferry.speed = 0.0
	ferry.place_underway()
	var goal := ferry.destination()

	var ship := CargoShip.new()
	sim.add_child(ship)
	var z := ferry.pos2().y + offset
	var track := NavPath.new(PackedVector2Array([Vector2(800, z), Vector2(-800, z)]))
	var spec := VesselTypes.cargo_ships()[0]
	var gap := ferry.half_seg + ferry.hull_radius + spec.half_seg() + spec.radius() + 3.0
	ship.setup(traffic, "Nordic Star", spec, track, 800.0 - ferry.pos2().x - gap, 0)
	ship.speed = 0.0
	traffic.cargo_ships.append(ship)
	traffic.register(ship, MarineTraffic.RANK_CARGO)

	var clearance := MarineClearance.new()
	var closest := clearance.hull_gap(traffic.vessels, ferry, ferry.pos2(), ferry.heading2())
	check(ferry.heading2().dot(ship.heading2()) < -0.99, "Vessels face each other")
	check(closest > 0.0 and closest < 4.0, "Both vessels start stopped bow to bow")
	var passed := false
	for tick in 360 * FerryServiceClock.HZ:
		if ferry.trips == 0:
			ferry.advance_service(STEP)
			ferry.yielding.advance_timer(STEP)
		clearance.update(traffic.vessels, STEP)
		if not ship.is_queued_for_deletion():
			ship.advance_marine(STEP)
			closest = minf(
				closest, clearance.hull_gap(traffic.vessels, ferry, ferry.pos2(), ferry.heading2())
			)
			passed = (
				passed
				or (ship.pos2().x < ferry.pos2().x and ship.speed > 0.0 and ferry.speed > 0.0)
			)
		if ferry.trips == 1 and ship.is_queued_for_deletion():
			print("Completed at ", tick * STEP, " s. Closest gap ", closest)
			break
	check(closest >= 0.0 and passed, "Ferry and cargo pass without hull overlap")
	check(ferry.trips == 1 and ferry.here() == goal, "Cedar Star reaches the far terminal")
	check(
		ship.s >= ship.path.length and not traffic.vessels.has(ship),
		"Nordic Star clears the channel"
	)
	sim.free()
