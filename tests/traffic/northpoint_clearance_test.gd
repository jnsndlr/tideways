extends SceneTree
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Roof = preload("res://scripts/map/terminal_apron.gd")
var apron: Roof
var margins := {}
var posts := INF
var worst := INF
var height := INF
var where := ""
var runs := 0
var current := ""


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var region := MapGenerator.new().generate(123)
	var frame := Node3D.new()
	root.add_child(frame)
	for t in region.dock_towns():
		if t.name != "Northpoint":
			continue
		var plan := Plan.new()
		plan.build_for_town(t)
		apron = plan.apron
		for m in plan.movements:
			for cab in VehicleSpec.TRACTORS:
				for tow in VehicleSpec.TRAILERS:
					var car := Vehicle.new()
					car.setup(VehicleSpec.from_parts(true, cab, tow), Node3D.new(), Node3D.new())
					frame.add_child(car)
					var path := m.line.duplicate()
					var h := (path[1] - path[0]).normalized()
					car.position = path[0] - h * 38
					car.rotation.y = atan2(h.x, h.z)
					car.straighten()
					path.append(path[-1] + (path[-1] - path[-2]).normalized() * 38)
					car.drive(path)
					current = "%s %s %s %s" % [m.street, m.booth, cab, tow]
					while not car.path.is_empty():
						car.advance_service(1.0 / 120)
						check(plan.square_frame * car.transform, VehicleData.VARIANTS[cab].size)
						check(
							plan.square_frame * car.trailer_xform(), VehicleData.VARIANTS[tow].size
						)
					car.free()
					runs += 1
			print("MOVEMENT ", m.street, " ", m.booth, " ", worst, " ", height, " ", where)
	print("MARGINS ", margins, " posts ", posts)
	frame.free()
	print("RIGS ", runs, " pavement ", worst, " height ", height, " ", where)
	var passed := runs == 480 and worst >= .5 and height >= 0 and posts >= .25
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func check(pose: Transform3D, size: Vector3) -> void:
	var c := pose.origin
	if c.z + size.length() * .5 < 7 or c.z - size.length() * .5 > 26:
		return
	var x := pose.basis.x * size.x * .5
	var z := pose.basis.z * size.z * .5
	for side in apron.posts:
		var delta := Vector3(side - c.x, 0, apron.canopy - c.z)
		var separation := -INF
		for axis: Vector3 in [pose.basis.x, pose.basis.z, Vector3.RIGHT, Vector3.BACK]:
			var extent := (
				absf(axis.dot(x))
				+ absf(axis.dot(z))
				+ Roof.FOOT * .5 * (absf(axis.x) + absf(axis.z))
			)
			separation = maxf(separation, absf(axis.dot(delta)) - extent)
		posts = minf(posts, separation)
	var prev := c - x + z
	for pt: Vector3 in [c - x - z, c + x - z, c + x + z, c - x + z]:
		var lo := minf(prev.z, pt.z)
		var hi := maxf(prev.z, pt.z)
		if hi >= 20.2 and lo <= 27.5:
			height = minf(height, Roof.LOWEST - size.y - maxf(pt.y, prev.y))
		for i in range(1, apron.rows.size()):
			var a: Vector3 = apron.rows[i - 1]
			var b: Vector3 = apron.rows[i]
			if b[0] < 7 or lo > b[0] or hi < a[0]:
				continue
			for d: float in [maxf(lo, maxf(a[0], 7)), minf(hi, b[0])]:
				if d < 7 or d > hi:
					continue
				var v := remap(d, prev.z, pt.z, prev.x, pt.x) if prev.z != pt.z else pt.x
				var margin := minf(
					v - remap(d, a[0], b[0], a[1], b[1]), remap(d, a[0], b[0], a[2], b[2]) - v
				)
				margins[i] = minf(margins.get(i, INF), margin)
				if margin < worst:
					worst = margin
					where = current + " " + str(Vector2(v, d))
		prev = pt
