extends "res://tests/session/world_build_shutdown_test.gd"
## Return to the menu or quit while the first 3D draw is still being staged.


func unfinished_construction(scene: Node, _second_load: bool) -> Node:
	var backdrop := scene.get_node_or_null("Backdrop") as Backdrop
	if backdrop and not backdrop.visible and not scene.built:
		return backdrop
	return null
