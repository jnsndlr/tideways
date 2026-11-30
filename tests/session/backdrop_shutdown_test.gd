extends "res://tests/session/world_build_shutdown_test.gd"
## Leave during near-tree assembly, then quit while the distant cards are being attached.


func unfinished_construction(scene: Node, second_load: bool) -> Node:
	var backdrop: Backdrop = scene._building_backdrop
	if backdrop == null:
		return null
	if second_load:
		if (
			backdrop.get_child_count()
			and String(backdrop.get_child(-1).name).begins_with("TreeCards_")
		):
			return backdrop
	elif backdrop.has_node("Mainland") and not backdrop._near_trees.is_empty():
		return backdrop
	return null
