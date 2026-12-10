class_name MarinaLanding
extends RefCounted
## Plan the stair endpoint and graded office pad even when the pier is never drawn.

const DockKit := preload("res://scripts/world/dock_kit.gd")
const MARINA_ARCHES := [
	"res://assets/models/dock_kit/dock_ramp_archway.glb",
	"res://assets/models/dock_kit/finger_ramp_archway.glb",
]
## Where the marina pier meets a cliff, dock-kit gangways switch back up the
## face beside it, landing to landing, and a deck carries the last landing in
## onto the clifftop.
const STAIR_RISE := 1.4  # per 6 m gangway
const STAIR_FLIGHT := 3  # gangways between landings

var sections: Array[Section] = []
var has_stairs := false
var stair_top: Vector3
var arch_path: String
var arch_pose: Transform3D
var has_office := false
var office_pose: Transform3D


class Section:
	var start: Vector3
	var direction: Vector2
	var rise: float


func _init(m: MapData.Marina, terrain: Terrain) -> void:
	_stairs(m, terrain)


func _section(start: Vector3, direction: Vector2, rise := 0.0) -> Vector3:
	var step := Section.new()
	step.start = start
	step.direction = direction
	step.rise = rise
	sections.append(step)
	return start + Vector3(direction.x, 0, direction.y) * DockKit.RUN + Vector3.UP * rise


func reserve_office(m: MapData.Marina, map: MapData, ground: TownGround) -> void:
	var terrain := ground.terrain
	var xf := m.xform()
	var face := -12.0
	var u := 4.0
	while u > -20.0:
		if terrain.height_v(xf * Vector3(0, 0, u)) > DockKit.HIGH:
			face = u
			break
		u -= 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = map.map_seed * 97 + m.id * 13 + 5
	arch_path = MARINA_ARCHES[rng.randi_range(0, MARINA_ARCHES.size() - 1)]
	# Over the pier's foot, or over the top of its cliff stair where it has one.
	var at := Vector3(
		0, maxf(DockKit.HIGH, terrain.height_v(xf * Vector3(0, 0, face + 1.0))), face + 1.0
	)
	if has_stairs:
		at = stair_top
	arch_pose = (xf * Transform3D(Basis.IDENTITY, at))
	# The office stands on the land to one side, its front to the walkway.
	var off_u := minf(at.z, face) - 7.0
	var off_c := at.x
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	for s2: float in [side, -side]:
		var off_v := off_c + s2 * (DockKit.MAIN_WIDTH * 0.5 + 6.0)
		var c := xf * Vector3(off_v, 0, off_u)
		var h := terrain.height_v(c)
		var lo := h
		var hi := h
		for o: Vector3 in [
			Vector3(4, 0, 4), Vector3(-4, 0, 4), Vector3(4, 0, -4), Vector3(-4, 0, -4)
		]:
			var hh := terrain.height_v(xf * (Vector3(off_v, 0, off_u) + o))
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
		if lo < 1.0 or hi - lo > TownBuildingCatalog.KIT_MAX_DROP:
			continue
		var yaw := -s2 * PI * 0.5  # front (+Z) turned to face the pier
		var basis := xf.basis * Basis(Vector3.UP, yaw)
		terrain.level_now(c, basis.z, -4.5, 4.5, -4.5, 4.5, h, TownLotFit.PAD_BLEND)
		office_pose = Transform3D(basis, Vector3(c.x, h, c.z))
		has_office = true
		ground.reserve(c, 7.0)
		return


func _stairs(m: MapData.Marina, terrain: Terrain) -> void:
	var xf := m.xform()
	var face := 0.0
	var u := 4.0
	while u > -20.0:
		if terrain.height_v(xf * Vector3(0, 0, u)) > DockKit.HIGH + 0.3:
			face = u
			break
		u -= 1.0
	if face == 0.0:
		return
	var v0 := DockKit.MAIN_WIDTH * 0.5
	var top := 0.0
	for du in range(2, 20, 2):
		top = maxf(top, terrain.height_v(xf * Vector3(0, 0, face - du)))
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
				g = maxf(g, terrain.height_v(xf * Vector3(side * (v0 + DockKit.RUN), 0, face - du)))
			t = maxf(g, top)
		rp = maxi(1, ceili((t - DockKit.HIGH) / STAIR_RISE))
		length = DockKit.RUN * (1 + mini(rp, STAIR_FLIGHT))
		var v := 0.0
		while v <= length + DockKit.MAIN_WIDTH:
			var uu := face + 12.0
			while (
				uu > face - 6.0
				and terrain.height_v(xf * Vector3(side * (v0 + v), 0, uu)) < DockKit.HIGH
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
	# Flights switch back toward the face, each lane LANE seaward of the next,
	# so the last flight ends against the rock. A level deck off the pier keeps
	# the returning flights and the deck in clear of the pier itself.
	const LANE := 8.0
	var lanes := ceili(float(ramps) / STAIR_FLIGHT)
	var p: Vector3 = _section(
		Vector3(sv * v0, DockKit.HIGH, su + (lanes - 1) * LANE), Vector2(sv, 0)
	)
	var dir := sv
	var done := 0
	while true:
		for k in mini(STAIR_FLIGHT, ramps - done):
			p = _section(p, Vector2(dir, 0), rise)
			done += 1
		if done >= ramps:
			break
		# A landing two decks long carries the turn shoreward to the next lane.
		var l := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
		for i in 2:
			l = _section(l, Vector2(0, -1))
		p = Vector3(p.x, p.y, p.z - LANE)
		dir = -dir
	# Deck in from the top of the run until it meets the clifftop, starting
	# level with the last ramp's far edge so the turn has no missing corner.
	var b := Vector3(p.x + dir * DockKit.MAIN_WIDTH * 0.5, p.y, p.z + DockKit.MAIN_WIDTH * 0.5)
	# Once over the clifftop, a deck is landing enough: `top` can be a rise well
	# back from the edge, and chasing it would carry the deck over the road.
	for i in 6:
		var g := terrain.height_v(xf * Vector3(b.x, 0, b.z))
		if g >= p.y - 0.6 or (i >= 1 and g > DockKit.HIGH + 1.5):
			break
		b = _section(b, Vector2(0, -1))
	stair_top = b
	has_stairs = true
