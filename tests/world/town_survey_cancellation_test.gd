extends "res://tests/rule_test_case.gd"
## Cancelling the frontage survey must stop town assembly before planning or reserving lots.


class InterruptedTown:
	extends TownGround
	var scanned := false
	var frames := BuildFrameBudget.new()

	func blocked_off_road(_x: float, _z: float) -> bool:
		scanned = true
		frames.cancel()
		return true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scenario := Scenario.load_file("res://maps/opening.json")
	var gen := MapGenerator.new()
	var map := gen.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), scenario.region_plan())
	var ground := InterruptedTown.new(gen.terrain)
	ground.frames.start(process_frame)
	var catalog := TownBuildingCatalog.new()
	await TownOpening.new(ground).prepare(map, catalog, ground.frames)
	ground.frames.finish()
	check(ground.scanned and ground.frames.cancelled, "Interrupt the survey of a real town")
	for town in map.towns:
		check(
			town.town_lots == null and town.growth_lots.is_empty(), "Cancel before lot reservations"
		)
	finish()
