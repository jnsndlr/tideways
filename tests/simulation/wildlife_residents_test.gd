extends SceneTree

var starts := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _run() -> void:
	var sim := TinyRegion.build().start(root)
	var wildlife := sim.wildlife
	wildlife.visit_started.connect(func(_visit: Wildlife.Visit): starts += 1)
	var residents := wildlife.active_visits()
	for i in 120:
		wildlife._keep_residents(false)
	_check(starts == 0, "Resident checks without haul-outs announced nonexistent groups")
	_check(wildlife.visits == residents, "Failed resident attempts remained in the visit history")

	var seal := wildlife.find_species("harbor_seal")
	var latest: Array[Wildlife.Visit] = []
	for i in Wildlife.HISTORY + 5:
		var visit := wildlife.start_visit(seal)
		_check(visit != null and visit.site == null, "An offshore visit still needs to be possible")
		wildlife._end(visit)
		latest.append(visit)
	_check(wildlife.active_visits() == residents, "Pruning history removed an active visit")
	_check(
		wildlife.visits == residents + latest.slice(-Wildlife.HISTORY),
		"An older living group hid expired history or changed visit order"
	)

	var site := MapData.HaulOut.new()
	sim.map.haul_outs.append(site)
	wildlife._keep_residents(true)
	var settled := wildlife.visits.back() as Wildlife.Visit
	_check(
		settled.site == site and settled.phase == Wildlife.Phase.HAULED,
		"A free site needs a resident"
	)
	var before := starts
	wildlife._keep_residents(false)
	_check(starts == before, "Two groups occupied the same haul-out")
	wildlife._end(settled)
	wildlife._keep_residents(false)
	var incoming := wildlife.visits.back() as Wildlife.Visit
	_check(
		starts == before + 1 and incoming.site == site and incoming.phase == Wildlife.Phase.ARRIVE,
		"A replacement must swim in when the previous resident leaves"
	)
	sim.free()
	if failures == 0:
		print("TEST PASSED")
	quit(0 if failures == 0 else 1)
