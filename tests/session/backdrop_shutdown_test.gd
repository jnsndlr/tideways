extends "res://tests/session/world_build_shutdown_test.gd"
## Leave during near-tree assembly, then quit while the distant cards are being attached.

var watching := false
var interrupted := false


func unfinished_construction(scene: Node, second_load: bool) -> Node:
	var backdrop: Backdrop = scene._building_backdrop
	if backdrop == null:
		return null
	if second_load:
		if not watching:
			watching = true
			backdrop.child_order_changed.connect(_on_tile.bind(backdrop))
		if (
			backdrop.get_child_count()
			and String(backdrop.get_child(-1).name).begins_with("TreeCards_")
		):
			return backdrop
	elif backdrop.has_node("Mainland") and not backdrop._near_trees.is_empty():
		return backdrop
	return null


## A fast machine can attach every card tile in one frame. Spend the rest
## of this test frame on the first tile so the next budget check suspends
## the real build. The normal shutdown assertion still requires a live tile.
func _on_tile(backdrop: Backdrop) -> void:
	if interrupted or backdrop.get_child_count() == 0:
		return
	if String(backdrop.get_child(-1).name).begins_with("TreeCards_"):
		interrupted = true
		OS.delay_usec(BuildFrameBudget.SLICE_USEC + 1)
