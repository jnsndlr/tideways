class_name AirfieldConstruction
extends RefCounted
## Builds one airport and reports its aircraft stands and occupied ground to the world.

const RUNWAY := "res://assets/models/airport_runway.glb"
const HANGAR := "res://assets/models/airplane_hangar.glb"
const HANGAR_AT := Vector3(-141.0, 0.0, -67.0)  # at the head of the taxiway, door onto the apron
const AIRFIELD := "res://assets/models/airfield_buildings/%s.glb"
const WINDSOCK := "res://assets/models/windsock.glb"
const CHAIN_LINK := "res://assets/models/home_gardens/fences/chain_link.tscn"
## Runway-model space: x along the runway, -z off to the apron side.
const APRON_X := Vector2(-212.0, -66.0)
const APRON_Z := Vector2(-56.0, -32.4)
## [model, x, z, yaw]: the row of airfield buildings facing the apron.
const AIRFIELD_ROW := [
	["control_tower", -201.0, -62.0, 0.0],
	["flight_office", -176.0, -61.0, 0.0],
	["open_gable_hangar", -110.0, -64.0, 0.0],
	["sawtooth_workshop_hangar", -85.0, -63.5, 0.0],
]
## Parking stands on the apron (x), planes nose-in toward the runway at z = STAND_Z.
const STANDS := [-196.0, -178.0, -110.0, -92.0]
const STAND_Z := -38.0
## Where the access road leaves the apron (its east end) for town.
const GATE := Vector2(-66.0, -44.0)
## Everything on the strip sits a touch proud of the graded ground, so the
## terrain's triangles don't poke through the verges.
const STRIP_LIFT := 0.12
const FENCE_Z := -80.0
const APRON_COLOR := Color(0.32, 0.36, 0.37)  # matches the runway asphalt
const APRON_LINE := Color(0.95, 0.59, 0.055)

var field: AirTraffic.Field
var access := PackedVector3Array()
var xf: Transform3D
var road_reservations := PackedVector3Array()
var footprint := PackedVector3Array()
var _on_strip: Callable


static func build(
	island: MapData.Island, region: MapData, terrain: Terrain, parent: Node3D, glows: GlowBuilder
) -> AirfieldConstruction:
	var airport := AirfieldConstruction.new()
	airport.plan_ground(island, region, terrain)
	airport.draw(island, parent, glows)
	return airport


