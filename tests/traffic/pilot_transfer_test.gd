extends "res://tests/rule_test_case.gd"
## A ship spawned after its pilot changes course at boarding speed. Measure both
## hulls after each complete frame, including the turn while the ladder is in use.


class TurningCargo:
	extends CargoShip
	var turn_now := false

	func _process(delta: float) -> void:
		if turn_now:
			rotation.y -= 0.58
			turn_now = false
		position += basis.z * speed * delta


var pilot := PilotBoat.new()
var cargo := TurningCargo.new()
var traffic := MarineTraffic.new()
var sim := Simulation.new(Callable())


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	Engine.time_scale = 4.0
	sim.map = MapData.new()
	sim.map.half_size = 1400.0
	sim.terrain = Terrain.new(123, sim.map.half_size)
	sim.terrain.h_grid.resize((sim.terrain.n + 1) * (sim.terrain.n + 1))
	sim.terrain.h_grid.fill(-30.0)
	traffic.sim = sim
	traffic.nav = NavGrid.new(sim.map, sim.terrain)
	traffic.pilotage = Pilotage.new(traffic)
	root.add_child(pilot)
	root.add_child(cargo)
	pilot.setup(
		traffic, "Salish Pilot", VesselTypes.pilot_boats()[0], MapData.PilotStation.new(), 0, 0
	)
	cargo.vessel_name = "Ocean Ranger"
	cargo.apply_spec(VesselTypes.cargo_ships()[3], 0)
	cargo.speed = 7.8
	cargo.pilot_boat = pilot
	pilot.ship = cargo
	pilot.consort = cargo
	pilot.side = -1.0
	# Rounded local coordinates and yaw from the failing Linux hull trace.
	var captured_gap := pilot._ship_gap(Vector2(14.6, -25.9), -0.58)
	check(absf(captured_gap + 14.55) < 0.1, "Captured hulls must reproduce the hosted contact")
	pilot._locked = true
	pilot._gap = pilot._working_gap()
	pilot._yaw = 0.0
	var station := pilot._station_world(pilot._gap)
	pilot.position = Vector3(station.x, 0.0, station.y)
	pilot.speed = cargo.speed
	pilot._pose(0.0)
	pilot.state = ShipTender.State.CLOSING
	var turned := false
	var minimum := INF
	for frame in 2000:
		await process_frame
		var a := pilot.heading2() * pilot.half_seg
		var b := cargo.heading2() * cargo.half_seg
		var distance := MarineTraffic._seg_dist(
			pilot.pos2() - a, pilot.pos2() + a, cargo.pos2() - b, cargo.pos2() + b
		)
		minimum = minf(minimum, distance - pilot.hull_radius - cargo.hull_radius)
		if not turned and pilot.state == ShipTender.State.WORKING:
			cargo.turn_now = true
			turned = true
		if cargo.pilot_aboard:
			break
	check(turned and cargo.pilot_aboard and traffic.pilotage.boarded == 1, "Pilot boards once")
	check(minimum >= 0.9, "Locked transfer hull clearance fell to %.2f m" % minimum)
	print(
		(
			"Captured gap %.2f m; transfer minimum %.2f m; boarded %d"
			% [captured_gap, minimum, traffic.pilotage.boarded]
		)
	)
	pilot.free()
	cargo.free()
	traffic.free()
	sim.free()
	finish()
