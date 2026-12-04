class_name FerryRightOfWay
extends RefCounted
## Resolves corridor priority and the safe holding distance on a ferry's approach.
## The ferry applies that distance to its voyage and owns the resulting movement.

# A ferry about to leave holds in at the dock while a stretch of water it shares
# with another route, no further out than this, is taken, or while a ferry
# coming in to the same terminal, this close to it, has it still to pass.
const ARRIVAL_PRIORITY := 660.0

var ferry: Ferry


func _init(boat: Ferry) -> void:
	ferry = boat


func distance_to_hold() -> float:
	var wait := minf(minf(_corridor_wait(), refit_wait()), minf(_slip_wait(), _occupied_wait()))
	wait = minf(wait, _shift_wait())
	wait = minf(wait, _physical_slip_wait())
	return wait


## Distance to go before she must hold off her destination while another ferry
## there is moving between slips. A ferry already inside the hold line waits
## where she is until the manoeuvre is complete.
func _shift_wait() -> float:
	if ferry.berth != Ferry.Berth.WORKING:
		return INF
	var term := ferry.destination()
	var dock := term.town.dock_center(ferry.route.id)
	var moving := false
	for f in ferry.sim.ferries:
		# At her terminal, or at another dock close by whose turn she'd sail through.
		if (
			f != ferry
			and f.shifting()
			and (f.here() == term or f.global_position.distance_to(dock) < Ferry.SHIFT_NEAR)
		):
			moving = true
			break
	if not moving:
		return INF
	# Inside the hold line she was already holding off (a move can't start with a
	# ferry coming in that close otherwise): she stays where she is.
	return maxf(0.0, ferry.path_left() - Terminal.REFIT_HOLD)


## Distance to go before she must hold off her destination's slip while another
## boat lies laid up in it, or is being towed in or out of it (Simulation.occupant):
## Terminal.REFIT_HOLD out, or where she is if she's already inside that. INF if
## the slip is clear, or she is all but alongside.
func _occupied_wait() -> float:
	ferry._lying_in_slip = null
	if ferry.berth != Ferry.Berth.WORKING:
		return INF
	var dest := ferry.destination()
	var o := ferry.sim.occupant(dest, ferry.slip_at(dest), ferry)
	var left := ferry.path_left()
	if o == null or left < 60.0:
		return INF
	ferry._lying_in_slip = o
	return maxf(0.0, left - Terminal.REFIT_HOLD)


## Distance to go before she must hold off her destination's slip while it is refitted
## (Terminal.REFIT_HOLD out; INF if it's open, or she was already inside that when it
## closed, and finishes her call).
func refit_wait() -> float:
	if (
		ferry.berth != Ferry.Berth.WORKING
		or not ferry.destination().slip_shut(ferry.slip_at(ferry.destination()))
	):
		return INF
	var left := ferry.path_left()
	if left < Terminal.REFIT_HOLD - 5.0:
		return INF
	return maxf(0.0, left - Terminal.REFIT_HOLD)


## Distance to go before the next run of corridors another ferry holds part of
## (INF if none). Reserves the next run when it is free and frees corridors as
## the ferry leaves them behind.
func _corridor_wait() -> float:
	ferry._waiting_for = null
	ferry._giving_way = false
	if ferry.traveled < 1.5 and _blocked_at_dock():
		return 0.0
	for run in ferry._corridor_runs():
		# (Not the water round the slip she is coming in to, if lying there she will
		# be in another route's way: she keeps that when she docks, _dock_corridors.)
		var keep := ferry._kept_docked(run)
		if not keep:
			run.release_before(ferry, ferry.traveled)
		if ferry.traveled > run.exit:
			continue
		if run.entry - ferry.traveled > ferry.self_look() + 30.0:
			break
		var holder := run.reserve(ferry, ferry.traveled)
		if holder != null:
			ferry._waiting_for = holder
			return run.entry - ferry.traveled
		break
	return INF


