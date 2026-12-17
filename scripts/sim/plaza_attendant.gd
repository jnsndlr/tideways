extends RefCounted
## Pick a ticket lane and a holding lane together. Only the terminal reserves space.
const Junction = preload("res://scripts/map/terminal_junction.gd")
const ALIGNED = 1.2
var gates: PackedFloat32Array
var lane: TerminalLane
var gate := -1
var fill_in_order := false
var _best := INF
var _freight_lane := true


func _init(readers: PackedFloat32Array = Junction.standard_gates()) -> void:
	gates = readers


func consider(
	candidates: Array,
	closed: Array,
	capacity: int,
	need: int,
	long_vehicle: bool,
	heading: float,
	preferred: int
) -> void:
	var reader := _aligned_reader(candidates, closed) if fill_in_order and not long_vehicle else -1
	for candidate: TerminalLane in candidates:
		if candidate in closed:
			continue
		var used := candidate.queued_slots() + candidate.enroute
		if used + need > capacity:
			continue
		for i in gates.size():
			var offset: float = candidate.v - gates[i]
			var distance := absf(offset)
			var score := float(used)
			if long_vehicle:
				# A full queue leaves too little runout for a lane change.
				if fill_in_order and distance > ALIGNED and used + need >= capacity:
					continue
				if not reachable(candidate.v, offset, heading):
					continue
				if distance > ALIGNED:
					score += capacity + 1
				score += distance * 0.01
			elif fill_in_order:
				# Fill the nearest ordinary lane before starting the next.
				# Use a straight freight lane only after the others fill.
				if reader >= 0 and i != reader:
					continue
				var freight := distance <= ALIGNED
				if freight and not _freight_lane:
					continue
				if not freight and _freight_lane:
					_best = INF
					_freight_lane = false
				score = distance
			elif i != preferred:
				continue
			if i == preferred and not fill_in_order:
				score -= 0.001
			if score < _best:
				_best = score
				lane = candidate
				gate = i


func _aligned_reader(candidates: Array, closed: Array) -> int:
	for candidate: TerminalLane in candidates:
		if candidate in closed:
			continue
		for i in gates.size():
			if absf(gates[i] - candidate.v) <= ALIGNED:
				return i
	return -1


func finish_path(path: PackedVector3Array, term: Terminal, long_vehicle: bool) -> void:
	var start: float = gates[gate]
	if fill_in_order and long_vehicle and absf(start - lane.v) <= ALIGNED:
		# Let the parking controller take over before a full queue's tail.
		path.append(term.lot_point(lane.v, Layout.LOT_BACK + 4.8))
	elif long_vehicle:
		for j in range(1, 15):
			var v := lerpf(start, lane.v, smoothstep(0, 14, j))
			path.append(term.lot_point(v, Layout.LOT_BACK + j))
	else:
		path.append(term.lot_point(start, Layout.LOT_BACK + 2.4))
		path.append(term.lot_point(lane.v, Layout.LOT_BACK + 4.8))


## Structural check only. A full lane is temporary, a missing path is not.
func supports_destination(group: Array, closed: Array, heading: float) -> bool:
	for item: TerminalLane in group:
		if item in closed:
			continue
		for reader in gates:
			if reachable(item.v, item.v - reader, heading):
				return true
	return false


static func reachable(v: float, offset: float, heading: float) -> bool:
	if v * (v - offset) <= 0 or absf(offset) > Layout.LANE_WIDTH + ALIGNED:
		return false
	return absf(offset) <= ALIGNED or absf(heading) <= .5 or heading * offset >= 0
