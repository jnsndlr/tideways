extends "res://tests/support/ui_test_driver.gd"
## An active construction project must reopen on the same frontage and finish there.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var folder := DirAccess.create_temp("town-build-continue")
	SaveGame._path = folder.get_current_dir().path_join("company.json")
	root.size = Vector2i(1366, 1024)
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	var passed := await enter_game("New company", Scenes.MAIN_MAP) and await exercise_build()
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	SaveGame._path = SaveGame.PATH
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func project_kind() -> MapData.TownLot.Kind:
	return MapData.TownLot.Kind.COMMERCIAL


func exercise_build() -> bool:
	var session: WorldSession = current_scene
	session.hud.set_speed(0)
	var town := session.sim.map.town_by_key("island-1/0")
	var growth := session.sim.town_growth
	var state := growth.state_for_town(town)
	growth.dev_set_population(town, town.population + 250)
	for job in state.active_builds:
		if job.kind != project_kind():
			continue
		growth.step(job.duration * 0.25)
		var job_id := job.id
		var lot_index := town.growth_lots.find(job.lot)
		var placement := building_transform(job.lot)
		var variant := job.lot.variant
		var street := job.lot.street
		var elapsed := job.elapsed
		var yard := Vector2(job.lot.yard_half, job.lot.yard_back)
		if session.save_company() != OK:
			return fail("Could not save during construction")
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		if not await enter_game("Continue", Scenes.MAIN_MAP):
			return false
		session = current_scene
		session.hud.set_speed(0)
		town = session.sim.map.town_by_key("island-1/0")
		growth = session.sim.town_growth
		for restored in growth.state_for_town(town).active_builds:
			if restored.id != job_id:
				continue
			if (
				town.growth_lots.find(restored.lot) != lot_index
				or restored.kind != project_kind()
				or Vector2(restored.lot.yard_half, restored.lot.yard_back) != yard
				or restored.lot.street != street
				or restored.lot.variant != variant
				or not building_transform(restored.lot).is_equal_approx(placement)
				or absf(restored.elapsed - elapsed) > 2.0
			):
				return fail("Continue changed the lot, building or construction progress")
			growth.step(restored.duration - restored.elapsed + 0.1)
			growth.step(0.1)
			return check_finished(session, restored, placement)
		return fail("Continue lost the active project")
	return fail("The opening town did not queue the requested project")


func building_transform(lot: MapData.TownLot) -> Transform3D:
	return Transform3D(
		Basis(Vector3.UP, lot.yaw).scaled(Vector3.ONE * lot.scale),
		Vector3(lot.pos.x, lot.lot_y, lot.pos.z)
	)


func check_finished(
	session: WorldSession, job: TownGrowth.BuildJob, placement: Transform3D
) -> bool:
	if not session.sim.town_growth.completed_builds.has(job):
		return fail("The restored project never completed")
	var records := 0
	for completed in session.sim.town_growth.completed_builds:
		if completed.id == job.id:
			records += 1
	if records != 1:
		return fail("Expected exactly one completed record for the saved project")
	var meshes := (
		session.builder.house_meshes
		if job.kind == MapData.TownLot.Kind.HOUSE
		else session.builder.shop_meshes
	)
	var matches := 0
	for child in session.get_node("TownConstruction").get_children():
		if (
			child is MeshInstance3D
			and child.mesh == meshes[job.lot.variant]
			and child.transform.is_equal_approx(placement)
		):
			matches += 1
	print(
		(
			"Completed %s variant %d at %s on street %d"
			% [
				MapData.TownLot.Kind.keys()[job.kind],
				job.lot.variant,
				placement.origin,
				job.lot.street
			]
		)
	)
	return matches == 1 or fail("Expected one finished building on the saved lot")
