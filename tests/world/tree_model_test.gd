extends "res://tests/rule_test_case.gd"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var authored := not "--classic-trees" in args and ResourceLoader.exists(TreeModel.TREES_GLB)
	var expected_pines := 1
	if authored:
		if "--old-pines" in args:
			expected_pines = 6
		elif "--meshy-pines" in args or not ResourceLoader.exists(TreeModel.LPINE_GLB):
			expected_pines = 4 if ResourceLoader.exists(TreeModel.MPINES_GLB) else 6
		else:
			expected_pines = 4
	for broadleaf: bool in [false, true]:
		var variants := TreeModel.variants(broadleaf)
		var expected := (6 if authored else 1) if broadleaf else expected_pines
		check(variants.size() == expected, "Keep the selected tree family and number of variants")
		for variant: Array in variants:
			var levels := TreeLod.lod_levels(variant)
			check(not levels.is_empty(), "Each tree has a visible detail level")
			var begin := 0.0
			for level: Array in levels:
				var mesh := level[0] as Mesh
				check(
					mesh != null and mesh.get_surface_count() > 0,
					"Every active level draws geometry"
				)
				check(
					is_equal_approx(level[1], begin), "Distance levels join at the same threshold"
				)
				begin = level[2]
			check(is_zero_approx(begin), "The last level is visible to the far clip")
			check(TreeLod.shadow_mesh(variant) != null, "Every tree has shadow geometry")
			if variant[0].has_meta("impostor_base"):
				_check_pine_shadow(variant, levels, "--full-tree-shadows" in args)
			if not authored:
				check(levels.size() == 1, "Classic trees use one mesh at all distances")
				check(
					TreeLod.shadow_mesh(variant) == variant[0],
					"The classic tree casts its own shadow"
				)
	finish()


func _check_pine_shadow(variant: Array, levels: Array, full_shadow: bool) -> void:
	var source: Mesh = variant[0]
	var caster := TreeLod.shadow_mesh(variant)
	if full_shadow:
		check(caster == source, "The reference mode uses the visible pine as its shadow caster")
		return
	check(
		caster.get_faces().size() < source.get_faces().size() / 4.0,
		"The pine shadow uses less than a quarter of the source geometry"
	)
	var bounds := source.get_aabb()
	var shadow := caster.get_aabb()
	check(
		is_equal_approx(shadow.position.y, bounds.position.y), "The shadow starts at the trunk base"
	)
	check(is_equal_approx(shadow.end.y, bounds.end.y), "The shadow reaches the crown")
	for level: Array in levels:
		check(level[0] != caster, "The shadow proxy stays out of visible detail levels")
