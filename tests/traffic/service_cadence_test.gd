extends SceneTree
## fast_ci runs each opening at both frame rates and compares every paid booking.
## Driving the normal tree also exercises actors activated during another actor's tick.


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
	var options := SessionLaunchOptions.new(OS.get_cmdline_user_args()).values
	records = FileAccess.open(str(options.get("records", "")), FileAccess.WRITE)
	if records == null:
		push_error("Pass --records=PATH for the per-booking replay")
		quit(1)
		return
	triangle = options.has("triangle")
	day_end = options.has("day-end")
	seed(TinyRegion.SEED)
	var region := TinyRegion.build(3 if triangle else 2)
	sim = RecordingSimulation.new(_vehicle, SlipModel.authored_span, SlipModel.authored_guides)
	sim.record = _booking
	root.add_child(sim)
	sim.setup(region.map, region.terrain)
	opening_day = sim.day
	Engine.time_scale = float(options.get("speed", 8))
	physics_frame.connect(_observe)


func _vehicle(rng: RandomNumberGenerator, truck_share: float) -> Vehicle:
	# Capture the source draw before creation: two identically painted cars can be distinct arrivals.
	var id := str(rng.state)
	var car := VehicleFactory.create(rng, truck_share)
	car.set_meta("replay_id", id)
	return car


func _booking(ferry: Ferry, kind: String, identity: Array, destination: int, fare: float) -> void:
	var cents := roundi(fare * 100.0)
	var row := [ferry.fleet_key, ferry.here().town.key, destination, kind, identity, cents]
	records.store_line(JSON.stringify(row))
	fare_cents += cents
	if kind == "vehicle":
		vehicle_bookings += 1
	else:
		passenger_bookings += 1


func _observe() -> void:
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
	print("Day end" if day_end else "Noon", " [trips, vehicles, walk-ons, cents]: ", total)
	physics_frame.disconnect(_observe)
	sim.free()
	Engine.time_scale = 1.0
	if failure.is_empty():
		print("TEST PASSED")
	else:
		push_error(failure)
	quit(0 if failure.is_empty() else 1)
