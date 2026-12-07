extends SceneTree
## Load every checked-in game, test and tool script so compiler errors in rarely run paths reach CI.


func _initialize() -> void:
	for setting: String in ["unused_variable", "unused_parameter"]:
		if ProjectSettings.get_setting("debug/gdscript/warnings/" + setting) != 2:
			push_error("Expected a compilation error for " + setting)
			quit(1)
			return
	for folder: String in ["res://scripts", "res://tests", "res://tools"]:
		if not _check_folder(folder):
			quit(1)
			return
	print("TEST PASSED")
	quit()


func _check_folder(path: String) -> bool:
	for file in DirAccess.get_files_at(path):
		if file.get_extension() == "gd":
			var script := load(path.path_join(file)) as GDScript
			if not script:
				push_error("Could not compile " + path.path_join(file))
				return false
	for directory in DirAccess.get_directories_at(path):
		if not _check_folder(path.path_join(directory)):
			return false
	return true
