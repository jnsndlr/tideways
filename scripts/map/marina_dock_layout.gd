class_name MarinaDockLayout
extends RefCounted
## Placement of a marina head and branch docks in metres, in the marina's local frame.

const RUN := 6.0
const MAIN_WIDTH := 4.0
const HEAD_C := 50.0
const TALL_SHIP_HEAD := 42.0
const TALL_SHIP_OFF := 3.6

## Resident model identities and their unscaled, hull-local navigation bounds.
## These dimensions are independent of mesh import or material availability.
const RESIDENT_MODELS := [
	"cuddy_runabout",
	"picnic_launch",
	"downeast_cruiser",
	"alloy_pilothouse",
]
const HULL_BOUNDS := {
	"cuddy_runabout": AABB(Vector3(-1.19, -0.374, -3.5254002), Vector3(2.38, 2.754, 6.9453998)),
	"picnic_launch": AABB(Vector3(-1.59, -0.506, -5.903407), Vector3(3.18, 4.396, 11.623407)),
	"downeast_cruiser": AABB(Vector3(-1.7, -0.561, -5.6389074), Vector3(3.4, 4.551, 11.108908)),
	"alloy_pilothouse": AABB(Vector3(-1.46, -0.55, -4.666), Vector3(2.92, 4.52, 9.136)),
}


class BranchRow:
	var shift: float
	var pitch: float
	var count: int
	var seed: int
	var positions: Array[float] = []


var sides: Array[BranchRow]
var reach: Array[float] = []
var extension: Vector3i
var marina: MapData.Marina
var _map: MapData
var _terrain: Terrain
var _tall_ship := false
var _tall_ship_at := Vector3.ZERO
var _tall_ship_yaw := 0.0


func _init(region: MapData, terrain: Terrain, m: MapData.Marina) -> void:
	_map = region
	_terrain = terrain
	marina = m
	sides = _marina_plan(m)
	# The head reaches just past the outermost branch on each side; drop branches
	# until it (and the water either side of it) stays clear of the island.
	for si in 2:
		var sp := sides[si]
		if m.visitors_only:
			sp.count = 0
		var side := -1.0 if si == 0 else 1.0
		var at := 21.0
		while true:
			var outer: float = (
				21.0 + sp.shift + sp.pitch * (sp.count - 0.5) + MAIN_WIDTH * 0.5
				if sp.count > 0
				else 21.0
			)
			at = ceilf((outer - 21.0) / RUN) * RUN + 21.0
			if sp.count == 0 or _marina_head_clear(m, side, at):
				break
			sp.count -= 1
		reach.append(at)
	_place_marina_branches(m)
	extension = m.extra_arm
	if extension != Vector3i.ZERO:
		var end := int(extension.x > 0)
		if _extension_clear(m, extension, reach[end]):
			reach[end] = _head_reach(extension.x)
		else:
			extension = Vector3i.ZERO
	# The tall ship's marina runs its head on past the branches on whichever side
	# stays clear, and she lies along its seaward face out there.
	if _map.tall_ship_candidate(m) and _map.tall_ship_marina() == null:
		for si: int in [1, 0]:
			var side := -1.0 if si == 0 else 1.0
			var longer := reach[si] + TALL_SHIP_HEAD
			if _marina_head_clear(m, side, longer):
				_tall_ship = true
				_tall_ship_yaw = (
					atan2(m.lateral().x, m.lateral().z)
					if side > 0.0
					else atan2(-m.lateral().x, -m.lateral().z)
				)
				var c := Vector3(
					side * (reach[si] + TALL_SHIP_HEAD * 0.5 + 2.0),
					0,
					HEAD_C + MAIN_WIDTH * 0.5 + TALL_SHIP_OFF
				)
				_tall_ship_at = m.xform() * c
				_tall_ship_at.y = 0.0
				reach[si] = longer
				break


