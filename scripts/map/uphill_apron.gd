extends RefCounted
## Fit the uphill pilot apron in square-local metres. Include the standard
## reader paths when a service change can move a reader across the exit.


static func fit(junction: RefCounted, turns: Array, half_width: float) -> void:
	var rows: Array[Vector3] = []
	var left_extent := 18.05
	var right_exit := false
	for movement in turns:
		var start: Vector3 = junction.square_frame * movement.line[0]
		if movement.booth < 0:
			continue
		if start.x < -20 and start.z < 0:
			left_extent = 19.1
		if start.x > 20 and absf(start.z) < RoadGeometry.HALF_WIDTH:
			right_exit = true
	for i in range(-29, -5):
		var lo := INF
		var hi := -INF
		for movement in turns:
			var mouth: Vector3 = (
				junction.square_frame
				* (movement.line[-1] if movement.booth < 0 else movement.line[0])
			)
			if mouth.x < 0 and i < -13:
				continue
			for point: Vector3 in movement.line:
				var q: Vector3 = junction.square_frame * point
				if absf(q.z - i) < 2.1:
					lo = minf(lo, q.x - RoadGeometry.HALF_WIDTH)
					hi = maxf(hi, q.x + RoadGeometry.HALF_WIDTH)
		if is_finite(lo):
			if i >= -13:
				lo = (
					lerpf(-10., -left_extent, smoothstep(-13., -8., i))
					+ maxf(0, left_extent - 18.35) * smoothstep(-8., -6., i)
				)
			lo = maxf(lo, -.94 * (i + 27.) + 6.9) if i < -21 else lo
			if i < -10:
				var outer := -INF
				for movement in turns:
					if movement.booth >= 0:
						continue
					for point: Vector3 in movement.line:
						var q: Vector3 = junction.square_frame * point
						if absf(q.z - i) < 1.0:
							outer = maxf(outer, q.x)
				if is_finite(outer):
					hi = outer + Layout.EXIT_V + .7
			else:
				hi = lerpf(12., 14.5, smoothstep(-10., -5., i))
			if lo < hi:
				rows.append(Vector3(i, lo, hi))
	for row: Vector3 in junction.apron.rows.slice(2):
		var w := lerpf(19., half_width, smoothstep(-4., junction.depth, row.x))
		var right := lerpf(14.5, 22., smoothstep(-6., -2., row.x))
		if row.x > 2.:
			right = lerpf(22., half_width, smoothstep(2., junction.depth, row.x))
		if right_exit and row.x >= 0.:
			right = lerpf(right, half_width, smoothstep(2., 7., row.x))
		var apron_left := -w
		for movement in turns:
			if movement.booth < 0:
				continue
			var q: Vector3 = junction.square_frame * movement.line[0]
			if q.z > 0 and q.x < 0:
				apron_left = minf(apron_left, q.x - 4. + (1. - smoothstep(0., 8., row.x)) * 15.)
		rows.append(Vector3(row.x, apron_left, right))
	junction.apron.rows = rows
