extends WorldSession
## A generated region. Each scene takes its seed on entry.


func _ready() -> void:
	SessionDiagnostics.attach(self)
	await start_generated(RegionEntryState.take_sandbox_seed(Scenes.launch_options.values))


## The HUD's opening toast: [title, body].
func intro(islands: int) -> Array[String]:
	return [
		"PROCEDURAL ARCHIPELAGO",
		(
			"Map seed %d · %d islands · %d routes.\nPress G for a new map."
			% [map.map_seed, islands, map.routes.size()]
		)
	]


func regenerate() -> void:
	Engine.time_scale = 1.0
	RegionEntryState.prepare_sandbox(RegionEntryState.roll_sandbox_seed())
	get_tree().reload_current_scene()
