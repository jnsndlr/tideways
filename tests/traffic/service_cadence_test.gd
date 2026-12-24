extends SceneTree
## fast_ci runs each opening at both frame rates and compares every paid booking.
## Driving the normal tree also exercises actors activated during another actor's tick.

# Captured from the seed-123 Sandbox scene. Compare discrete identity only so the
# fixture works across renderers and archives; movement is checked by the replay.
const BUSY_FLEET_SHA256 := "2cc867fdfe7723bb98dfc8919ed89362d6981fefa4a5f0ef6121ff9f93c2e9d6"

# Seed 42 uses the same Sandbox capture procedure for the Orca Point trial.
const ORCA_FLEET_SHA256 := "b7e9ed954992994c7373c8ca5eae84ba26d098ad6e8c3bd53494ec2a0af05bc4"

# Seed 777 has a terminal without a street grid at Driftwood. Pin the actual
# opening lots and built streets rather than treating empty towns as valid.
const TERN_FLEET_SHA256 := "b8462075e871f353de89a1ce63701b40c78a73e2823888a3d66cc7c34379f8a4"
const TERN_LAYOUT := {
	"Driftwood": Vector2i.ZERO,
	"Madrona": Vector2i(319, 16),
	"Tern Island": Vector2i(311, 26),
	"Bramble Bay": Vector2i(295, 15),
	"Lumber Bay": Vector2i(208, 19),
	"Orca Point": Vector2i(322, 18),
	"Gull Rock": Vector2i(356, 13),
}

const OPENINGS := {
	42: {"marinas": 9, "slips": 214, "fleet": Vector2i(95, 155), "digest": ORCA_FLEET_SHA256},
	123: {"marinas": 9, "slips": 267, "fleet": Vector2i(109, 194), "digest": BUSY_FLEET_SHA256},
	777: {"marinas": 8, "slips": 106, "fleet": Vector2i(59, 79), "digest": TERN_FLEET_SHA256},
}


class RecordingFerry:
	extends Ferry
	var record: Callable

	func _walk_on(pax: Dictionary, term: Terminal) -> void:
		super(pax, term)
		var identity := [pax.variant, pax.arrival]
		record.call(self, "walk-on", identity, pax.dest, passengers_aboard.back().fare_paid)

	func _drive_on(car: Vehicle, term: Terminal) -> void:
		super(car, term)
		record.call(
			self, "vehicle", [car.get_meta("replay_id"), car.model], car.dest, car.fare_paid
		)


class RecordingSimulation:
	extends Simulation
	var record: Callable

	func make_vehicle(
		parent: Node3D = null,
		truck_share := TrafficDemand.DEFAULT_TRUCK_SHARE,
		source: RandomNumberGenerator = null
	) -> Vehicle:
		var id := str((source if source else rng).state)
		var car := super(parent, truck_share, source)
		car.set_meta("replay_id", id)
		return car

	func create_ferry_actor(
		key: String, route: MapData.Route, display_name: String, size: int
	) -> Ferry:
		var ferry := RecordingFerry.new(operating_costs, dwell)
		ferry.fleet_key = key
		ferry.record = record
		add_child(ferry)
		ferry.setup(self, route, display_name, size)
		return ferry


