extends "res://tests/rule_test_case.gd"

## Hull-only queries keep their ordered blockers, including at strip boundaries.
## A path-following vessel must still see conflicts beyond its immediate hull.


class Track:
	extends Vessel
	var origin := Vector2.ZERO
	var direction := Vector2.RIGHT
	var farthest_sample := 0.0
	var moving := true
	var waiting_queries := 0

	func waiting_on() -> Array[Vessel]:
		waiting_queries += 1
		return super()

	func pos2() -> Vector2:
		return origin

	func heading2() -> Vector2:
		return direction

	func ahead(distance: float) -> Vector2:
		farthest_sample = maxf(farthest_sample, distance)
		return origin + direction * distance

	func path_left() -> float:
		return 1000.0

	func wants_to_move() -> bool:
		return moving

	func self_look() -> float:
		return 50.0

	func shown_look() -> float:
		return minf(100.0, clear)


class StraightTrack:
	extends Track
	var advertised := 100.0

	func shown_look() -> float:
		return advertised

	func straight_prediction_direction() -> Vector2:
		return direction


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var follower := Track.new()
	var crossing := Track.new()
	var peer := Track.new()
	var clearance := MarineClearance.new()
	var boats: Array[Vessel] = [follower, crossing, peer]
	# Exercise both signs and a path whose hull straddles a boundary.
	for x: float in [110, -110, 255, -257]:
		follower.direction = Vector2.DOWN
		follower.origin = Vector2(x, 0)
		follower.free_nav = true
		crossing.direction = Vector2.RIGHT
		crossing.origin = Vector2(x + 19, 25)
		crossing.half_seg = 18.0
		peer.direction = crossing.direction
		peer.origin = crossing.origin
		peer.half_seg = crossing.half_seg
		boats.assign([follower, crossing, peer])
		clearance.update(boats, 1.0 / 30.0)
		var distance := follower.clear
		check(follower.blocker == crossing and is_finite(distance), "current long hull intersects")
		boats.assign([follower, peer, crossing])
		clearance.update(boats, 1.0 / 30.0)
		check(
			follower.blocker == peer and distance == follower.clear,
			"first tied blocker in input order"
		)
	boats.assign([follower, crossing])
	follower.origin = Vector2(235, 0)
	follower.free_nav = false
	crossing.origin = Vector2(325, 28)
	crossing.direction = Vector2.LEFT
	crossing.half_seg = 3.0
	crossing.rank = 2
	clearance.update(boats, 1.0 / 30.0)
	check(
		follower.blocker == crossing and is_finite(follower.clear) and not follower.blocked_by_hull,
		"shown path crosses a strip"
	)
	var saved_origin := crossing.origin
	crossing.origin = Vector2(2000, 2000)
	crossing.waiting_queries = 0
	clearance.update(boats, 1.0 / 30.0)
	check(crossing.waiting_queries == 0, "disjoint tracks need no wait-chain traversal")
	crossing.origin = saved_origin
	follower.yielding.go_t = 3.0
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == null and is_inf(follower.clear), "stuck breaker ignores future paths")
	follower.yielding.go_t = 0.0
	follower.direction = Vector2.RIGHT
	follower.speed = 6.0
	follower.cruise = 6.0
	crossing.origin = follower.origin + Vector2(150, -150)
	crossing.direction = Vector2.DOWN
	crossing.speed = 6.0
	crossing.cruise = 6.0
	clearance.update(boats, 1.0 / 30.0)
	check(
		is_equal_approx(follower.cpa_cap, 2.7) and is_inf(follower.clear),
		"CPA beyond both immediate paths"
	)
	# Process the higher-ranked vessel first. Its old clearance bounds the path
	# it advertises even though its own clearance is reset earlier in this tick.
	boats.assign([crossing, follower])
	follower.free_nav = true
	crossing.farthest_sample = 0.0
	crossing.clear = 78.0
	clearance.update(boats, 1.0 / 30.0)
	check(crossing.farthest_sample == 50.0, "no advertised samples without a path follower")
	follower.free_nav = false
	crossing.farthest_sample = 0.0
	crossing.clear = 78.0
	clearance.update(boats, 1.0 / 30.0)
	check(crossing.farthest_sample == 78.0, "use the advertised distance from before the reset")
	# A stationary hull can cross a cell edge. Its endpoints and bucket must
	# follow changes of heading and berth on the next update.
	follower.free_nav = true
	follower.origin = Vector2(62, 0)
	follower.direction = Vector2.DOWN
	crossing.origin = Vector2(82, 25)
	crossing.direction = Vector2.RIGHT
	crossing.half_seg = 22
	crossing.moving = false
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == crossing and follower.blocked_by_hull, "stationary bow spans cells")
	crossing.direction = Vector2.DOWN
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == null, "turning the stationary hull opens the path")
	crossing.origin = Vector2(62, 35)
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == crossing, "stationary hull at its new berth blocks the path")
	# The same scratch slot now belongs to a different stationary vessel.
	crossing.moving = true
	crossing.origin = Vector2(500, 500)
	peer.moving = false
	peer.origin = Vector2(500, 0)
	boats.assign([follower, peer, crossing])
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == null, "reassigned stationary slot drops the old hull")
	peer.origin = Vector2(62, 25)
	clearance.update(boats, 1.0 / 30.0)
	check(follower.blocker == peer, "reassigned stationary slot identifies the current blocker")
	for boat in [follower, crossing, peer]:
		boat.free()
	check_straight_clearance()
	check_fast_ferry_turn()
	check_ferry_yield_timer()
	finish()


