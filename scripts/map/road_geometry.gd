class_name RoadGeometry
extends RefCounted
## Shared dimensions and measurements of town roads, in metres.

const HALF_WIDTH := 5.1


## Horizontal length of a polyline.
static func length_of(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in points.size() - 1:
		total += Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
	return total


## Point on a line `dist` metres in from its start (or end).
static func point_along(pts: PackedVector3Array, from_end: bool, dist: float) -> Vector3:
	var s := 0.0
	for k in pts.size() - 1:
		var a := pts[pts.size() - 1 - k] if from_end else pts[k]
		var b := pts[pts.size() - 2 - k] if from_end else pts[k + 1]
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		if s + seg >= dist:
			return a.lerp(b, (dist - s) / maxf(seg, 0.001))
		s += seg
	return pts[0] if from_end else pts[pts.size() - 1]


## Flat heading out of a line's start (or, with `from_end`, back out of its end),
## taken ~8 m along so a curving street points the way it actually leaves.
static func heading(pts: PackedVector3Array, from_end: bool) -> Vector3:
	var p0 := pts[pts.size() - 1] if from_end else pts[0]
	var p1 := p0
	for i in pts.size():
		p1 = pts[pts.size() - 1 - i] if from_end else pts[i]
		if Vector2(p1.x - p0.x, p1.z - p0.z).length() > 8.0:
			break
	return Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()


## How far out along each arm its street must stop so neighbouring streets' full
## widths clear each other: sharper angles push the mouth further out.
static func junction_reach(arms: Array[Vector3]) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in arms.size():
		var tightest := PI
		for j in arms.size():
			if j != i:
				tightest = minf(tightest, acos(clampf(arms[i].dot(arms[j]), -1.0, 1.0)))
		var need := (
			HALF_WIDTH / tan(maxf(tightest, 0.2) * 0.5) if tightest < PI * 0.5 else HALF_WIDTH
		)
		out.append(clampf(need + 1.0, HALF_WIDTH + 1.0, 30.0))
	return out


## Evenly spaced points along the line, no further apart than `step`, ending on its end.
static func resample(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length())
	var total := cum[cum.size() - 1]
	var n := maxi(1, ceili(total / step))
	var out := PackedVector3Array()
	var j := 0
	for k in n + 1:
		var s := total * k / n
		while j < pts.size() - 2 and cum[j + 1] < s:
			j += 1
		var seg := cum[j + 1] - cum[j]
		out.append(pts[j].lerp(pts[j + 1], (s - cum[j]) / seg if seg > 0.0 else 0.0))
	return out
