extends "res://tests/rule_test_case.gd"
## A ship held up partway through a sidestep must neither jerk its long hull round
## nor swing or slide it into a ship lying close by, and a convoy must hold off
## when that would carry a flanker into another hull.

const STEP := 1.0 / 7.5
const TRACK := 2000.0

var traffic := MarineTraffic.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sim := Simulation.new(Callable())
	sim.map = MapData.new()
	sim.map.half_size = 2400.0
	traffic.sim = sim
	traffic.rng.seed = 7
	for side: float in [-1.0, 1.0]:
		check_ship(side)
		check_convoy(side)
	check(traffic.vessels.is_empty(), "Every case cleans up its vessels")
	sim.free()
	traffic.free()
	finish()


## Under way and sidestepping, then stopped short. With a neighbour 8 m off its
## side it may not touch it, whichever way the sidestep was going.
func check_ship(side: float) -> void:
	for toward: float in [-1.0, 1.0]:
		var ship := cargo("Ship", 0.0)
		var other := cargo("Neighbour", 2.0 * ship.hull_radius + 8.0)
		ship.speed = 6.0
		ship.dodge_want = 60.0 * side * toward
		ship.dodge_hold = 1000.0
		other.position.x *= side
		var jerk := 0.0
		var closest := INF
		for i in 400:
			ship.clear = INF if i < 20 or i > 200 else 0.0
			var was := ship.heading2()
			ship.advance_marine(STEP)
			jerk = maxf(jerk, absf(was.angle_to(ship.heading2())))
			closest = minf(closest, gap(ship, other))
		check(jerk < deg_to_rad(1.0), "The bow turned %.1f degrees at once" % rad_to_deg(jerk))
		check(closest > 0.0, "The ship swung %.1f m into its neighbour" % -closest)
		retire([ship, other])


func check_convoy(side: float) -> void:
	var lead := navy("sub", null, Vector2.ZERO)
	var flank := navy("tug", lead, Vector2(48.0 * side, 20.0))
	var other := cargo("Neighbour", 0.0)
	var abeam := 48.0 + flank.hull_radius + other.hull_radius + 6.0
	# Starboard of a track heading down +z is -x.
	other.position.x = -abeam * side
	other.position.z = lead.position.z
	lead.speed = 0.0
	lead.dodge_want = 60.0 * side
	lead.dodge_hold = 1000.0
	var closest := INF
	for i in 400:
		lead.clear = 0.0
		lead.advance_marine(STEP)
		flank.advance_marine(STEP)
		closest = minf(closest, gap(flank, other))
	check(closest > 0.0, "The convoy carried its flanker %.1f m into a ship" % -closest)
	retire([flank, lead, other])


func cargo(nm: String, x: float) -> CargoShip:
	var ship := CargoShip.new()
	root.add_child(ship)
	ship.set_physics_process(false)
	var track := NavPath.new(PackedVector2Array([Vector2(x, 0), Vector2(x, TRACK)]))
	ship.setup(traffic, nm, VesselTypes.cargo_ships()[0], track, 600.0, 0)
	traffic.vessels.append(ship)
	return ship


func navy(kind: String, lead: NavalVessel, station: Vector2) -> NavalVessel:
	var vessel := NavalVessel.new()
	root.add_child(vessel)
	vessel.set_physics_process(false)
	var track := NavPath.new(PackedVector2Array([Vector2.ZERO, Vector2(0, TRACK)]))
	vessel.setup(traffic, kind, kind, track, 600.0, lead, station)
	traffic.convoy.append(vessel)
	traffic.vessels.append(vessel)
	return vessel


func gap(a: Vessel, b: Vessel) -> float:
	var ha := a.heading2() * a.half_seg
	var hb := b.heading2() * b.half_seg
	return (
		MarineClearance.segment_distance(a.pos2() - ha, a.pos2() + ha, b.pos2() - hb, b.pos2() + hb)
		- a.hull_radius
		- b.hull_radius
	)


func retire(done: Array[Vessel]) -> void:
	for vessel in done:
		traffic.vessels.erase(vessel)
		if vessel is NavalVessel:
			traffic.convoy.erase(vessel)
		vessel.free()
