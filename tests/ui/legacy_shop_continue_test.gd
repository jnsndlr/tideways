extends "res://tests/ui/town_build_continue_test.gd"
## Port Rosario's old shop site disappeared when its streets changed.
## The exact claimant follows the displaced job in save order.

const OPENING := "res://tests/fixtures/company/opening-496e79c.json"
const OLD_SITE := "1/244302/-8506"
const CLOSEST := "1/245154/-9058"
const NEXT_FREE := "1/243927/-6320"
const ELAPSED := 146.89920681858317
const TOWN := "island-1/0"

var _completions := 0


func legacy_slot() -> Dictionary:
	var slot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OPENING))
	var progression: Dictionary = slot.snapshot.progression
	progression.erase("street_layout_version")
	var shop := {
		"id": 2,
		"town": TOWN,
		"island": "island-1",
		"site": OLD_SITE,
		"kind": MapData.TownLot.Kind.COMMERCIAL,
		"milestone": "",
		"duration": 420.0,
		"elapsed": ELAPSED,
		"completed": false,
	}
	var existing := shop.duplicate()
	existing.merge({"id": 3, "site": CLOSEST, "completed": true, "elapsed": 420.0}, true)
	progression.jobs = [shop, existing]
	progression.next_job = 4
	return slot


func run() -> void:
	var folder := DirAccess.create_temp("legacy-shop-continue")
	SaveGame._path = folder.get_current_dir().path_join("company.json")
	root.size = Vector2i(1366, 1024)
	var slot := legacy_slot()
	var passed := SavedText.replace(SaveGame._path, JSON.stringify(slot, "", true, true)) == OK
	node_added.connect(_pause_at_restore)
	for visit in 2:
		if not passed:
			break
		change_scene_to_file(Scenes.MENU)
		await scene_changed
		passed = await enter_game("Continue", Scenes.MAIN_MAP)
		if passed:
			passed = _verify_visit(current_scene, visit)
	change_scene_to_file(Scenes.MENU)
	await scene_changed
	SaveGame._path = SaveGame.PATH
	if passed:
		print("TEST PASSED")
	quit(0 if passed else 1)


func _pause_at_restore(node: Node) -> void:
	if node is WorldSession:
		node.world_ready.connect(func(): node.sim.process_mode = Node.PROCESS_MODE_DISABLED)


func _verify_visit(session: WorldSession, visit: int) -> bool:
	var growth := session.sim.town_growth
	var town := session.sim.map.town_by_key(TOWN)
	var state := growth.state_for_town(town)
	var exact := false
	for existing in growth.completed_builds:
		if existing.id == 3 and existing.town_id == town.id:
			exact = existing.lot.occupied and TownBuildSnapshot._site(existing.lot) == CLOSEST
	if not exact:
		return fail("The exact commercial lot was taken during migration")
	for job in state.active_builds:
		if job.id != 2:
			continue
		if (
			not job.lot.occupied
			or TownBuildSnapshot._site(job.lot) != NEXT_FREE
			or job.kind != MapData.TownLot.Kind.COMMERCIAL
			or job.duration != 420.0
			or not is_equal_approx(job.elapsed, ELAPSED)
		):
			return fail("Continue changed the migrated shop site or progress")
		print("Continue ", visit + 1, " shop ", job.id, " at ", NEXT_FREE, " elapsed ", job.elapsed)
		if visit == 0:
			return session.save_company() == OK or fail("Could not save migrated company")
		var initial := state.built_commercial
		growth.construction_completed.connect(_completed)
		growth.step(job.duration - job.elapsed + 0.01)
		growth.step(0.01)
		if _completions != 1 or state.built_commercial != initial + 1 or job in state.active_builds:
			return fail("Expected exactly one commercial completion")
		return check_finished(session, job, building_transform(job.lot))
	return fail("Continue lost the displaced shop")


func _completed(job: TownGrowth.BuildJob) -> void:
	if job.id == 2:
		_completions += 1