static func prepare_region(
	region: MapData, terrain: Terrain, random_layout: bool, should_stop: Callable
) -> void:
	if random_layout and region.map_seed == 123:
		# The seed-123 harbor retains its working fleet when ferry expansion lanes
		# displace slips. Each entry is [branch lateral metres, sails, yachts].
		var extensions := {
			"Bramble Bay": Vector3i(-174, 5, 10),
			"Tern Island": Vector3i(174, 5, 10),
			"Sunset Point": Vector3i(162, 5, 10),
			"Driftwood": Vector3i(-120, 5, 9),
		}
		for marina in region.marinas:
			marina.extra_arm = extensions.get(region.islands[marina.island].name, Vector3i.ZERO)
	for marina in region.marinas:
		if not prepare(region, terrain, marina, should_stop):
			return


## Publish a complete plan and its ordered traffic records together.
static func prepare(
	region: MapData, terrain: Terrain, m: MapData.Marina, should_stop := Callable()
) -> bool:
	if should_stop.is_valid() and should_stop.call():
		return false
	if m.dock_plan != null:
		return true
	var layout := MarinaDockLayout.new(region, terrain, m)
	var plan := MarinaBerthPlan.new()
	var records: Array = []
	if not layout._plan_branches(plan, records, should_stop):
		return false
	plan.reach = layout.reach
	m.dock_plan = plan
	m.slips = records
	m.tall_ship = layout._tall_ship
	m.tall_ship_at = layout._tall_ship_at
	m.tall_ship_yaw = layout._tall_ship_yaw
	return true


func _plan_branches(plan: MarinaBerthPlan, records: Array, should_stop: Callable) -> bool:
	var outer: Array = [[], []]
	for si in 2:
		var row := sides[si]
		var r := RandomNumberGenerator.new()
		r.seed = row.seed
		var side := -1.0 if si == 0 else 1.0
		for bv: float in row.positions:
			if should_stop.is_valid() and should_stop.call():
				return false
			var sea := 5 + r.randi_range(0, 4) + row.count
			var land := r.randi_range(1, 4)
			var n := _add_branch(plan, records, r, bv, 1.0, sea, side, row.pitch)
			_add_branch(plan, records, r, bv, -1.0, land, side, row.pitch)
			var end := int(bv > 0.0)
			if n > 0 and (outer[end].is_empty() or absf(bv) > absf(outer[end][0])):
				outer[end] = [bv, signf(bv), n]
	if extension != Vector3i.ZERO:
		var r := RandomNumberGenerator.new()
		r.seed = _map.map_seed + marina.id
		var fleet := Vector2i(extension.y, extension.z)
		var runs := ceili((fleet.x + fleet.y) * 0.5) + 1
		var side := signf(extension.x)
		var n := _add_branch(plan, records, r, extension.x, 1.0, runs, side, 54.0, fleet)
		outer[int(side > 0.0)] = [float(extension.x), side, n]
	plan.outer = outer.filter(func(arm: Array): return not arm.is_empty())
	return not (should_stop.is_valid() and should_stop.call())


func _add_branch(
	plan: MarinaBerthPlan,
	records: Array,
	r: RandomNumberGenerator,
	bv: float,
	dir: float,
	runs: int,
	side: float,
	pitch: float,
	fleet := Vector2i.ZERO
) -> int:
	var n := branch_runs(bv, dir, runs)
	if n == 0:
		return 0
	var branch := MarinaBerthPlan.Branch.new()
	branch.bv = bv
	branch.dir = dir
	branch.n = n
	var u0 := HEAD_C + dir * MAIN_WIDTH * 0.5
	branch.furniture_state = r.state
	_advance_resident_sequence(r, n)
	var covered := maxi(1 if dir > 0 else 0, roundi((n - 1) * 2 / 5.0))
	for fs: float in [-1.0, 1.0]:
		for j in n - 1:
			var slot := MarinaBerthPlan.Slot.new()
			slot.fs = fs
			slot.j = j
			branch.slots.append(slot)
			var from_end := n - 2 - j
			var is_cov := fleet == Vector2i.ZERO and from_end * 2 + int(fs != side) < covered
			if is_cov:
				slot.cover = 0 if r.randf() < 0.6 else 1
			if fleet == Vector2i.ZERO and r.randf() < (0.3 if is_cov else 0.12):
				continue
			slot.sail = not is_cov and r.randf() < 0.35
			if fleet != Vector2i.ZERO:
				var index := j * 2 + int(fs > 0.0)
				var total := fleet.x + fleet.y
				if index >= total:
					continue
				slot.sail = (
					floori(float(index + 1) * fleet.x / total)
					> floori(float(index) * fleet.x / total)
				)
			slot.occupied = true
			if not slot.sail:
				slot.model = RESIDENT_MODELS[r.randi() % RESIDENT_MODELS.size()]
			slot.yaw = 0.0 if r.randf() < 0.5 else PI
			if dir > 0.0:
				records.append(_resident_slip(branch, slot, u0, pitch))
	plan.branches.append(branch)
	return n


