extends "res://tests/device/company_reopen_probe.gd"
## Opening company, isolated record and resume runs. Compare the first sailing
## after a timetable gap with the uninterrupted control's clock and ledger.


func _record(session: WorldSession) -> void:
	var ferry := session.sim.ferries[0]
	session.hud.set_speed(3)
	var deadline := Time.get_ticks_msec() + 300000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if (
			ferry.state == FerryVoyage.State.SAILING
			and ferry.destination().town.id == ferry.stops[0]
		):
			break
	if ferry.state != FerryVoyage.State.SAILING or ferry.destination().town.id != ferry.stops[0]:
		_fail_review("Did not reach the return crossing")
		return
	var minute := posmod(ceili(session.sim.abs_minutes()) + 420, Timetable.DAY)
	ferry.set_timetable([minute])
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if ferry.between_sailings() and ferry.berth == FerryLayUp.Berth.TIED_UP:
			session.hud.set_speed(2)
			await _record_checkpoint(session, ferry)
			return
	_fail_review("Scheduled ferry did not automatically move to its tie-up")


func _checkpoint(ferry: Ferry) -> Dictionary:
	var record := super._checkpoint(ferry)
	record.lay_up = FerryLayUpSnapshot.capture(ferry)
	return _json_form(record)


func _follow_receipts(sim: Simulation, _initial: Dictionary) -> Dictionary:
	var ferry := sim.ferries[0]
	var returned := false
	var departure := {}
	var exits: Array[int] = []
	var deadline := Time.get_ticks_msec() + 300000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		returned = returned or ferry.berth == FerryLayUp.Berth.TO_WORKING
		if departure.is_empty() and ferry.state == FerryVoyage.State.SAILING:
			var manifest: Array = FerryVehicleManifest.capture(ferry)
			# Deck cells identify physical cars even if two boarding animations finish together.
			manifest.sort_custom(func(a: Dictionary, b: Dictionary): return a.slot < b.slot)
			for car in ferry.aboard:
				var cell := ferry.deck.occupants.find(car.get_instance_id())
				car.tree_exiting.connect(func(): exits.append(cell), CONNECT_ONE_SHOT)
			departure = _json_form(
				{
					"returned": returned,
					"departed": sim.abs_minutes(),
					"ledger": sim.ledger.snapshot(sim.map.routes),
					"manifest": manifest,
					"passengers": ferry.passengers_aboard,
					"destination": ferry.destination().town.key,
				}
			)
		elif not departure.is_empty() and ferry.state == FerryVoyage.State.LOADING:
			if exits.size() != departure.manifest.size() or exits.is_empty():
				return {}
			departure.exits = exits
			departure.unloaded_at = sim.abs_minutes()
			departure.arrival_ledger = sim.ledger.snapshot(sim.map.routes)
			return _json_form(departure)

	return {}


func _finish(session: WorldSession, observed: Dictionary) -> void:
	session.hud.set_speed(0)
	_report.departure = observed
	if not observed.get("returned", false):
		_fail_review("Ferry did not return to the ramp and sail")
	elif _phase == "resume" and observed != _control.departure:
		_fail_review("Scheduled departure, paid manifest or ledger differs")
	else:
		_pass()
