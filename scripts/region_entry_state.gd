class_name RegionEntryState
extends RefCounted
## Inputs kept between scene instances. Worker and live-world state belongs to WorldSession.

## Only companies opened from the player menu automatically write the player slot.
static var player_company := false
static var layout: MapLayout
static var unsaved := false
static var scenario_path := ""
static var editor_restore := {}
static var unlimited_cash := false
static var company_name := ""
static var pending_save: Dictionary = {}
static var load_error := ""

## Supplied for one upcoming generated world. A null value also lets explicit seed 0 work.
static var _next_sandbox_seed: Variant


static func prepare_sandbox(seed_value: int) -> void:
	_next_sandbox_seed = seed_value


static func roll_sandbox_seed() -> int:
	return randi_range(1, 99999)


static func take_sandbox_seed(options: Dictionary[String, String]) -> int:
	if _next_sandbox_seed != null:
		var chosen := int(_next_sandbox_seed)
		_next_sandbox_seed = null
		return chosen
	return int(options["seed"]) if options.has("seed") else roll_sandbox_seed()
