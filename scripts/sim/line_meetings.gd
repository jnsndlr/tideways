class_name LineMeetings
extends RefCounted
## Where two boats of one route, sailing different lines of it on their own lanes,
## would come within reach of each other. One of them at a time takes each place.

const BLOCK := 16  # poses in a block: meetings this close together count as one
## Of a stretch where both go the same way together, the metres held at the join.
## Past it, whoever is behind follows on.
const JOIN := 240.0
const PAD := 12.0


class Meeting:
	var first: Vector2  # stretch of the first line, from its A end
	var second: Vector2


## `mine` and `theirs` give a hull's poses every `step` metres from `start` along her
## line, as [stern ends, bow ends], for sailing [toward B, toward A].
static func find(
	mine: Array, theirs: Array, gap: float, half_seg: float, step: float, start: float
) -> Array[Meeting]:
	var out: Array[Meeting] = []
	for way in 2:
		out.append_array(_meetings(mine[way], theirs[1 - way], gap, half_seg, step, start))
		for shared in _meetings(mine[way], theirs[way], gap, half_seg, step, start):
			var toward_b := way == 0
			shared.first = _join(shared.first, toward_b)
			shared.second = _join(shared.second, toward_b)
			out.append(shared)
	return out


static func _join(span: Vector2, toward_b: bool) -> Vector2:
	if toward_b:
		return Vector2(span.x, minf(span.y, span.x + JOIN))
	return Vector2(maxf(span.x, span.y - JOIN), span.y)


static func _meetings(
	mine: Array, theirs: Array, gap: float, half_seg: float, step: float, start: float
) -> Array[Meeting]:
	var cell := half_seg * 2.0 + gap
	var buckets := {}
	for j in theirs[0].size():
		var key := _cell((theirs[0][j] + theirs[1][j]) * 0.5, cell)
		if not buckets.has(key):
			buckets[key] = PackedInt32Array()
		buckets[key].append(j)
	var blocks := {}  # Vector2i(their block, my block) -> [first i, last i, first j, last j]
	for i in mine[0].size():
		var a: Vector2 = mine[0][i]
		var b: Vector2 = mine[1][i]
		var at := _cell((a + b) * 0.5, cell)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for j: int in buckets.get(at + Vector2i(dx, dy), PackedInt32Array()):
					if MarineClearance.segment_distance(a, b, theirs[0][j], theirs[1][j]) >= gap:
						continue
					var key := Vector2i(floori(float(i) / BLOCK), floori(float(j) / BLOCK))
					var seen: Array = blocks.get(key, [i, i, j, j])
					blocks[key] = [
						mini(seen[0], i), maxi(seen[1], i), mini(seen[2], j), maxi(seen[3], j)
					]
	var out: Array[Meeting] = []
	while not blocks.is_empty():
		var open: Array = [blocks.keys()[0]]
		var span: Array = blocks[open[0]]
		while not open.is_empty():
			var key: Vector2i = open.pop_back()
			if not blocks.has(key):
				continue
			var part: Array = blocks[key]
			blocks.erase(key)
			span = [
				mini(span[0], part[0]),
				maxi(span[1], part[1]),
				mini(span[2], part[2]),
				maxi(span[3], part[3])
			]
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					open.append(key + Vector2i(dx, dy))
		var meeting := Meeting.new()
		meeting.first = Vector2(start + span[0] * step - PAD, start + span[1] * step + PAD)
		meeting.second = Vector2(start + span[2] * step - PAD, start + span[3] * step + PAD)
		out.append(meeting)
	return out


static func _cell(p: Vector2, size: float) -> Vector2i:
	return Vector2i(floori(p.x / size), floori(p.y / size))
