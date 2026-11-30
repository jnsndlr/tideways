extends SceneTree


func _initialize() -> void:
	var boat := HelmVessel.new()
	boat.spec = VesselSpec.new()
	var sea := Terrain.new(123, 64 * Terrain.CELL)
	sea.h_grid.resize((sea.n + 1) * (sea.n + 1))
	sea.h_grid.fill(-20.0)
	var valid := boat._deep_water(Vector2.ZERO, sea)
	var another := Terrain.new(123, sea.half_size)
	another.h_grid.resize(sea.h_grid.size())
	another.h_grid.fill(-1.0)
	valid = valid and not boat._deep_water(Vector2.ZERO, another)
	valid = valid and boat._deep_water(Vector2.ZERO, sea)
	sea.level_now(Vector3.ZERO, Vector3.BACK, -8, 8, -8, 8, 0.0, 2.0)
	valid = valid and not boat._deep_water(Vector2.ZERO, sea)
	valid = valid and not boat._deep_water(Vector2.ONE * (sea.half_size - 1.0), sea)
	boat.free()
	if valid:
		print("TEST PASSED")
	else:
		push_error(
			"Deep-water proof must expire on a new chart, an edited seabed, and chart edges."
		)
	quit(0 if valid else 1)
