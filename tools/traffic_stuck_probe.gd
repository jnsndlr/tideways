extends SceneTree
## Runs the main map fast and reports sailboats and ships that sit still or circle
## while under way. Headless:
##   godot --headless --path . --script tools/traffic_stuck_probe.gd -- [--minutes=40] [--scale=8]
var main: Node
var minutes := 40.0
var scale := 8.0
var t := 0.0
var hist := {}  # vessel -> Array of [t, Vector2, path_len]
var reported := {}
var next_sample := 0.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--minutes="):
			minutes = float(a.substr(10))
		elif a.begins_with("--scale="):
			scale = float(a.substr(8))
	main = load("res://scenes/main_map.tscn").instantiate()
	root.add_child(main)


func _process(delta: float) -> bool:
	Engine.time_scale = scale
	t += delta
	if t > minutes * 60.0:
		print("PROBE done at %.0f s" % t)
		return true
	var session = main.get("session") if main.get("session") else main
	var sim = session.get("sim") if session.get("sim") else null
	if sim == null:
		for c in main.find_children("*", "", true, false):
			if c.get("sim") is Simulation:
				sim = c.get("sim")
				break
	if sim == null or sim.marine == null or t < next_sample:
		return false
	next_sample = t + 5.0
	var shared := 0
	for h in sim.marine.harbour_manoeuvres._lock.keys():
		if sim.marine.harbour_manoeuvres._holders(h).size() > 1:
			shared += 1
	if shared > 0:
		print("SHARED t=%.0f marinas=%d" % [t, shared])
	if int(t / 120.0) != int((t - 5.0) / 120.0):
		var mt: MarineTraffic = sim.marine
		for h in mt.harbour_manoeuvres._queue.keys():
			var q: Array = mt.harbour_manoeuvres._queue[h]
			if q.is_empty():
				continue
			var hold := mt.harbour_manoeuvres.lock_holder(h)
			var names := []
			for w in q:
				names.append(
					(
						"%s(%s)" % [w.vessel_name, w.status_text()]
						if is_instance_valid(w)
						else "<freed>"
					)
				)
			print(
				(
					"QUEUE t=%.0f %s lock=%s | %s"
					% [
						t,
						h.get("island"),
						("%s [%s]" % [hold.vessel_name, hold.status_text()]) if hold else "-",
						", ".join(names)
					]
				)
			)
	for v in sim.marine.vessels:
		if not is_instance_valid(v) or not (v is Sailboat or v is CargoShip or v is MotorYacht):
			continue
		if (
			v.resting()
			or (v is MarinaBoat and v._moored())
			or v.status_text().begins_with("At anchor")
		):
			hist.erase(v)
			continue
		var h: Array = hist.get(v, [])
		var trav: float = h.back()[2] if not h.is_empty() else 0.0
		if not h.is_empty():
			trav += (h.back()[1] as Vector2).distance_to(v.pos2())
		h.append([t, v.pos2(), trav])
		while h.size() > 1 and t - h[0][0] > 180.0:
			h.pop_front()
		hist[v] = h
		if t - h[0][0] < 170.0:
			continue
		var net: float = (h[0][1] as Vector2).distance_to(v.pos2())
		var moved: float = h.back()[2] - h[0][2]
		var stuck := net < 40.0
		if not stuck:
			continue
		var key := "%s@%d" % [v.vessel_name, int(t / 600.0)]
		if reported.has(key):
			continue
		reported[key] = true
		var extra := ""
		if v is Sailboat:
			extra = (
				"state=%s motoring=%s goals=%d left=%.0f"
				% [
					Sailboat.State.keys()[v.state],
					v.motoring,
					v._goals.size(),
					v.helm.distance_left() if v.helm else -1.0
				]
			)
			if v.path and v.state == Sailboat.State.ARRIVING:
				extra += (
					" leg s=%.0f/%.0f berth=%d slip=%s half_len=%.1f blocker_half_len=%.1f blocker_berth=%d pts=%s"
					% [
						v.s,
						v.path.length,
						v.dest_berth,
						v.dest_berth >= Layout.MARINA_BERTHS,
						v.spec.half_length,
						v.blocker.spec.half_length if is_instance_valid(v.blocker) else 0.0,
						(
							v.blocker.berth
							if is_instance_valid(v.blocker) and v.blocker is MarinaBoat
							else -1
						),
						v.path.pts.slice(-3)
					]
				)
		print(
			(
				(
					"STUCK t=%.0f %s %s at %s net=%.0f moved=%.0f speed=%.1f "
					+ "blocked_by_hull=%s blocker=%s | %s | %s"
				)
				% [
					t,
					v.get_class() if not v.get_script() else v.get_script().get_global_name(),
					v.vessel_name,
					v.pos2().round(),
					net,
					moved,
					v.speed,
					v.blocked_by_hull,
					(
						(
							"%s %s @%s [%s]"
							% [
								v.blocker.get_script().get_global_name(),
								v.blocker.vessel_name,
								v.blocker.pos2().round(),
								v.blocker.status_text()
							]
						)
						if is_instance_valid(v.blocker)
						else "-"
					),
					v.status_text(),
					extra
				]
			)
		)
	return false
