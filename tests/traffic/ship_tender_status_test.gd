extends "res://tests/rule_test_case.gd"
## All tender states keep their own wording, including holds and return-leg give-way text.

const WHARF := "Sunset pilot station"
const HELM_REASON := "Giving way to Cedar Star"


func _initialize() -> void:
	var sim := Simulation.new(Callable())
	sim.map = MapData.new()
	var island := MapData.Island.new()
	island.name = "Sunset"
	sim.map.islands.append(island)
	var traffic := MarineTraffic.new()
	traffic.sim = sim
	var ship := CargoShip.new()
	ship.vessel_name = "Ranger"
	var station := MapData.PilotStation.new()
	station.island = 0
	for boat: ShipTender in [PilotBoat.new(), Tug.new()]:
		boat.traffic = traffic
		boat.wharf = station
		boat.ship = ship
		boat.helm = Helm.new(boat, traffic)
		boat.helm.give_way_why = HELM_REASON
		check_shared(boat)
		if boat is PilotBoat:
			var pilot := boat as PilotBoat
			for job: PilotBoat.Job in [PilotBoat.Job.BOARD, PilotBoat.Job.LAND]:
				pilot.job = job
				var boarding := job == PilotBoat.Job.BOARD
				expect(
					boat,
					ShipTender.State.OUTBOUND,
					(
						"Running the pilot out to Ranger"
						if boarding
						else "Running out to fetch the pilot off Ranger"
					)
				)
				expect(boat, ShipTender.State.CLOSING, "Coming alongside Ranger")
				expect(
					boat,
					ShipTender.State.WORKING,
					(
						"Pilot boarding Ranger"
						if boarding
						else "Pilot coming down the ladder of Ranger"
					)
				)
				expect(boat, ShipTender.State.SHEERING, "Sheering off from Ranger")
		else:
			expect(boat, ShipTender.State.OUTBOUND, "Heading out to meet Ranger")
			expect(boat, ShipTender.State.CLOSING, "Taking station on Ranger")
			expect(boat, ShipTender.State.WORKING, "Escorting Ranger")
			expect(boat, ShipTender.State.SHEERING, "Escort done · leaving Ranger")
		boat.clear = 0.0
		boat.blocker = ship
		expect(boat, ShipTender.State.WORKING, "Holding for Ranger")
		expect(boat, ShipTender.State.RETURNING, "Holding for Ranger")
		boat.free()
	ship.free()
	traffic.free()
	sim.free()
	finish()


func check_shared(boat: ShipTender) -> void:
	expect(boat, ShipTender.State.ALONGSIDE, "Alongside at " + WHARF)
	expect(boat, ShipTender.State.LEAVING, "Leaving " + WHARF)
	expect(boat, ShipTender.State.STANDING_BY, "Standing by for Ranger")
	expect(boat, ShipTender.State.WAITING, "Waiting to come alongside at " + WHARF)
	expect(boat, ShipTender.State.ARRIVING, "Coming alongside at " + WHARF)
	expect(boat, ShipTender.State.RETURNING, HELM_REASON)
	boat.helm.give_way_why = ""
	expect(boat, ShipTender.State.RETURNING, "Returning to " + WHARF)
	var old_ship := boat.ship
	boat.ship = null
	expect(boat, ShipTender.State.STANDING_BY, "Standing by for ")
	boat.ship = old_ship


func expect(boat: ShipTender, state: ShipTender.State, wording: String) -> void:
	boat.state = state
	check(boat.status_text() == wording, "Expected '%s', got '%s'" % [wording, boat.status_text()])
