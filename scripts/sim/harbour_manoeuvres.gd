class_name HarbourManoeuvres
extends RefCounted
## Admission and waiting order for vessels manoeuvring around harbour berths.

const SHARE_MAX := 3
const SHARE_BERTHS_APART := 30.0
const SHARE_BOATS_APART := 40.0

var _lock := {}
var _queue := {}


## Boats back out of, or nose into, a harbour's berths one at a time where they
## would turn across each other's lanes: at a marina, a few may at once if their
## berths lie well apart and none is near another (the hull check still keeps
## them clear as they pass). Boats waiting their turn to come in (see queue_for)
## go in the order they got there, before any boat leaving.
func try_lock(h: MapData.Harbour, who: Vessel) -> bool:
	var holders := _holders(h)
	if who in holders:
		return true
	if not holders.is_empty() and not _can_share(h, who, holders):
		return false
	var q: Array = _queue.get(h, [])
	# (One that has since gone elsewhere, or berthed, no longer holds its place.)
	while not q.is_empty() and (not is_instance_valid(q[0]) or not (q[0] as Vessel).queued_at(h)):
		q.pop_front()
	if not q.is_empty() and q[0] != who:
		return false
	q.erase(who)
	holders.append(who)
	_lock[h] = holders
	return true


## Those manoeuvring at `h` now.
func _holders(h: MapData.Harbour) -> Array:
	var out: Array = _lock.get(h, []).filter(func(v: Variant) -> bool: return is_instance_valid(v))
	_lock[h] = out
	return out


func _can_share(h: MapData.Harbour, who: Vessel, holders: Array) -> bool:
	if not (h is MapData.Marina) or holders.size() >= SHARE_MAX:
		return false
	var mine := who.lock_point(h)
	if mine == Vector2.INF:
		return false
	for o: Vessel in holders:
		var theirs := o.lock_point(h)
		if theirs == Vector2.INF or theirs.distance_to(mine) < SHARE_BERTHS_APART:
			return false
		if o.pos2().distance_to(who.pos2()) < SHARE_BOATS_APART:
			return false
	return true


## Joins the line of boats waiting to go in to `h`.
func queue_for(h: MapData.Harbour, who: Vessel) -> void:
	if not _queue.has(h):
		_queue[h] = []
	if not _queue[h].has(who):
		_queue[h].append(who)


## Leaves the line for `h` (it has somewhere else to be).
func leave_queue(h: MapData.Harbour, who: Vessel) -> void:
	if _queue.has(h):
		_queue[h].erase(who)


func lock_holder(h: MapData.Harbour) -> Vessel:
	var holders := _holders(h)
	return holders[0] if not holders.is_empty() else null


func unlock(h: MapData.Harbour, who: Vessel) -> void:
	if h != null and _lock.has(h):
		_lock[h].erase(who)
