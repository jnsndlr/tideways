class_name MarinaDockConstruction
extends RefCounted
## Builds a marina's dock kit and shore scenery from its generated berth plan.

const DockKit := preload("res://scripts/world/dock_kit.gd")

## A seaplane float: the outermost seaward arm on one side runs on past its last
## finger as plain dock, and a floatplane ties up along its open outer face,
## nose in. Needs deep water beside it and a clear run out to sea for take-off.
const SEAPLANE_EXT := 4  # plain runs past the last finger
const SEAPLANE_RUN := 520.0  # open water needed ahead of the float for a take-off
const MARINA_PEDESTAL := "res://assets/models/dock_kit/power_pedestal.glb"
const MARINA_DOCK_BOX := "res://assets/models/dock_kit/dock_box.glb"
const MARINA_FENDER := "res://assets/models/dock_kit/fender.glb"
const MARINA_CRAB_POT := "res://assets/models/dock_kit/crab_pot.glb"
const MARINA_FISH_CRATE := "res://assets/models/dock_kit/fish_crate.glb"
var water_dock: AirTraffic.WaterDock
var furniture: ArrayMesh
var stairs: ArrayMesh
var stair_top: Vector3

var _terrain: Terrain
var _glows: GlowBuilder
var _island_name: String


## The marina from the dock kit: a fixed pier on piles from the shore, a ramp down
## to the T-head float, and finger floats between the berths.
static func build(
	region: MapData,
	ground: Terrain,
	marina: MapData.Marina,
	parent: Node3D,
	lights: GlowBuilder,
	landing: MarinaLanding = null
) -> MarinaDockConstruction:
	var docks := MarinaDockConstruction.new()
	if landing == null:
		landing = MarinaLanding.new(marina, ground)
	docks._assemble(region, ground, marina, parent, lights, landing)
	return docks


func _assemble(
	region: MapData,
	ground: Terrain,
	m: MapData.Marina,
	parent: Node3D,
	lights: GlowBuilder,
	landing: MarinaLanding
) -> void:
	_terrain = ground
	_glows = lights
	_island_name = region.islands[m.island].name
	var kit := DockKit.new()
	kit.name = _island_name + " MarinaDocks" + str(m.id)
	parent.add_child(kit)
	kit.transform = m.xform()
	var p := Vector3(0, DockKit.HIGH, -12.0)
	while p.z < MarinaDockLayout.HEAD_C - DockKit.MAIN_WIDTH * 0.5 - DockKit.RUN * 2.0 - 0.01:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.PILES)
	p = kit.add_ramp(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.LOW)
	kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.FLOATS)
	var layout := m.dock_plan
	var reach := layout.reach
	var h := Vector3(-reach[0], DockKit.LOW, MarinaDockLayout.HEAD_C)
	for k in roundi((reach[0] + reach[1]) / DockKit.RUN):
		h = kit.add_deck(DockKit.Width.MAIN, h, Vector2(1, 0), DockKit.Support.FLOATS)
	var edge := MarinaDockLayout.HEAD_C + DockKit.MAIN_WIDTH * 0.5
	for b in Layout.MARINA_BERTHS + 1:
		var v := m.berth_v(b) - Layout.MARINA_BERTH_SPACING * 0.5
		var fp := kit.add_deck(
			DockKit.Width.FINGER,
			Vector3(v, DockKit.LOW, edge),
			Vector2(0, 1),
			DockKit.Support.FLOATS
		)
		kit.add_deck(DockKit.Width.FINGER, fp, Vector2(0, 1), DockKit.Support.FLOATS)
	_marina_branches(m, kit, edge)
	_marina_cliff_stair(m, kit, landing)
	if not OS.has_environment("TW_NO_DOCK_BAKE"):
		kit.bake()


## Branch docks cross the head (the spine) like the ribs of a fish, long runs of
## 12 m finger slips down both sides, seaward and, where it is deep enough,
## shoreward too. About one slip in five is under a boathouse, kept together at
## a branch's outer end; nearly every open slip holds a boat.
func _marina_branches(m: MapData.Marina, kit: DockKit, edge: float) -> void:
	var layout := m.dock_plan
	var xf := m.xform()
	var mb := MeshBuilder.new()
	mb.xform = xf
	_glows.xform = xf
	for branch in layout.branches:
		_marina_branch(kit, branch, mb)
	_marina_seaplane_dock(m, kit, layout.outer, edge, mb)
	if not mb.is_empty():
		furniture = mb.commit()


