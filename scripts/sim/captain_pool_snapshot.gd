class_name CaptainPoolSnapshot
extends RefCounted
## Saves who a company employs, who is looking for work, and their experience.

const VERSION := 1
const FIRST_COMPANY_VERSION := 10
## Before the pool, two captains were free and could command every boat at once.
const RENAMED := {"halloran": "haugland"}


static func capture(pool: CaptainPool) -> Dictionary:
	var crossings := {}
	for person in pool.cast:
		if person.crossings > 0:
			crossings[person.id] = float(person.crossings)
	return {
		"version": VERSION,
		"hired": pool.hired.map(func(c: Captain) -> String: return c.id),
		"offers": pool.offers.map(func(c: Captain) -> String: return c.id),
		"next_offers_day": float(pool.next_offers_day),
		"crossings": crossings,
	}


static func restore(record: Variant, pool: CaptainPool) -> bool:
	if not record is Dictionary or record.get("version") != VERSION:
		return false
	var crossings: Variant = record.get("crossings")
	if not _whole(record.get("next_offers_day")) or not crossings is Dictionary:
		return false
	var hired := _people(record.get("hired"), pool)
	var offers := _people(record.get("offers"), pool)
	if hired.has(null) or offers.has(null) or offers.size() > CaptainPool.OFFERS:
		return false
	var seen := {}
	for person: Captain in hired + offers:
		if seen.has(person):
			return false
		seen[person] = true
	for id: Variant in crossings:
		var person := pool.by_id(id)
		if person == null or person.vacant or not _whole(crossings[id]):
			return false
	for person in pool.cast:
		person.crossings = int(crossings.get(person.id, 0))
	pool.hired.assign(hired)
	pool.offers.assign(offers)
	pool.next_offers_day = int(record.next_offers_day)
	return true


## Every restored boat is commanded by someone on the payroll, and nobody by two.
static func fleet_matches(pool: CaptainPool) -> bool:
	var seen := {}
	for ferry in pool.sim.ferries:
		var person := ferry.next_captain
		if person.vacant:
			continue
		if person not in pool.hired or seen.has(person):
			return false
		seen[person] = true
	return true


## An older company, given a captain for each boat so that none stops sailing. The
## first boat a captain commanded keeps them.
static func upgrade(data: Dictionary) -> Dictionary:
	if data.version >= FIRST_COMPANY_VERSION:
		return data
	var upgraded := data.duplicate(true)
	var taken: Array[String] = []
	var unstaffed: Array[Dictionary] = []
	for voyage: Variant in upgraded.voyages.values():
		if not voyage is Dictionary or not voyage.get("service") is Dictionary:
			continue
		for key in ["last_captain", "previous_captain"]:
			if voyage.has(key):
				voyage[key] = RENAMED.get(voyage[key], voyage[key])
		var service: Dictionary = voyage.service
		var wanted: Variant = service.get("next_captain")
		wanted = RENAMED.get(wanted, wanted)
		if wanted is String and wanted in taken:
			unstaffed.append(service)
		else:
			_put_in_command(service, wanted)
			if wanted is String:
				taken.append(wanted)
	for person in CaptainCast.build():
		if unstaffed.is_empty():
			break
		if person.id not in taken:
			_put_in_command(unstaffed.pop_front(), person.id)
			taken.append(person.id)
	for service in unstaffed:
		_put_in_command(service, "")
	# Already due, so the first captains look for work as soon as the clock is restored.
	upgraded.captains = {
		"version": VERSION, "hired": taken, "offers": [], "next_offers_day": 0.0, "crossings": {}
	}
	return upgraded


static func _put_in_command(service: Dictionary, id: Variant) -> void:
	service.captain = id
	service.next_captain = id


static func _people(ids: Variant, pool: CaptainPool) -> Array:
	if not ids is Array:
		return [null]
	return ids.map(
		func(id: Variant) -> Captain:
			var person := pool.by_id(id)
			return null if person == null or person.vacant else person
	)


static func _whole(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and floor(value) == value
