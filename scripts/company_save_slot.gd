class_name CompanySaveSlot
extends RefCounted
## Keep the last company that actually reached its playable world. A separately
## retained initial candidate survives repeated autosaves before the first Continue.

var path: String


func _init(primary: String) -> void:
	path = primary


func _sources() -> Array[String]:
	return [path, path + ".confirmed", path + ".previous", path + ".initial"]


func read_for_continue() -> Dictionary:
	var rejected_primary := {}
	for source in _sources():
		var file := FileAccess.open(source, FileAccess.READ)
		if file == null:
			continue
		var bytes := file.get_buffer(file.get_length())
		var data := SaveGame.decode(bytes.get_string_from_utf8())
		if data.is_empty():
			continue
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		data._digest = hash.finish().hex_encode()
		data._source = source
		if not FileAccess.file_exists(path + ".rejected-" + data._digest):
			return data
		if source == path:
			rejected_primary = data
	# A later build may understand a previously rejected company.
	return rejected_primary


func replace(contents: String) -> Error:
	if FileAccess.file_exists(path):
		var digest := FileAccess.get_sha256(path)
		if digest.is_empty():
			return ERR_FILE_CANT_READ
		var error := OK
		var rejected := path + ".rejected-" + digest
		if SaveGame.read_at(path).is_empty() or FileAccess.file_exists(rejected):
			error = _preserve(path, rejected, digest)
		elif not FileAccess.file_exists(path + ".confirmed"):
			var previous := path + ".previous"
			var initial := path + ".initial"
			if FileAccess.file_exists(previous) and not FileAccess.file_exists(initial):
				error = _preserve(previous, initial)
			if error == OK:
				error = _preserve(path, previous, digest)
		if error != OK:
			return error
	return SavedText.replace(path, contents)


func finish_load(source: String, digest: String, accepted: bool) -> Error:
	# A suspended load must not certify or quarantine a different on-disk save.
	if source not in _sources() or digest.is_empty():
		return ERR_INVALID_PARAMETER
	if not FileAccess.file_exists(source):
		return ERR_FILE_CANT_READ
	return _preserve(
		source, path + ".confirmed" if accepted else path + ".rejected-" + digest, digest
	)


## Copy exact bytes, including malformed text, and verify before the atomic rename.
func _preserve(source: String, target: String, expected := "") -> Error:
	var digest := FileAccess.get_sha256(source)
	if digest.is_empty() or (not expected.is_empty() and digest != expected):
		return ERR_FILE_CANT_READ
	if FileAccess.file_exists(target) and FileAccess.get_sha256(target) == digest:
		return OK
	var temp := "%s.%s.tmp" % [target, ResourceUID.create_id()]
	var err := DirAccess.copy_absolute(source, temp)
	if err == OK and FileAccess.get_sha256(temp) != digest:
		err = ERR_FILE_CANT_WRITE
	if err == OK:
		err = DirAccess.rename_absolute(temp, target)
	if err != OK and FileAccess.file_exists(temp):
		DirAccess.remove_absolute(temp)
	return err
