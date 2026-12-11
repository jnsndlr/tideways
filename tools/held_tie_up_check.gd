extends SceneTree
## Sends a loaded ferry by hand straight to a tie-up and checks she lies there
## with everyone held aboard under the caution sign, then returns them.
##   godot --path . --script tools/held_tie_up_check.gd -- --scenario=tie_up_pier --out=DIR

var main: Node
var frames := 0
var out := "user://"
var cam := Camera3D.new()
var f: Ferry
var phase := 0
var t0 := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	main = load("res://scenes/main_map.tscn").instantiate()
	root.add_child(main)
	root.add_child(cam)
	cam.far = 4000


func _process(_d: float) -> bool:
	frames += 1
	if frames < 60 or main.sim == null:
		return false
	if phase == 0:
		for t: Terminal in main.sim.terminals.values():
			if t.town.tie_ups().is_empty():
				continue
			for ferry: Ferry in main.sim.ferries:
				if ferry.state == FerryVoyage.State.SAILING and ferry.destination() == t:
					f = ferry
					break
			if f:
				for k in 6:
					f.passengers_aboard.append({"dest": t.town.id, "variant": k, "fare_paid": 1.0})
				print("order: ", f.order_move(t.town.id, t.town.tie_ups()[0]), " to ", t.town.name)
				Engine.time_scale = 8.0
				phase = 1
				break
		if f == null:
			print("no ferry sailing to a tie-up terminal yet")
		return frames > 3000
	if phase == 1:
		if f.berth == FerryLayUp.Berth.TIED_UP:
			print(
				"tied up, held=",
				f.held_aboard(),
				" pax=",
				f.passengers_aboard.size(),
				" can_sell=",
				f.can_sell()
			)
			Engine.time_scale = 1.0
			phase = 2
			t0 = frames
		elif frames % 300 == 0:
			print("berth=", f.berth, " state=", f.state, " status=", f.status_text())
		return frames > 20000
	if phase == 2:
		var at := f.global_position
		cam.look_at_from_position(at + Vector3(70, 55, 70), at + Vector3(0, 8, 0))
		cam.make_current()
		if frames - t0 == 30 or frames - t0 == 70:
			root.get_viewport().get_texture().get_image().save_png(
				"%s/held_%d.png" % [out, frames - t0]
			)
		if frames - t0 > 80:
			print("return: ", f.order_move(f.here().town.id, f.here().town.slip_index(f.route.id)))
			Engine.time_scale = 8.0
			phase = 3
		return false
	if (
		f.state == FerryVoyage.State.UNLOADING
		or (f.berth == FerryLayUp.Berth.WORKING and f.passengers_aboard.is_empty())
	):
		print(
			"back at working slip: berth=",
			f.berth,
			" state=",
			f.state,
			" pax=",
			f.passengers_aboard.size(),
			" held=",
			f.held_aboard()
		)
		return true
	if frames % 300 == 0:
		print("returning berth=", f.berth, " state=", f.state)
	return frames > 40000