## The shoreward arm has static boats. Traffic supplies the seaward arm’s residents.
func _marina_branch(kit: DockKit, branch: MarinaBerthPlan.Branch, mb: MeshBuilder) -> void:
	var bv := branch.bv
	var dir := branch.dir
	var n := branch.n
	var u0 := MarinaDockLayout.HEAD_C + dir * DockKit.MAIN_WIDTH * 0.5
	var p := Vector3(bv, DockKit.LOW, u0)
	for i in n:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, dir), DockKit.Support.FLOATS)
	var dressing_rng := RandomNumberGenerator.new()
	dressing_rng.state = branch.furniture_state
	_marina_furniture(kit, mb, dressing_rng, bv, u0, dir, n)
	for fs: float in [-1.0, 1.0]:
		var x0 := bv + fs * DockKit.MAIN_WIDTH * 0.5
		for j in n:
			var fp := Vector3(x0, DockKit.LOW, u0 + dir * DockKit.RUN * (j + 0.5))
			for q in 2:
				fp = kit.add_deck(DockKit.Width.FINGER, fp, Vector2(fs, 0), DockKit.Support.FLOATS)
		for slot in branch.slots:
			if slot.fs != fs:
				continue
			var su := u0 + dir * DockKit.RUN * (slot.j + 1.0)
			if slot.cover >= 0:
				kit.add_boathouse(
					slot.cover as DockKit.Boathouse, Vector3(x0, DockKit.LOW, su), Vector2(fs, 0)
				)
			if not slot.occupied:
				continue
			if dir < 0.0:
				var boat: Node3D
				if slot.sail:
					var mi := MeshInstance3D.new()
					mi.mesh = Models.sailboat_furled()
					boat = mi
				else:
					var path := VesselAppearance.powerboat_path(slot.model)
					boat = (load(path) as PackedScene).instantiate() as Node3D
				kit.add_child(boat)
				boat.transform = Transform3D(
					Basis(Vector3.UP, fs * PI * 0.5 + slot.yaw), Vector3(x0 + fs * 6.5, 0.0, su)
				)
				if slot.sail:
					# (After the transform, which would reset it: the sloop is built a third size.)
					boat.scale = Vector3.ONE * Models.LEGACY_SCALE
			# Fenders over the finger edges either side of the hull.
			for e: float in [-1.0, 1.0]:
				for along: float in [4.0, 8.5]:
					_marina_prop(
						kit,
						MARINA_FENDER,
						Vector3(
							x0 + fs * along,
							DockKit.LOW,
							su + e * (DockKit.RUN - DockKit.FINGER_WIDTH) * 0.5
						),
						0.0 if e < 0 else PI
					)


func _marina_seaplane_dock(
	m: MapData.Marina, kit: DockKit, outer: Array, edge: float, mb: MeshBuilder
) -> void:
	var xf := m.xform()
	var order := outer.duplicate()
	if order.size() == 2 and (m.id % 2) == 1:
		order.reverse()
	for o: Array in order:
		var bv: float = o[0]
		var side: float = o[1]
		var u_end: float = edge + DockKit.RUN * o[2]
		var moor_v := bv + side * (DockKit.MAIN_WIDTH * 0.5 + 3.2)
		var ok := true
		for i in SEAPLANE_EXT + 1:
			for dv: float in [0.0, side * 12.0]:
				if (
					_terrain.height_v(xf * Vector3(bv + dv, 0, u_end + DockKit.RUN * (i + 0.5)))
					> -2.0
				):
					ok = false
		var d := 0.0
		while ok and d < SEAPLANE_RUN:
			for dv: float in [-10.0, 10.0]:
				if _terrain.height_v(xf * Vector3(moor_v + side * 14.0 + dv, 0, u_end + d)) > -2.0:
					ok = false
			d += 20.0
		if not ok:
			continue
		var p := Vector3(bv, DockKit.LOW, u_end)
		for i in SEAPLANE_EXT:
			p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.FLOATS)
		for along: float in [3.0, 9.0, 15.0, 21.0]:
			_marina_prop(
				kit,
				MARINA_FENDER,
				Vector3(bv + side * DockKit.MAIN_WIDTH * 0.5, DockKit.LOW, u_end + along),
				PI * 0.5 * side
			)
		# A windsock-orange post at the end, lit at night.
		var tip := Vector3(bv, DockKit.LOW, p.z - 0.8)
		mb.box(tip + Vector3(0, 1.5, 0), Vector3(0.2, 3.0, 0.2), Color(0.95, 0.45, 0.1))
		_glows.glow(
			tip + Vector3(0, 3.1, 0),
			GlowBuilder.RED,
			0.18,
			2.5,
			true,
			0.0,
			Vector3.ZERO,
			ModelLights.LAMP_ON_AT
		)
		# Moored nose in, so it heads back out to sea when it leaves.
		var moor := xf * Vector3(moor_v, 0.0, u_end + DockKit.RUN * SEAPLANE_EXT * 0.5 + 1.0)
		water_dock = AirTraffic.WaterDock.new(
			_island_name + " Marina", moor, m.dir, m.lateral() * side
		)
		return


