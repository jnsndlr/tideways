extends "res://tests/rule_test_case.gd"


func _check_damaged_bytes(slot: CompanySaveSlot, fixture: String, confirmed: String) -> void:
	var unicode := fixture.replace("Island Ferries", "Fähre ⛴ �")
	var marked := PackedByteArray([0xef, 0xbb, 0xbf])
	marked.append_array(unicode.to_utf8_buffer())
	check(
		SaveGame.decode_bytes(marked).get("company") == "Fähre ⛴ �", "Read Unicode and a UTF-8 BOM"
	)
	var trailing := fixture.to_utf8_buffer()
	trailing.append_array(PackedByteArray([0, 123, 125]))
	var parts := fixture.split("Island Ferries", true, 1)
	var bad_name := parts[0].to_utf8_buffer()
	bad_name.append(0xff)
	bad_name.append_array(parts[1].to_utf8_buffer())
	for bytes: PackedByteArray in [trailing, bad_name]:
		var file := FileAccess.open(slot.path, FileAccess.WRITE)
		file.store_buffer(bytes)
		file.close()
		var digest := FileAccess.get_sha256(slot.path)
		check(SaveGame.read_at(slot.path).is_empty(), "Reject lossy decoding on direct read")
		check(
			slot.read_for_continue().get("_source") == slot.path + ".confirmed",
			"Offer the intact company"
		)
		check(slot.replace(fixture) == OK, "Save again after rejecting damaged bytes")
		check(
			FileAccess.get_sha256(slot.path + ".rejected-" + digest) == digest,
			"Keep original bytes"
		)
		check(FileAccess.get_sha256(slot.path + ".confirmed") == confirmed, "Keep confirmed bytes")


func _initialize() -> void:
	var dir := "user://slot-recovery-%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(dir)
	var path := dir + "/company.json"
	var slot := CompanySaveSlot.new(path)
	var fixture := FileAccess.get_file_as_string(
		"res://tests/fixtures/company/opening-496e79c.json"
	)
	_before_first_continue(dir, fixture)
	check(slot.replace(fixture) == OK, "Create the original company")
	var digest := FileAccess.get_sha256(path)
	var newer: Dictionary = JSON.parse_string(fixture)
	newer.company = "Second company"
	var updated := JSON.stringify(newer, "", true, true)
	check(
		slot.replace(updated) == OK and FileAccess.get_sha256(path + ".previous") == digest,
		"Preserve the previous candidate before the first Continue"
	)
	check(
		(
			slot.finish_load(path, digest, true) != OK
			and not FileAccess.file_exists(path + ".confirmed")
		),
		"A stale load cannot certify a changed slot"
	)
	check(
		slot.finish_load(path + ".previous", digest, true) == OK,
		"A completed historical load certifies its exact bytes"
	)
	newer.snapshot.ledger = {}
	var corrupt := JSON.stringify(newer)
	check(
		slot.replace(corrupt) == OK and slot.read_for_continue().get("_source") == path,
		"Attempt a plausible envelope through the ordinary loader"
	)
	var rejected := FileAccess.get_sha256(path)
	check(
		(
			slot.finish_load(path, rejected, false) == OK
			and slot.read_for_continue().get("_source") == path + ".confirmed"
		),
		"After a semantic failure offer the confirmed company"
	)
	check(
		(
			slot.replace(updated) == OK
			and FileAccess.get_sha256(path + ".rejected-" + rejected) == rejected
		),
		"Saving another company preserves the rejected file"
	)
	var future: Dictionary = JSON.parse_string(fixture)
	future.version = SaveGame.VERSION + 1
	for raw in [JSON.stringify(future), "{truncated"]:
		SavedText.replace(path, raw)
		var before := FileAccess.get_sha256(path)
		check(
			(
				slot.read_for_continue().get("_source") == path + ".confirmed"
				and FileAccess.get_sha256(path) == before
			),
			"Recovery selection preserves the primary bytes"
		)
		check(
			(
				slot.replace(updated) == OK
				and FileAccess.get_sha256(path + ".rejected-" + before) == before
			),
			"Protect unknown and incomplete files on subsequent saves"
		)
	check(
		FileAccess.get_sha256(path + ".confirmed") == digest,
		"Repeated failures cannot replace the last confirmed company"
	)
	DirAccess.remove_absolute(path + ".confirmed")
	DirAccess.remove_absolute(path + ".previous")
	DirAccess.make_dir_absolute(path + ".previous")
	check(
		slot.replace(fixture) != OK and FileAccess.get_file_as_string(path) == updated,
		"A failed backup leaves the current file intact"
	)
	DirAccess.remove_absolute(path + ".previous")
	check(
		slot.finish_load(path, FileAccess.get_sha256(path), true) == OK, "Confirm current company"
	)
	_check_damaged_bytes(slot, fixture, FileAccess.get_sha256(path))
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + file)
	DirAccess.remove_absolute(dir)
	finish()


func _before_first_continue(dir: String, fixture: String) -> void:
	var path := dir + "/fresh.json"
	var slot := CompanySaveSlot.new(path)
	var damaged: Dictionary = JSON.parse_string(fixture)
	damaged.snapshot.ledger = {}
	# Model an older installation with a primary and previous backup only.
	check(SavedText.replace(path + ".previous", fixture) == OK, "Seed original company")
	var original := FileAccess.get_sha256(path + ".previous")
	check(SavedText.replace(path, JSON.stringify(damaged)) == OK, "Seed unreadable company")
	var recent := FileAccess.get_sha256(path)
	damaged.company = "Later autosave"
	var next := JSON.stringify(damaged)
	DirAccess.make_dir_absolute(path + ".initial")
	check(slot.replace(next) != OK, "Report a failed initial backup")
	check(
		(
			FileAccess.get_sha256(path) == recent
			and FileAccess.get_sha256(path + ".previous") == original
		),
		"Failed backup preserves both older candidates"
	)
	DirAccess.remove_absolute(path + ".initial")
	check(slot.replace(next) == OK, "Autosave while the company has never been reopened")
	check(FileAccess.get_sha256(path + ".previous") == recent, "Retain the latest previous slot")
	for source: String in [path, path + ".previous"]:
		var selected := slot.read_for_continue()
		check(selected.get("_source") == source, "Offer most recent candidate first")
		check(slot.finish_load(source, selected.get("_digest", ""), false) == OK, "Record refusal")
	var fallback := slot.read_for_continue()
	check(
		fallback.get("_source") == path + ".initial" and fallback.get("_digest") == original,
		"Two refused autosaves still leave the original company available"
	)
	check(not FileAccess.file_exists(path + ".confirmed"), "Only a completed load can certify")
	check(slot.finish_load(path + ".initial", original, true) == OK, "Confirm recovered company")
	check(FileAccess.get_sha256(path + ".confirmed") == original, "Confirm exact original bytes")
