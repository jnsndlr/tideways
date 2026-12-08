extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var map := MapData.new()
	map.half_size = 600.0
	var sea := Terrain.new(123, map.half_size)
	sea.h_grid.resize((sea.n + 1) * (sea.n + 1))
	sea.h_grid.fill(-20.0)
	var sim := Simulation.new(Callable())
	sim.terrain = sea
	var traffic := MarineTraffic.new()
	traffic.sim = sim
	traffic.nav = NavGrid.new(map, sea)
	var quay := MapData.FishQuay.new()
	var first := FishingBoat.new()
	var second := FishingBoat.new()
	root.add_child(first)
	root.add_child(second)
	first.setup(traffic, "First", VesselTypes.fishing_boats()[0], quay, 0, 0)
	second.setup(traffic, "Second", VesselTypes.fishing_boats()[0], quay, 1, 0)
	check(traffic.harbour_manoeuvres.try_lock(quay, first), "First trawler takes the quay")
	var station := traffic.wait_spot(quay, 1)
	second.position = Vector3(station.x, 0.0, station.y)
	second._start_helm(FishingBoat.State.HOMEWARD)
	second.helm.set_goal(station)
	second._navigate(0.1)
	check(second.waiting_for_berth(), "Second trawler waits for the occupied quay")
	var offshore := Vector2(quay.dir.x, quay.dir.z)
	check(
		(second.helm.goal - station).dot(offshore) > 2.0 * FishingBoat.HOLD_R,
		"The waiting area clears the original inbound station"
	)
	var outside := second.helm.goal
	var channel := traffic.nav.cell(station.lerp(outside, 0.5))
	traffic.nav.small.set_point_solid(channel, true)
	var stopped_at := second.pos2()
	second._start_helm(FishingBoat.State.HOMEWARD)
	second.helm.set_goal(station)
	second._navigate(0.1)
	check(
		second.helm.goal.is_equal_approx(stopped_at),
		"A waiter holds where it is when the offshore path crosses closed water"
	)
	traffic.nav.small.set_point_solid(channel, false)
	traffic.harbour_manoeuvres.unlock(quay, first)
	second._navigate(0.1)
	check(second.state == FishingBoat.State.ARRIVING, "The waiter enters when the lock clears")
	first.free()
	second.free()
	traffic.free()
	sim.free()
	finish()