var sim: RecordingSimulation
var records: FileAccess
var fare_cents := 0
var vehicle_bookings := 0
var passenger_bookings := 0
var busy_harbor := false
var harbor_seed := 123
var was_sailing := {}
var triangle := false
var day_end := false
var opening_day: int
var pause_ticks := 0
var paused_at := 0.0
var paused_bookings := 0
var changed_speed := false
var failure := ""


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var launch := SessionLaunchOptions.new(OS.get_cmdline_user_args())
	var options := launch.values
	records = FileAccess.open(str(options.get("records", "")), FileAccess.WRITE)
	if records == null:
		push_error("Pass --records=PATH for the per-booking replay")
		quit(1)
		return
	triangle = options.has("triangle")
	day_end = options.has("day-end")
	busy_harbor = options.has("busy-harbor")
	var map: MapData
	var terrain: Terrain
	if busy_harbor:
		harbor_seed = int(options.get("seed", 123))
		if not OPENINGS.has(harbor_seed):
			records.close()
			push_error("No opening fleet fixture for seed %d" % harbor_seed)
			quit(1)
			return
		seed(harbor_seed)
		var generator := MapGenerator.new()
		launch.prepare_roads(generator, harbor_seed)
		map = generator.generate(harbor_seed)
		terrain = generator.terrain
		launch.prepare_terminal_pilot(map)
		if options.has("uphill-roads"):
			var expected := "Orca Point" if harbor_seed == 42 else "Bramble Bay"
			var sites: Array[String] = []
			for town in map.terminal_towns():
				if town.plaza and town.plaza.trial_approach:
					sites.append(town.name)
			if sites != [expected]:
				records.close()
				push_error("Expected uphill roads at " + expected)
				quit(1)
				return
		if options.has("terminal-pair"):
			var active: Array[String] = []
			for town in map.terminal_towns():
				if town.plaza:
					active.append(town.name)
			active.sort()
			if active != ["Bramble Bay", "Northpoint"]:
				records.close()
				push_error("The paired replay requires both terminal pilots")
				quit(1)
				return
		var problem := await _prepare_busy_opening(map, terrain)
		if not problem.is_empty():
			records.close()
			push_error(problem)
			quit(1)
			return
	else:
		seed(TinyRegion.SEED)
		var region := TinyRegion.build(3 if triangle else 2)
		map = region.map
		terrain = region.terrain
	sim = RecordingSimulation.new(
		VehicleFactory.create,
		SlipModel.authored_span,
		SlipModel.authored_guides,
		Passenger.create,
		launch.simulation
	)
	if busy_harbor:
		sim.includes_tall_ship = ResourceLoader.exists(TallShipView.ART)
	sim.record = _booking
	root.add_child(sim)
	sim.setup(map, terrain)
	if busy_harbor:
		var problem := _opening_fleet_problem()
		if not problem.is_empty():
			records.close()
			sim.free()
			push_error(problem)
			quit(1)
			return
	opening_day = sim.day
	Engine.time_scale = float(options.get("speed", 8))
	physics_frame.connect(_observe)


## Check the generated harbor before scenery can supply any missing berth data.
func _prepare_busy_opening(map: MapData, terrain: Terrain) -> String:
	var slips := 0
	for marina in map.marinas:
		if marina.dock_plan == null:
			return (
				"Seed %d marina %d is missing its generated berth plan" % [harbor_seed, marina.id]
			)
		slips += marina.slips.size()
	var expected: int = OPENINGS[harbor_seed].slips
	var marinas: int = OPENINGS[harbor_seed].marinas
	if map.marinas.size() != marinas or slips != expected:
		return (
			"Seed %d expected %d marinas with %d resident slips; got %d and %d"
			% [harbor_seed, marinas, expected, map.marinas.size(), slips]
		)
	# Captured from Sandbox: no head has enough room for the tall ship on this seed.
	if map.tall_ship_marina() != null:
		return "Opening unexpectedly reserved a tall-ship berth"

	await TownOpening.prepare_without_scenery(map, terrain)
	var layouts := {}
	for town in map.terminal_towns():
		if harbor_seed == 777:
			layouts[town.name] = Vector2i(town.growth_lots.size(), town.street_built.size())
			continue
		if town.growth_lots.is_empty() or town.street_built.is_empty():
			return "Opening is missing initial lots or streets at " + town.key
	var expected_layout := TERN_LAYOUT.duplicate()
	# The exit reserves three future lots in the rendered Sandbox.
	if "--tern-bypass" in OS.get_cmdline_user_args():
		expected_layout["Tern Island"] = Vector2i(308, 26)
	if harbor_seed == 777 and layouts != expected_layout:
		return "Seed 777 terminal layouts differ from Sandbox: %s" % layouts
	return ""


func _opening_fleet_problem() -> String:
	var sails := sim.marine.sailboats.size()
	var yachts := sim.marine.motor_yachts.size()
	var expected: Vector2i = OPENINGS[harbor_seed].fleet
	if Vector2i(sails, yachts) != expected or is_instance_valid(sim.marine.tall_ship):
		return (
			"Seed %d expected %d sailboats, %d yachts and no tall ship; got %d, %d, %s"
			% [
				harbor_seed,
				expected.x,
				expected.y,
				sails,
				yachts,
				is_instance_valid(sim.marine.tall_ship)
			]
		)
	var roster := PackedStringArray()
	for boat in sim.get_children():
		if boat is MarinaBoat:
			roster.append(
				JSON.stringify(
					[boat.marina.id, boat.berth, boat.vessel_name, boat.spec.id, boat.model_variant]
				)
			)
	var digest: String = OPENINGS[harbor_seed].digest
	if "\n".join(roster).sha256_text() != digest:
		return "Opening marina resident order, assignment, name, spec or variant changed"
	print("Busy harbor opening: ", sails, " sailboats and ", yachts, " motor yachts")
	return ""


