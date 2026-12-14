extends "res://tests/rule_test_case.gd"
const Plan = preload("res://scripts/map/terminal_junction.gd")
const View = preload("res://scripts/world/northpoint_plaza.gd")


func _initialize() -> void:
	var count := 0
	for depth in [12., 18., 26., 40.]:
		for width in [72., 90., 150.]:
			var a := TerminalLane.new(-8.7)
			var b := TerminalLane.new(8.7)
			var groups := [[a, TerminalLane.new(-15.9)], [b, TerminalLane.new(15.9)]]
			var open_mesh := PackedVector3Array()
			var open_posts := PackedFloat32Array()
			for closed: Array in [[], [a], [b], [a, b], []]:
				var plan := Plan.new()
				plan.build(
					StreetPlan.new(),
					StreetPlan.new(),
					Vector3.ZERO,
					Vector3.BACK * depth,
					Vector3.BACK,
					Plan.service_gates(groups, closed),
					width * .5
				)
				var p := plan.apron
				var mesh := MeshBuilder.new()
				View.build(mesh, GlowBuilder.new(), plan)
				check(
					(
						p.readers
						== (PackedFloat32Array(
							[-15.9 if a in closed else -8.7, 15.9 if b in closed else 8.7]
						))
					),
					"Closed readers excluded"
				)
				check(p.exit == Layout.EXIT_V and p.stop > depth, "Central exit clear")
				check(
					(
						is_equal_approx(p.rows[-1].x, depth)
						and is_equal_approx(p.rows[-1].z, width * .5)
					),
					"Pavement reaches lot"
				)
				check(
					p.posts[0] < p.readers[0] - 2 and p.posts[1] > p.readers[1] + 2,
					"Supports clear lanes"
				)
				check(not mesh.verts.is_empty(), "Built apron")
				if open_mesh.is_empty():
					open_mesh = mesh.verts
					open_posts = p.posts
				else:
					check(p.posts == open_posts, "Stable supports")
					check((open_mesh == mesh.verts) == closed.is_empty(), "Restore reader geometry")
				count += 1
	print("Closure layouts ", count)
	finish()