## Ready to cast off: whether to hold in at the dock instead, because a stretch
## of shared water not far out is taken by another ferry (rather than going out
## only to stop short of it), or one coming in here has it still to pass (the
## arrival goes first). Never for a ferry already waiting on this one, which
## this one may be lying in the way of.
func _blocked_at_dock() -> bool:
	# Another ferry moving between slips close by: her way out may cross its turn.
	for f in ferry.sim.ferries:
		if (
			f != ferry
			and f.shifting()
			and f.global_position.distance_to(ferry.global_position) < Ferry.SHIFT_NEAR
		):
			ferry._waiting_for = f
			return true
	for run in ferry._corridor_runs():
		if run.entry - ferry.traveled > ARRIVAL_PRIORITY:
			break
		var holder := run.holder(ferry, ferry.traveled)
		# The water round her destination slip, kept by the boat lying there, doesn't
		# hold her in: she leaves and holds off outside it (freeing this slip).
		var at_far_slip: bool = (
			run.entry > 3.0
			and run.exit >= ferry.run_length() - 3.0
			and holder != null
			and holder.state != Ferry.State.SAILING
		)
		if holder != null and holder._waiting_for != ferry and not at_far_slip:
			ferry._waiting_for = holder
			return true
		holder = _arriving_through(run)
		if holder != null:
			ferry._waiting_for = holder
			ferry._giving_way = true
			return true
	return false


## Another ferry coming in to the terminal this one is leaving that has a corridor
## of `run` still to pass and is nearly there: the arrival goes first. (Not one
## already waiting on this ferry, which may be lying in its way.)
func _arriving_through(run: FerryCorridorRun) -> Ferry:
	for passage in run.passages:
		var c := passage.corridor
		for f: Ferry in c.boats:
			if (
				f == ferry
				or f.berth != Ferry.Berth.WORKING
				or f.state != Ferry.State.SAILING
				or f.destination() != ferry.here()
				or f._waiting_for == ferry
			):
				continue
			if f.slip_at(ferry.here()) != ferry.here().town.slip_index(f.route.id):
				continue  # coming in to another slip: not through this water
			var to_go := f.distance_to(c)
			if to_go >= 0.0 and to_go < ARRIVAL_PRIORITY:
				return f
	return null


## Failsafe on top of every other rule: whatever boat is physically lying in, or
## swinging through, the slip she is coming in to, she holds off until it's gone.
func _physical_slip_wait() -> float:
	if ferry.berth != Ferry.Berth.WORKING:
		return INF
	var left := ferry.path_left()
	if left > Terminal.REFIT_HOLD + 200.0 or left < 25.0:
		return INF
	var s_end := ferry._route_s(ferry.run_length())
	var p := ferry.route_point(s_end) + ferry._end_shift(s_end)
	var s_out := s_end - 80.0 if not ferry.at_a else s_end + 80.0
	var q := ferry.route_point(s_out) + ferry._end_shift(s_out)
	p.y = 0.0
	q.y = 0.0
	var seen := {}
	var boats: Array = []
	boats.append_array(ferry.sim.ferries)
	if ferry.sim.marine:
		var middle := (p + q) * 0.5
		var radius := p.distance_to(q) * 0.5 + ferry.fc.half_width_at(0.0) + 4.0
		boats.append_array(ferry.sim.marine.helm_candidates(Vector2(middle.x, middle.z), radius))
	for v in boats:
		if v == ferry or not is_instance_valid(v) or seen.has(v):
			continue
		seen[v] = true
		var vp: Vector3 = v.global_position
		vp.y = 0.0
		var c := Geometry3D.get_closest_point_to_segment(vp, p, q)
		if c.distance_to(vp) < maxf(v.hull_radius, 4.0) + ferry.fc.half_width_at(0.0):
			if v is Ferry:
				ferry._waiting_for = v
			return maxf(0.0, left - Terminal.REFIT_HOLD)
	return INF


## Distance to go before she must hold off for the slip she is coming in to, where
## the boat using it isn't one the shared water already makes her wait for: one
## at a slip not its route's own, or any when she is (INF if it is free).
func _slip_wait() -> float:
	if ferry.berth != Ferry.Berth.WORKING or not ferry._slip_chosen:
		return INF
	var left := ferry.path_left()
	if left < Terminal.REFIT_HOLD - 5.0:
		return INF
	var term := ferry.destination()
	var mine := ferry.slip_at(term)
	var flexed := mine != term.town.slip_index(ferry.route.id)
	var user := term.slip_user(mine, ferry)
	if user == null or not (flexed or user.slip_at(term) != term.town.slip_index(user.route.id)):
		return INF
	ferry._waiting_for = user
	return maxf(0.0, left - Terminal.REFIT_HOLD)