## Older maps interleaved deck dressing and berth occupancy in one random sequence.
## Reserve the historical draws so existing fleets keep their seed identity.
## Rendering starts from its saved copy of the state and may take arbitrary draws.
static func _advance_resident_sequence(r: RandomNumberGenerator, runs: int) -> void:
	for j in runs:
		if j % 2 == 1:
			r.randf()
			r.randf()
	if r.randf() < 0.45:
		r.randf()
		r.randf()
		var stack_height := r.randi_range(1, 3)
		for _pot in stack_height:
			r.randf()
		var crate_count := r.randi_range(0, 2)
		for _crate in crate_count:
			r.randf()


func _resident_slip(
	branch: MarinaBerthPlan.Branch, slot: MarinaBerthPlan.Slot, u0: float, pitch: float
) -> Dictionary:
	var su := u0 + branch.dir * RUN * (slot.j + 1.0)
	var x0 := branch.bv + slot.fs * MAIN_WIDTH * 0.5
	var fair := branch.bv + slot.fs * pitch * 0.5
	var bow := marina.lateral() * -slot.fs
	var at := marina.at(su, x0 + slot.fs * 6.5)
	var out := marina.at(su, fair)
	var mouth := marina.at(u0 + branch.dir * (RUN * branch.n + 24.0), fair)
	return {
		hull_bounds = AABB() if slot.sail else HULL_BOUNDS[slot.model],
		at = Vector2(at.x, at.z),
		out = Vector2(out.x, out.z),
		mouth = Vector2(mouth.x, mouth.z),
		yaw = atan2(bow.x, bow.z),
		sail = slot.sail,
		model = slot.model,
	}


## Limit the length at the first shallow sample across the whole occupied width.
func branch_runs(bv: float, dir: float, runs: int) -> int:
	var u0 := HEAD_C + dir * MAIN_WIDTH * 0.5
	var xf := marina.xform()
	var n := 0
	while n < runs:
		var ok := true
		for dv: float in [-14.0, 0.0, 14.0]:
			if _terrain.height_v(xf * Vector3(bv + dv, 0, u0 + dir * RUN * (n + 1))) > -2.0:
				ok = false
		if not ok:
			break
		n += 1
	if n < 2:
		return 0
	return n


## Keep the occupied fingers out of ferry berths. When the opposite end of
## the head has room, move the whole branch with its slips and fairway.
func _place_marina_branches(m: MapData.Marina) -> void:
	var xf := m.xform().affine_inverse()
	var berths: Array[PackedVector2Array] = []
	for town in _map.dock_towns():
		for i in town.slips.size():
			var centre := xf * town.berth_center(i)
			var half := xf.basis * town.dock_dir * Layout.FERRY_HALF
			berths.append(
				PackedVector2Array(
					[
						Vector2(centre.x - half.x, centre.z - half.z),
						Vector2(centre.x + half.x, centre.z + half.z)
					]
				)
			)
	for si in 2:
		var side := -1.0 if si == 0 else 1.0
		var sp := sides[si]
		for k in sp.count:
			var bv: float = side * (21.0 + sp.shift + sp.pitch * (k + 0.5))
			if _branch_at_terminal(bv, berths):
				var other := 1 - si
				var alternative: float = -side * (reach[other] + sp.pitch)
				if (
					not _branch_at_terminal(alternative, berths)
					and _marina_head_clear(m, -side, absf(alternative))
				):
					bv = alternative
					reach[other] = _head_reach(bv)
			sp.positions.append(bv)
	reach.fill(21.0)
	for sp in sides:
		for bv: float in sp.positions:
			var si := int(bv > 0.0)
			reach[si] = maxf(reach[si], _head_reach(bv))


