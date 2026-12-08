class_name MarinaDockConstruction
extends RefCounted
## Builds a marina’s dock kit and records the placements needed by traffic and shore scenery.

const DockKit := preload("res://scripts/world/dock_kit.gd")

const MARINA_SLIP_BOATS := [
	"res://assets/models/powerboats/cuddy_runabout.glb",
	"res://assets/models/powerboats/picnic_launch.glb",
	"res://assets/models/powerboats/downeast_cruiser.glb",
	"res://assets/models/powerboats/alloy_pilothouse.glb",
]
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
## Where the marina pier meets a cliff, dock-kit gangways switch back up the
## face beside it, landing to landing, and a deck carries the last landing in
## onto the clifftop.
const STAIR_RISE := 1.4  # per 6 m gangway
const STAIR_FLIGHT := 3  # gangways between landings

var slips: Array[Dictionary] = []
var water_dock: AirTraffic.WaterDock
var furniture: ArrayMesh
var stairs: ArrayMesh
var stair_top: Vector3

var _terrain: Terrain
var _glows: GlowBuilder
var _island_name: String
var _seed: int


## The marina from the dock kit: a fixed pier on piles from the shore, a ramp down
## to the T-head float, and finger floats between the berths.
static func build(
	region: MapData, ground: Terrain, marina: MapData.Marina, parent: Node3D, lights: GlowBuilder
) -> MarinaDockConstruction:
	var docks := MarinaDockConstruction.new()
	docks._assemble(region, ground, marina, parent, lights)
	return docks


func _assemble(
	region: MapData, ground: Terrain, m: MapData.Marina, parent: Node3D, lights: GlowBuilder
) -> void:
	_terrain = ground
	_glows = lights
	_island_name = region.islands[m.island].name
	_seed = region.map_seed
	var kit := DockKit.new()
	kit.name = _island_name + " MarinaDocks" + str(m.id)
	parent.add_child(kit)
	kit.transform = m.xform()
	var p := Vector3(0, DockKit.HIGH, -12.0)
	while p.z < MarinaDockLayout.HEAD_C - DockKit.MAIN_WIDTH * 0.5 - DockKit.RUN * 2.0 - 0.01:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.PILES)
	p = kit.add_ramp(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.LOW)
	kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, 1), DockKit.Support.FLOATS)
	var layout := MarinaDockLayout.new(region, _terrain, m)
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
	_marina_branches(layout, kit, edge)
	_marina_cliff_stair(m, kit)
	if not OS.has_environment("TW_NO_DOCK_BAKE"):
		kit.bake()


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


## Branch docks cross the head (the spine) like the ribs of a fish, long runs of
## 12 m finger slips down both sides, seaward and, where it is deep enough,
## shoreward too. About one slip in five is under a boathouse, kept together at
## a branch's outer end; nearly every open slip holds a boat.
func _marina_branches(layout: MarinaDockLayout, kit: DockKit, edge: float) -> void:
	var m := layout.marina
	var extension := layout.extension
	var xf := m.xform()
	var mb := MeshBuilder.new()
	mb.xform = xf
	_glows.xform = xf
	var outer: Array = [[], []]
	for si in 2:
		var sp := layout.sides[si]
		var r := RandomNumberGenerator.new()
		r.seed = sp.seed
		for bv: float in sp.positions:
			# Retain this branch's original occupied and covered slips when moved.
			var side := -1.0 if si == 0 else 1.0
			var sea: int = 5 + r.randi_range(0, 4) + sp.count
			var land := r.randi_range(1, 4)
			var reach_n := _marina_branch(layout, kit, r, bv, 1.0, sea, side, mb, sp.pitch)
			_marina_branch(layout, kit, r, bv, -1.0, land, side, mb, sp.pitch)
			var end := int(bv > 0.0)
			if reach_n > 0 and (outer[end].is_empty() or absf(bv) > absf(outer[end][0])):
				outer[end] = [bv, signf(bv), reach_n]
	if extension != Vector3i.ZERO:
		var r := RandomNumberGenerator.new()
		r.seed = _seed + m.id
		var fleet := Vector2i(extension.y, extension.z)
		var runs := ceili((fleet.x + fleet.y) * 0.5) + 1
		var side := signf(extension.x)
		var n := _marina_branch(layout, kit, r, extension.x, 1.0, runs, side, mb, 54.0, fleet)
		outer[int(side > 0.0)] = [float(extension.x), side, n]
	outer = outer.filter(func(arm: Array): return not arm.is_empty())
	_marina_seaplane_dock(m, kit, outer, edge, mb)
	if not mb.is_empty():
		furniture = mb.commit()


