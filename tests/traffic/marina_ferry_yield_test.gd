extends "res://tests/rule_test_case.gd"


class OpenWater:
	extends Terrain

	func height_at(_x: float, _z: float) -> float:
		return -30.0


class CrossingFerry:
	extends Ferry

	func wants_to_move() -> bool:
		return true

	func ahead(distance: float) -> Vector2:
		return pos2() + Vector2.RIGHT * distance


class StraightVessel:
	extends Vessel

	func wants_to_move() -> bool:
		return true

	func straight_prediction_direction() -> Vector2:
		return Vector2.RIGHT


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sim := Simulation.new(Callable())
	sim.map = MapData.new()
	sim.map.half_size = 700.0
	sim.terrain = OpenWater.new(0, 10.0)
	root.add_child(sim)
	var traffic := MarineTraffic.new()
	sim.add_child(traffic)
	traffic.sim = sim
	traffic.nav = NavGrid.new(sim.map, sim.terrain)
	var boat := MotorYacht.new()
	sim.add_child(boat)
	boat.traffic = traffic
	boat.apply_spec(VesselTypes.motor_yachts()[0])
	boat.state = MotorYacht.State.CRUISING
	boat.free_nav = true
	boat.speed = boat.cruise
	boat.helm = Helm.new(boat, traffic)
	boat.helm.goal = Vector2(0.0, 500.0)
	traffic.register(boat, MarineTraffic.RANK_POWER)
	boat.helm._decide()
	check(
		boat.helm.want_yaw == 0.0 and boat.helm.want_speed == boat.cruise,
		"A cruising yacht holds course and speed in clear water"
	)
	var ferry := CrossingFerry.new()
	sim.add_child(ferry)
	ferry.vessel_name = "Crossing ferry"
	ferry.speed = 8.0
	ferry.cruise = 8.0
	ferry.half_seg = 22.0
	ferry.hull_radius = 8.0
	ferry.rotation.y = PI / 2.0
	ferry.position = Vector3(-ferry.speed * 4.0, 0.0, boat.speed * 4.0)
	traffic.register(ferry, MarineTraffic.RANK_FERRY)
	boat.helm._decide()
	check(boat.helm.give_way_to == ferry, "A cruising yacht gives way to the crossing ferry")
	check(
		boat.helm.want_yaw != 0.0 or boat.helm.want_speed < boat.cruise,
		"The cruising yacht turns or slows for the ferry"
	)
	var dest := MapData.Marina.new()
	dest.slips = [{"mouth": Vector2(0, 500), "out": Vector2(0, 525), "at": Vector2(12, 525)}]
	boat.dest = dest
	boat.dest_berth = Layout.MARINA_BERTHS
	var has_lock := traffic.harbour_manoeuvres.try_lock(dest, boat)
	boat._begin_berthing()
	check(
		has_lock and boat.free_nav and boat.path == null and boat.helm != null,
		"A distant finger arrival keeps steering while it holds its marina lock"
	)
	if boat.helm == null:
		sim.free()
		finish()
		return
	boat.helm._decide()
	check(
		boat.helm.give_way_to == ferry, "The next steering decision gives way to the crossing ferry"
	)
	check(
		boat.helm.want_yaw != 0.0 or boat.helm.want_speed < boat.cruise,
		"The yacht turns or slows for the ferry"
	)
	traffic.remove(ferry)
	_check_straight_pass(boat, traffic)
	_check_moored_pass(boat, traffic)
	boat.position = Vector3(0, 0, 490)
	boat._berth_in(1.0 / 30.0)
	check(
		not boat.free_nav and boat.helm == null and boat.path != null,
		"The yacht takes its fixed berthing path near the fairway entrance"
	)
	check(
		not traffic.harbour_manoeuvres.try_lock(dest, ferry),
		"The marina stays reserved through the handover"
	)
	sim.free()
	finish()


func _check_moored_pass(boat: MotorYacht, traffic: MarineTraffic) -> void:
	var moored := MotorYacht.new()
	traffic.sim.add_child(moored)
	moored.state = MotorYacht.State.MOORED
	moored.half_seg = 1.0
	moored.hull_radius = 0.0
	moored.position.z = 300.0
	traffic.register(moored, MarineTraffic.RANK_POWER)
	var threats := boat.helm._threats(boat.pos2())
	check(threats.size() == 1, "The helm sees the moored boat ahead")
	if threats.size() != 1:
		return
	var target := threats[0]
	check(
		target.a.size() == 1 and target.b.size() == 1 and target.fwd.size() == 1,
		"A stationary target uses one hull pose"
	)
	# At 10 m/s only the 30-second sample touches this hull. The cost includes
	# that sample's worst penalty and its contribution to the full-horizon mean.
	var cost := boat.helm._pass_cost(boat.pos2(), 0.0, 0.0, 10.0, 0.0, target)
	var penalty := (1.6 - 30.0 / Helm.HORIZON) * 6.0
	check(
		is_equal_approx(cost, penalty + penalty / Helm.SAMPLE_COUNT),
		"The stationary hull is scored at the future encounter with the original weight"
	)


func _check_straight_pass(boat: MotorYacht, traffic: MarineTraffic) -> void:
	var crossing := StraightVessel.new()
	traffic.sim.add_child(crossing)
	crossing.position = Vector3(-80, 0, 80)
	crossing.half_seg = 10
	crossing.hull_radius = 3
	crossing.speed = 8
	crossing.cruise = 8
	traffic.register(crossing, MarineTraffic.RANK_POWER)
	var threats := boat.helm._threats(boat.pos2())
	check(threats.size() == 1, "The helm sees the straight crossing track")
	if threats.size() == 1:
		var target := threats[0]
		var reference := boat.helm._threats(boat.pos2())[0]
		reference.sample_moving(crossing, crossing.pos2(), crossing.speed)
		var far := Vector2(0, -600)
		check(
			boat.helm._pass_cost(far, PI, PI, 8, 2, target) == 0 and target.a.is_empty(),
			"A distant course needs no sampled hulls"
		)
		var expected := boat.helm._pass_cost(Vector2.ZERO, 0, 0, 8, 2, reference)
		var actual := boat.helm._pass_cost(Vector2.ZERO, 0, 0, 8, 2, target)
		check(
			(
				expected > 0
				and actual == expected
				and target.a == reference.a
				and target.b == reference.b
				and target.fwd == reference.fwd
			),
			"A crossing uses the full prediction and the same avoidance cost"
		)
	traffic.remove(crossing)