func _head_reach(bv: float) -> float:
	var span := absf(bv) + MAIN_WIDTH * 0.5 - 21.0
	return 21.0 + ceilf(span / RUN) * RUN


func _branch_at_terminal(bv: float, berths: Array[PackedVector2Array]) -> bool:
	# At most 13 six-metre runs plus the finger at the tip. Allow the 14 m
	# occupied finger and the beam of the widest ferry at the berth.
	var start := Vector2(bv, HEAD_C)
	var end := start + Vector2.DOWN * (14.0 * RUN)
	for berth in berths:
		var closest := Geometry2D.get_closest_points_between_segments(
			start, end, berth[0], berth[1]
		)
		if closest[0].distance_to(closest[1]) < 36.0:
			return true
	return false


## Both hulls and their exit lanes need open water, including the last 24 m
## past the arm. Leave a full fairway between the arm and the previous docks.
func _extension_clear(m: MapData.Marina, arm: Vector3i, previous: float) -> bool:
	if absf(arm.x) - previous < 42.0 or not _marina_head_clear(m, signf(arm.x), _head_reach(arm.x)):
		return false
	var xf := m.xform()
	var runs := ceili((arm.y + arm.z) * 0.5) + 1
	var end := HEAD_C + MAIN_WIDTH * 0.5 + runs * RUN + 24.0
	for u in range(int(HEAD_C), ceili(end) + 4, 3):
		for v in range(-27, 28, 3):
			var p := xf * Vector3(arm.x + v, 0, u)
			if _terrain.height_v(p) > -3.0 or Layout.in_slip_approach(_map, p):
				return false
	return true


## Deep water all along the head out to `to` on one side, with room for slips
## on its shoreward and seaward faces.
func _marina_head_clear(m: MapData.Marina, side: float, to: float) -> bool:
	var xf := m.xform()
	var v := 21.0
	while v <= to + 14.0:
		for u: float in [HEAD_C - 14.0, HEAD_C, HEAD_C + 14.0]:
			if _terrain.height_v(xf * Vector3(side * v, 0, u)) > -2.0:
				return false
		v += 3.0
	# Branches run well off the head both ways; keep all of that out of any
	# ferry slip's approach, or the ferries can never get in.
	var bv := 21.0
	while bv <= to + 14.0:
		var u := HEAD_C - 60.0
		while u <= HEAD_C + 100.0:
			if Layout.in_slip_approach(_map, xf * Vector3(side * bv, 0, u)):
				return false
			u += 10.0
		bv += 10.0
	return true


## Each side of the head gets a run of branch docks, packed close like a real
## marina: a few metres out past the visitor berths, a fairway apart. Bigger
## towns get more branches.
func _marina_plan(m: MapData.Marina) -> Array[BranchRow]:
	var lots := 0
	for t in _map.towns:
		if t.island == m.island:
			lots = maxi(lots, t.growth_lots.size())
	var most := 2 if lots < 80 else (3 if lots < 160 else 4)
	var r := RandomNumberGenerator.new()
	r.seed = m.id * 977 + m.island * 31 + 5
	var plan: Array[BranchRow] = []
	for i in 2:
		var side := BranchRow.new()
		side.shift = 6.0 * r.randi_range(1, 2)
		# Fingers and hulls on both sides leave a roughly 22 m fairway.
		side.pitch = 50.0 + 2.0 * r.randi_range(0, 2)
		side.count = r.randi_range(maxi(most - 1, 1), most)
		side.seed = r.randi()
		plan.append(side)
	return plan
