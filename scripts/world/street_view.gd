extends RefCounted
## A street and its lamps appear in stages. A junction inherits the most
## advanced surface among the connected streets.


static func create(town_id: int, edge: int, mesh: Mesh) -> Node3D:
	var node := Node3D.new()
	node.name = "Street_%d_%d" % [town_id, edge]
	node.visible = false
	var road := MeshInstance3D.new()
	road.name = "Road"
	road.mesh = mesh
	road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(road)
	return node


static func set_stage(node: Node3D, stage: int) -> void:
	node.visible = stage >= 0
	(node.get_node("Road") as GeometryInstance3D).set_instance_shader_parameter(
		"road_stage", float(maxi(stage, 0))
	)
	(node.get_node("Lamps") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED
	if node.has_meta("glow"):
		(node.get_meta("glow") as Node3D).visible = stage == TownStreetSurface.Stage.PAVED


static func refresh_junctions(
	town_id: int, junction_nodes: Dictionary, stages: PackedInt32Array
) -> void:
	for key: Vector2i in junction_nodes:
		if key.x != town_id:
			continue
		var j: Array = junction_nodes[key]
		var best := -1
		for li: int in j[1]:
			best = maxi(best, stages[li])
		(j[0] as MeshInstance3D).visible = best >= 0
		(j[0] as MeshInstance3D).set_instance_shader_parameter("road_stage", float(maxi(best, 0)))
