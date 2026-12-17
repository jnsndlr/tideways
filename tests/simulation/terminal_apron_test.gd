extends SceneTree
## Turning space belongs to the working slip and the queue that crosses it.
## Test the actual bodies, including the trailer after its tractor reaches the span.

const Contacts := preload("res://tests/traffic/vehicle_contact_samples.gd")
const Apron := preload("res://scripts/sim/terminal_apron.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for side in [-1.0, 1.0]:
		for speed in [1.0, 4.0, 8.0]:
			for offset in [8.7, 15.9]:
				_paired(side, speed / 30.0, offset)
	_check_full_queues(2)
	_check_full_queues(3)
	_check_full_queues(3, true)
	_check_staging()
	_check_merge()
	_check_queue_entry()
	for rate in [30, 60]:
		for side in [-1., 1.]:
			_check_last_truck(side, rate)
	_check_parked_pickup()
	for side in [-1.0, 1.0]:
		for speed in [1.0, 4.0, 8.0]:
			_check_turn(side, speed / 30.0)
			for start in [14.0, 15.0]:
				_check_exit(side, speed / 30.0, start)
	if not failures:
		print("TEST PASSED")
	quit(1 if failures else 0)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		push_error(what)


func _terminal() -> Terminal:
	var sim := Simulation.new(VehicleFactory.create)
	sim.traffic = Node3D.new()
	sim.add_child(sim.traffic)
	root.add_child(sim)
	var term := Terminal.new()
	term.sim = sim
	term.town = MapData.Town.new()
	term.town.id = 0
	term.town.dock_dir = Vector3.BACK
	term.town.lot_y = 3.6
	term.town.slips.append(MapData.Slip.new())
	var ramp := SlipRamp.new(0.0)
	term.add_child(ramp)
	term.slip_ramps.append(ramp)
	sim.add_child(term)
	return term


func _park(term: Terminal, lane: TerminalLane, model: String) -> Vehicle:
	var truck := model == "tractor_day"
	var car := VehicleFactory.from_parts(
		truck, model, 0, "trailer_reefer" if truck else "", 0 if truck else -1
	)
	car.dest = 1
	car.lane_v = lane.v
	car.road_traffic = term.sim.road_traffic
	term.sim.traffic.add_child(car)
	car.position = term.queue_position(lane.parking_v, lane.queued_slots(), car, lane.stop_line)
	car.straighten()
	lane.enqueue(car.get_instance_id(), car.slots)
	return car


func _check_staging() -> void:
	var term := _terminal()
	term.town.slips.append(MapData.Slip.new())
	var ferry := Ferry.new()
	ferry.term_a = term
	ferry.at_a = true
	ferry.state = FerryVoyage.State.LOADING
	ferry.itinerary.set_circuit([0, 1], [])
	term.sim.ferries.append(ferry)
	var outside := TerminalLane.new(-30.3)
	var inside := TerminalLane.new(-23.1)
	term.lanes = {1: [outside, inside]}
	_park(term, outside, "tractor_day")
	ferry.voyage.end_slips[0] = 2
	_expect(Apron.stop_line(term, inside) == 0.0, "A reassigned slip can be unavailable")
	ferry.voyage.end_slips[0] = 0
	_expect(Apron.stop_line(term, inside) == 0.0, "The unused slip cannot reserve another lane")
	ferry.voyage.end_slips[0] = 1
	inside.stop_line = Apron.stop_line(term, inside)
	_expect(inside.stop_line == TerminalLane.MAX_STOP_LINE, "The serving slip reserves the turn")
	for i in term.slots_per_lane - 1:
		_park(term, inside, "sedan_modern")
	var last := VehicleFactory.from_parts(false, "sedan_sport", 0)
	last.dest = 1
	last.road_traffic = term.sim.road_traffic
	term.sim.traffic.add_child(last)
	last.position = term.lot_point(inside.v, Layout.LOT_BACK + 4.8)
	inside.reserve_arrival(last.get_instance_id(), 1, false)
	term.arrive_at_lot(last, inside)
	_expect(inside.queued_slots() == 7 and inside.stop_line == 0.0, "Admit all seven slots")
	for tick in 75:
		for waiting in inside.queue:
			var car := instance_from_id(waiting.vehicle_id) as Vehicle
			if not car.path.is_empty():
				car.advance_service(1.0 / 30.0)
	for i in inside.queue.size():
		var car := instance_from_id(inside.queue[i].vehicle_id) as Vehicle
		var spot := term.queue_position(inside.v, i, car)
		_expect(car.position.is_equal_approx(spot), "Each car reaches its own full-lane position")
	ferry.free()
	term.sim.free()


## Driftwood. A short vehicle following a trailer still has to clear a
## full-size pickup at the ordinary stop line, without relying on a setback.
func _check_parked_pickup() -> void:
	var term := _terminal()
	var outer := TerminalLane.new(30.3)
	var inner := TerminalLane.new(15.9)
	var rig := _park(term, outer, "tractor_day")
	outer.take_front()
	var car := _park(term, outer, "suv_ev")
	var pickup := _park(term, inner, "pickup_fullsize")
	car.drive(term.boarding_path(car, 0, rig))
	var clear := true
	for tick in 150:
		if car.path.is_empty():
			break
		car.advance_service(1.0 / 30.0)
		clear = clear and not Contacts.surfaces_intersect(car, pickup)
	_expect(clear and car.path.is_empty(), "SUV clears the parked pickup and reaches the ramp")
	term.sim.free()


## Northpoint, frame 1728. The SUV still faces across the aisle when its
## parking path turns toward a pickup that has not yet moved up.
func _check_queue_entry() -> void:
	var term := _terminal()
	var lane := TerminalLane.new(8.7)
	var pickup := _park(term, lane, "pickup_midsize")
	var suv := _park(term, lane, "suv_cherokee")
	pickup.position = term.lot_point(lane.v, -67)
	suv.position = term.lot_point(lane.v, -73.2)
	suv.rotation.y = 1.43
	pickup.park_in_lane(term.lot_point(lane.v, -54), 0.0)
	suv.park_in_lane(term.lot_point(lane.v, -61.8), 0.0)
	suv.leader = pickup
	var clear := true
	for tick in 20:
		if tick > 0 and not pickup.path.is_empty():
			pickup.advance_service(4.0 / 30.0)
		if not suv.path.is_empty():
			suv.advance_service(4.0 / 30.0)
		clear = clear and not Contacts.surfaces_intersect(suv, pickup)
	_expect(clear, "Turning into a queue must leave room behind the pickup")
	_expect(suv.path.is_empty() and pickup.path.is_empty(), "Both cars finish closing up")
	term.sim.free()


func _check_merge() -> void:
	var term := _terminal()
	var ferry := Ferry.new()
	ferry.term_a = term
	ferry.at_a = true
	ferry.voyage.end_slips[0] = 0
	var inside := TerminalLane.new(-8.7)
	var middle := TerminalLane.new(-15.9)
	var outside := TerminalLane.new(-23.1)
	term.lanes = {1: [inside, middle, outside]}
	var leader := _park(term, middle, "pickup_squarebody")
	var waiting := _park(term, inside, "pickup_midsize")
	_park(term, outside, "sedan_modern")
	term.board_next([1], func(car: Vehicle) -> bool: return car == leader)
	ferry.dock_service.dispatch_leader = leader
	ferry.boarding.count = 1
	var clear := ferry.boarding.can_enter.bind(ferry)
	var fits := func(_car: Vehicle) -> bool: return true
	_expect(clear.call(middle), "Same lane can follow")
	var other := Ferry.new()
	_expect(other.boarding.can_enter(outside, other), "A separate ferry can keep loading")
	other.free()
	_expect(term.board_next([1], fits, clear) == null, "Do not skip a blocked lane head")
	_expect(term.served_today == 1 and term.has_waiting([1], fits), "A hold is not a dispatch")
	leader.position = term.lot_point(-3, Layout.LOT_FRONT + 10)
	_expect(term.board_next([1], fits, clear) == waiting, "Release before the leader parks")
	ferry.free()
	term.sim.free()


func _check_turn(side: float, delta: float) -> void:
	var term := _terminal()
	var outside := TerminalLane.new(side * 30.3)
	var near := TerminalLane.new(side * 23.1)
	var far := TerminalLane.new(side * 15.9)
	term.lanes = {1: [outside, near, far]}
	var rig := _park(term, outside, "tractor_day")
	var next := _park(term, outside, "sedan_luxury")
	near.stop_line = Apron.stop_line(term, near)
	far.stop_line = Apron.stop_line(term, far)
	var pickup := _park(term, near, "pickup_squarebody")
	var suv := _park(term, far, "suv_threerow")
	var first := term.board_next([1], func(car: Vehicle) -> bool: return car == rig)
	_expect(first == rig and next.leader == rig, "The lane follows the departing trailer")
	var path := term.boarding_path(rig, 0)
	path.append(Vector3(-3, Layout.LOT_Y, 60))
	rig.drive(path)
	var following := false
	var clear := true
	var rail := true
	for tick in ceili(5.5 / delta):
		if not rig.path.is_empty():
			rig.advance_service(delta)
		if not following and tick * delta >= 1.4:
			var second := term.board_next([1], func(car: Vehicle) -> bool: return car == pickup)
			_expect(second == pickup, "The held pickup takes its turn")
			pickup.leader = rig
			pickup.drive(term.boarding_path(pickup, 0, rig))
			following = true
		if not pickup.path.is_empty():
			pickup.advance_service(delta)
			rail = rail and _inside_rail(term, pickup)
		if not next.path.is_empty():
			next.advance_service(delta)
		for other: Vehicle in [next, pickup, suv]:
			clear = clear and not Contacts.surfaces_intersect(rig, other)
		rail = rail and _inside_rail(term, rig)
	_expect(pickup.path.is_empty(), "The following pickup reaches the span")
	var context := " side %s, step %s" % [side, delta]
	_expect(clear, "Trailer clears neighboring lanes and follower" + context)
	_expect(rail, "Tractor, trailer and following pickup stay within the rail" + context)
	_expect(rig.position.z > Layout.PIER_END, "Truck reaches the ferry" + context)
	term.sim.free()


func _check_exit(side: float, delta: float, start: float) -> void:
	var term := _terminal()
	var sv := side * Layout.SLIP_SPACING * 0.5
	term.town.slips[0].v = sv
	var parked: Array[Vehicle] = []
	for offset in [8.7, 15.9, 23.1, 30.3, -8.7]:
		var lane := TerminalLane.new(side * offset)
		lane.stop_line = Apron.stop_line(term, lane)
		_expect(lane.stop_line == 0.0, "The exit does not consume a waiting space")
		for i in 3:
			parked.append(_park(term, lane, "sedan_luxury"))
	var rig := VehicleFactory.from_parts(true, "tractor_day", 0, "trailer_flatbed", 0)
	rig.road_traffic = term.sim.road_traffic
	term.sim.traffic.add_child(rig)
	rig.position = term.lot_point(sv + 3.0, start)
	rig.rotation.y = PI
	rig.straighten()
	var path := term.trestle_path(sv + 3.0, true)
	path.append_array(Apron.exit_turn(term, sv, true))
	rig.drive(path)
	var clear := true
	var rail := true
	for tick in ceili(10.0 / delta):
		if rig.path.is_empty():
			break
		rig.advance_service(delta)
		for other in parked:
			clear = clear and not Contacts.surfaces_intersect(rig, other)
		rail = rail and _inside_rail(term, rig, sv)
	var context := " side %s, step %s" % [side, delta]
	_expect(rig.path.is_empty(), "Trailer exits" + context)
	_expect(clear, "Trailer clears parked cars" + context)
	_expect(rail, "Trailer stays inside exit rail" + context)
	term.sim.free()


func _inside_rail(term: Terminal, car: Vehicle, sv := 0.0) -> bool:
	var front := term.town.lot_front_u()
	for part: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		var box := part.get_aabb()
		for i in 8:
			var a := part.global_transform * box.get_endpoint(i)
			if a.z > front and not _inside_mouth(sv, a.x, a.z - front, term.town.wide_exit()):
				return false
			for bit in [1, 2, 4]:
				if not i & bit:
					continue
				var b := part.global_transform * box.get_endpoint(i ^ bit)
				if (a.z - front) * (b.z - front) < 0.0:
					var x := lerpf(a.x, b.x, (front - a.z) / (b.z - a.z))
					if not _inside_mouth(sv, x, 0.0, term.town.wide_exit()):
						return false
	return true


func _inside_mouth(sv: float, x: float, distance: float, pilot: bool) -> bool:
	if not Layout.flared_approach(sv, pilot):
		return x >= sv + Layout.TRESTLE_V_WALK and x <= sv + Layout.TRESTLE_V_OUT
	var left := Layout.trestle_edge(sv, -Layout.TRESTLE_ROAD_HALF, distance, pilot)
	var right := Layout.trestle_edge(sv, Layout.TRESTLE_ROAD_HALF, distance, pilot)
	return x >= sv + left and x <= sv + right


func _paired(side: float, delta: float, offset: float) -> void:
	var term := _terminal()
	term.town.plaza = Apron.Plan.new()
	var sv := side * 30
	term.town.slips.append(MapData.Slip.new())
	term.town.slips[0].v = sv
	term.slip_ramps[0].free()
	term.slip_ramps[0] = null
	var inside := TerminalLane.new(side * offset)
	var outside := TerminalLane.new(side * 30.3)
	term.lanes = {1: [inside, outside]}
	var truck := _park(term, inside, "tractor_day")
	outside.stop_line = Apron.head_margin(term, outside)
	var car := _park(term, outside, "minivan_modern")
	truck.drive(term.boarding_path(truck, 0))
	var clear := true
	var rail := true
	for tick in ceili(10 / delta):
		if truck.path.is_empty():
			break
		truck.advance_service(delta)
		clear = clear and not Contacts.surfaces_intersect(truck, car)
		rail = rail and _inside_rail(term, truck, sv)
	_expect(clear and rail and truck.path.is_empty(), "Keep the trailer clear at a paired slip")
	term.sim.free()


## Enter from the span so trailer yaw is established before the turn.
## The canopy sweep starts in the lot and cannot see these contacts.
func _check_full_queues(count: int, slip_only := false) -> void:
	var term := _terminal()
	if slip_only:
		term.town.trial_slip_flare = true
	else:
		term.town.plaza = Apron.Plan.new()
	for i in range(1, count):
		term.town.slips.append(MapData.Slip.new())
	term.town.lot_half_width = 75.0
	var parked: Array[Vehicle] = []
	for v in Layout.lane_positions(term.town.lot_half_width, 1)[0]:
		var lane := TerminalLane.new(v)
		Apron.start_line(term, lane, true)
		for i in term.slots_per_lane:
			var car := _park(term, lane, "pickup_dually")
			if i:
				_expect(not Contacts.surfaces_intersect(car, parked.back()), "Queue spacing")
			parked.append(car)
		_expect(lane.queued_slots() == term.slots_per_lane, "Keep every waiting slot")
		_expect(Apron.stop_line(term, lane) == lane.stop_line, "Full lane keeps its margin")
	var runs := 0
	for slip in count:
		var sv := term.town.slip_offset(slip)
		var path := term.trestle_path(sv + 3., true)
		path.append_array(Apron.exit_turn(term, sv, true))
		for cab in VehicleSpec.TRACTORS:
			for tow in VehicleSpec.TRAILERS:
				var rig := VehicleFactory.from_parts(true, cab, 0, tow, 0)
				term.sim.traffic.add_child(rig)
				rig.position = Vector3(sv + 3., term.town.lot_y, 15.)
				rig.rotation.y = PI
				rig.straighten()
				rig.drive(path)
				var result := _exit_conflict(term, rig, sv, parked)
				rig.free()
				runs += 1
				if not result.is_empty():
					_expect(false, "%s %s at %s m: %s" % [cab, tow, sv, result])
					term.sim.free()
					return
	_expect(runs == count * 40, "All slips and every tractor and trailer")
	term.sim.free()


func _exit_conflict(term: Terminal, rig: Vehicle, sv: float, parked: Array[Vehicle]) -> String:
	var reach := rig.length + Layout.SLOT
	for tick in 600:
		if rig.path.is_empty():
			return ""
		rig.advance_service(1. / 60.)
		if not _inside_rail(term, rig, sv):
			return "outside rail at tick %d" % tick
		for car in parked:
			if rig.position.distance_squared_to(car.position) > reach * reach:
				continue
			if Contacts.surfaces_intersect(rig, car):
				return "hit parked car in lane %s at tick %d" % [car.lane_v, tick]
	return "exit stalled"


## Lumber Bay 5186. A box truck fills the last two slots while five parked
## vehicles still leave a trailer's turning margin at the head of the lane.
func _check_last_truck(side: float, rate: int) -> void:
	var term := _terminal()
	term.town.trial_paired_readers = true
	var lane := TerminalLane.new(side * 37.5)
	term.lanes = {1: [lane]}
	lane.stop_line = TerminalLane.MAX_STOP_LINE
	for i in 4:
		_park(term, lane, "sedan_compact")
	var suv := _park(term, lane, "suv_crossover")
	var truck := VehicleFactory.from_parts(true, "truck_box", 0)
	truck.dest = 1
	truck.road_traffic = term.sim.road_traffic
	term.sim.traffic.add_child(truck)
	var reader := side * 30.3
	var choice := preload("res://scripts/sim/plaza_attendant.gd").new(PackedFloat32Array([reader]))
	choice.fill_in_order = true
	choice.lane = lane
	choice.gate = 0
	var path := PackedVector3Array(
		[term.lot_point(reader, Layout.TICKET_U - 20.), term.lot_point(reader, Layout.TICKET_U)]
	)
	choice.finish_path(path, term, true)
	lane.reserve_arrival(truck.get_instance_id(), truck.slots, false)
	term.depart_for_lot(truck, lane, path)
	var clear := true
	for tick in rate * 2:
		if not truck.path.is_empty():
			truck.advance_service(4. / rate)
		clear = clear and not Contacts.surfaces_intersect(truck, suv)
		for waiting in lane.queue:
			var car := instance_from_id(waiting.vehicle_id) as Vehicle
			if car != truck and not car.path.is_empty():
				car.advance_service(4. / rate)
	_expect(clear, "Box truck clears the last parked SUV at %d FPS on side %s" % [rate, side])
	_expect(
		truck.path.is_empty() and lane.queued_slots() == 7 and lane.enroute == 0, "All slots filled"
	)
	term.sim.free()
