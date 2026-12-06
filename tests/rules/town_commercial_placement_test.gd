extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var plans: Array[Rect2] = []
	for i in 4:
		plans.append(Rect2(-1, -1, 2, 2))
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	# One regular variant, a grocery, a civic and a city hall.
	var placement := TownCommercialPlacement.new(250, 12, plans, 1, 3, [[2]], rng)
	var grid := {"p": Vector3.ZERO}
	var hall := placement.choose_fit(grid)
	check(hall.variant == 3, "City hall gets first choice")
	# Terrain rejected this site, so ask again without claiming it.
	check(placement.choose_fit(grid).variant == 3, "A rejected site leaves city hall pending")
	check(placement.claim_initial(hall.variant), "City hall starts built")
	var civic := placement.choose_fit(grid)
	check(civic.variant == 2 and placement.claim_initial(civic.variant), "Civic starts built")
	check(placement.initial_count == 0, "Civic buildings do not consume the shop quota")
	grid.zone = StreetPlan.Zone.CORE
	var grocery := placement.choose_fit(grid)
	check(
		grocery.variant == 1 and placement.claim_initial(grocery.variant),
		"First core shop is the grocery"
	)
	for i in 2:
		check(not placement.complete(), "Growth reserve still needs a site")
		var shop := placement.choose_fit(grid)
		check(
			shop.variant == 0 and not placement.claim_initial(shop.variant),
			"Extra shop site is reserved"
		)
	check(
		placement.complete() and placement.initial_count == 1,
		"Stop after one shop and two reserves"
	)
	finish()
