extends "res://tests/rule_test_case.gd"
## The inspector reports clearance holds before local work, then helm advice
## before a route or fishing activity. Exercise competing reasons together.

const GIVE_WAY := "Giving way to Cedar Star"
const HOLD := "Holding for Ranger"


class Yacht:
	extends MotorYacht

	func depart_in(minutes: float) -> void:
		_leave_at = _now() + minutes

	func run(passing_cove: bool, slow_zone: bool) -> void:
		trip = Trip.RUN
		_goals = [Vector2.RIGHT, Vector2.UP]
		_outbound = passing_cove
		_no_wake = slow_zone


class Trawler:
	extends FishingBoat

	func landed_ago(minutes: float) -> void:
		_landed_at = _now() - minutes


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var sim := Simulation.new(Callable())
	sim.map = MapData.new()
	for title in ["Sunset", "Fox"]:
		var island := MapData.Island.new()
		island.name = title
		sim.map.islands.append(island)
	var traffic := MarineTraffic.new()
	traffic.sim = sim
	var ship := CargoShip.new()
	ship.vessel_name = "Ranger"
	check_yacht(traffic, ship)
	check_trawler(traffic, ship)
	check_tow(ship)
	ship.free()
	traffic.free()
	sim.free()
	finish()


func expect(boat: Vessel, wording: String) -> void:
	var actual := boat.status_text()
	check(actual == wording, "Expected '%s', got '%s'" % [wording, actual])


func check_yacht(traffic: MarineTraffic, ship: Vessel) -> void:
	var boat := Yacht.new()
	boat.traffic = traffic
	boat.spec = VesselTypes.motor_yachts()[0]
	boat.marina = MapData.Marina.new()
	boat.dest = MapData.Marina.new()
	boat.dest.island = 1
	boat.spot = Anchorage.Spot.new()
	boat.spot.place = "in a cove on Fox Island"
	boat.helm = Helm.new(boat, traffic)
	boat.helm.give_way_why = GIVE_WAY
	expect(boat, "Moored at Sunset Marina")
	boat.state = MotorYacht.State.LEAVING
	expect(boat, "Leaving Sunset Marina")
	boat.state = MotorYacht.State.WAITING
	expect(boat, "Waiting to berth at Fox Marina")
	boat.state = MotorYacht.State.ARRIVING
	expect(boat, "Berthing at Fox Marina")
	boat.clear = 0.0
	boat.blocker = ship
	expect(boat, HOLD)
	boat.clear = INF
	boat.state = MotorYacht.State.SETTING
	expect(boat, "Dropping anchor in a cove on Fox Island")
	boat.state = MotorYacht.State.ANCHORED
	boat.overnight = true
	boat.depart_in(121.0)
	expect(boat, "At anchor in a cove on Fox Island for the night")
	boat.depart_in(120.0)
	expect(boat, "At anchor in a cove on Fox Island")
	boat.state = MotorYacht.State.WEIGHING
	expect(boat, "Weighing anchor")
	boat.state = MotorYacht.State.ANCHORING
	expect(boat, GIVE_WAY)
	boat.helm.give_way_why = ""
	expect(boat, "Coming up to anchor in a cove on Fox Island")
	boat.state = MotorYacht.State.CRUISING
	expect(boat, "Cruising to Fox Marina")
	boat.dest = boat.marina
	expect(boat, "Heading home to Sunset Marina")
	boat.run(false, false)
	expect(boat, "Out for a run")
	boat.run(true, true)
	expect(boat, "Heading for a cove on Fox Island · no-wake speed")
	boat.speed = boat.spec.motor_speed * 1.3
	expect(boat, "Heading for a cove on Fox Island")
	boat.free()


func check_trawler(traffic: MarineTraffic, ship: Vessel) -> void:
	var boat := Trawler.new()
	root.add_child(boat)
	boat.traffic = traffic
	boat.quay = MapData.FishQuay.new()
	boat.wharf = boat.quay
	boat.helm = Helm.new(boat, traffic)
	boat.helm.give_way_why = GIVE_WAY
	boat.landed_ago(49.0)
	expect(boat, "Landing the catch at Sunset fish quay")
	boat.landed_ago(50.0)
	expect(boat, "Alongside at Sunset fish quay")
	boat.state = FishingBoat.State.LEAVING
	expect(boat, "Leaving Sunset fish quay")
	boat.state = FishingBoat.State.WAITING
	expect(boat, "Waiting to come alongside at Sunset fish quay")
	boat.state = FishingBoat.State.ARRIVING
	expect(boat, "Coming alongside at Sunset fish quay")
	boat.clear = 0.0
	boat.blocker = ship
	expect(boat, HOLD)
	boat.clear = INF
	boat.state = FishingBoat.State.FISHING
	boat.work = FishingBoat.Work.SHOOTING
	expect(boat, GIVE_WAY)
	boat.helm.give_way_why = ""
	expect(boat, "Shooting the net")
	boat.work = FishingBoat.Work.HAULING
	expect(boat, "Hauling the net")
	boat.work = FishingBoat.Work.TOWING
	boat.helm.goal = Vector2.DOWN
	expect(boat, "Trawling")
	boat.helm.goal = Vector2.RIGHT
	expect(boat, "Trawling · turning for the next tow")
	boat.state = FishingBoat.State.STEAMING
	expect(boat, "Steaming out to the fishing grounds")
	boat.state = FishingBoat.State.HOMEWARD
	expect(boat, "Steaming home with the catch")
	boat.free()


func check_tow(ship: Vessel) -> void:
	var tow := DeliveryTow.new()
	expect(tow, "Heading back out to sea")
	var ferry := Ferry.new()
	ferry.ferry_name = "Hiyu"
	ferry.term_a = Terminal.new()
	ferry.term_a.town = MapData.Town.new()
	ferry.term_a.town.name = "Port Rosario"
	ferry.at_a = true
	tow.ferry = ferry
	tow.path = NavPath.new(PackedVector2Array([Vector2.ZERO, Vector2(500, 0)]))
	tow.s = tow.path.length - DeliveryTow.ASTERN
	expect(tow, "Towing Hiyu in to Port Rosario")
	tow.s += 1.0
	expect(tow, "Pushing Hiyu in to Port Rosario")
	tow.waiting = true
	expect(tow, "Holding off Port Rosario with Hiyu until the slip is clear")
	tow.phase = DeliveryTow.Phase.FETCHING
	expect(tow, "Coming for Hiyu, sold")
	tow.phase = DeliveryTow.Phase.TURNING
	expect(tow, "Coming for Hiyu, sold")
	tow.phase = DeliveryTow.Phase.PULLING
	expect(tow, "Towing Hiyu away, sold")
	tow.phase = DeliveryTow.Phase.LEAVING
	expect(tow, "Heading back out to sea")
	tow.waiting = false
	tow.clear = 0.0
	tow.blocker = ship
	expect(tow, HOLD)
	ferry.term_a.free()
	ferry.free()
	tow.phase = DeliveryTow.Phase.PULLING
	expect(tow, HOLD)
	tow.clear = INF
	expect(tow, "Heading back out to sea")
	tow.free()
