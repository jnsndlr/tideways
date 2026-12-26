class_name FerryStatus
extends RefCounted
## A read-only observation of the ferry. Blockers are live vessel references,
## so two vessels with the same display name remain distinguishable.

enum Reason {
	PULLED_ASIDE,
	FREE_SAILING,
	MANUAL_HEADING,
	MANUAL_MOVING,
	MANUAL_LEAVING,
	MANUAL_LYING,
	MANUAL_WAIT_WATER,
	MANUAL_UNDER_WAY,
	MANUAL_CASTING_OFF,
	MANUAL_UNLOADING,
	MANUAL_WAIT_SLIP,
	MANUAL_NO_ROUTE,
	MANUAL_ALONGSIDE,
	SOLD,
	TOW_WAITING,
	UNDER_TOW,
	MOVING_TO_TIE_UP,
	WAIT_WORKING_SLIP,
	BETWEEN_SAILINGS,
	UNASSIGNED,
	TIED_UP,
	LAID_UP,
	RETURNING,
	POSITIONING,
	OCCUPIED_SLIP,
	REFIT,
	GIVE_WAY,
	CHANNEL,
	CLEARANCE,
	UNLOADING,
	BOARDING_PASSENGERS,
	BOARDING_VEHICLES,
	OFF_SHIFT,
	EARLY,
	EN_ROUTE,
	NO_CAPTAIN,
	CAPTAIN_STILL_OUT
}
enum LayUp { NONE, REQUESTED, NEXT_TIE_UP }

var reason: Reason
var blocker: Vessel
var town := ""
var via := ""
var slip := ""
var minutes := -1
var due := -1.0
var late_minutes := 0
var empty_positioning := false
var resume_due := false
var lay_up := LayUp.NONE


func _init(why: Reason, location := "", obstruction: Vessel = null) -> void:
	reason = why
	town = location
	blocker = obstruction


static func observe(f: Ferry) -> FerryStatus:
	if _wants_captain(f):
		return FerryStatus.new(Reason.NO_CAPTAIN, f.here().town.name)
	var order := f.manual_orders.status()
	if order:
		return order
	match f.berth:
		FerryLayUp.Berth.DELIVERING:
			if f.tow and f.tow.outbound:
				return FerryStatus.new(Reason.SOLD)
			if f.tow and f.tow.waiting:
				return FerryStatus.new(Reason.TOW_WAITING, f.here().town.name)
			var report := FerryStatus.new(Reason.UNDER_TOW)
			if f.tow:
				report.town = f.here().town.name
				report.minutes = ceili(f.tow.minutes_left())
			return report
		FerryLayUp.Berth.TO_TIE_UP:
			return FerryStatus.new(Reason.MOVING_TO_TIE_UP, f.here().town.name)
		FerryLayUp.Berth.TIED_UP:
			return _tied_up(f)
		FerryLayUp.Berth.TO_WORKING:
			return FerryStatus.new(Reason.RETURNING, f.here().town.name)
	var service := _service(f)
	if f.lay_up_requested and f.state != FerryVoyage.State.UNLOADING:
		service.lay_up = LayUp.NEXT_TIE_UP if f.can_lay_up() else LayUp.REQUESTED
	return service


## Ready to go but for a captain. Laid up, or without stops, she needs none yet.
static func _wants_captain(f: Ferry) -> bool:
	if not f.next_captain.vacant or not f.assigned or f.free_sail:
		return false
	if f.manual and f.manual_orders.landed:
		return false
	if f.berth == FerryLayUp.Berth.TIED_UP:
		return f.return_requested or f.between_sailings()
	return f.berth == FerryLayUp.Berth.WORKING and f.state == FerryVoyage.State.LOADING


static func _tied_up(f: Ferry) -> FerryStatus:
	var terminal := f.here()
	var name := terminal.town.name
	if f.return_requested:
		var slip_index := f.slip_at(terminal)
		var occupant := terminal.slip_user(slip_index, f) if f.tie_up != slip_index else null
		return FerryStatus.new(Reason.WAIT_WORKING_SLIP, name, occupant)
	if f.between_sailings():
		var report := FerryStatus.new(Reason.BETWEEN_SAILINGS, name)
		report.due = round(fmod(f.lay_up.gap_due, Timetable.DAY))
		return report
	if not f.assigned:
		return FerryStatus.new(Reason.UNASSIGNED, name)
	var why := Reason.TIED_UP if terminal.town.slips[f.tie_up].tie_up else Reason.LAID_UP
	return FerryStatus.new(why, name)


static func _service(f: Ferry) -> FerryStatus:
	if f.voyage.positioning and f.state != FerryVoyage.State.SAILING:
		return FerryStatus.new(Reason.POSITIONING, f.here().town.name)
	if f.state == FerryVoyage.State.SAILING and f.speed < 0.6:
		var occupant := f.occupied_slip_blocker()
		if occupant:
			return FerryStatus.new(Reason.OCCUPIED_SLIP, f.destination().town.name, occupant)
		if f._refit_wait() < 30.0:
			return FerryStatus.new(Reason.REFIT, f.destination().town.name)
		if f._giving_way and f._waiting_for:
			return FerryStatus.new(Reason.GIVE_WAY, "", f._waiting_for)
	if f.speed < 0.6:
		var owner := f.channel_blocker()
		if owner:
			return FerryStatus.new(Reason.CHANNEL, "", owner)
	if f.yielding.holding_for_clearance():
		return FerryStatus.new(Reason.CLEARANCE, "", f.blocker)
	match f.state:
		FerryVoyage.State.UNLOADING:
			return FerryStatus.new(Reason.UNLOADING, f.here().town.name)
		FerryVoyage.State.LOADING:
			return _loading(f)
	var report := FerryStatus.new(Reason.EN_ROUTE, f.destination().town.name)
	report.minutes = ceili(f.eta_minutes())
	report.empty_positioning = f.voyage.positioning
	report.late_minutes = roundi(f.late_by) if f.late_by >= 2.0 else 0
	return report


static func _loading(f: Ferry) -> FerryStatus:
	var why := (
		Reason.BOARDING_VEHICLES
		if f.walk_ons.phase == FerryWalkOnBoarding.Phase.VEHICLES
		else Reason.BOARDING_PASSENGERS
	)
	var report := FerryStatus.new(why, f.here().town.name)
	var other := f.sim.captains.still_out(f)
	if other:
		return FerryStatus.new(Reason.CAPTAIN_STILL_OUT, f.here().town.name, other)
	report.due = f.due()
	if report.due >= 0.0:
		if f.off_shift():
			report.reason = Reason.OFF_SHIFT
		elif f.sim.abs_minutes() < report.due - f.dwell.maximum_loading:
			report.reason = Reason.EARLY
	return report
