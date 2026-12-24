extends RefCounted
## Create the lamp, glow, light pool and perch together. Check the complete
## planned road surface before placing a post, even on a future street.
const STREETLIGHT := "res://assets/models/streetlight.glb"
const LAMP_SCALE := 1.8
var connector: RefCounted
var exclusion: RefCounted
var _grounding: RefCounted
var _perch: Callable


func _init(grounding: RefCounted, perch: Callable) -> void:
	_grounding = grounding
	_perch = perch


func add_lane(
	node: Node3D, line: PackedVector3Array, crossing: Vector3, plaza: RefCounted
) -> MeshInstance3D:
	var lane_lamps := MeshBuilder.new()
	var lane_glows := GlowBuilder.new()
	build(lane_lamps, lane_glows, line, crossing, plaza)
	var lmi := MeshInstance3D.new()
	lmi.name = "Lamps"
	lmi.mesh = lane_lamps.commit()
	lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(lmi)
	if not lane_glows.is_empty():
		var gmi := MeshInstance3D.new()
		gmi.name = "Glow"
		gmi.mesh = lane_glows.commit()
		gmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.set_meta("glow", gmi)
		return gmi
	return null


func build(
	mb: MeshBuilder,
	glows: GlowBuilder,
	line: PackedVector3Array,
	crossing: Vector3,
	plaza: RefCounted = null
) -> void:
	glows.xform = Transform3D.IDENTITY
	for spot: Array in TownGround.street_lamp_spots(line, crossing):
		var p: Vector3 = spot[0]
		if exclusion and is_finite(exclusion.height(p)):
			continue
		if connector and is_finite(_grounding.surface.height(p)):
			continue
		if (
			plaza
			and (
				plaza.apron.contains(plaza.square_frame * p)
				or is_finite(_grounding.surface.height(p))
			)
		):
			continue
		var out: Vector3 = spot[1]
		var xf := Transform3D(
			Basis(Vector3.UP, atan2(-out.z, out.x)).scaled(Vector3.ONE * LAMP_SCALE), p
		)
		mb.append_part(ModelParts.baked(STREETLIGHT), xf)
		var head := xf * Vector3(1.55, 5.18, 0.0)
		glows.glow(
			head,
			GlowBuilder.SODIUM,
			0.66,
			5.0,
			p.y < 12.0,
			0.0,
			Vector3.ZERO,
			ModelLights.LAMP_ON_AT
		)
		glows.pool(
			Vector3(head.x, p.y + 0.36, head.z) + out * 1.5,
			GlowBuilder.SODIUM,
			15.0,
			0.22,
			-1.,
			0.,
			spot[2] if plaza else Vector2.ZERO
		)
		var cap := xf * Vector3(1.55, 5.4, 0.0)
		_perch.call(cap, cap, 0.0, Seagulls.Kind.LAMP)


## Index future roads before placing lamps, then attach each glow to its lane.
func add_town(
	town: MapData.Town,
	plan: StreetPlan,
	nodes: Dictionary,
	lines: Array[PackedVector3Array],
	lamps: MeshBuilder,
	glows: GlowBuilder,
	lane_glows: Array[MeshInstance3D]
) -> void:
	for li in town.road_lanes.size():
		var node: Node3D = nodes.get(Vector2i(town.id, li))
		if node:
			var line: PackedVector3Array = plan.edges[li].pts if plan else town.road_lanes[li]
			var glow := add_lane(node, line, town.road_main_a[-1], town.plaza)
			if glow:
				lane_glows.append(glow)
	for line in lines:
		build(lamps, glows, line, town.road_main_a[-1], town.plaza)
