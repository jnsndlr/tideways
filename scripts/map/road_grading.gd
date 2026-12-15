class_name RoadGrading
extends RefCounted
## Elevation profiles for road centrelines. The caller supplies terrain samples
## and horizontal spacing in metres; grades are rise per metre.

const DEFAULT_GRADE := 0.09
const MAX_CUT := 2.4


## Prefer the normal road grade. On steep ground, allow a steeper profile
## one percentage point at a time until the cut fits or the grade limit is reached.
static func fit(
	ground: PackedFloat32Array, step: float, steepest: float, pin: float
) -> PackedFloat32Array:
	var grade := DEFAULT_GRADE
	var heights := profile(ground, step * grade, pin)
	while grade < steepest - 0.001 and _deepest(heights, ground) > MAX_CUT:
		grade = minf(grade + 0.01, steepest)
		heights = profile(ground, step * grade, pin)
	return heights


## A road's heights over `ground` (samples a step apart): the ground eased over
## about 30 m, then held to `rise` per step either way, and eased again. A
## `pin` (not NAN) fixes the first height, and the road leaves it level.
static func profile(ground: PackedFloat32Array, rise: float, pin: float) -> PackedFloat32Array:
	var y := _ease(ground, 7)
	var pinned := not is_nan(pin)
	if pinned:
		y[0] = pin
	y = _hold_grade(y, rise, pinned)
	y = _ease(y, 3)
	if pinned:
		# Leave the lot (or junction) level, easing into the climb over ~10 m.
		for i in mini(6, y.size()):
			y[i] = lerpf(pin, y[i], smoothstep(0.0, 5.0, float(i)))
	return _hold_grade(y, rise, pinned)


## Ease a line pinned at both ends to no steeper than `steepest` where it can;
## returns how much too steep it still is (0 when it fits).
static func limit_pinned_slope(g: PackedVector3Array, steepest: float) -> float:
	var lim := PackedFloat32Array([0.0])  # lim[i]: most rise from i - 1 to i
	for i in range(1, g.size()):
		lim.append(Vector2(g[i].x - g[i - 1].x, g[i].z - g[i - 1].z).length() * steepest)
	var worst := 0.0
	var last := g.size() - 1
	for pass_i in 6:
		for i in range(1, last):
			g[i].y = clampf(g[i].y, g[i - 1].y - lim[i], g[i - 1].y + lim[i])
		for i in range(last - 1, 0, -1):
			g[i].y = clampf(g[i].y, g[i + 1].y - lim[i + 1], g[i + 1].y + lim[i + 1])
		worst = 0.0
		for i in range(1, g.size()):
			worst = maxf(worst, absf(g[i].y - g[i - 1].y) - lim[i])
		if worst <= 0.0005:
			return 0.0
	return worst


static func _deepest(y: PackedFloat32Array, ground: PackedFloat32Array) -> float:
	var most := 0.0
	for i in y.size():
		most = maxf(most, absf(y[i] - ground[i]))
	return most


## Moving average over `r` samples either side, the end samples standing in for
## those past the ends (so a free end levels out rather than kinks).
static func _ease(v: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var out := v.duplicate()
	var last := v.size() - 1
	for i in v.size():
		var sum := 0.0
		for j in range(i - r, i + r + 1):
			sum += v[clampi(j, 0, last)]
		out[i] = sum / (2 * r + 1)
	return out


## Clamps each step's rise to `rise`: forward, back (leaving a pinned start), and
## forward again.
static func _hold_grade(y: PackedFloat32Array, rise: float, pinned: bool) -> PackedFloat32Array:
	for i in range(1, y.size()):
		y[i] = clampf(y[i], y[i - 1] - rise, y[i - 1] + rise)
	for i in range(y.size() - 2, 0 if pinned else -1, -1):
		y[i] = clampf(y[i], y[i + 1] - rise, y[i + 1] + rise)
	for i in range(1, y.size()):
		y[i] = clampf(y[i], y[i - 1] - rise, y[i - 1] + rise)
	return y


## Pin the ends before distributing the remaining climb over the feeder.
static func grade_approach(g: PackedVector3Array, limit: float) -> void:
	var h0 := g[0].y
	var h1 := g[-1].y
	var run := RoadGeometry.length_of(g)
	var shelf := minf(16.0, maxf(0., (run - absf(h1 - h0) / .13) * .5))
	if run <= 2. * shelf:
		return
	var d := 0.
	var raw := g.duplicate()
	for k in g.size():
		if k > 0:
			d += raw[k].distance_to(raw[k - 1])
		g[k].y = lerpf(h0, h1, clampf((d - shelf) / (run - 2. * shelf), 0., 1.))
	RoadGrading.limit_pinned_slope(g, limit)
