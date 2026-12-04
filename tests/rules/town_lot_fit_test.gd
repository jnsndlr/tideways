extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var plans: Array[Rect2] = [Rect2(-5, -4, 10, 8), Rect2(-1, -3, 4, 6)]
	var lot := {"lot_w": 6.4, "lot_d": 10.0, "front": Vector2(10, 20), "facing": Vector2(0, 1)}
	var fit := TownLotFit.choose(lot, plans, 0, 2, 1.0)
	check(fit != null and fit.variant == 1, "Narrow frontage chooses a fitting fallback")
	if fit:
		check(
			fit.position == Vector3(9, 0, 16),
			"Offset footprint is centred one metre behind the street"
		)
		var pad := TownLotFit.pad(lot, plans[1], fit.scale)
		check(pad.end.y == 3.0, "The graded pad stops at the front of the building")
	lot.lot_w = 10.6
	fit = TownLotFit.choose(lot, plans, 0, 2, 1.0)
	check(
		fit != null and fit.variant == 0 and fit.scale == 1.0,
		"Retain the preferred model when it fits"
	)
	lot.lot_d = 2.0
	check(TownLotFit.choose(lot, plans, 0, 2, 1.0) == null, "Leave undersized lots empty")
	var grid := {"p": Vector3(4, 5, 6)}
	fit = TownLotFit.choose(grid, plans, 1, 2, 0.9)
	check(
		fit.variant == 1 and fit.position == grid.p and fit.scale == 0.9, "Preserve grid placement"
	)
	finish()