## A player-controlled ferry redirects across a fast motor vessel's approach,
## then away. The native candidate list must follow the new plotted course immediately.
func check_fast_ferry_turn() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var ferry := Ferry.new()
	var craft := Track.new()
	world.add_child(ferry)
	world.add_child(craft)
	ferry.set_physics_process(false)
	ferry.free_sail = true
	ferry.state = FerryVoyage.State.SAILING
	ferry.speed = 20
	ferry.cruise = 20
	ferry.rank = 10
	ferry.position = Vector3(100, 0, -100)
	craft.speed = 20
	craft.cruise = 20
	craft.direction = Vector2.RIGHT
	var boats: Array[Vessel] = [ferry, craft]
	var indexed := MarineClearance.new()
	var index := VesselNeighborhood.new(world)
	for boat in boats:
		index.add(boat)
	for course in [Vector2.DOWN, Vector2.UP, Vector2.DOWN]:
		ferry.free_course.path = PackedVector2Array([ferry.pos2(), ferry.pos2() + course * 600])
		var reference := MarineClearance.new()
		for boat in boats:
			boat.clear = INF
			boat.blocker = null
		reference.update(boats, 1.0 / 30.0)
		var cap := craft.cpa_cap
		var room := craft.clear
		var blocker := craft.blocker
		for boat in boats:
			boat.clear = INF
			boat.blocker = null
		indexed.update(boats, 1.0 / 30.0, index)
		check(
			craft.cpa_cap == cap and craft.clear == room and craft.blocker == blocker,
			"Fast ferry course change matches the reference right of way"
		)
		check(
			is_finite(cap) == (course == Vector2.DOWN),
			"Crossing the ferry path requires yielding until it turns away"
		)
	world.free()


func check_ferry_yield_timer() -> void:
	var ferry := Ferry.new()
	root.add_child(ferry)
	ferry.set_physics_process(false)
	ferry.free_sail = true
	ferry.state = FerryVoyage.State.SAILING
	ferry.free_course.path = PackedVector2Array([Vector2.ZERO, Vector2.DOWN * 600])
	var boats: Array[Vessel] = [ferry]
	var clearance := MarineClearance.new()
	var service_step := 8.0 / FerryServiceClock.HZ
	for draws_per_tick in [1, 2]:
		ferry.yielding.stuck_t = 0.0
		ferry.yielding.go_t = 0.0
		for tick in range(1, 70):
			ferry.yielding.advance_timer(service_step)
			for draw in draws_per_tick:
				clearance.update(boats, service_step / draws_per_tick)
			check(
				(ferry.yielding.go_t > 0.0) == (tick >= 31 and tick < 69),
				"Ferry override window at tick %d with %d renders" % [tick, draws_per_tick]
			)
	ferry.free()


func check_straight_clearance() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var follower := Track.new()
	var crossing := StraightTrack.new()
	follower.direction = Vector2.DOWN
	crossing.free_nav = true
	crossing.rank = 2
	crossing.direction = Vector2.LEFT
	var boats: Array[Vessel] = [follower, crossing]
	var index := VesselNeighborhood.new(world)
	var clearance := MarineClearance.new()
	for boat in boats:
		world.add_child(boat)
		index.add(boat)
	for x: float in [90, 2000, 500, 90]:
		crossing.advertised = 510.0 if x == 500 else 100.0
		crossing.origin = Vector2(x, 28)
		crossing.farthest_sample = 0.0
		crossing.clear = INF
		clearance.update(boats, 1.0 / 30.0, index)
		if x != 2000:
			check(follower.blocker == crossing, "Advertised path beyond stopping range crosses")
			check(
				crossing.farthest_sample == crossing.advertised, "Sample the full advertised path"
			)
		else:
			check(follower.blocker == null, "Distant vessel is clear")
			if FleetKernel.available:
				check(crossing.farthest_sample == 0, "Distant straight path needs no samples")
	world.free()
