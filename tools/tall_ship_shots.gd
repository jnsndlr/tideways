extends SceneTree
## Shots of the Lady Washington: alongside at her berth, then under way on her
## day sail (time sped up), on the main map.
## godot --path . --resolution 1600x1000 --script tools/tall_ship_shots.gd -- --out=DIR

var main: Node
var frames := 0
var out := "user://"
var ready_at := -1
var shots := 0
var phase := 0
var wait := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	main = load("res://scenes/main_map.tscn").instantiate()
	root.add_child(main)


func _look(at: Vector3, dist: float, pitch: float, yaw: float) -> void:
	main.rig.focus_on(at, dist)
	main.rig.target_pos = at
	main.rig.position = at
	main.rig.distance = dist
	main.rig.target_dist = dist
	main.rig.target_pitch = pitch
	main.rig.pitch = pitch
	main.rig.target_yaw = yaw
	main.rig.yaw = yaw


func _shot(tag: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(
		"%s/tall_ship_%02d_%s.png" % [out, shots, tag]
	)
	shots += 1


func _process(_delta: float) -> bool:
	frames += 1
	if main.get("rig") == null or main.get("sim") == null or main.sim.get("marine") == null:
		return false
	var ship: TallShip = main.sim.marine.tall_ship
	if ready_at < 0:
		ready_at = frames
		print("tall ship: ", ship, " marina ", main.map.tall_ship_marina())
		if ship == null:
			return true
		main.sim.minutes = 9.0 * 60.0
	if frames - ready_at < 60:
		return false
	var m: MapData.Marina = ship.marina
	var yaw := atan2(m.dir.x, m.dir.z) + 0.8
	match phase:
		0:
			wait += 1
			if wait == 1:
				_look(ship.global_position, 90.0, 0.45, yaw)
			if wait == 40:
				_shot("berth")
				_look(ship.global_position, 220.0, 0.6, yaw + 0.8)
			if wait == 80:
				_shot("berth_wide")
				main.sim.minutes = 10.05 * 60.0
				Engine.time_scale = 30.0
				phase = 1
				wait = 0
		1:
			wait += 1
			if wait % 300 == 0:
				Engine.time_scale = 1.0
				_look(ship.global_position, 110.0, 0.4, ship.rotation.y + 2.4)
				phase = 2
		2:
			wait += 1
			if wait % 300 == 40:
				print(
					"state ",
					ship.state,
					" ",
					ship.status_text(),
					" at ",
					ship.global_position,
					" hour ",
					main.sim.hour(),
					" berth ",
					ship._berth(),
					" off ",
					ship._off_berth(),
					" left ",
					ship.helm.distance_left() if ship.helm else -1.0,
					" open ",
					main.sim.marine.nav.open_at(ship._off_berth(), false),
					" speed ",
					ship.speed
				)
				_shot("sail_%d" % ship.state)
				if shots >= 7:
					return true
				Engine.time_scale = 30.0
				phase = 1
	return false
