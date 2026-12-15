extends SceneTree
## Two vessels on rails meeting head-on on the same track must both get past: the
## lower-ranked one sidesteps (it can't win by slowing), and neither hull overlaps.


class OpenWater:
	extends Terrain

	func height_at(_x: float, _z: float) -> float:
		return -30.0


func _initialize() -> void:
	var sim := Simulation.new(Callable())
	sim.map = MapData.new()
	sim.map.half_size = 2400.0
	sim.terrain = OpenWater.new(0, 10.0)
	root.add_child(sim)
	var traffic := MarineTraffic.new()
	traffic.sim = sim
	traffic.rng.seed = 7
	traffic.nav = NavGrid.new(sim.map, sim.terrain)
	var error := await _run(sim, traffic, 700.0)
	if error.is_empty():
		# Already nose to nose and stopped: the jam breaker has to part them.
		error = await _run(sim, traffic, 0.0)
	if error.is_empty():
		error = _retire_formation(sim, traffic)
	sim.free()
	traffic.free()
	if error.is_empty():
		print("TEST PASSED")
	else:
		push_error(error)
	quit(0 if error.is_empty() else 1)


## Head-on along x = 0 from ±700; with `run_up` 0 both start stopped with their
## bows almost touching.
func _run(sim: Simulation, traffic: MarineTraffic, run_up: float) -> String:
	var clear := MarineClearance.new()
	var a := _tug(sim, traffic, Vector2(0, -700), Vector2(0, 700), "A")
	var b := _tug(sim, traffic, Vector2(0, 700), Vector2(0, -700), "B")
	if run_up <= 0.0:
		var meet := 700.0 - a.half_seg - a.hull_radius - 3.0
		a.s = meet
		b.s = meet
		a.speed = 0.0
		b.speed = 0.0
	var vs: Array[Vessel] = [a, b]
	await process_frame
	a._place()
	b._place()
	var dt := 1.0 / 20.0
	var worst := INF
	var error := ""
	for i in 20 * 400:
		clear.update(vs, dt)
		for v: NavalVessel in vs:
			v.advance_marine(dt)
		var gap := (
			MarineClearance.segment_distance(
				a.pos2() - a.heading2() * a.half_seg,
				a.pos2() + a.heading2() * a.half_seg,
				b.pos2() - b.heading2() * b.half_seg,
				b.pos2() + b.heading2() * b.half_seg
			)
			- a.hull_radius
			- b.hull_radius
		)
		worst = minf(worst, gap)
		if a.s > 1300.0 and b.s > 1300.0:
			break
	if a.s <= 1300.0 or b.s <= 1300.0:
		error = "Head-on pair jammed: s = %.0f, %.0f" % [a.s, b.s]
	elif worst < -0.5:
		error = "Hulls overlapped by %.1f m" % -worst
	print("closest gap %.1f m, s = %.0f / %.0f" % [worst, a.s, b.s])
	for v in vs:
		traffic.vessels.erase(v)
		v.queue_free()
	return error


func _tug(sim: Simulation, t: MarineTraffic, from: Vector2, to: Vector2, nm: String) -> NavalVessel:
	var v := NavalVessel.new()
	sim.add_child(v)
	v.setup(t, nm, "tug", NavPath.new(PackedVector2Array([from, to])), 0.0)
	t.register(v, MarineTraffic.RANK_CARGO)
	v._place()
	return v


func _retire_formation(sim: Simulation, traffic: MarineTraffic) -> String:
	var lead := _tug(sim, traffic, Vector2.ZERO, Vector2(0, 1000), "Lead")
	var escort := NavalVessel.new()
	sim.add_child(escort)
	escort.setup(traffic, "Escort", "tug", lead.path, 0.0, lead, Vector2(40, 20))
	traffic.convoy.append_array([lead, escort])
	traffic.register(escort, MarineTraffic.RANK_CARGO)
	lead._leave()
	if not traffic.convoy.is_empty() or traffic.vessels.has(escort):
		return "An escort left its station for the centreline after the convoy departed"
	return ""
