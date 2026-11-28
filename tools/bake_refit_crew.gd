extends SceneTree
## Bake the animated rig and its vertex colours after changing the workboat models.
## Run with a renderer so the skiff palette texture can be sampled.
## godot --path . --script tools/bake_refit_crew.gd

const PUSHER_GLB := "res://assets/models/pusher_mid.glb"
const SCOW_GLB := "res://assets/models/barge_construction_mid.glb"
const SKIFF_GLB := "res://assets/models/work_skiff_mid.glb"
const SLING_COLOR := Color("c95738")
var rig := SlipRefitCrew.new()


func _initialize() -> void:
	rig._tow = Node3D.new()
	rig._scow = Node3D.new()
	rig._slew = Node3D.new()
	rig._skiff = Node3D.new()
	rig._sling = MeshInstance3D.new()
	rig.add_child(rig._tow)
	# Both are painted in vertex colours, which the shared material shows as modelled.
	var mb := MeshBuilder.new()
	Models._append_part(mb, ModelParts.baked(PUSHER_GLB), Transform3D.IDENTITY)
	rig._tow.add_child(_mesh(mb))
	rig._scow.position = Vector3(0, 0, SlipRefitCrew.TOW_GAP)
	rig._tow.add_child(rig._scow)
	_build_scow()
	# The tow's wake runs from the pusher's stern to the scow's bow.
	var aft := 0.0
	for p in ModelParts.baked(PUSHER_GLB).verts:
		aft = minf(aft, p.z)
	var bow := SlipRefitCrew.TOW_GAP + 12.0
	rig._tow_mid = (aft + bow) * 0.5
	rig._tow_aft = aft
	_build_skiff()
	rig.add_child(rig._skiff)
	rig._tow.name = "Tow"
	rig._scow.name = "Scow"
	rig._slew.name = "Crane"
	rig._lines.name = "HoistLines"
	rig._hook.name = "Hook"
	rig._hook.get_parent().name = "Boom"
	rig._straps.name = "Straps"
	rig._sling.name = "Sling"
	rig._skiff.name = "Skiff"
	for i in rig._piles.size():
		rig._piles[i].name = "Pile%d" % (i + 1)
	for i in rig._outboards.size():
		rig._outboards[i].name = "Motor%d" % (i + 1)
	rig.visible = false
	rig.name = "SlipRefitCrew"
	for node in rig.find_children("*", "", true, false):
		node.owner = rig
	var scene := PackedScene.new()
	var error := scene.pack(rig)
	if error == OK:
		error = ResourceSaver.save(scene, SlipRefitCrew.SCENE, ResourceSaver.FLAG_COMPRESS)
	rig.free()
	print("Refit rig bake: ", error_string(error))
	quit(error)


func _mesh(mb: MeshBuilder) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mb.commit()
	return m


func _part(parts: Dictionary, key: String, parent: Node3D, xf := Transform3D.IDENTITY) -> Node3D:
	var node := Node3D.new()
	node.transform = xf
	node.add_child(_mesh(parts[key]))
	parent.add_child(node)
	return node


