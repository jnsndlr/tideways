extends SaveGame
## Own a disposable slot for the duration of a menu test. Keep the temporary
## directory alive until the last game scene has exited.
var _folder: DirAccess
var _previous: String


func open() -> bool:
	_folder = DirAccess.create_temp("test-company")
	if not _folder:
		return false
	_previous = _path
	_path = _folder.get_current_dir().path_join("company.json")
	return true


func close() -> void:
	_path = _previous
	_folder = null
