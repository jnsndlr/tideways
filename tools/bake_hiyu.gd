extends SceneTree
## godot --headless --path . --script tools/bake_hiyu.gd [-- --check]


func _initialize() -> void:
	var fc := Scenes.launch_options.simulation.hulls.of(2)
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
			or not _same("hull", live.hull, saved.hull)
			or not _same("thin_shadow", live.thin_shadow, saved.thin_shadow)
			or not _same("net", live.net, saved.net)
		):
			push_error("Hiyu's packaged meshes are stale. Run tools/bake_hiyu.gd.")
			quit(1)
			return
		print("TEST PASSED")
		quit()
		return
	quit(ResourceSaver.save(live, HiyuMeshes.PATH, ResourceSaver.FLAG_COMPRESS))


func _same(part: String, a: ArrayMesh, b: ArrayMesh) -> bool:
	if not a or not b:
		return a == b
	if a.get_surface_count() != b.get_surface_count():
		return false
	for i in a.get_surface_count():
		var live := a.surface_get_arrays(i)
		var saved := b.surface_get_arrays(i)
		for channel in live.size():
			if not _same_channel(part, channel, live[channel], saved[channel]):
				return false
		var ma := a.surface_get_material(i) as ShaderMaterial
		var mb := b.surface_get_material(i) as ShaderMaterial
		if (ma == null) != (mb == null) or (ma and ma.shader != mb.shader):
			return false
	return _same(part + "/shadow", a.shadow_mesh, b.shadow_mesh)


func _same_channel(part: String, channel: int, live: Variant, saved: Variant) -> bool:
	if live == saved:
		return true
	if typeof(live) != typeof(saved) or live.size() != saved.size():
		printerr(part, " channel ", channel, " has a different layout")
		return false
	for i in live.size():
		if live[i] == saved[i]:
			continue
		# Imported positions and compressed normal/tangent directions can round
		# differently on different platforms. Indices and other channels stay exact.
		if channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
			if (live[i] as Vector3).distance_to(saved[i]) <= 0.0001:
				continue
		if channel == Mesh.ARRAY_TANGENT and absf(live[i] - saved[i]) <= 0.0001:
			continue
		printerr(part, " channel ", channel, " element ", i, ": ", live[i], " versus ", saved[i])
		return false
	return true