## The scow as a tree of moving parts: hull and deck fixed, the crane's upper works
## slewing with the boom, the hoist lines and hook block, the five piles and their straps.
func _build_scow() -> void:
	var parts := ModelParts.library(SCOW_GLB)
	var root := (load(SCOW_GLB) as PackedScene).instantiate()
	var node := func(n: String) -> Node3D: return root.find_child(n, true, false)
	var fixed := MeshBuilder.new()
	Models._append_part(fixed, parts["steelscow"], Transform3D.IDENTITY)
	Models._append_part(
		fixed,
		parts["workdeckandstores"],
		ModelParts.relative_xform(node.call("Work deck and stores"), root)
	)
	rig._scow.add_child(_mesh(fixed))
	var slew: Node3D = node.call("CraneSlew")
	rig._slew.transform = ModelParts.relative_xform(slew, root)
	rig._slew_rest = slew.rotation.y
	rig._slew_pos = rig._slew.position
	rig._scow.add_child(rig._slew)
	rig._slew.add_child(_mesh(parts["craneslew"]))
	var boom: Node3D = node.call("Boom and running gear")
	var boom_node := _part(parts, "boomandrunninggear", rig._slew, boom.transform)
	var lines: Node3D = node.call("HoistLines")
	var hook: Node3D = node.call("HookBlock")
	rig._lines = _part(parts, "hoistlines", boom_node, lines.transform)
	rig._hook = _part(parts, "hookblock", boom_node, hook.transform)
	rig._slew_y = rig._slew_pos.y + boom.position.y
	rig._reach = hook.position.z
	rig._sheave = lines.position.y
	rig._hook_rest = hook.position.y
	for i in 5:
		var pile: MeshInstance3D = node.call("Pile%d" % (i + 1))
		var xf := ModelParts.relative_xform(pile, root)
		rig._pile_rest.append(xf)
		rig._pile_half.append(pile.mesh.get_aabb().size.z * 0.5)
		rig._piles.append(_part(parts, "pile%d" % (i + 1), rig._scow, xf))
	rig._straps = _part(
		parts, "pilestraps", rig._scow, ModelParts.relative_xform(node.call("PileStraps"), root)
	)
	root.free()
	var sling := MeshBuilder.new()
	sling.box(Vector3(0, -0.5, 0), Vector3(0.07, 1.0, 0.07), SLING_COLOR)
	rig._sling.mesh = sling.commit()
	rig._scow.add_child(rig._sling)


## The skiff is painted from a palette texture; read it into vertex colours so she
## takes the same lighting as the rest of the fleet.
func _build_skiff() -> void:
	var root := (load(SKIFF_GLB) as PackedScene).instantiate()
	var hull := MeshBuilder.new()
	var motors := {}
	for n: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var motor: Node3D = (
			n
			if String(n.name).begins_with("Outboard") and not String(n.name).ends_with("unit")
			else null
		)
		if (
			motor == null
			and n.get_parent() is MeshInstance3D
			and String(n.get_parent().name).begins_with("Outboard")
		):
			motor = n.get_parent()
		if motor == null:
			Models._append_part(hull, _palette_part(n), ModelParts.relative_xform(n, root))
			continue
		if not motors.has(motor):
			motors[motor] = MeshBuilder.new()
		Models._append_part(motors[motor], _palette_part(n), ModelParts.relative_xform(n, motor))
	rig._skiff.add_child(_mesh(hull))
	for motor: Node3D in motors:
		var pivot := Node3D.new()
		pivot.transform = ModelParts.relative_xform(motor, root)
		pivot.add_child(_mesh(motors[motor]))
		rig._skiff.add_child(pivot)
		rig._outboards.append(pivot)
	root.free()


func _palette_part(n: MeshInstance3D) -> MeshBuilder:
	var part := MeshBuilder.new()
	for s in n.mesh.get_surface_count():
		var arrays := n.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = (
			arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		)
		var indices: PackedInt32Array = (
			arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		)
		var mat := n.get_active_material(s) as BaseMaterial3D
		var img: Image = null
		if mat and mat.albedo_texture:
			img = mat.albedo_texture.get_image()
			if img and img.is_compressed():
				img.decompress()
		var flat := mat.albedo_color if mat else Color(0.8, 0.82, 0.83)
		var count := indices.size() if not indices.is_empty() else verts.size()
		for k in count:
			var i := indices[k] if not indices.is_empty() else k
			var c := flat
			if img and not uvs.is_empty():
				var uv := uvs[i]
				c = (
					img.get_pixel(
						clampi(int(uv.x * img.get_width()), 0, img.get_width() - 1),
						clampi(int(uv.y * img.get_height()), 0, img.get_height() - 1)
					)
					* flat
				)
			part.verts.append(verts[i])
			part.normals.append(normals[i])
			part.colors.append(c)
	return part