func _booking(ferry: Ferry, kind: String, identity: Array, destination: int, fare: float) -> void:
	if records == null:
		return
	var cents := roundi(fare * 100.0)
	var row := [ferry.fleet_key, ferry.here().town.key, destination, kind, identity, cents]
	records.store_line(JSON.stringify(row))
	fare_cents += cents
	if kind == "vehicle":
		vehicle_bookings += 1
	else:
		passenger_bookings += 1


func _record_departures() -> void:
	for ferry: Ferry in sim.ferries:
		var sailing := ferry.state == FerryVoyage.State.SAILING
		if sailing and not was_sailing.get(ferry.fleet_key, sailing):
			records.store_line(JSON.stringify(["depart", ferry.fleet_key, floori(sim.minutes)]))
		was_sailing[ferry.fleet_key] = sailing


func _observe() -> void:
	if busy_harbor:
		_record_departures()
	if triangle and not changed_speed and sim.minutes >= 375.0:
		if pause_ticks == 0:
			paused_at = sim.minutes
			paused_bookings = passenger_bookings + vehicle_bookings
			Engine.time_scale = 0.0
		elif sim.minutes != paused_at or passenger_bookings + vehicle_bookings != paused_bookings:
			failure = "The company clock or bookings advanced while paused"
		pause_ticks += 1
		if pause_ticks == 16:
			Engine.time_scale = 16.0
			changed_speed = true
	var finished := sim.day > opening_day if day_end else sim.minutes >= 720.0
	if not finished and failure.is_empty():
		return
	var trips: Array[int] = []
	for ferry: Ferry in sim.ferries:
		trips.append(ferry.trips)
	if (
		vehicle_bookings == 0
		or passenger_bookings == 0
		or vehicle_bookings != sim.ledger.cars_total
		or passenger_bookings != sim.ledger.passengers_total
		or fare_cents != roundi(sim.ledger.revenue_total * 100.0)
		or trips.max() == 0
		or (triangle and (trips.size() < 2 or not changed_speed))
	):
		failure = "The per-booking replay did not cover both fares and completed service"
	var total := [trips, vehicle_bookings, passenger_bookings, fare_cents]
	records.store_line(JSON.stringify(total))
	if day_end:
		var ledger := sim.ledger
		var closed := ledger.yesterday
		if (
			ledger.cars_yesterday + ledger.cars_today != vehicle_bookings
			or ledger.passengers_yesterday + ledger.passengers_today != passenger_bookings
			or roundi((closed.fares + ledger.today.fares) * 100.0) != fare_cents
			or closed.crew <= 0.0
			or closed.fuel <= 0.0
		):
			failure = "Midnight did not preserve the completed service day's receipts and costs"
		records.store_line(JSON.stringify(ledger.snapshot(sim.map.routes), "", true, true))
	records.close()
	records = null
	print("Day end" if day_end else "Noon", " [trips, vehicles, walk-ons, cents]: ", total)
	physics_frame.disconnect(_observe)
	if busy_harbor and failure.is_empty():
		await _check_ambient_yield()
	sim.free()
	Engine.time_scale = 1.0
	if failure.is_empty():
		print("TEST PASSED")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)


## After recording the unmodified harbor, place a stationary craft ahead of a sailing ferry.
## This makes the ambient encounter independent of the day's random traffic movements.
func _check_ambient_yield() -> void:
	var target: Ferry
	for tick in 300:
		for ferry: Ferry in sim.ferries:
			if (
				ferry.state == FerryVoyage.State.SAILING
				and ferry.speed > 4.0
				and ferry.path_left() > 150.0
			):
				target = ferry
				break
		if target:
			break
		await physics_frame
	if not target:
		failure = "No sailing ferry reached open water for the ambient yield check"
		return
	var craft := Vessel.new()
	var point := target.ahead(target.half_seg + 40.0)
	sim.marine.add_child(craft)
	craft.position = Vector3(point.x, 0.0, point.y)
	sim.marine.register(craft, 0)
	for tick in 160:
		await physics_frame
		if target.blocker == craft and target.speed < 0.4 and target.yielding.safe_speed() < 0.4:
			print("Ambient yield: ", target.vessel_name, " stopped for the stationary craft")
			return
	failure = "The sailing ferry did not yield to the stationary craft"
