extends "res://tests/rule_test_case.gd"
## A failed editor bake must leave both the previous file and the pending refresh usable.


class InterruptedCache:
	extends TownLotCache
	var writes := 0

	func _write(path: String, entries: Dictionary) -> Error:
		writes += 1
		if writes <= 2:
			# Simulate a reported write failure, then a short write noticed only on readback.
			var err := super(path, {})
			return ERR_FILE_CANT_WRITE if writes == 1 else err
		return super(path, entries)


func _initialize() -> void:
	var folder := DirAccess.create_temp("town-lot-cache")
	var path := folder.get_current_dir().path_join("towns.bin")
	var terrain := Terrain.new(123, 300.0)
	terrain.h_grid.resize(terrain.e_grid.size())
	terrain.h_grid.fill(10.0)
	var plan := StreetPlan.new()
	plan.nodes = PackedVector3Array([Vector3(-100, 10, 0), Vector3(100, 10, 0)])
	plan.edges.append({"a": 0, "b": 1, "pts": plan.nodes, "zone": StreetPlan.Zone.MIDDLE})
	var original := TownLotCache.new(path)
	var first := original.lots_for(plan, terrain, Vector3.ZERO)
	check(not first.lots.is_empty() and original.save() == OK, "Write the original bake")
	var previous := FileAccess.get_sha256(path)
	check(not previous.is_empty(), "The original file exists")

	var refresh := InterruptedCache.new(path)
	var square := plan.nodes[1]
	var fresh := refresh.lots_for(plan, terrain, square)
	check(fresh.lots != first.lots, "Moving the square changes lot order")
	for attempt in 2:
		check(
			refresh.save() == ERR_FILE_CANT_WRITE,
			"Reject incomplete output on attempt %d" % (attempt + 1)
		)
		check(FileAccess.get_sha256(path) == previous, "Keep every byte of the previous cache")
		check(folder.get_files() == PackedStringArray(["towns.bin"]), "Clean up failed staging")
	check(refresh.save() == OK and refresh.writes == 3, "Retry without regenerating lots")
	check(FileAccess.get_sha256(path) != previous, "Publish the refreshed cache")
	check(refresh.save() == OK and refresh.writes == 3, "A successful retry clears pending work")

	var reopened := InterruptedCache.new(path)
	var hit := reopened.lots_for(plan, terrain, square)
	check(hit.lots == fresh.lots and hit.block_count == fresh.block_count, "Restore ordered lots")
	check(reopened.save() == OK and reopened.writes == 0, "A cache hit requires no write")

	# Let staging succeed, then make the filesystem refuse the final rename.
	var blocked := folder.get_current_dir().path_join("blocked.bin")
	var retry := TownLotCache.new(blocked)
	retry.lots_for(plan, terrain, square)
	check(DirAccess.make_dir_absolute(blocked) == OK, "Block the destination")
	check(retry.save() != OK, "Report failed replacement")
	check(folder.get_files() == PackedStringArray(["towns.bin"]), "Remove the rejected temporary")
	check(DirAccess.remove_absolute(blocked) == OK, "Unblock the destination")
	check(retry.save() == OK and FileAccess.file_exists(blocked), "Retry failed replacement")
	finish()