func draw(isl: MapData.Island, parent: Node3D, glows: GlowBuilder) -> void:
	var slope := isl.airstrip_slope
	var tilted := xf
	tilted.basis.x = isl.airstrip_dir + Vector3.UP * slope
	tilted.origin += Vector3.UP * STRIP_LIFT
	var runway := ModelMeshCache.get_or_build(
		RUNWAY, func(): return ModelParts.baked(RUNWAY).commit()
	)
	_place_mesh(parent, runway, isl.name + " Runway", false).transform = tilted
	# The apron: asphalt from the taxiway mouth to the building row, a yellow lead-in line.
	var mb := MeshBuilder.new()
	mb.xform = tilted
	var ac := Vector3((APRON_X.x + APRON_X.y) * 0.5, 0.035, (APRON_Z.x + APRON_Z.y) * 0.5)
	mb.box(ac, Vector3(APRON_X.y - APRON_X.x, 0.07, APRON_Z.y - APRON_Z.x), APRON_COLOR)
	mb.box(
		Vector3(ac.x, -0.41, ac.z),
		Vector3(APRON_X.y - APRON_X.x + 3.0, 0.8, APRON_Z.y - APRON_Z.x + 3.0),
		Color(0.28, 0.27, 0.215)
	)
	mb.box(Vector3(-141.0, 0.07, -44.0), Vector3(0.25, 0.02, 24.0), APRON_LINE)
	mb.box(Vector3(ac.x, 0.07, -50.0), Vector3(APRON_X.y - APRON_X.x - 8.0, 0.02, 0.25), APRON_LINE)
	for px: float in STANDS:
		mb.box(Vector3(px, 0.07, STAND_Z), Vector3(0.25, 0.02, 10.0), APRON_LINE)
	_place_mesh(parent, mb.commit(), isl.name + " Apron", false)
	var hangar := ModelMeshCache.get_or_build(
		HANGAR, func(): return ModelParts.baked(HANGAR).commit()
	)
	var hxf: Transform3D = _on_strip.call(HANGAR_AT.x, HANGAR_AT.z)
	_place_mesh(parent, hangar, isl.name + " Hangar").transform = hxf
	glows.entry_light(hxf, Vector3(0.0, 9.2, 7.8), Vector3(0.0, 0.3, 9.0), false)
	for b: Array in AIRFIELD_ROW:
		var path: String = AIRFIELD % b[0]
		var m := ModelMeshCache.get_or_build(path, func(): return ModelParts.baked(path).commit())
		var bxf: Transform3D = _on_strip.call(b[1], b[2], b[3])
		_place_mesh(parent, m, "%s %s" % [isl.name, b[0]]).transform = bxf
		glows.entry_light(bxf, Vector3(0.0, 3.2, 5.0), Vector3(0.0, 0.1, 6.0), false)
	# Planes are AirTraffic's: it parks, lands and launches them (see air_traffic.gd).
	field = AirTraffic.Field.new(isl.name, xf, slope, STRIP_LIFT, STANDS, STAND_Z)
	if not access.is_empty():
		_build_road(isl, access, parent)
	_airfield_windsock(_on_strip.call(-56.0, -27.0), isl.name, parent)
	_airfield_fence(isl.name, parent)
	# Edge lights (runway model: every 46 m, 11.8 m off the centreline).
	glows.xform = tilted
	var lx := -230.0
	while lx <= 230.0:
		for side: float in [-11.8, 11.8]:
			glows.glow(
				Vector3(lx, 0.45, side),
				GlowBuilder.WARM,
				0.9,
				4.0,
				false,
				0.0,
				Vector3.ZERO,
				ModelLights.LAMP_ON_AT
			)
		lx += 46.0
	for end: float in [-241.0, 241.0]:
		for side: float in [-9.0, -4.5, 0.0, 4.5, 9.0]:
			glows.glow(
				Vector3(end, 0.3, side),
				GlowBuilder.GREEN,
				0.8,
				4.0,
				false,
				0.0,
				Vector3.ZERO,
				ModelLights.LAMP_ON_AT
			)


func plan_ground(isl: MapData.Island, region: MapData, terrain: Terrain) -> void:
	var d := isl.airstrip_dir
	xf = Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), isl.airstrip_at)
	var slope := isl.airstrip_slope
	var base := xf
	_on_strip = func(x: float, z: float, yaw := 0.0) -> Transform3D:
		return base * Transform3D(Basis(Vector3.UP, yaw), Vector3(x, slope * x + STRIP_LIFT, z))
	access = _access_road(isl, region, terrain)
	_reserve()


func _reserve() -> void:
	for i in range(0, access.size(), 2):
		road_reservations.append(access[i])
	var u := -250.0
	while u <= 250.0:
		for v: float in [-30.0, -18.0, -6.0, 6.0, 18.0, 30.0]:
			footprint.append(xf * Vector3(u, 0, v))
		u += 9.0
	var bu := APRON_X.x - 6.0
	while bu <= APRON_X.y + 6.0:
		for v: float in [36.0, 48.0, 60.0, 72.0, 82.0]:
			footprint.append(xf * Vector3(bu, 0, -v))
		bu += 9.0


