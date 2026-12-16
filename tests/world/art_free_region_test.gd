extends SceneTree
## Generate the production Sandbox region and step a voyage along one of its routes.
const Plan = preload("res://scripts/map/terminal_junction.gd")


func _initialize() -> void:
	if not check_slip_guides():
		fail("Docking contacts must fit and respond to pressure without a rendered guide")
		return
	if not check_transfer_span():
		fail("Transfer span gates did not follow the lowering and lifting sequence without a view")
		return
	if not check_marine_catalogue():
		fail("Marine types must support clearance and wake calculations without imported art")
		return
	var hulls := FerryHullCatalog.new(0)
	var costs := FerryOperatingCosts.new()
	for size in range(1, 6):
		var hull := hulls.of(size)
		var fuel := costs.fuel_cost(hull, 1852.0, hull.cruise * 0.5)
		var forecast := costs.forecast_fuel(hull, 1852.0 * pow(hull.cruise * 0.5, 2))
		if not is_equal_approx(fuel, 3.6 * hull.burn * 0.25) or not is_equal_approx(fuel, forecast):
			fail("Metered and forecast fuel must agree at half service speed for size %d" % size)
			return
		if costs.crew_per_hour(hull) != 12.0 * hull.crew:
			fail("Hourly crew cost must follow the complement for size %d" % size)
			return
		var measured := FerryWaterlineProfiles.profile(size, hull.half_length)
		if measured.size() != HullWaterline.STATIONS + 2 or measured[1] <= 0.0 or measured[2] <= 0.0:
			fail("Art-free ferry size %d has no measured waterline" % size)
			return
		if hull.half_width_at(0.0) <= 0.0 or hull.half_width_at(2.0 * hull.half_length) != 0.0:
			fail("Art-free ferry size %d has an invalid hull outline" % size)
			return
		var deck := FerryDeck.new(hull)
		var slot := deck.find_space(1, false, true)
		if slot < 0:
			fail("Art-free ferry size %d has no space for its first car" % size)
			return
		deck.reserve(slot, 1, true, 1)
		if deck.find_space(1, false, true) == slot:
			fail("An occupied slot must be unavailable for the next car")
			return
	var generator := MapGenerator.new()
	var region := generator.generate(123)
	if region == null or region.routes.size() != 4:
		fail("Seed 123 should produce four routes")
		return
	if not check_resident_berths(region) or not check_terminal_plans(region):
		return
	var route := region.routes[0]
	if route.a == route.b or route.curve == null or route.length <= 0.0:
		fail("The crossing needs a nonempty route between two different terminals")
		return

	var voyage := FerryVoyage.new()
	voyage.depart()
	var speed := voyage.sailing_speed(1.0, route.length, 0.0, 20.0, 0.0, INF)
	if voyage.state != FerryVoyage.State.SAILING or speed != 0.0:
		fail("The ferry must wait while traffic blocks departure")
		return
	var steps := 0
	while not voyage.has_arrived(route.length) and steps < 10000:
		speed = voyage.sailing_speed(0.25, route.length, speed, 20.0, INF, INF)
		voyage.advance(0.25, speed, route.length)
		steps += 1
	if not voyage.has_arrived(route.length) or steps == 0:
		fail("The ferry did not reach the destination after traffic cleared")
		return
	voyage.arrive()
	if voyage.at_a or voyage.trips != 1 or voyage.state != FerryVoyage.State.UNLOADING:
		fail("Arrival should record one crossing and start unloading at the other terminal")
		return
	print("Seed 123: %d routes; %s to %s, %.3f m, %d voyage steps" % [
		region.routes.size(), region.towns[route.a].key, region.towns[route.b].key, route.length, steps])
	print("TEST PASSED")
	quit(0)


## Exercise the production plans before town scenery or model libraries exist.
func check_terminal_plans(region: MapData) -> bool:
	var docks := region.dock_towns()
	var compact := 0
	var arms := 0
	for town in docks:
		var plan := Plan.new()
		plan.build_for_town(town)
		if plan.compact:
			compact += 1
		var apron := plan.apron
		if plan.movements.is_empty() or not plan.short_arms.is_empty():
			fail("Incomplete terminal approaches at " + town.name)
			return false
		if apron.readers != Plan.standard_gates() or apron.posts.size() != 2:
			fail("Missing readers or canopy supports at " + town.name)
			return false
		var streets := {}
		for move in plan.movements:
			var turns: Dictionary = streets.get_or_add(move.street, {})
			if turns.has(move.booth) or move.line.size() < 2:
				fail("Duplicate or empty terminal movement at " + town.name)
				return false
			turns[move.booth] = move.line
		for street: int in streets:
			var site := "%s street %d" % [town.name, street]
			if not check_arm(plan, streets[street], site):
				return false
			arms += 1
	if docks.size() != 6 or compact != 1 or arms != 8:
		fail(
			(
				"Seed 123 terminal coverage changed: %d docks, %d compact, %d arms"
				% [docks.size(), compact, arms]
			)
		)
		return false
	print("Art-free terminals: %d docks, %d arms" % [docks.size(), arms])
	return true