## One arm of a branch from the head's face at `u0`, `runs` long toward `dir`
## (+1 seaward), cut short of shallow water.
## Boats in the seaward arms' slips are real vessels (MarineTraffic spawns them
## from m.slips); the shoreward arms, boxed in by the head, keep still props.
func _marina_branch(
	layout: MarinaDockLayout,
	kit: DockKit,
	r: RandomNumberGenerator,
	bv: float,
	dir: float,
	runs: int,
	side: float,
	mb: MeshBuilder,
	pitch: float,
	resident_fleet := Vector2i.ZERO
) -> int:
	var m := layout.marina
	var u0 := MarinaDockLayout.HEAD_C + dir * DockKit.MAIN_WIDTH * 0.5
	var n := layout.branch_runs(bv, dir, runs)
	if n == 0:
		return 0
	var p := Vector3(bv, DockKit.LOW, u0)
	for i in n:
		p = kit.add_deck(DockKit.Width.MAIN, p, Vector2(0, dir), DockKit.Support.FLOATS)
	_marina_furniture(kit, mb, r, bv, u0, dir, n)
	var fingers := n
	var covered := maxi(1 if dir > 0 else 0, roundi((fingers - 1) * 2 / 5.0))
	for fs: float in [-1.0, 1.0]:
		var x0 := bv + fs * DockKit.MAIN_WIDTH * 0.5
		for j in fingers:
			var fp := Vector3(x0, DockKit.LOW, u0 + dir * DockKit.RUN * (j + 0.5))
			for q in 2:
				fp = kit.add_deck(DockKit.Width.FINGER, fp, Vector2(fs, 0), DockKit.Support.FLOATS)
		for j in fingers - 1:
			var su := u0 + dir * DockKit.RUN * (j + 1.0)
			var from_end := fingers - 2 - j
			var is_cov := (
				resident_fleet == Vector2i.ZERO
				and from_end * 2 + (0 if fs == side else 1) < covered
			)
			if is_cov:
				kit.add_boathouse(
					DockKit.Boathouse.OPEN if r.randf() < 0.6 else DockKit.Boathouse.ENCLOSED,
					Vector3(x0, DockKit.LOW, su),
					Vector2(fs, 0)
				)
			if resident_fleet == Vector2i.ZERO and r.randf() < (0.3 if is_cov else 0.12):
				continue
			var sail := not is_cov and r.randf() < 0.35
			if resident_fleet != Vector2i.ZERO:
				var index := j * 2 + int(fs > 0.0)
				var total := resident_fleet.x + resident_fleet.y
				if index >= total:
					continue
				sail = (
					floori(float(index + 1) * resident_fleet.x / total)
					> floori(float(index) * resident_fleet.x / total)
				)
			var model: String = (
				"" if sail else MARINA_SLIP_BOATS[r.randi() % MARINA_SLIP_BOATS.size()]
			)
			var yaw := 0.0 if r.randf() < 0.5 else PI
			if dir > 0.0:
				var fair := bv + fs * pitch * 0.5
				var bow := m.lateral() * -fs
				var hull_bounds := AABB() if sail else VesselAppearance.art_mesh(model).get_aabb()
				(
					slips
					. append(
						{
							hull_bounds = hull_bounds,
							at = _xz(m.at(su, x0 + fs * 6.5)),
							out = _xz(m.at(su, fair)),
							mouth = _xz(m.at(u0 + dir * (DockKit.RUN * n + 24.0), fair)),
							yaw = atan2(bow.x, bow.z),
							sail = sail,
							model = model,
						}
					)
				)
			else:
				var boat: Node3D
				if sail:
					var mi := MeshInstance3D.new()
					mi.mesh = Models.sailboat_furled()
					boat = mi
				else:
					boat = (load(model) as PackedScene).instantiate() as Node3D
				kit.add_child(boat)
				boat.transform = Transform3D(
					Basis(Vector3.UP, fs * PI * 0.5 + yaw), Vector3(x0 + fs * 6.5, 0.0, su)
				)
				if sail:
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
	return n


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


