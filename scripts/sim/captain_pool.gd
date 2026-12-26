class_name CaptainPool
extends RefCounted
## The captains one company employs, and the few looking for a berth this week.
## Who commands which boat is read from the fleet, so there is one record of it.

const OFFERS := 3
const WEEK := 7

var sim: Simulation
var cast := CaptainCast.build()
var hired: Array[Captain] = []
var offers: Array[Captain] = []
var next_offers_day := 0


func _init(company: Simulation = null) -> void:
	sim = company


## The captain with a saved ID; the empty ID is a boat with nobody in command.
func by_id(value: Variant) -> Captain:
	if not value is String:
		return null
	if value.is_empty():
		return Captain.unassigned()
	for person in cast:
		if person.id == value:
			return person
	return null


## Gives an opening fleet its captains, then opens the pool. A fleet larger than
## the cast leaves its last boats waiting.
func staff(fleet: Array[Ferry], day: int) -> void:
	for i in fleet.size():
		if i < cast.size():
			hired.append(cast[i])
			fleet[i].assign_captain(cast[i])
		else:
			fleet[i].assign_captain(Captain.unassigned())
	_draw_offers(day)


## The pool turns over weekly. A place left by a hire fills the next morning.
func start_day(day: int) -> void:
	if day >= next_offers_day:
		_draw_offers(day)
	else:
		_fill_offers(day, [])


func _draw_offers(day: int) -> void:
	var previous := offers.duplicate()
	offers.clear()
	next_offers_day = day + WEEK
	_fill_offers(day, previous)


## Draws without the company's random stream, so hiring leaves traffic unchanged.
## Captains in `previous` come up again only when nobody else is looking.
func _fill_offers(day: int, previous: Array) -> void:
	var looking := cast.filter(func(c: Captain) -> bool: return c not in hired and c not in offers)
	var company_seed := sim.map.map_seed if sim and sim.map else 0
	var rank := func(c: Captain) -> int:
		var draw := absi(hash([company_seed, day, c.id])) % 1000000
		return draw + (1000000 if c in previous else 0)
	looking.sort_custom(func(a: Captain, b: Captain) -> bool: return rank.call(a) < rank.call(b))
	for person: Captain in looking.slice(0, OFFERS - offers.size()):
		offers.append(person)


## The boat `c` commands, or will from her next sailing.
func boat_of(c: Captain) -> Ferry:
	if c.vacant:
		return null
	for ferry in sim.ferries:
		if ferry.next_captain == c:
			return ferry
	return null


## The other boat that `boat`'s next captain is still bringing in, if any. She can
## load, but not sail without them.
func still_out(boat: Ferry) -> Ferry:
	var c := boat.next_captain
	if c.id.is_empty():
		return null
	for ferry in sim.ferries:
		if (
			ferry != boat
			and ferry.captain == c
			and ferry.state == FerryVoyage.State.SAILING
			and ferry.berth != FerryLayUp.Berth.DELIVERING
		):
			return ferry
	return null


## Everyone this company could put in command: its own captains and those on offer.
func available() -> Array[Captain]:
	return hired + offers


## Whoever available makes the quickest crossing of `boat`'s route.
func quickest(boat: Ferry) -> Captain:
	var best: Captain = null
	for c in available():
		if best == null or boat.forecast_minutes(c) < boat.forecast_minutes(best):
			best = c
	return best


## Puts `c` in command of `boat`, hiring from the pool first if need be. A captain
## taken from another boat trades places with this one's.
func command(boat: Ferry, c: Captain) -> bool:
	if c in offers:
		offers.erase(c)
		hired.append(c)
	if c not in hired:
		return false
	var outgoing := boat.next_captain
	if outgoing == c:
		return true
	var other := boat_of(c)
	boat.assign_captain(c)
	if other:
		other.assign_captain(outgoing if outgoing in hired else Captain.unassigned())
	return true


## Lets `c` go. The boat they command finishes her crossing, then waits for another.
func dismiss(c: Captain) -> bool:
	if c not in hired:
		return false
	var boat := boat_of(c)
	hired.erase(c)
	if boat:
		boat.assign_captain(Captain.unassigned())
	return true


## What the captains calling at `term` add to its satisfaction, on average.
func welcome_at(term: Terminal) -> float:
	var total := 0.0
	var boats := 0
	for ferry in sim.ferries:
		if not ferry.next_captain.vacant and ferry.calls_at(term):
			total += ferry.next_captain.welcome
			boats += 1
	return total / boats if boats > 0 else 0.0
