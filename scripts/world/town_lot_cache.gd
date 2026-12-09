class_name TownLotCache
extends RefCounted
## One world build can read packaged town lots. Only the editor refreshes the bake.

var _path: String
var _entries := {}
var _used := {}
var _dirty := false


func _init(path: String) -> void:
	_path = path
	if not path.is_empty() and FileAccess.file_exists(path):
		_entries = _read(path)


func lots_for(plan: StreetPlan, terrain: Terrain, square: Vector3) -> TownLots:
	if _path.is_empty():
		return TownLots.build(plan, terrain, square)
	var result := TownLots.build_cached(plan, terrain, square, _entries)
	var key: String = result[1]
	# Drop obsolete plans when this build needs to refresh the bake.
	_used[key] = _entries[key]
	_dirty = _dirty or result[2]
	return result[0]


func save() -> Error:
	if not _dirty or not OS.has_feature("editor"):
		return OK
	var target := ProjectSettings.globalize_path(_path)
	var err := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if err != OK:
		return err
	var temporary := "%s.%d.%d.tmp" % [target, OS.get_process_id(), ResourceUID.create_id()]
	err = _write(temporary, _used)
	# Compression buffers writes until close. Verify the final file before publishing it.
	if err == OK and _read(temporary) != _used:
		err = ERR_FILE_CANT_WRITE
	if err == OK:
		err = DirAccess.rename_absolute(temporary, target)
	if err == OK:
		_dirty = false
	elif FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return err


func _write(path: String, entries: Dictionary) -> Error:
	var file := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return FileAccess.get_open_error()
	var written := file.store_var(entries)
	file.close()
	return OK if written else ERR_FILE_CANT_WRITE


func _read(path: String) -> Dictionary:
	var file := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if file == null:
		return {}
	var data = file.get_var()
	return data if data is Dictionary else {}