func _marina_cliff_stair(m: MapData.Marina, kit: DockKit) -> void:
	var xf := m.xform()
	var face := 0.0
	var u := 4.0
	while u > -20.0:
		if _terrain.height_v(xf * Vector3(0, 0, u)) > DockKit.HIGH + 0.3:
			face = u
			break
		u -= 1.0
	if face == 0.0:
		return
	var v0 := DockKit.MAIN_WIDTH * 0.5
	var top := 0.0
	for du in range(2, 20, 2):
		top = maxf(top, _terrain.height_v(xf * Vector3(0, 0, face - du)))
	if top < DockKit.HIGH + 2.5:
		return
	# Run along whichever side keeps the stair closest in to the face: its
	# length follows the height, and the lane stands just off the rock.
	var best := INF
	var sv := 1.0
	var su := face
	var ramps := 1
	for side: float in [1.0, -1.0]:
		var t := top
		var rp := 1
		var length := 0.0
		var lane := face
		# The clifftop never drops below what stands behind the face: sampling
		# the stair's far end can land off the island, in the sea.
		for it in 3:
			rp = maxi(1, ceili((t - DockKit.HIGH) / STAIR_RISE))
			length = DockKit.RUN * (1 + mini(rp, STAIR_FLIGHT))
			var g := 0.0
			for du in range(2, 14, 2):
				g = maxf(
					g, _terrain.height_v(xf * Vector3(side * (v0 + DockKit.RUN), 0, face - du))
				)
			t = maxf(g, top)
		rp = maxi(1, ceili((t - DockKit.HIGH) / STAIR_RISE))
		length = DockKit.RUN * (1 + mini(rp, STAIR_FLIGHT))
		var v := 0.0
		while v <= length + DockKit.MAIN_WIDTH:
			var uu := face + 12.0
			while (
				uu > face - 6.0
				and _terrain.height_v(xf * Vector3(side * (v0 + v), 0, uu)) < DockKit.HIGH
			):
				uu -= 0.5
			lane = maxf(lane, uu)
			v += 1.0
		if lane < best:
			best = lane
			sv = side
			su = lane
			ramps = rp
			top = t
	su += DockKit.MAIN_WIDTH * 0.5 + 0.4
	var rise := (top - DockKit.HIGH) / ramps
	var mb := MeshBuilder.new()
	mb.xform = xf
	var post := Color(0.3, 0.25, 0.2)
	# Flights switch back toward the face, each lane LANE seaward of the next,
	# so the last flight ends against the rock. A level deck off the pier keeps
	# the returning flights and the deck in clear of the pier itself.
	const LANE := 8.0
	var lanes := ceili(float(ramps) / STAIR_FLIGHT)
	var p: Vector3 = kit.add_deck(
		DockKit.Width.MAIN,
		Vector3(sv * v0, DockKit.HIGH, su + (lanes - 1) * LANE),
		Vector2(sv, 0),
		DockKit.Support.PILES
	)
	var dir := sv
	var done := 0
	while true:
		for k in mini(STAIR_FLIGHT, ramps - done):
			p = kit.add_ramp(DockKit.Width.MAIN, p, Vector2(dir, 0), p.y + rise)
			done += 1
			for e: float in [-1.0, 1.0]:
				mb.box(
					Vector3(
						p.x, (p.y - 0.25) * 0.5 - 0.5, p.z + e * (DockKit.MAIN_WIDTH * 0.5 - 0.2)
					),
					Vector3(0.25, p.y + 0.75, 0.25),
					post
				)
		if done >= ramps:
			break
		# A landing two decks long carries the turn shoreward to the next lane.
		var l := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
		for i in 2:
			l = kit.add_deck(DockKit.Width.MAIN, l, Vector2(0, -1), DockKit.Support.PILES)
		p = Vector3(p.x, p.y, p.z - LANE)
		dir = -dir
	# Deck in from the top of the run until it meets the clifftop, starting
	# level with the last ramp's far edge so the turn has no missing corner.
	var b := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
	# Once over the clifftop, a deck is landing enough: `top` can be a rise well
	# back from the edge, and chasing it would carry the deck over the road.
	for i in 6:
		var g := _terrain.height_v(xf * Vector3(b.x, 0, b.z))
		if g >= p.y - 0.6 or (i >= 1 and g > DockKit.HIGH + 1.5):
			break
		b = kit.add_deck(DockKit.Width.MAIN, b, Vector2(0, -1), DockKit.Support.PILES)
	stair_top = b
	stairs = mb.commit()
