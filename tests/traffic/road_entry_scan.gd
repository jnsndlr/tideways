extends RefCounted
## A pending driver owns space in a lane but isn't in moving_vehicles yet.
## Match the existing stationary check (150 samples spaced five frames apart).
const LIMIT := 150 * 5
var frames := 0
var stalls := 0
var sites := {}


class Site:
	var waiting := {}
	# Preserve the raw stall alarm even for a stuck red light. Track how
	# much time drivers could actually move across all green intervals.
	var green_age := {}
	var longest_green := 0
	var red_frames := 0
	var peak := 0
	var longest := 0
	var entries := 0
	var timed := 0
	var blocked := 0
	var stalls := 0

	func inspect(term: Terminal) -> void:
		var current := {}
		var green := {}
		var held := term.sim.road_traffic.held_at_signal(term.town.key)
		red_frames += int(held)
		timed = 0
		for lanes: Array in term.lanes.values():
			for lane: TerminalLane in lanes:
				for id: int in lane.approaching:
					var car := instance_from_id(id) as Vehicle
					if not car or not car.pending_entry:
						continue
					if not waiting.has(id):
						entries += 1
					var age := int(waiting.get(id, 0)) + 1
					if car.delay > 0.:
						age = 0
						timed += 1
					var elapsed := int(green_age.get(id, 0)) + int(not held)
					green[id] = elapsed if age > 0 else 0
					longest_green = maxi(longest_green, green[id])
					current[id] = age
					longest = maxi(longest, age)
					if age == LIMIT:
						stalls += 1
						print("ENTRY_STALL|", term.town.name, "|", car.model, "|", lane.v)
		green_age = green
		waiting = current
		blocked = waiting.size() - timed
		peak = maxi(peak, waiting.size())


func inspect(sim: Simulation) -> void:
	frames += 1
	for term: Terminal in sim.terminals.values():
		var key := term.town.key
		if not sites.has(key):
			sites[key] = Site.new()
		var site: Site = sites[key]
		var previous := site.stalls
		site.inspect(term)
		stalls += site.stalls - previous


func report() -> void:
	for key in sites:
		var site: Site = sites[key]
		if site.red_frames:
			print("SIGNAL_WAIT|", key, "|red=", site.red_frames, "|max_green=", site.longest_green)
		print(
			"ENTRY|",
			key,
			"|",
			site.entries,
			"|",
			site.peak,
			"|",
			site.longest,
			"|",
			site.blocked,
			"|",
			site.timed
		)
	print("Entry frames ", frames, ", terminals ", sites.size(), ", stalls ", stalls)