func check_arm(plan: Plan, turns: Dictionary, site: String) -> bool:
	if turns.size() != plan.gates.size() + 1 or not turns.has(Plan.EXIT):
		fail("Missing exit or reader turn at %s" % site)
		return false
	var exit: PackedVector3Array = turns[Plan.EXIT]
	var start := plan.square_frame * exit[0]
	if absf(start.x - Layout.EXIT_V) > .001 or start.z < plan.depth - .001:
		fail("Exit misses the central aisle at " + site)
		return false
	for booth in plan.gates.size():
		var approach: PackedVector3Array = turns.get(booth, PackedVector3Array())
		var gate := Vector3(plan.gates[booth], 0, plan.depth)
		if approach.is_empty() or (plan.square_frame * approach[-1]).distance_to(gate) > .001:
			fail("Approach misses its reader at %s booth %d" % [site, booth])
			return false
		var spacing := approach[0].distance_to(exit[-1])
		if absf(spacing - 2. * Layout.EXIT_V) > .001:
			fail("Street lanes do not align at %s" % site)
			return false
	return true


## Ordered berth records captured from player Sandbox startup on 3b3885d, before scenery
## stopped writing the resident fleet. Tolerate millimetre differences across platforms.
func check_resident_berths(region: MapData) -> bool:
	var fixture := FileAccess.get_file_as_string("res://tests/fixtures/marina_berths_seed123.txt")
	var reference: Array = str_to_var(fixture)
	if reference.size() != region.marinas.size():
		fail("Seed 123 resident marina count changed")
		return false
	var count := 0
	for i in reference.size():
		var marina := region.marinas[i]
		var expected: Array = reference[i]
		var town := region.islands[marina.island].name
		var slips: Array = expected[2]
		if marina.id != expected[0] or town != expected[1] or marina.slips.size() != slips.size():
			fail(
				(
					"Resident plan mismatch at %s: expected %d slips, got %d"
					% [town, slips.size(), marina.slips.size()]
				)
			)
			return false
		for j in slips.size():
			var row: Array = slips[j]
			var slip: Dictionary = marina.slips[j]
			if not (
				slip.at.distance_to(row[0]) < 0.005
				and slip.out.distance_to(row[1]) < 0.005
				and slip.mouth.distance_to(row[2]) < 0.005
				and is_equal_approx(slip.yaw, row[3])
				and slip.model == row[4]
				and slip.sail == row[5]
				and slip.hull_bounds.is_equal_approx(row[6])
			):
				fail("Resident hull or berth geometry changed at %s slip %d" % [town, j])
				return false
		count += slips.size()
	print("Art-free resident plan matched all %d berths in %d marinas" % [count, reference.size()])
	return true


func check_slip_guides() -> bool:
	var guide := SlipGuides.new(3.0, Transform3D.IDENTITY, FerryHullCatalog.new(0))
	guide.fit(2)
	var valid := not guide.fenders.is_empty() and guide.walls.size() == 2
	if valid:
		var fender := guide.fenders[0]
		var wall := guide.walls[0]
		fender.target = 1.0
		wall.target = 1.0
		guide._process(0.1)
		valid = is_equal_approx(fender.squish, 0.5) and is_equal_approx(wall.squish, 0.5)
		guide.fit(4)
		valid = valid and guide.fenders[0].face > fender.face and is_zero_approx(guide.fenders[0].squish)
	guide.free()
	return valid


func check_transfer_span() -> bool:
	var ramp := SlipRamp.new(10.0)
	var passed := ramp.is_clear() and not ramp.is_down()
	ramp.land()
	ramp.advance_service(SlipRamp.SPAN_TIME)
	passed = passed and ramp.is_clear() and not ramp.is_down()
	ramp.advance_service(SlipRamp.APRON_TIME * 0.5)
	passed = passed and not ramp.is_clear() and not ramp.is_down()
	ramp.advance_service(SlipRamp.APRON_TIME * 0.5)
	passed = passed and ramp.is_down()
	ramp.lift()
	ramp.advance_service(SlipRamp.APRON_TIME)
	passed = passed and ramp.is_clear() and not ramp.is_down()
	ramp.snap_down()
	passed = passed and ramp.is_down() and ramp.get_child_count() == 0
	ramp.free()
	return passed


func check_marine_catalogue() -> bool:
	var fleet := VesselTypes.sailboats() + VesselTypes.cargo_ships()
	fleet.append_array(VesselTypes.fishing_boats())
	fleet.append_array(VesselTypes.motor_yachts())
	fleet.append_array(VesselTypes.pilot_boats())
	fleet.append_array(VesselTypes.tugs())
	for spec: VesselSpec in fleet:
		if spec.half_seg() <= 0.0 or spec.radius() < spec.half_beam:
			return false
		var trail := spec.make_wake()
		trail.update(1.0, Vector3.FORWARD * spec.cruise, Vector3.FORWARD, spec.cruise, 1.0, true)
		if trail.is_empty() or not is_equal_approx(trail.odometer, spec.cruise):
			return false
	return not fleet.is_empty()


func fail(message: String) -> void:
	push_error(message)
	quit(1)
