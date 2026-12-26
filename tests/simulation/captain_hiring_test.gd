extends "res://tests/rule_test_case.gd"
## Hiring, swapping and losing captains on two boats that share one passage.

const STEP := 1.0 / 30.0

var _started := false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_check_growth()
		_check_company()
		finish()
	return true


func _check_growth() -> void:
	var pool := CaptainPool.new()
	var novice := pool.by_id("fenske")
	var before := novice.stat(Captain.Stat.HOSPITALITY)
	for i in Captain.CROSSINGS_PER_LEVEL - 1:
		check(not novice.finish_crossing(), "No level before the last crossing it needs")
	check(novice.finish_crossing() and novice.level == 1, "Forty crossings raise a level")
	check(novice.stat(Captain.Stat.HOSPITALITY) == before + 1, "The strongest stat rises first")
	check(novice.wage == novice.base_wage + 1.0, "A raise comes with the level")
	novice.crossings = 100000
	for which: int in Captain.Stat.values():
		check(novice.stat(which) <= Captain.BEST, "Stats stop at ten")
	check(CaptainPool.new().by_id("fenske").level == 0, "Companies do not share experience")
	var ids := {}
	for person in pool.cast:
		ids[person.id] = true
	check(ids.size() == 12, "Every captain has their own ID")


func _check_company() -> void:
	var region := TinyRegion.build(3)
	var sim := Simulation.new(VehicleFactory.create, true, false)
	root.add_child(sim)
	sim.setup(region.map, region.terrain)
	var pool := sim.captains
	var a := sim.ferries[0]
	var b := sim.ferries[1]
	check(pool.hired.size() == 3 and pool.offers.size() == 3, "Each opening boat has a captain")
	check(a.captain != b.captain, "Two boats never share a captain")

	# Hiring takes the captain out of the pool; the gap fills the next morning.
	var first := a.next_captain
	var recruit := pool.offers[0]
	check(pool.command(a, recruit) and a.next_captain == recruit, "Hire into command")
	check(pool.boat_of(first) == null and first in pool.hired, "The one replaced is ashore")
	check(pool.offers.size() == 2, "A hire leaves a gap in the pool")
	pool.start_day(sim.day + 1)
	check(pool.offers.size() == 3 and recruit not in pool.offers, "The gap fills by morning")
	var last_week := pool.offers.duplicate()
	pool.start_day(sim.day + CaptainPool.WEEK)
	check(pool.offers != last_week, "The pool turns over weekly")

	# A swap trades places, but nobody can be aboard two boats.
	for boat in sim.ferries:
		_empty(boat)
	a.state = FerryVoyage.State.SAILING
	b.state = FerryVoyage.State.LOADING
	var other := b.next_captain
	check(pool.command(b, recruit), "Take the captain of a boat under way")
	check(a.captain == recruit and a.next_captain == other, "She is brought in by the same captain")
	check(pool.still_out(b) == a, "The boat alongside waits for that captain")
	a.captain_assignment.arrive()
	a.state = FerryVoyage.State.UNLOADING
	check(a.captain == other and pool.still_out(b) == null, "Both sail on once she is in")

	# Letting a captain go keeps the boat at the dock, unpaid captain and all.
	var paid := b.crew_per_hour()
	check(pool.dismiss(recruit) and b.next_captain.vacant, "Letting a captain go leaves no one")
	check(is_equal_approx(paid - b.crew_per_hour(), recruit.wage), "Their wage stops")
	var trips := b.trips
	for i in 1200:
		_step(b)
	check(b.state == FerryVoyage.State.LOADING and b.trips == trips, "She waits without a captain")
	check(b.status().reason == FerryStatus.Reason.NO_CAPTAIN, "Her status says why")
	check(b.aboard.is_empty(), "No one boards a boat that can't sail")
	check(is_inf(b.minutes_until_departure_from(b.here())), "No departure is promised")
	check(pool.command(b, first), "Bring back the captain ashore")
	b.voyage.positioning = true
	for i in 3000:
		_step(b)
		if b.state == FerryVoyage.State.SAILING:
			break
	check(b.state == FerryVoyage.State.SAILING, "She sails again with a captain")

	sim.ledger.cash = 1e7
	var bought := sim.buy_ferry(1)
	check(bought != null and bought.next_captain.vacant, "A new boat comes without a captain")
	_check_records(pool)
	sim.free()


func _step(boat: Ferry) -> void:
	boat.sim.minutes += Units.game_minutes(STEP)
	for ramp in boat.here().slip_ramps:
		if ramp:
			ramp.advance_service(STEP)
	boat.advance_service(STEP)


func _empty(boat: Ferry) -> void:
	for car in boat.aboard:
		car.free()
	boat.aboard.clear()
	boat.passengers_aboard.clear()
	boat.deck.clear()


func _check_records(pool: CaptainPool) -> void:
	pool.cast[4].crossings = 85
	var record: Dictionary = JSON.parse_string(JSON.stringify(CaptainPoolSnapshot.capture(pool)))
	var copy := CaptainPool.new()
	check(CaptainPoolSnapshot.restore(record, copy), "Restore the payroll from a file")
	var again: Dictionary = JSON.parse_string(JSON.stringify(CaptainPoolSnapshot.capture(copy)))
	check(again == record, "The payroll survives a round trip")
	check(copy.cast[4].level == 2, "Experience survives")
	var twice := record.duplicate(true)
	twice.offers = [record.hired[0]]
	check(not CaptainPoolSnapshot.restore(twice, copy), "Reject a captain hired and on offer")
	var old := {"version": 9, "voyages": {}}
	for hull in ["a", "b", "c"]:
		old.voyages[hull] = {
			"service": {"captain": "halloran", "next_captain": "halloran"}, "last_captain": "tran"
		}
	var upgraded := CaptainPoolSnapshot.upgrade(old)
	var seen := {}
	for voyage: Dictionary in upgraded.voyages.values():
		seen[voyage.service.next_captain] = true
	check(seen.size() == 3 and seen.has("haugland"), "Older boats each get their own captain")
	check(old.voyages.a.service.captain == "halloran", "The older file is left as it was")
