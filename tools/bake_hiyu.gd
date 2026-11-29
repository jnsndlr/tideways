extends SceneTree
## godot --headless --path . --script tools/bake_hiyu.gd [-- --check]


func _initialize() -> void:
	var fc := FerryClass.of(2)
	if not fc.hiyu or not FerryNetModel.authored:
		push_error("Baking Hiyu requires the authored hull and deck net.")
		quit(1)
		return
	var live := HiyuMeshes.new()
	live.hull = FerryHullModel.build(fc)
	live.thin_shadow = FerryHullModel.shadow(fc)
	live.net = FerryNetModel.build(fc)
	for path in HiyuMeshes.SOURCES:
		if not FileAccess.file_exists(path):
			push_error("Missing Hiyu source asset: " + path)
			quit(1)
			return
		live.source_hashes.append(FileAccess.get_sha256(path))
	if "--check" in OS.get_cmdline_user_args():
		var saved := HiyuMeshes.current()
		if (
			not saved
			or not _same(live.hull, saved.hull)
			or not _same(live.thin_shadow, saved.thin_shadow)
			or not _same(live.net, saved.net)
		):
			push_error("Hiyu's packaged meshes are stale. Run tools/bake_hiyu.gd.")
			quit(1)
			return
		print("TEST PASSED")
		quit()
		return
	quit(ResourceSaver.save(live, HiyuMeshes.PATH, ResourceSaver.FLAG_COMPRESS))


func _same(a: ArrayMesh, b: ArrayMesh) -> bool:
	if not a or not b:
		return a == b
	if a.get_surface_count() != b.get_surface_count():
		return false
	for i in a.get_surface_count():
		if a.surface_get_arrays(i) != b.surface_get_arrays(i):
			return false
		var ma := a.surface_get_material(i) as ShaderMaterial
		var mb := b.surface_get_material(i) as ShaderMaterial
		if (ma == null) != (mb == null) or (ma and ma.shader != mb.shader):
			return false
	return _same(a.shadow_mesh, b.shadow_mesh)
