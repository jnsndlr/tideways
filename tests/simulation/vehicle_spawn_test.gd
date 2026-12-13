extends SceneTree
## Exercise the normal creation path for the queue and for vehicles that begin
## aboard, with authored traffic and the classic fallback models.

var failures := 0


func expect(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	_check_street_turn()
	_check_turning_leader()
	check_injected_spawner()
	_check_profiles()
	for authored: bool in [true, false]:
		_check_arrivals(authored)
		check_spawned_traffic(authored)
		# A saved vehicle keeps its selected parts even if the launch option changed.
		var restored := VehicleFactory.from_parts(false, "" if authored else "sedan_compact", 2)
		expect(restored != null, "Both saved vehicle families load with either launch option")
		if restored != null:
			expect(restored.model.is_empty() == authored, "Restore preserves the saved model ID")
			expect(restored.body_paint == 2, "Restore preserves the saved paint index")
			restored.free()
	check_invalid_parts()
	check_queue_parking()
	check_parking_trailer_clearance()
	check_booth_crossing()
	check_adjacent_turns(false)
	check_adjacent_turns(true)
	check_opposing_booth_turn(false)
	check_opposing_booth_turn(true)
	check_boarding_approaches()
	check_merge_priority()
	check_turning_pickup()
	check_world_isolation()
	check_busy_road_index()
	if failures == 0:
		print("TEST PASSED")
	quit(1 if failures else 0)


func _check_profiles() -> void:
	var defaults := ModelSelection.new([])
	var classic := ModelSelection.new(["--classic-cars"])
	expect(
		SessionLaunchOptions.traffic_profile(defaults, true) == VehicleSpec.Profile.AUTHORED,
		"Installed bodies enable authored traffic"
	)
	expect(
		SessionLaunchOptions.traffic_profile(classic, true) == VehicleSpec.Profile.CLASSIC,
		"Classic override selects classic traffic even when the art exists"
	)
	expect(
		SessionLaunchOptions.traffic_profile(defaults, false) == VehicleSpec.Profile.CLASSIC,
		"Missing artwork selects classic traffic before the first draw"
	)


func _traffic_session(authored: bool, view := VehicleFactory.create) -> Simulation:
	var settings := SimulationLaunchSettings.new()
	settings.traffic_profile = (
		VehicleSpec.Profile.AUTHORED if authored else VehicleSpec.Profile.CLASSIC
	)
	return Simulation.new(view, true, true, Passenger.create, settings)


## A second presentation can change every paint without rerolling a single trip.
func _repaint(spec: VehicleSpec, cosmetic: RandomNumberGenerator) -> Vehicle:
	for i in 7:
		cosmetic.randf()
	return VehicleFactory.create(spec, cosmetic)


func _check_arrivals(authored: bool) -> void:
	var normal := _sample_arrivals(authored, VehicleFactory.create)
	var alternate := _sample_arrivals(authored, _repaint)
	expect(normal.paint != alternate.paint, "Extra view draws should actually change paints")
	expect(normal.rows == alternate.rows, "Repainting changed a load, approach or charged fare")
	expect(normal.next == alternate.next, "Paint draws escaped into the simulation stream")


func _sample_arrivals(authored: bool, view: Callable) -> Dictionary:
	seed(123)
	var region := TinyRegion.build(3)
	var sim := _traffic_session(authored, view)
	root.add_child(sim)
	sim.setup(region.map, region.terrain)
	var port := sim.terminals[0] as Terminal
	# Keep the fixture from filling the lot before we've seen both vans and rigs.
	port.slots_per_lane = 500
	var first := sim.traffic.get_child_count()
	var ticks := 60 * Simulation.ARRIVAL_TICKS_PER_MINUTE
	for tick in range(8 * ticks, 12 * ticks):
		port.advance_arrivals(tick)
	var rows := []
	var paints := []
	for ferry in sim.ferries:
		for car in ferry.aboard:
			rows.append(_trip(car, car.fare_paid))
			paints.append([car.body_paint, car.trailer_paint])
	expect(not rows.is_empty(), "Exercise vehicles already aboard at startup")
	var destinations := {}
	var rig := false
	var van := false
	for i in range(first, sim.traffic.get_child_count()):
		var car := sim.traffic.get_child(i) as Vehicle
		destinations[car.dest] = true
		rig = rig or car.trailer != null
		van = van or car.model.begins_with("van_")
		rows.append(_trip(car, sim.collect_fare(car)))
		paints.append([car.body_paint, car.trailer_paint])
	expect(destinations.size() == 2, "Exercise both destinations")
	expect(not authored or (rig and van), "Exercise a van and a tractor-trailer")
	var next := sim.rng.randi()
	sim.free()
	return {"rows": rows, "paint": paints, "next": next}


func _trip(car: Vehicle, fare: float) -> Array:
	return [
		car.is_truck,
		car.model,
		car.trailer_model,
		car.length,
		car.center_offset,
		car.scale,
		car.is_tall,
		car.slots,
		car.speed,
		car.fare_multiplier(),
		fare,
		car.dest,
		car.position,
		car.path.duplicate()
	]


## A rules-only simulation can spawn and charge a fare without constructing a model.
func check_injected_spawner() -> void:
	var create := func(spec: VehicleSpec, _paint: RandomNumberGenerator) -> Vehicle:
		var car := Vehicle.new()
		car.setup(spec, Node3D.new())
		return car
	var sim := _traffic_session(false, create)
	sim.traffic = Node3D.new()
	sim.add_child(sim.traffic)
	var deck := Node3D.new()
	sim.add_child(deck)
	sim.rng.seed = 123
	var road_vehicle := sim.make_vehicle(null, 1.0)
	var deck_vehicle := sim.make_vehicle(deck, 0.0)
	expect(road_vehicle.is_truck and not deck_vehicle.is_truck, "Forward resolved identities")
	expect(
		road_vehicle.get_parent() == sim.traffic and deck_vehicle.get_parent() == deck,
		"Simulation should attach injected vehicles to the requested parent"
	)
	expect(
		(
			road_vehicle.road_traffic == sim.road_traffic
			and deck_vehicle.road_traffic == sim.road_traffic
		),
		"Both vehicles should share their simulation's traffic registry"
	)
	sim.collect_fare(deck_vehicle)
	expect(
		is_equal_approx(sim.revenue_today, 18.0),
		"A vehicle without a mesh should earn the same car fare"
	)
	sim.free()


func check_spawned_traffic(authored: bool) -> void:
	var sim := _traffic_session(authored)
	sim.rng.seed = 123
	sim.traffic = Node3D.new()
	sim.add_child(sim.traffic)
	var ferry := Node3D.new()
	sim.add_child(ferry)
	var saw_car := false
	var saw_truck := false
	var saw_trailer := false
	for i in 32:
		var aboard := i % 2 == 0
		var car := sim.make_vehicle(ferry) if aboard else sim.make_vehicle()
		expect(car.get_parent() == (ferry if aboard else sim.traffic), "Vehicle spawned under the wrong parent")
		var body := car.get_child(0) as MeshInstance3D
		expect(body != null and body.mesh != null, "Spawned vehicle has no visible body")
		expect(car.slots >= 1 and car.length > 0, "Vehicle has no usable dimensions")
		saw_car = saw_car or not car.is_truck
		saw_truck = saw_truck or car.is_truck
		if authored:
			expect(not car.model.is_empty(), "Authored vehicle missing its model key")
			expect(car.speed == (20.0 if car.is_truck else 24.0), "Authored vehicle cruise speed changed")
			if car.trailer != null:
				saw_trailer = true
				var trailer_body := car.trailer.get_child(0) as MeshInstance3D
				expect(trailer_body != null and trailer_body.mesh != null, "Spawned trailer has no visible body")
				expect(car.is_truck and car.trailer.get_parent() == car and car.slots > 1, "Rig must tow its trailer and occupy multiple deck slots")
		else:
			expect(
				car.model.is_empty() and car.trailer == null,
				"Classic traffic unexpectedly used authored assets"
			)
			expect(
				car.slots == (2 if car.is_truck else 1) and car.speed == 24.0,
				"Classic vehicle behavior changed"
			)
		check_reconstructed_vehicle(car, body.mesh)
		car.free()
	expect(saw_car and saw_truck, "Seed 123 should exercise both car and truck construction")
	if authored:
		expect(saw_trailer, "Seed 123 should exercise a tractor with an attached trailer")
	sim.free()


func check_reconstructed_vehicle(car: Vehicle, mesh: Mesh) -> void:
	var saved := VehiclePartsSnapshot.capture(car)
	var copy := VehiclePartsSnapshot.rebuild(saved, VehicleFactory.from_parts)
	expect(copy != null, "Reconstruct the selected vehicle")
	if not copy:
		return
	expect(VehiclePartsSnapshot.capture(copy) == saved, "Resume restores all parts and paints")
	var body := copy.get_child(0) as MeshInstance3D
	expect(body.mesh == mesh, "Reconstructed vehicle uses the same painted mesh")
	expect(
		(
			copy.slots == car.slots
			and copy.length == car.length
			and copy.speed == car.speed
			and copy.fare_multiplier() == car.fare_multiplier()
		),
		"Reconstructed vehicle keeps its deck and fare rules"
	)
	if car.trailer:
		var original := car.trailer.get_child(0) as MeshInstance3D
		var rebuilt := copy.trailer.get_child(0) as MeshInstance3D
		expect(
			original.mesh == rebuilt.mesh and copy.trailer_paint == car.trailer_paint,
			"Reconstructed trailer keeps its selected paint, including fixed-color trailers"
		)
	copy.free()


func check_invalid_parts() -> void:
	var damaged := {
		"truck": false, "model": "sedan_compact", "paint": 1.5, "trailer": "", "trailer_paint": -1
	}
	expect(
		VehiclePartsSnapshot.rebuild(damaged, VehicleFactory.from_parts) == null,
		"Reject a fractional paint index before conversion"
	)
	expect(
		VehicleFactory.from_parts(false, "", RoadVehicleModel.CAR_COLORS.size()) == null,
		"Reject classic paint outside its palette"
	)
	expect(VehicleFactory.from_parts(true, "tractor_day", 0) == null, "Reject incomplete rigs")
	expect(VehicleFactory.from_parts(true, "rig", 0) == null, "Reject the selection placeholder")
	expect(
		VehicleFactory.from_parts(false, "truck_box", 0) == null,
		"Reject a truck presented as a car"
	)
	expect(
		VehicleFactory.from_parts(false, "sedan_compact", 0, "trailer_van", 0) == null,
		"Reject trailer on a car"
	)
	expect(
		VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", -1) == null,
		"Reject an unknown trailer paint"
	)


func make_world() -> Simulation:
	var sim := Simulation.new(VehicleFactory.create)
	sim.traffic = Node3D.new()
	sim.add_child(sim.traffic)
	root.add_child(sim)
	return sim


func moving_car(sim: Simulation, z: float) -> Vehicle:
	# These clearance fixtures need a rigid body. A random rig measures its tail at the trailer.
	var car := VehicleFactory.from_parts(false, "sedan_compact", 0)
	car.road_traffic = sim.road_traffic
	sim.traffic.add_child(car)
	car.position.z = z
	car.drive(PackedVector3Array([Vector3(0, 0, z + 50)]))
	return car


func check_world_isolation() -> void:
	var first := make_world()
	var second := make_world()
	var follower := moving_car(first, 0)
	var other_world_car := moving_car(second, 12)
	expect(is_inf(follower._room_ahead()), "A car in another simulation should never block the road")
	var lead := moving_car(first, 12)
	expect(not is_inf(follower._room_ahead()), "A moving car ahead in the same world should constrain the following car")
	lead.free()
	expect(first.moving_vehicles.size() == 1 and is_inf(follower._room_ahead()), "Removing a car should clear its traffic registration")
	first.free()
	expect(
		second.moving_vehicles == [other_world_car],
		"Closing one world changed the other world's traffic"
	)
	second.free()


func check_busy_road_index() -> void:
	var sim := make_world()
	var follower := moving_car(sim, -140)
	var lead := moving_car(sim, -125)
	var original_room := follower._room_ahead()
	expect(is_finite(original_room), "Fixture should follow a car across a negative cell boundary")
	for index in RoadTraffic.MIN_INDEXED_FLEET:
		moving_car(sim, 500 + index * 150)
	expect(
		is_equal_approx(follower._room_ahead(), original_room),
		"Indexed traffic preserves following distance"
	)
	var near := sim.road_traffic.nearby(follower._g_front, 4500.0)
	expect(near.size() == 2 and near.has(lead), "Distant cells should be skipped")
	lead.reparent(sim)
	expect(sim.moving_vehicles.count(lead) == 1, "Reparenting keeps exactly one registration")
	lead.position.x += 400
	lead._cache_ends()
	expect(is_inf(follower._room_ahead()), "Crossing a cell boundary releases the previous lane")
	lead.position.x -= 400
	lead._cache_ends()
	expect(
		is_equal_approx(follower._room_ahead(), original_room),
		"Returning to the lane restores clearance"
	)
	lead.free()
	expect(is_inf(follower._room_ahead()), "Removed vehicles leave their last occupied cell")
	sim.free()


## The two cars see each other ahead as their lanes converge. The older car can
## have been sent second by the ferry.
func check_merge_priority() -> void:
	var sim := make_world()
	var follower := moving_car(sim, 0.0)
	var lead := moving_car(sim, 0.2)
	for car in [follower, lead]:
		car.center_offset = 0
		car.length = 4
	lead.position.x = 2.0
	lead.rotation.y = -0.6
	lead._cache_ends()
	follower._cache_ends()
	expect(is_inf(follower._room_ahead()), "Unassigned merging cars use creation order")
	follower.leader = lead
	expect(is_zero_approx(follower._room_ahead()), "Wait for the assigned leader at the merge")
	expect(is_inf(lead._room_ahead()), "The leader must be free to clear that merge")
	sim.free()


func check_turning_pickup() -> void:
	var sim := make_world()
	var sedan := moving_car(sim, 0)
	var pickup := VehicleFactory.from_parts(false, "pickup_fullsize", 0)
	pickup.road_traffic = sim.road_traffic
	sim.traffic.add_child(pickup)
	pickup.lane_v = Layout.LANE_WIDTH
	pickup.rotation.y = -PI / 2.0
	pickup.position = sedan._g_front + Vector3(pickup.length * 0.5 + 3, 0, 4)
	pickup.drive(PackedVector3Array([pickup.position + Vector3.LEFT * 20]))
	expect(is_inf(sedan._room_ahead()), "An unassigned crossing car has no merge priority")
	sedan.leader = pickup
	expect(is_inf(sedan._room_to(pickup)), "Pickup tail and middle are outside the sedan's lane")
	expect(
		is_equal_approx(sedan._room_ahead(), 4.0 - Vehicle.FOLLOW_GAP),
		"Yield when the assigned pickup's side reaches the sedan's approach"
	)
	pickup.position.x -= pickup.length + 8
	pickup._cache_ends()
	expect(is_inf(sedan._room_ahead()), "Proceed once the pickup clears the approach")
	sim.free()


func check_booth_crossing() -> void:
	var sim := make_world()
	var pickup := VehicleFactory.from_parts(false, "pickup_trail", 0)
	var truck := VehicleFactory.from_parts(true, "truck_reefer", 0)
	for car: Vehicle in [pickup, truck]:
		car.road_traffic = sim.road_traffic
		sim.traffic.add_child(car)
	pickup.position.z = -pickup.center_offset - pickup.length * 0.5
	pickup.drive(PackedVector3Array([Vector3(0, 0, 10), Vector3(20, 0, 12)]))
	pickup.entering_lot = true
	truck.position = Vector3(0, 0, 7)
	truck.rotation.y = PI / 2.0
	truck.drive(PackedVector3Array([truck.position + Vector3.RIGHT * 40.0]))
	truck.entering_lot = true
	var approach := pickup.position
	pickup.advance_service(10.0 / pickup.speed)
	var stopped := pickup.position
	expect(
		is_equal_approx(stopped.z - approach.z, 7.0 - Vehicle.FOLLOW_GAP),
		"An unassigned booth arrival stops before a rigid truck crossing its exit"
	)
	pickup.advance_service(1.0 / pickup.speed)
	expect(pickup.position == stopped, "Stay clear while the truck still spans the exit")
	truck.advance_service(20.0 / truck.speed)
	expect(truck.position.x > 19.9, "The vehicle already crossing has priority")
	pickup.advance_service(1.0 / pickup.speed)
	expect(pickup.position.z > stopped.z, "Resume as soon as the crossing clears")
	sim.free()


func check_adjacent_turns(long_body: bool) -> void:
	const Contacts := preload("res://tests/traffic/vehicle_contact_samples.gd")
	var sim := make_world()
	var model := "truck_reefer" if long_body else "sedan_sport"
	var first := VehicleFactory.from_parts(long_body, model, 0)
	var second := VehicleFactory.from_parts(false, "sedan_modern", 0)
	for car: Vehicle in [first, second]:
		car.road_traffic = sim.road_traffic
		sim.traffic.add_child(car)
	first.position = Vector3(-6, 0, -2)
	second.position = Vector3(0, 0, -6.6)
	first.drive(PackedVector3Array([Vector3(-6, 0, 0), Vector3(14, 0, 2.4)]))
	second.drive(PackedVector3Array([Vector3.ZERO, Vector3(20, 0, 2.4)]))
	first.entering_lot = true
	second.entering_lot = true
	if long_body:
		var start := second.position
		var delta := 4.0 / 30.0
		second.advance_service(delta)
		expect(
			is_equal_approx(second.position.distance_to(start), second.speed * delta),
			"A truck spanning both booth approaches does not reserve an empty aisle"
		)
		sim.free()
		return
	var clear := true
	for step in 10:
		if first.path.is_empty():
			break
		second.advance_service(4.0 / 30.0)
		clear = clear and not Contacts.surfaces_intersect(first, second)
		first.advance_service(4.0 / 30.0)
		clear = clear and not Contacts.surfaces_intersect(first, second)
	expect(clear, "Cars turning from adjacent booths keep their bodies clear")
	expect(first.path.is_empty(), "The car already turning can finish the crossing")
	expect(second.position.z > 0.0, "The adjacent car follows into the aisle")
	sim.free()


func check_opposing_booth_turn(committed: bool) -> void:
	var sim := make_world()
	var incoming := VehicleFactory.from_parts(false, "suv_crossover", 0)
	var crossing := VehicleFactory.from_parts(false, "suv_ev", 0)
	for car: Vehicle in [incoming, crossing]:
		car.road_traffic = sim.road_traffic
		sim.traffic.add_child(car)
	incoming.position.z = 3.0 if committed else -incoming.center_offset - incoming.length * 0.5
	incoming.drive(PackedVector3Array([Vector3(0, 0, 4), Vector3(25, 0, 6)]))
	incoming.entering_lot = true
	crossing.rotation.y = -PI / 2.0
	crossing.position = Vector3(6.5 + crossing.length * 0.5, 0, 4)
	crossing.drive(PackedVector3Array([Vector3(-15, 0, 4)]))
	crossing.entering_lot = true
	var start := incoming.position
	incoming.advance_service(3.2 / incoming.speed)
	if committed:
		expect(incoming.position != start, "Clear the turn when the nose is already in the aisle")
		sim.free()
		return
	expect(
		is_equal_approx(incoming.position.z - start.z, 4.0 - Vehicle.FOLLOW_GAP),
		"Wait before the turn when the approaching noses would meet in the aisle"
	)
	crossing.advance_service(19.0 / crossing.speed)
	var stopped := incoming.position
	incoming.advance_service(3.2 / incoming.speed)
	expect(incoming.position != stopped, "An opposing turn proceeds once the aisle clears")
	sim.free()


func check_queue_parking() -> void:
	var sim := make_world()
	var rig := Vehicle.new()
	rig.setup(
		VehicleSpec.from_parts(true, "tractor_classic", "trailer_van"), Node3D.new(), Node3D.new()
	)
	sim.traffic.add_child(rig)
	var terminal := Terminal.new()
	terminal.town = MapData.Town.new()
	terminal.town.dock_dir = Vector3.BACK
	terminal.sim = sim
	sim.add_child(terminal)
	var lane := Terminal.Lane.new(Layout.LANE_WIDTH)
	lane.enroute = rig.slots
	var spot := terminal.queue_position(lane.v, 0, rig)
	rig.position = spot - Vector3(0, 0, 14)
	rig.trailer.rotation.y = deg_to_rad(35)
	terminal.arrive_at_lot(rig, lane)
	rig.advance_service(0.1)
	expect(absf(rig.trailer.rotation.y) > 0.01, "Rig should ease into its lane over the approach")
	for tick in 100:
		if rig.path.is_empty():
			break
		rig.advance_service(0.033)
	expect(rig.position.is_equal_approx(spot), "Rig should arrive at the reserved queue position")
	expect(absf(rig.tail_position().x - lane.v) < 0.01, "Parked trailer should fit in its own lane")
	terminal._close_up(lane)
	rig.advance_service(0.033)
	expect(absf(rig.tail_position().x - lane.v) < 0.01, "Closing up preserves the parked pose")
	sim.free()


func check_parking_trailer_clearance() -> void:
	var sim := make_world()
	var follower := moving_car(sim, 0.0)
	var rig := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_van", 0)
	rig.road_traffic = sim.road_traffic
	sim.traffic.add_child(rig)
	rig.position = follower._g_front + Vector3(8, 0, 6)
	rig.rotation.y = PI / 2.0
	rig.straighten()
	var crossing := PackedVector3Array([rig.position + Vector3.RIGHT * 40.0])
	rig.drive(crossing)
	rig.entering_lot = true
	follower.drive(PackedVector3Array([Vector3(0, 0, 30), Vector3(12, 0, 35)]))
	expect(is_inf(follower._room_ahead()), "Traffic outside the booth approach keeps its route")
	follower.entering_lot = true
	expect(
		is_equal_approx(follower._room_ahead(), 6.0 - Vehicle.FOLLOW_GAP),
		"A booth arrival yields to a crossing trailer before the rig starts parking"
	)
	follower.path = PackedVector3Array([follower.path[-1]])
	expect(is_inf(follower._room_ahead()), "A vehicle already crossing can clear the booths")
	rig.park_in_lane(rig.position + Vector3.RIGHT * 40.0, rig.rotation.y)
	expect(
		is_equal_approx(follower._room_ahead(), 6.0 - Vehicle.FOLLOW_GAP),
		"Yield to the trailer across the aisle after its tractor has turned into a lane"
	)
	rig.position.x += rig.length
	rig._cache_ends()
	expect(is_inf(follower._room_ahead()), "Proceed as soon as the tail clears the aisle")
	sim.free()


func check_boarding_approaches() -> void:
	var terminal := Terminal.new()
	terminal.town = MapData.Town.new()  # the lot's frame and the trestle's profile
	root.add_child(terminal)
	terminal.rotation.y = 1.1
	terminal.position = Vector3(45, 0, 80)
	var slip := 30.0
	terminal.town = MapData.Town.new()
	var berth := MapData.Slip.new()
	berth.v = slip
	terminal.town.slips.append(berth)
	terminal.slip_ramps.append(null)
	var car := Vehicle.new()
	var widest := 0.0
	for data: Dictionary in VehicleData.VARIANTS.values():
		widest = maxf(widest, data.size.x * Units.VEHICLE_MODEL_SCALE)
	for mid: bool in [false, true]:
		if mid:
			var ramp := SlipRamp.new(slip)
			terminal.add_child(ramp)
			terminal.slip_ramps[0] = ramp
		car.lane_v = slip - 18
		var left := terminal.boarding_path(car, 0)
		car.lane_v = slip + 18
		var right := terminal.boarding_path(car, 0)
		var left_center := terminal.to_local(left[1]).x - slip
		var right_center := terminal.to_local(right[1]).x - slip
		# The authored transfer span has curbs at ±6.6 and an exit lane at +3.
		expect(left_center - widest * 0.5 > -6.6, "Approach meets the ramp curb")
		expect(right_center - left_center > widest, "Boarding streams cross at the lot edge")
		expect(3.0 - right_center > widest, "Boarding approach meets the unloading lane")
		expect(left[-1].is_equal_approx(right[-1]), "Boarding vehicles should converge before the ferry")
	terminal.free()
	car.free()


## Tern Island's offset outbound lane doubled back across itself at the square.
func _check_street_turn() -> void:
	const Turn = preload("res://scripts/sim/street_turn.gd")
	var lane := PackedVector3Array(
		[
			Vector3(377, 9, -1360),
			Vector3(365, 9, -1381),
			Vector3(363, 9, -1385),
			Vector3(362, 9, -1380),
			Vector3(371, 9, -1373),
			Vector3(382, 9, -1364),
		]
	)
	var trimmed := Turn.trim(lane)
	expect(trimmed.size() == 4, "The outbound lane takes the direct turn")
	expect(trimmed[0] == lane[0] and trimmed[-1] == lane[-1], "Keep both endpoints")
	expect(trimmed[1].distance_to(Vector3(368.43, 9, -1375)) < 0.1, "Join at the crossing")
	expect(Turn.trim(trimmed) == trimmed, "A clear turn stays unchanged")
	var bridge := lane.duplicate()
	bridge[3].y += 5.0
	bridge[4].y += 5.0
	expect(Turn.trim(bridge) == bridge, "Do not join streets on different levels")
	var block := lane.duplicate()
	for i in block.size():
		block[i] *= 10.0
	expect(Turn.trim(block) == block, "Keep a circuit around the block")


## At Tern Island the box truck has turned across its departing follower.
func _check_turning_leader() -> void:
	var sim := make_world()
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	truck.road_traffic = sim.road_traffic
	sim.traffic.add_child(truck)
	truck.position = Vector3(3.8, 0, 6)
	truck.rotation.y = PI / 2
	truck.drive(PackedVector3Array([Vector3(50, 0, 6)]), truck.finish_road_exit)
	var car := moving_car(sim, 0)
	car.drive(PackedVector3Array([Vector3(0, 0, 50)]), car.finish_road_exit)
	car.leader = truck
	car.advance_service(0.2)
	expect(car.position.z < 3.0, "Wait while a departing truck still spans the turn")
	for i in 5:
		truck.advance_service(0.2)
		car.advance_service(0.2)
	expect(car.position.z > 10.0, "Follow the truck once the turn clears")
	sim.free()
