extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var traffic := MarineTraffic.new()
	traffic.rng.seed = 123
	var path := NavPath.new(PackedVector2Array([Vector2.ZERO, Vector2(200, 0), Vector2(200, 200)]))
	check_rail_predictions(path)
	var cargo := Vessel.new()
	var lead := NavalVessel.new()
	root.add_child(lead)
	lead.setup(traffic, "Submarine", "sub", path, 100)
	traffic.convoy.append(lead)
	check(lead.ahead(10).is_equal_approx(path.sample(110)), "The lead follows the channel centre")
	for side: float in [-1.0, 1.0]:
		var escort := NavalVessel.new()
		root.add_child(escort)
		escort.setup(traffic, "Escort", "tug", path, 80, lead, Vector2(48.0 * side, 20))
		var station := escort.pos2() - lead.pos2()
		check(station.y * side > 45.0, "Escort occupies its side, including its drift")
		check(escort.ahead(0).is_equal_approx(escort.pos2()), "Claim starts on the actual hull")
		check(
			escort.ahead(8).is_equal_approx(escort.pos2() + Vector2(8, 0)),
			"Nearby claims travel along the escort track"
		)
		check(
			escort.ahead(150).is_equal_approx(lead.ahead(150) + Vector2(-station.y, station.x)),
			"The lateral offset turns with the track"
		)
		traffic.convoy.append(escort)
		escort.blocker = cargo
		escort.clear = 0.0
		lead.advance_marine(0.1)
		check(lead.speed == 0.0, "A blocked flank slows the formation")
		check(
			lead.yielding.waits_for(cargo),
			"The crossing ship can see that the formation yields to it"
		)
		escort.blocker = null
		escort.clear = INF
		lead.advance_marine(0.1)
		check(
			lead.speed > 0.0 and not lead.yielding.waits_for(cargo),
			"A cleared flank releases the formation"
		)
		traffic.convoy.erase(escort)
		escort.free()
	cargo.free()
	lead.free()
	traffic.free()
	finish()


func check_rail_predictions(path: NavPath) -> void:
	var ship := CargoShip.new()
	ship.path = path
	ship.s = 100
	var lead := NavalVessel.new()
	lead.spec = NavalVessel.make_spec("sub")
	lead.path = path
	lead.s = ship.s
	for vessel: RailVessel in [ship, lead]:
		var span := 4.5 if vessel == ship else lead.spec.half_length * .4
		for change: Vector2 in [Vector2.ZERO, Vector2(0, 12), Vector2(-18, 0), Vector2(20, -10)]:
			vessel.dodge = change.x
			vessel.dodge_want = change.y
			for d: float in [1, 15, 98, 100, 104, 220, 400]:
				var at := ship.s + d
				var right := RailVessel.starboard(path.tangent(at, span))
				var expected := path.sample(at) + right * vessel.dodge_at(d)
				check(vessel.ahead(d) == expected, "Match sampled rail through a bend at %s" % d)
	ship.free()
	lead.free()