## A road from the apron's gate to the nearest street of a town on the same island:
## out along the apron's line, then straight across the land. None if it would
## have to cross water or run too far.
func _access_road(isl: MapData.Island, region: MapData, terrain: Terrain) -> PackedVector3Array:
	var gate: Vector3 = (_on_strip.call(GATE.x, GATE.y) as Transform3D).origin
	var out: Vector3 = (_on_strip.call(GATE.x + 30.0, GATE.y) as Transform3D).origin
	var best := Vector3.ZERO
	var best_d := INF
	var best_town: MapData.Town = null
	var best_lane := -1  # plan street (road_lanes index) the road joins, if any
	for t in region.towns:
		if t.island != region.islands.find(isl):
			continue
		var lines: Array[PackedVector3Array] = [t.road_main_a, t.road_main_b]
		lines.append_array(t.road_cross)
		lines.append_array(t.road_lanes)
		for li in lines.size():
			for q in lines[li]:
				var dd := Vector2(q.x - out.x, q.z - out.z).length()
				if dd < best_d:
					best_d = dd
					best = q
					best_town = t
					best_lane = li - (lines.size() - t.road_lanes.size())
	if best_d > 1600.0:
		print("airport road: no town street near ", isl.name)
		return PackedVector3Array()
	var pts := PackedVector3Array([gate])
	var n := maxi(2, ceili(best_d / 6.0))
	for i in range(0, n + 1):
		var q := out.lerp(best, float(i) / n)
		var h := terrain.height_at(q.x, q.z)
		if h < 0.6:
			print("airport road: water in the way on ", isl.name)
			return PackedVector3Array()
		pts.append(Vector3(q.x, h + 0.15, q.z) if i < n else best)
	pts[1].y = out.y
	# The street it joins is paved from the start, and so the way back to the square.
	if best_town != null and best_lane >= 0:
		best_town.street_pinned[best_lane] = true
	return pts


func _build_road(isl: MapData.Island, pts: PackedVector3Array, parent: Node3D) -> void:
	var mb := MeshBuilder.new()
	RoadMesh.strip(
		mb, pts, RoadMesh.ASPHALT_COLOR, RoadMesh.Style.DASHED, func(_s: float) -> float: return 1.0
	)
	var mat := ShaderMaterial.new()
	mat.shader = load(RoadMesh.SHADER_PATH)
	_place_mesh(parent, mb.commit(mat), isl.name + " AirportRoad", false)
	for i in range(0, pts.size(), 2):
		road_reservations.append(pts[i])


## The windsock, its streaming animation looped.
func _airfield_windsock(at: Transform3D, isl_name: String, parent: Node3D) -> void:
	var scene := load(WINDSOCK) as PackedScene
	if scene == null:
		return
	var ws := scene.instantiate() as Node3D
	ws.name = isl_name + " Windsock"
	ws.transform = at
	parent.add_child(ws)
	var anim := ws.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim != null and not anim.get_animation_list().is_empty():
		var a := anim.get_animation(anim.get_animation_list()[0])
		a.loop_mode = Animation.LOOP_LINEAR
		anim.play(anim.get_animation_list()[0])


## Chain-link fence round the back of the airfield: along FENCE_Z behind the
## building row and down both sides to the runway's shoulder.
func _airfield_fence(isl_name: String, parent: Node3D) -> void:
	var scene := load(CHAIN_LINK) as PackedScene
	if scene == null:
		return
	var fence := Node3D.new()
	fence.name = isl_name + " AirfieldFence"
	parent.add_child(fence)
	var span := 2.4
	var x0 := APRON_X.x - 6.0
	var x1 := APRON_X.y + 6.0
	var runs := [
		[Vector2(x0, FENCE_Z), Vector2(x1, FENCE_Z)],
		[Vector2(x0, -22.0), Vector2(x0, FENCE_Z)],
		[Vector2(x1, FENCE_Z), Vector2(x1, GATE.y - 6.0)],
		[Vector2(x1, GATE.y + 6.0), Vector2(x1, -22.0)]
	]
	for r: Array in runs:
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		var n := ceili(a.distance_to(b) / span)
		var dir := (b - a).normalized()
		var yaw := atan2(-dir.y, dir.x)
		for i in n:
			var p := a + dir * span * i
			var f := scene.instantiate() as Node3D
			f.transform = _on_strip.call(p.x, p.y, yaw)
			fence.add_child(f)


static func _place_mesh(
	parent: Node3D, mesh: Mesh, label: String, shadows := true
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	if not shadows:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
