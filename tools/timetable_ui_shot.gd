extends "res://tools/capture_harness.gd"
## Screenshots of the stop editor's timetable (stage 4), driven as a player would:
## Set times, add sailings, nudge one, then switch her to Economy so a sailing
## turns red. Needs a window (not --headless).
##
##   godot --path . --script tools/timetable_ui_shot.gd -- --out=/tmp


func _initialize() -> void:
	var main := open_region(Scenes.MAIN_MAP, ".")
	await wait_frames(30)
	var hud := main.hud
	var hiyu: Ferry = main.sim.ferries[0]
	hud.select_ferry(hiyu)
	var editor := hud._ferry_panel.open_schedule()
	_press(editor, "Set times")
	for i in 3:
		_press(editor, "Add a sailing")
	await wait_frames(10)
	save_frame("timetable_draft.png")
	_press(editor, "Apply")
	await wait_frames(10)
	save_frame("timetable_panel.png")
	hiyu.set_pace(0)
	editor.open(hiyu)
	await wait_frames(10)
	save_frame("timetable_economy_red.png")
	print("Status: " + hiyu.status_text())
	finish_capture()


func _press(ed: Control, prefix: String) -> void:
	for b: Button in ed.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and b.text.begins_with(prefix):
			b.pressed.emit()
			return
	fail_capture("No enabled button " + prefix)