func _marina_prop(kit: DockKit, path: String, at: Vector3, yaw: float) -> void:
	var n := (load(path) as PackedScene).instantiate() as Node3D
	kit.add_child(n)
	n.transform = Transform3D(Basis(Vector3.UP, yaw), at)


## Along a branch: a power pedestal at every other finger (a little light on
## top at night), white dock boxes here and there, and a lamp at the outer end.
func _marina_furniture(
	kit: DockKit,
	mb: MeshBuilder,
	r: RandomNumberGenerator,
	bv: float,
	u0: float,
	dir: float,
	n: int
) -> void:
	var hw := DockKit.MAIN_WIDTH * 0.5
	for j in n:
		var u := u0 + dir * DockKit.RUN * (j + 0.5)
		for e: float in [-1.0, 1.0]:
			var x := bv + e * (hw - 0.35)
			var yaw := -e * PI * 0.5  # face across the branch
			if j % 2 == 0:
				_marina_prop(kit, MARINA_PEDESTAL, Vector3(x, DockKit.LOW, u), yaw)
				_glows.glow(
					Vector3(x, DockKit.LOW + 1.1, u),  # _glows.xform already places it
					GlowBuilder.LED,
					0.12,
					1.2,
					true,
					0.0,
					Vector3.ZERO,
					ModelLights.LAMP_ON_AT
				)
			elif r.randf() < 0.45:
				_marina_prop(kit, MARINA_DOCK_BOX, Vector3(x, DockKit.LOW, u + 1.6 * e), yaw)
	# Gear left out near the head: a stack of crab pots, a crate or two.
	if r.randf() < 0.45:
		var g := Vector3(
			bv + (0.9 if r.randf() < 0.5 else -0.9),
			DockKit.LOW,
			u0 + dir * (DockKit.RUN * 1.0 + r.randf() * DockKit.RUN)
		)
		for i in r.randi_range(1, 3):
			_marina_prop(kit, MARINA_CRAB_POT, g + Vector3(0, 0.43 * i - 0.43, 0), r.randf() * 0.5)
		for i in r.randi_range(0, 2):
			_marina_prop(
				kit,
				MARINA_FISH_CRATE,
				g + Vector3(0, 0, dir * (1.3 + 0.7 * i)),
				r.randf() * 0.4 - 0.2
			)
	var end := Vector3(bv, DockKit.LOW, u0 + dir * (DockKit.RUN * n - 0.8))
	mb.box(end + Vector3(0, 2.0, 0), Vector3(0.22, 4.0, 0.22), Color(0.25, 0.26, 0.28))
	var lamp := end + Vector3(0, 4.0, 0)
	ModelLights.add_lantern(mb, lamp, GlowBuilder.WARM, 2.2)
	_glows.glow(
		ModelLights.lantern_glow_at(lamp, 2.2),
		GlowBuilder.WARM,
		0.4,
		3.5,
		true,
		0.0,
		Vector3.ZERO,
		ModelLights.LAMP_ON_AT
	)
	_glows.pool(end + Vector3(0, 0.1, -dir * 2.5), GlowBuilder.WARM, 7.0, 0.22)


func _marina_cliff_stair(m: MapData.Marina, kit: DockKit, landing: MarinaLanding) -> void:
	if not landing.has_stairs:
		return
	var mb := MeshBuilder.new()
	mb.xform = m.xform()
	var post := Color(0.3, 0.25, 0.2)
	for step in landing.sections:
		if step.rise == 0.0:
			kit.add_deck(DockKit.Width.MAIN, step.start, step.direction, DockKit.Support.PILES)
		else:
			var p := kit.add_ramp(
				DockKit.Width.MAIN, step.start, step.direction, step.start.y + step.rise
			)
			for e: float in [-1.0, 1.0]:
				mb.box(
					Vector3(
						p.x, (p.y - 0.25) * 0.5 - 0.5, p.z + e * (DockKit.MAIN_WIDTH * 0.5 - 0.2)
					),
					Vector3(0.25, p.y + 0.75, 0.25),
					post
				)
	stair_top = landing.stair_top
	stairs = mb.commit()
