extends RefCounted
## Pick a ticket lane and a holding lane together. Only the terminal reserves space.
const Junction = preload("res://scripts/map/terminal_junction.gd")
const ALIGNED = 1.2
var gates: PackedFloat32Array
var lane: TerminalLane
var gate := -1
var _best := INF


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
				if not reachable(candidate.v, offset, heading):
					continue
				if distance > ALIGNED:
					score += capacity + 1
				score += distance * 0.01
			elif i != preferred:
				continue
			if i == preferred:
				score -= 0.001
			if score < _best:
				_best = score
				lane = candidate
				gate = i


func finish_path(path: PackedVector3Array, term: Terminal, long_vehicle: bool) -> void:
	var start: float = gates[gate]
	if long_vehicle:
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
