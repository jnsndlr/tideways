class_name TerminalUpgradeCatalog
extends RefCounted
## Computes current quotes for one terminal. Offers are rechecked against live state at purchase.

const REFIT_PRICE := [0, 0, 8000, 20000]
const SLIP_PRICE := [0, 0, 12000, 18000]  # by the working slip it makes (2nd, 3rd)
const TIE_UP_PRICE := [0, 4000, 6000]  # by the tie-up it makes (1st, 2nd)
const DREDGE_PRICE := 0.25  # $ per cubic metre (rounded up to $500, at least $1,000)
const DREDGE_RATE := 12000.0  # cubic metres an hour, added to the build

var _terminal: Terminal


func _init(terminal: Terminal) -> void:
	_terminal = terminal


static func refit_price(slip: MapData.Slip) -> int:
	if slip.size >= MapData.Slip.LARGEST_BOAT.size() - 1:
		return 0
	return REFIT_PRICE[slip.size + 1]


## Every upgrade this terminal can take, with its price, build time and what (if
## anything) stops it being bought now. One that can never be had here again (a
## third slip once there are three) is left out.
func upgrades() -> Array[TerminalUpgrade]:
	var out: Array[TerminalUpgrade] = []
	if (
		_terminal.town.lane_extension_price > 0
		and not (_terminal.extra_lane != null and _terminal.site_lanes.is_empty())
	):
		var lane := TerminalUpgrade.new(
			TerminalUpgrade.Kind.LANE,
			"Holding lane (+%d spaces)" % _terminal.slots_per_lane,
			_terminal.town.lane_extension_price,
			Terminal.BUILD_MINUTES
		)
		lane.blocked = _lane_blocked()
		out.append(lane)
	var working := _slip_count(false)
	if working < Terminal.MAX_WORKING_SLIPS:
		out.append_array(
			_slip_offers(
				TerminalUpgrade.Kind.SLIP,
				["", "", "Second", "Third"][working + 1] + " working slip",
				SLIP_PRICE[working + 1],
				Terminal.REFIT_ARRIVAL + Terminal.SLIP_WORK + Terminal.REFIT_DEPARTURE
			)
		)
	var ties := _slip_count(true)
	if ties < Terminal.MAX_TIE_UPS:
		out.append_array(
			_slip_offers(
				TerminalUpgrade.Kind.TIE_UP,
				"Tie-up slip" if ties == 0 else "Second tie-up slip",
				TIE_UP_PRICE[ties + 1],
				Terminal.REFIT_ARRIVAL + Terminal.TIE_UP_WORK + Terminal.REFIT_DEPARTURE
			)
		)
	for i in _terminal.town.slips.size():
		var price := refit_price(_terminal.town.slips[i])
		if price <= 0 or _terminal.town.slips[i].building:
			continue
		var s := _terminal.town.slips[i]
		var kind := TerminalUpgrade.Kind.TIE_UP_REFIT if s.tie_up else TerminalUpgrade.Kind.REFIT
		var refit := TerminalUpgrade.new(
			kind,
			(
				"Refit %s %d to %s"
				% [
					"tie-up" if s.tie_up else "slip",
					_terminal.slip_number(i),
					MapData.Slip.SIZE_NAMES[s.size + 1]
				]
			),
			price,
			Terminal.REFIT_ARRIVAL + Terminal.REFIT_WORK + Terminal.REFIT_DEPARTURE
		)
		refit.slip = i
		refit.blocked = _crane_busy()
		out.append(refit)
	return out


## A new slip (or tie-up) for each side of the slips it can go on, cheapest side
## first, each with the dredging it needs there; or one entry saying why it can't.
func _slip_offers(
	kind: TerminalUpgrade.Kind, title: String, price: int, minutes: float
) -> Array[TerminalUpgrade]:
	var out: Array[TerminalUpgrade] = []
	var sites := _terminal.site_survey.sites(kind == TerminalUpgrade.Kind.TIE_UP)
	for site in sites:
		var u := TerminalUpgrade.new(
			kind,
			title + (", %s side" % _side_name(site.x) if sites.size() > 1 else ""),
			price,
			minutes
		)
		u.v = site.x
		u.dredge_m3 = site.y
		if site.y > 0.0:
			u.dredge_price = maxi(1000, ceili(site.y * DREDGE_PRICE / 500.0) * 500)
			u.price += u.dredge_price
			u.build_minutes += ceilf(site.y / DREDGE_RATE) * 60.0
		u.blocked = _crane_busy()
		out.append(u)
	if out.is_empty():
		var none := TerminalUpgrade.new(kind, title, price, minutes)
		none.blocked = _crane_busy()
		if none.blocked.is_empty():
			none.blocked = "No room beside the slips, even dredged"
		out.append(none)
	return out


## Which way (a compass point) a slip at `v` lies from the others.
func _side_name(v: float) -> String:
	var mid := 0.0
	for i in _terminal.town.slips.size():
		mid += _terminal.town.slip_offset(i) / _terminal.town.slips.size()
	var d := _terminal.town.lateral() * signf(v - mid)
	var a := fposmod(rad_to_deg(atan2(d.x, -d.z)) + 22.5, 360.0)
	return ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][int(
		a / 45.0
	)]


## The catalogue's `kind` entry (for a refit, of slip `i`; for a new slip, the one
## at `v` if given), or null if there is none.
func find_upgrade(kind: TerminalUpgrade.Kind, i := -1, v := NAN) -> TerminalUpgrade:
	for u in upgrades():
		if u.kind == kind and u.slip == i and (is_nan(v) or is_equal_approx(u.v, v)):
			return u
	return null


## Working slips (or tie-ups) here, counting one being built.
func _slip_count(tie_up: bool) -> int:
	var n := 0
	for slip in _terminal.town.slips:
		if slip.tie_up == tie_up:
			n += 1
	return n


func _crane_busy() -> String:
	if _terminal.refit_stage == Terminal.RefitStage.NONE:
		return ""
	return (
		"Building slip %d" % _terminal.slip_number(_terminal.refit_slip)
		if _terminal.refit_new
		else "Wait until the slip refit is done"
	)


func _lane_blocked() -> String:
	# An idle terminal (no boat scheduled to call) has nobody to queue in a new lane.
	if not _terminal.has_service():
		return "No boat calls here yet"
	if not (
		_terminal.work_stage == Terminal.WorkStage.IDLE
		or _terminal.work_stage == Terminal.WorkStage.OPEN and not _terminal.site_lanes.is_empty()
	):
		return "A lane is being built"
	if not _terminal.can_stage_construction():
		return "Keep one lane open for service"
	return ""
