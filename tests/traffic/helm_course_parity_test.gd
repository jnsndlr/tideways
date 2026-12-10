extends "res://tests/rule_test_case.gd"

# Allow single-precision vector rounding, well below the 0.14 rad heading step
# and a millimetre per second of speed.
const YAW_EPS := 0.00001
const SPEED_EPS := 0.0001
const CASES := ["clear", "ferry", "starboard", "upwind", "downwind", "land", "close", "deadlock"]


class Traffic:
	extends MarineTraffic

	func prepare_clearance(native: bool) -> bool:
		if native:
			_neighborhood = VesselNeighborhood.new(sim)
			for vessel in vessels:
				_neighborhood.add(vessel)
		_clearance.update(vessels, 1.0 / 30.0, _neighborhood)
		return _clearance.native_current


class Probe:
	extends Helm
	var attempted := false
	var accepted := false
	var scripted := false

	func _land_cost(p: Vector2, h: float, sp: float) -> float:
		scripted = true
		return super(p, h, sp)

	func decide() -> void:
		_last = 0.19
		_slow = 1.0
		_decide()

	func _compiled_course(
		p: Vector2, yaw: float, courses: Array, threats: Array[Threat], radius: float
	) -> bool:
		attempted = true
		accepted = super(p, yaw, courses, threats, radius)
		return accepted


class CrossingFerry:
	extends Ferry

	func wants_to_move() -> bool:
		return true

	func ahead(distance: float) -> Vector2:
		return pos2() + Vector2.RIGHT * distance


class CrossingPowerboat:
	extends Vessel

	func road() -> Road:
		return Road.POWER

	func wants_to_move() -> bool:
		return true

	func straight_prediction_direction() -> Vector2:
		return Vector2.RIGHT

	func ahead(distance: float) -> Vector2:
		return pos2() + Vector2.RIGHT * distance


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	if not FleetKernel.available:
		print("SCRIPT ONLY: FleetKernel unavailable, no native course comparisons")
		check(not OS.get_cmdline_user_args().has("--require-native"), "Native fleet required")
	var comparisons := 0
	for scenario in CASES:
		var reference := _decision(scenario, false)
		if FleetKernel.available:
			var actual := _decision(scenario, true)
			if scenario not in ["close", "deadlock"]:
				comparisons += 1
			check(
				(
					absf(angle_difference(reference.yaw, actual.yaw)) <= YAW_EPS
					and absf(reference.speed - actual.speed) <= SPEED_EPS
					and reference.blocker == actual.blocker
					and reference.reason == actual.reason
					and reference.land == actual.land
				),
				"%s scripted=%s native=%s" % [scenario, reference, actual]
			)
	if FleetKernel.available:
		check(comparisons > 0, "No native comparisons ran")
		print("Compared %d native courses plus close-gap and deadlock fallbacks" % comparisons)
	finish()


func _decision(scenario: String, native: bool) -> Dictionary:
	var sim := Simulation.new(Callable())
	root.add_child(sim)
	sim.wind_dir = "S" if scenario == "upwind" else "N"
	sim.wind_speed = 16.0
	sim.map = MapData.new()
	sim.map.half_size = 330.0
	sim.terrain = _terrain(scenario == "land")
	var traffic := Traffic.new()
	sim.add_child(traffic)
	traffic.sim = sim
	traffic.nav = NavGrid.new(sim.map, sim.terrain)
	var boat := _skipper(traffic, scenario in ["upwind", "downwind"])
	var probe := Probe.new(boat, traffic)
	boat.helm = probe
	probe.goal = Vector2(0.0, 300.0)
	var other := _encounter(traffic, boat, scenario)
	check(traffic.prepare_clearance(native) == native, "%s clearance backend" % scenario)
	if scenario == "deadlock":
		boat.blocked_by_hull = true
		boat.blocker = other
		other.blocker = boat
	var gap := traffic.hull_gap(boat, boat.pos2(), boat.heading2())
	check((gap < 6.0) == (scenario == "close"), "%s gap %s" % [scenario, gap])
	probe.decide()
	var answer := {
		"yaw": probe.want_yaw,
		"speed": probe.want_speed,
		"blocker": traffic.vessels.find(probe.give_way_to) if probe.give_way_to else -1,
		"reason": probe.give_way_why,
		"land": probe.blocked_land,
	}
	check(probe.attempted == (native and scenario != "close"), "%s steering dispatch" % scenario)
	var compiled := native and scenario not in ["close", "deadlock"]
	check(probe.scripted == (not compiled), "%s scripted course loop" % scenario)
	check(
		probe.accepted == compiled, "%s expected native=%s, got %s" % [scenario, compiled, answer]
	)
	if scenario in ["ferry", "starboard"]:
		check(
			probe.give_way_to == other and answer.reason != "", "%s yield %s" % [scenario, answer]
		)
	check(answer.land == (scenario == "land"), "%s land flag %s" % [scenario, answer])
	sim.free()
	return answer


func _terrain(land: bool) -> Terrain:
	var sea := Terrain.new(0, 660.0)
	sea.h_grid.resize((sea.n + 1) * (sea.n + 1))
	sea.h_grid.fill(-30.0)
	if land:
		var mid := sea.n >> 1
		for z in range(mid + 14, mid + 20):
			for x in range(mid - 3, mid + 4):
				sea.h_grid[z * (sea.n + 1) + x] = 3.0
	return sea


func _skipper(traffic: Traffic, sailing: bool) -> MarinaBoat:
	var boat: MarinaBoat = Sailboat.new() if sailing else MotorYacht.new()
	traffic.sim.add_child(boat)
	boat.traffic = traffic
	if boat is Sailboat:
		boat.apply_spec(VesselTypes.sailboats()[0])
		boat.state = Sailboat.State.SAILING
		boat.motoring = false
	else:
		boat.apply_spec(VesselTypes.motor_yachts()[0])
		boat.state = MotorYacht.State.CRUISING
	boat.free_nav = true
	boat.speed = boat.cruise
	traffic.register(boat, MarineTraffic.RANK_SAIL if sailing else MarineTraffic.RANK_POWER)
	return boat


func _encounter(traffic: Traffic, boat: MarinaBoat, scenario: String) -> Vessel:
	if scenario not in ["ferry", "starboard", "close", "deadlock"]:
		return null
	var ferry := scenario == "ferry"
	if ferry:
		# An earlier, harmless contact catches mis-indexed native blocker results.
		var distant := CrossingPowerboat.new()
		traffic.sim.add_child(distant)
		distant.position = Vector3(190, 0, 120)
		distant.rotation.y = PI / 2.0
		distant.speed = 5.0
		distant.cruise = 5.0
		traffic.register(distant, MarineTraffic.RANK_POWER)
	var other: Vessel = CrossingFerry.new() if ferry else CrossingPowerboat.new()
	traffic.sim.add_child(other)
	other.vessel_name = scenario
	other.speed = 8.0
	other.cruise = other.speed
	other.half_seg = 22.0 if ferry else 4.0
	other.hull_radius = 8.0 if ferry else 1.5
	other.rotation.y = PI / 2.0
	other.position = Vector3(-other.speed * 4.0, 0.0, boat.speed * 4.0)
	if scenario == "close":
		other.position = Vector3(boat.hull_radius + other.hull_radius + other.half_seg + 4.0, 0, 0)
	traffic.register(other, MarineTraffic.RANK_FERRY if ferry else MarineTraffic.RANK_POWER)
	return other
