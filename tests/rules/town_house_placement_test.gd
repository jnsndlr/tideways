extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var plan := Rect2(-2, -3, 4, 6)
	var plans: Array[Rect2] = [plan]
	var placement := TownHousePlacement.new(75, plans, RandomNumberGenerator.new())
	var frontage := {"lot_w": 8.0, "lot_d": 2.0, "front": Vector2.ZERO, "facing": Vector2.UP}
	check(placement.choose_fit(frontage) == null, "Skip an unbuildable site")
	frontage.lot_d = 12.0
	check(placement.choose_fit(frontage) != null, "Fit a home on the next frontage")
	check(placement.claim_initial(), "First accepted site fills the opening quota")
	check(not placement.claim_initial() and placement.initial_count == 1, "Reserve later sites")
	check(TownHousePlacement.yard_extent({}, plan, 1.0) == Vector2.ZERO, "Grid lot has no yard")
	frontage.lot_d = 10.0
	check(
		TownHousePlacement.yard_extent(frontage, plan, 1.0) == Vector2.ZERO, "Skip a shallow yard"
	)
	frontage.lot_d = 30.0
	check(
		TownHousePlacement.yard_extent(frontage, plan, 1.0).is_equal_approx(Vector2(3.6, -14.0)),
		"Cap rear yard depth and keep its width within the parcel"
	)
	finish()
