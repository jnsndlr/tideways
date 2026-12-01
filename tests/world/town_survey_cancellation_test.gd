extends "res://tests/rule_test_case.gd"
## Cancelling the frontage survey must stop town assembly before planning or reserving lots.


class InterruptedTown:
	extends WorldBuilder
	var scanned := false
	var planned := false

	func _is_blocked_off_road(_x: float, _z: float) -> bool:
		scanned = true
		_frames.cancel()
		return true

	func _plan_lot_candidates(_town: MapData.Town) -> Array[Dictionary]:
		planned = true
		return []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scenario := Scenario.load_file("res://maps/opening.json")
	var gen := MapGenerator.new()
	var map := gen.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), scenario.region_plan())
	var builder := InterruptedTown.new(map, gen.terrain)
	builder.root = Node3D.new()
	root.add_child(builder.root)
	builder._frames.start(process_frame)
	await builder._build_towns()
	builder._frames.finish()
	check(builder.scanned and builder._frames.cancelled, "Interrupt the survey of a real town")
	check(not builder.planned, "Cancel before street-plan lots are read or reserved")
	builder.root.free()
	finish()
