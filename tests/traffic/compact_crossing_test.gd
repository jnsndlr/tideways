extends SceneTree
const Plan = preload("res://scripts/map/terminal_junction.gd")
const Samples = preload("res://tests/traffic/vehicle_contact_samples.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	seed(123)
	var tested := 0
	var failed := 0
	var region := MapGenerator.new().generate(123)
	for t in region.dock_towns():
		if t.name != "Bramble Bay":
			continue
		for spacing in [8.7, 15.9]:
			var plan := Plan.new()
			plan.build(
				t.street_plan,
				StreetJunctionPlan.for_town(t),
				t.road_main_a[-1],
				t.road_main_a[0],
				t.dock_dir,
				PackedFloat32Array([-spacing, spacing])
			)
			var frame := Node3D.new()
			root.add_child(frame)
			for m in plan.movements:
				if m.booth < 0:
					continue
				for exit in plan.movements:
					if exit.booth != -1:
						continue
					for delay in [0.0, .45, 1.0, 1.35, 1.6, 1.96, 2.4, 3.1]:
						var traffic := RoadTraffic.new()
						t.plaza = plan
						var car := VehicleFactory.from_parts(
							true, "tractor_classic", 1, "trailer_carhauler", 1
						)
						var out := VehicleFactory.from_parts(false, "sedan_modern", 3)
						for v: Vehicle in [car, out]:
							frame.add_child(v)
							v.road_traffic = traffic
						var path := m.line.duplicate()
						var h: Vector3 = (path[1] - path[0]).normalized()
						car.position = path[0] - h * 38
						car.rotation.y = atan2(h.x, h.z)
						car.straighten()
						for j in range(1, 15):
							path.append(m.line[-1] + t.dock_dir * j)
						path.append(path[-1] + t.dock_dir * 33)
						car.drive(path)
						car.approach(t)
						car.entering_lot = true
						out.position = t.road_main_a[-1] + t.dock_dir * 52 + t.lateral() * 2.4
						out.rotation.y = atan2(-t.dock_dir.x, -t.dock_dir.z)
						var road := exit.line.duplicate()
						road.append(road[-1] + (road[-1] - road[-2]).normalized() * 160)
						out.drive(road, out.finish_road_exit, delay)
						out.approach(t)
						var hits := 0
						var waits := Vector2i.ZERO
						for i in 2100:
							var a := car.position
							var b := out.position
							car.advance_service(.005)
							out.advance_service(.005)
							if car.position == a and not car.path.is_empty():
								waits.x += 1
							if out.position == b and i * .005 > delay:
								waits.y += 1
							if Samples.surfaces_intersect(car, out):
								hits += 1
								break
						print(
							"PAIR ",
							m.booth,
							" ",
							delay,
							" ",
							hits,
							" ",
							waits,
							" ",
							car.path.size(),
							" ",
							out.path.size()
						)
						tested += 1
						if (
							hits
							or not car.path.is_empty()
							or out.path.size() > 1
							or (delay == 0 and waits.x == 0)
							or (delay == 1.96 and waits.y == 0)
						):
							push_error(
								(
									"Crossing failed at spacing %s gate %s delay %s"
									% [spacing, m.booth, delay]
								)
							)
							failed += 1
						car.free()
						out.free()
			frame.free()
	if tested != 32:
		push_error("Missing crossing cases")
	var passed := tested == 32 and failed == 0
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)
