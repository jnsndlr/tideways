class_name ModelMeshCache
extends RefCounted
## Shared immutable model geometry, keyed by family, appearance and variant.

static var _meshes: Dictionary[String, ArrayMesh] = {}


static func get_or_build(key: String, build: Callable) -> ArrayMesh:
	if not _meshes.has(key):
		_meshes[key] = build.call()
	return _meshes[key]


static func has_mesh(key: String) -> bool:
	return _meshes.has(key)


static func store(key: String, mesh: ArrayMesh) -> void:
	_meshes[key] = mesh


static func entry_count() -> int:
	return _meshes.size()
