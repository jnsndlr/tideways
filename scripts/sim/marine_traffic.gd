class_name MarineTraffic
extends Node
## Everything on the water besides the ferries' own schedule: the sailboats moving
## between marinas, cargo ships passing through, and the right-of-way rules that
## keep every hull (ferries included) from touching another.
##
## Each frame, before anything moves, every vessel under way gets `clear`: how far
## its centre may go along its path before it would come within reach of
##   - another vessel's hull, whatever its rank, or
##   - the path just ahead of a higher-ranked vessel that is under way (unless
##     it is already inside that path, when it must keep going to get out of it).
## Ferries outrank cargo ships, which outrank sailboats, but nothing gives way to
## a vessel that is itself waiting on it. Sailboats out on open water steer their
## own way (Helm) and keep clear of the others themselves; for them this is only
## the check against touching another hull.
##
## Ferries can't leave their routes, and in places two routes run too close for
## two hulls to pass (out of neighbouring slips, say). Each such stretch is a
## Corridor that one ferry at a time reserves before going in.

signal vessel_registered(vessel: Vessel)

const SAIL_NAMES := ["Windsong", "Blue Heron", "Sea Otter", "Kittiwake", "Halcyon", "Second Wind",
	"Puffin", "Moonraker", "Tern", "Salt Spray", "Whimbrel", "Northern Light", "Selkie", "Dovekie",
	"Sandpiper", "Wayfarer", "Petrel", "Fair Isle", "Larkspur", "Merganser", "Loon", "Skerry",
	"Cormorant II", "Seabright", "Gannet", "Islay", "Brant", "Westerly"]
const CARGO_NAMES := ["Pacific Trader", "Nordic Star", "Cascade Carrier", "Salish Voyager",
	"Coastal Venture", "Georgia Strait", "Harbour Pride", "Ocean Ranger", "Juan de Fuca", "Arctic Tern"]
const YACHT_NAMES := ["Serenity", "Knot Working", "Reel Time", "Sea Esta", "Island Time", "Aquavit",
	"Blue Moon", "Liquid Asset", "Wanderlust", "Sundowner", "Pacific Rose", "Osprey", "Second Star", "Driftaway",
	"Tide Runner", "Madrona Lady", "Free Spirit", "Orca Bay"]
const FISH_NAMES := ["Northern Dawn", "Ocean Harvest", "Kristi Ann", "Sea Wolf", "Arctic Fox", "Pacific Pride",
	"Mary Ellen", "Silver Bay", "Westward", "Sea Rover", "Kodiak Queen", "Morning Star", "Lady Grace", "Provider"]
const MAX_CARGO := 2
const CARGO_GAP := Vector2(35.0, 90.0)   # game minutes between cargo ships
const RANK_SAIL := 1000
const RANK_POWER := 1200
const RANK_FISH := 1500
const RANK_CARGO := 2000
const CONVOY_GAP := Vector2(150.0, 360.0)  # game minutes between navy convoys
const NAUTILUS_ODDS := 20  # about one convoy in this many is the Nautilus's
const RANK_FERRY := 3000
# Kept between hulls (their capsules already stand a little proud of the hulls).
const MARGIN := 1.2
# Two ferry hulls (as capsule segments) are in each other's way closer than their
# two hull radii and this: MARGIN, the extra kept clear of a higher rank's path,
# and three metres over.
const CORRIDOR_CLEAR := 5.7
const POSE_STEP := 6.0
# Radar-style give way (path-following vessels): any higher-ranked vessel within
# CPA_RANGE whose closest point of approach comes inside CPA_KEEP (plus both hulls)
# within CPA_HORIZON seconds makes the lower one slow, letting it pass ahead (so
# it passes astern of it), down to a stop if it has to.
const CPA_RANGE := 400.0
const CPA_HORIZON := 90.0
const CPA_KEEP := 40.0
const CPA_FACTORS := [1.0, 0.7, 0.45, 0.25, 0.1, 0.0]
# Held up this long without making way, a vessel stops giving way to paths and
# CPAs (only hulls still count) for STUCK_GO seconds and works its own way out.
const STUCK_AFTER := 8.0
const STUCK_GO := 10.0

var sim: Simulation
var nav: NavGrid
var rng := RandomNumberGenerator.new()
var vessels: Array[Vessel] = []
var sailboats: Array[Sailboat] = []
var motor_yachts: Array[MotorYacht] = []
var convoy: Array[NavalVessel] = []
var cargo_ships: Array[CargoShip] = []
var lanes: ShippingLanes   # the cargo channels, if the map has any
var fishing_boats: Array[FishingBoat] = []
var grounds: Array[FishingGround] = []
var anchorages: Array[Anchorage] = []
var pilotage: Pilotage
var berths := {}            # marina id -> Array of the MarinaBoat holding each berth (or null)
var corridors := {}         # route id -> Array of the Corridors along it
var _shared := {}           # route id -> true if two or more boats sail it (each keeps to her own lane)
var _lock := {}             # harbour -> the vessel manoeuvring there
# Rebuilt each frame before the vessels move (_update_clearances): the vessels
# under way, and the still ones (at a berth, at anchor) bucketed by where they lie,
# so a check against hulls nearby needn't look at every boat in every marina.
const STILL_CELL := 64.0
var _movers: Array[Vessel] = []
var _still := {}            # Vector2i cell -> Array[Vessel] lying (partly) in it
var _still_reach := 0.0     # the most any still hull reaches from its centre
var _grid_built := false
var _queue := {}            # harbour -> the vessels waiting to go in, in the order they got there
var _wait_spots := {}       # harbour -> where boats wait to go in (see wait_spot)
var _cargo_timer := 0.0
var _next := 0
var _cargo_named := 0
var _convoy_timer := 0.0
var _convoys := 0
var coast_guard: Array[CoastGuardBoat] = []


## Synchronous entry point for tools that prepare charts ahead of setup.
func prepare(s: Simulation) -> void:
	sim = s
	var charts := MarineCharts.new(s.map, s.terrain)
	charts.build()
	_use_charts(charts)


func _use_charts(charts: MarineCharts) -> void:
	nav = charts.nav
	grounds = charts.grounds
	anchorages = charts.anchorages


func setup(s: Simulation, charts: MarineCharts = null, frames: BuildFrameBudget = null) -> void:
	sim = s
	name = "MarineTraffic"
	# Before the vessels move this frame.
	process_priority = -10
	rng.seed = s.map.map_seed * 7 + 11
	var t0 := Time.get_ticks_msec()
	if charts != null:
		_use_charts(charts)
	elif nav == null:
		prepare(s)
	_find_corridors()
	for f in s.ferries:
		f.claim_corridors_at_start()
	for f in s.ferries:
		_register(f, RANK_FERRY)
	for m in s.map.marinas:
		var row := []
		row.resize(Layout.MARINA_BERTHS + m.slips.size())
		berths[m.id] = row
	await _spawn_sailboats(frames)
	if frames and not await frames.can_continue():
		return
	_spawn_fishing_boats()
	pilotage = Pilotage.new(self)
	coast_guard = CoastGuardBoat.spawn_fleet(self)
	if not s.map.shipping_channels.is_empty():
		lanes = ShippingLanes.trace(s.terrain, s.map.half_size, s.terrain.mainland.axis, s.map.shipping_channels)
	_spawn_cargo(true)
	_cargo_timer = rng.randf_range(CARGO_GAP.x, CARGO_GAP.y) * 0.5
	_convoy_timer = rng.randf_range(CONVOY_GAP.x, CONVOY_GAP.y) * 0.3
	print("Marine traffic: %d marinas, %d sailboats, %d motor yachts, %d fish quays, %d fishing grounds, %d fishing boats, %d pilot boats, %d tugs, %d cargo ships (%d ms)" % [
		s.map.marinas.size(), sailboats.size(), motor_yachts.size(), s.map.quays.size(), grounds.size(), fishing_boats.size(),
		pilotage.pilot_boats.size(), pilotage.tugs.size(), cargo_ships.size(), Time.get_ticks_msec() - t0])


func register(v: Vessel, base_rank: int) -> void:
	_register(v, base_rank)


func _register(v: Vessel, base_rank: int) -> void:
	v.rank = base_rank + _next
	_next += 1
	vessels.append(v)
	vessel_registered.emit(v)


func remove(v: Vessel) -> void:
	vessels.erase(v)
	if v is Ferry:
		# Sold: whatever water she held is free, and her routes' corridors are found afresh.
		for id in corridors:
			for c: Corridor in corridors[id]:
				if c.owner == v:
					c.owner = null
				c.boats.erase(v)
	if v is NavalVessel:
		convoy.erase(v)
	if v is CargoShip:
		cargo_ships.erase(v)
	elif v is Sailboat:
		sailboats.erase(v)
	elif v is MotorYacht:
		motor_yachts.erase(v)
	elif v is FishingBoat:
		fishing_boats.erase(v)
	if pilotage:
		pilotage.remove(v)


# --- Ferry corridors ---------------------------------------------------------------

## Where two ferry routes run too close for both to be sailed at once:
## `span[route id]` is the stretch of each (curve offsets from the route's A end)
## where a hull would be in the other route's way, `owner` the ferry that has the
## corridor reserved. One per pair of routes, however many places they meet.
## `docked[route id]` says whether a ferry docked at that route's A end (x) or
## B end (y) is itself in the other route's way (the other route runs past the
## slip that close).
class Corridor:
	var span := {}
	var docked := {}
	var boats: Array[Ferry] = []    # every boat on its routes
	var owner: Ferry = null
	var key := ""                   # the same for the corridor found afresh


## Finds the corridors afresh, for the boats on the routes now (after one takes
## new stops). Each keeps its owner if that boat still sails one of its routes.
func refresh_corridors() -> void:
	var owners := {}
	for id in corridors:
		for c: Corridor in corridors[id]:
			if c.owner != null:
				owners[c.key] = c.owner
	_find_corridors()
	for id in corridors:
		for c: Corridor in corridors[id]:
			var f: Ferry = owners.get(c.key)
			if f != null and c.owner == null and f.route.id in c.span:
				c.owner = f
	for f in sim.ferries:
		f.reclaim_corridors()


func _find_corridors() -> void:
	corridors.clear()
	_shared.clear()
	var routes := sim.map.routes
	for r in routes:
		corridors[r.id] = []
		if boats_on(r).size() > 1:
			_shared[r.id] = true
	for i in routes.size():
		for j in range(i + 1, routes.size()):
			var r1 := routes[i]
			var r2 := routes[j]
			var f1 := biggest_on(r1)
			var f2 := biggest_on(r2)
			if f1 == null or f2 == null:
				continue   # no boat sails it (its schedule could not be run)
			var w1 := _in_the_way(f1, r1, f2, r2)
			var w2 := _in_the_way(f2, r2, f1, r1)
			var span1: Vector2 = w1[0]
			var span2: Vector2 = w2[0]
			if span1.x > span1.y or span2.x > span2.y:
				continue
			var c := Corridor.new()
			var route_keys := [r1.key, r2.key]
			route_keys.sort()
			c.key = JSON.stringify(["crossing", route_keys])
			c.span[r1.id] = span1
			c.span[r2.id] = span2
			c.docked[r1.id] = w1[1]
			c.docked[r2.id] = w2[1]
			c.boats = boats_on(r1) + boats_on(r2)
			corridors[r1.id].append(c)
			corridors[r2.id].append(c)
	# Two boats on one route pass on their own lanes, but come in and go out of
	# each slip on the centreline: one at a time there, from the slip out to
	# where she is on her lane.
	for r in routes:
		var boats := boats_on(r)
		if boats.size() < 2:
			continue
		# Keep the opposite ferry clear until the departing hull's stern is on its lane.
		var reach := minf(
			Ferry.LANE_OUT + Ferry.lane_ease(r.length) + FerryHullDimensions.MAX_HALF_LENGTH,
			r.length * 0.5
		)
		for end_a in [true, false]:
			var c := Corridor.new()
			c.key = JSON.stringify(["approach", r.key, sim.map.towns[r.a if end_a else r.b].key])
			c.span[r.id] = Vector2(-60.0, reach) if end_a else Vector2(r.length - reach, r.length + 60.0)
			c.docked[r.id] = Vector2i(1, 0) if end_a else Vector2i(0, 1)
			c.boats = boats
			corridors[r.id].append(c)


## Whether two or more boats sail `r`, each on her own lane.
func shared(r: MapData.Route) -> bool:
	return _shared.has(r.id)


## Every boat with `r` among her legs, or on it now (lying at a slip on the route
## she sailed in on, before she takes new stops' first leg).
func boats_on(r: MapData.Route) -> Array[Ferry]:
	var out: Array[Ferry] = []
	for f in sim.ferries:
		if not f.assigned:
			continue   # (bought, not yet given stops: she sails nothing)
		if r in f.legs or f.route == r:
			out.append(f)
	return out


## The biggest boat on `r` (the one whose hull reaches furthest), or null.
func biggest_on(r: MapData.Route) -> Ferry:
	var best: Ferry = null
	for f in boats_on(r):
		if best == null or f.half_seg + f.hull_radius > best.half_seg + best.hull_radius:
			best = f
	return best


## The first boat on `r`, or null.
func ferry_on(r: MapData.Route) -> Ferry:
	for f in sim.ferries:
		if f.assigned and r in f.legs:
			return f
	return null


## [the stretch of `f`'s route (first to last curve offset, padded a little) over
## which its hull comes within reach of `other`'s hull anywhere along its route
## (empty, x > y, if none), whether `f` docked at its A / B end is (x / y)].
func _in_the_way(f: Ferry, r: MapData.Route, other: Ferry, other_r: MapData.Route) -> Array:
	var ta := PackedVector2Array()
	var tb := PackedVector2Array()
	for way in _ways(other_r):
		var poses := _route_poses(other, other_r, way[0], way[1])
		ta.append_array(poses[0])
		tb.append_array(poses[1])
	var theirs := [ta, tb]
	var gap := f.hull_radius + other.hull_radius + CORRIDOR_CLEAR
	# Their poses bucketed by where they are; two hulls that close are within a
	# bucket of each other.
	var cell := maxf(f.half_seg, other.half_seg) * 2.0 + gap
	var buckets := {}
	for j in theirs[0].size():
		var m: Vector2 = (theirs[0][j] + theirs[1][j]) * 0.5
		var key := Vector2i(floori(m.x / cell), floori(m.y / cell))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(j)
	var lo := INF
	var hi := -INF
	var ends := Vector2i.ZERO
	var s0 := -f.dock_inset()
	for way in _ways(r):
		var mine := _route_poses(f, r, way[0], way[1])
		var last: int = mine[0].size() - 1
		for k in mine[0].size():
			var a: Vector2 = mine[0][k]
			var b: Vector2 = mine[1][k]
			var mid := (a + b) * 0.5
			var near := []
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					near.append_array(buckets.get(Vector2i(floori(mid.x / cell) + dx, floori(mid.y / cell) + dy), []))
			for j in near:
				if _seg_dist(a, b, theirs[0][j], theirs[1][j]) < gap:
					lo = minf(lo, s0 + k * POSE_STEP)
					hi = maxf(hi, s0 + k * POSE_STEP)
					if k == 0:
						ends.x = 1
					if k == last:
						ends.y = 1
					break
	if lo > hi:
		return [Vector2(1, 0), ends]
	return [Vector2(maxf(lo - 12.0, s0), minf(hi + 12.0, r.length - s0)), ends]


## A ferry's hull every POSE_STEP along its crossing, dock to dock, `k` out on
## her lane A → B (`toward_b`) or B → A, as [ends a, ends b].
## The ways a hull goes along `r`, as [toward B, how far out on her lane]: the
## centreline, and on a shared route each lane (and the centreline, for a boat
## still moving over).
func _ways(r: MapData.Route) -> Array:
	if not shared(r):
		return [[true, 0.0]]
	return [[true, 0.0], [true, 1.0], [false, 1.0]]


func _route_poses(f: Ferry, r: MapData.Route, toward_b: bool, k: float) -> Array:
	var ea := PackedVector2Array()
	var eb := PackedVector2Array()
	var half := f.half_seg
	var s := -f.dock_inset()
	var end := r.length + f.dock_inset()
	while s <= end + 0.03:
		var p := f.lane_pose_on(r, s, toward_b, k)
		var t2 := Vector2(sin(p.w), cos(p.w)) * half
		ea.append(Vector2(p.x, p.z) - t2)
		eb.append(Vector2(p.x, p.z) + t2)
		s += POSE_STEP
	return [ea, eb]


# --- Sailboats ----------------------------------------------------------------------


func _spawn_sailboats(frames: BuildFrameBudget) -> void:
	var names := SAIL_NAMES.duplicate()
	for i in range(names.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: String = names[i]
		names[i] = names[j]
		names[j] = t
	var k := 0
	var sail_types := VesselTypes.sailboats()
	var yacht_types := VesselTypes.motor_yachts()
	var yacht_names := YACHT_NAMES.duplicate()
	for i in range(yacht_names.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: String = yacht_names[i]
		yacht_names[i] = yacht_names[j]
		yacht_names[j] = t
	for m in sim.map.marinas:
		for b in Layout.MARINA_BERTHS:
			if rng.randf() > 0.6:
				continue
			# About a third of the boats kept at the marinas are motor yachts.
			if rng.randf() < 0.35:
				var y := MotorYacht.new()
				sim.add_child(y)
				var ysp := VesselTypes.pick(yacht_types, rng)
				y.setup(self, yacht_names[motor_yachts.size() % yacht_names.size()], ysp, m, b,
						rng.randi_range(0, ysp.variants - 1), rng.randf_range(2.0, 120.0))
				berths[m.id][b] = y
				motor_yachts.append(y)
				_register(y, RANK_POWER)
				continue
			var boat := Sailboat.new()
			sim.add_child(boat)
			boat.setup(self, names[k % names.size()], VesselTypes.pick(sail_types, rng), m, b, rng.randf_range(2.0, 90.0))
			berths[m.id][b] = boat
			sailboats.append(boat)
			_register(boat, RANK_SAIL)
			k += 1
	_spawn_slip_boats(names, yacht_names)
	# A few already out sailing, so the water isn't empty at first light.
	for boat in sailboats:
		if frames and not await frames.can_continue():
			return
		if rng.randf() < 0.3:
			boat.depart(rng.randf_range(0.2, 0.7))
	# A few lay at anchor in a cove overnight.
	for y in motor_yachts:
		if frames and not await frames.can_continue():
			return
		if rng.randf() < 0.3:
			y.start_at_anchor()


## Boats kept in the finger slips along the marinas' branch docks (as WorldBuilder
## laid them out): the same sailboats and motor boats as the rest, but they go
## out about a fifth as often, and always come back to their own slip.
const SLIP_DWELL_SCALE := 5.0
func _spawn_slip_boats(names: Array, yacht_names: Array) -> void:
	var sail_types := VesselTypes.sailboats().filter(func(t: VesselSpec) -> bool: return t.id != "cruiser")
	for m in sim.map.marinas:
		for i in m.slips.size():
			var slip: Dictionary = m.slips[i]
			var b := Layout.MARINA_BERTHS + i
			var first := rng.randf_range(30.0, 1440.0 * 2.0)
			var boat: MarinaBoat
			if slip.sail:
				var sb := Sailboat.new()
				sim.add_child(sb)
				sb.dwell_scale = SLIP_DWELL_SCALE
				sb.setup(self, names[sailboats.size() % names.size()], VesselTypes.pick(sail_types, rng), m, b, first)
				sailboats.append(sb)
				_register(sb, RANK_SAIL)
				boat = sb
			else:
				var y := MotorYacht.new()
				sim.add_child(y)
				y.dwell_scale = SLIP_DWELL_SCALE
				y.setup(self, yacht_names[motor_yachts.size() % yacht_names.size()], VesselTypes.slip_powerboat(slip.model), m, b, 0, first)
				motor_yachts.append(y)
				_register(y, RANK_POWER)
				boat = y
			berths[m.id][b] = boat


## Picks a free berth for `boat` to sail to (another marina if there is one,
## otherwise back home) and reserves it. Returns [marina, berth] or [].
func reserve_berth(boat: MarinaBoat) -> Array:
	if boat.berth >= Layout.MARINA_BERTHS:
		return [boat.marina, boat.berth]   # slip boats go out and come home
	var options: Array = []
	for m in sim.map.marinas:
		if m == boat.marina and sim.map.marinas.size() > 1 and rng.randf() < 0.85:
			continue
		var row: Array = berths[m.id]
		for b in Layout.MARINA_BERTHS:
			if row[b] == null or row[b] == boat:
				options.append([m, b])
	if options.is_empty():
		return []
	var pick: Array = options[rng.randi_range(0, options.size() - 1)]
	berths[pick[0].id][pick[1]] = boat
	return pick


func release_berth(m: MapData.Marina, b: int, boat: MarinaBoat) -> void:
	if berths[m.id][b] == boat:
		berths[m.id][b] = null


## One boat at a time backs out of, or noses into, a harbour's berths: they turn
## across each other's lanes there. Boats waiting their turn to come in (see
## queue_for) go in the order they got there, before any boat leaving.
func try_lock(h: MapData.Harbour, who: Vessel) -> bool:
	var holder := lock_holder(h)
	if holder != null and holder != who:
		return false
	var q: Array = _queue.get(h, [])
	while not q.is_empty() and not is_instance_valid(q[0]):
		q.pop_front()
	if not q.is_empty() and q[0] != who:
		return false
	q.erase(who)
	_lock[h] = who
	return true


## Joins the line of boats waiting to go in to `h`.
func queue_for(h: MapData.Harbour, who: Vessel) -> void:
	if not _queue.has(h):
		_queue[h] = []
	if not _queue[h].has(who):
		_queue[h].append(who)


## Leaves the line for `h` (it has somewhere else to be).
func leave_queue(h: MapData.Harbour, who: Vessel) -> void:
	if _queue.has(h):
		_queue[h].erase(who)


func lock_holder(h: MapData.Harbour) -> Vessel:
	var who: Variant = _lock.get(h)
	return who if is_instance_valid(who) else null


func unlock(h: MapData.Harbour, who: Vessel) -> void:
	if h != null and _lock.get(h) == who:
		_lock.erase(h)


# --- Fishing boats ------------------------------------------------------------------

## A boat or two at each fish quay. Those that would have gone out before the map
## opens are already out on their grounds.
func _spawn_fishing_boats() -> void:
	if grounds.is_empty():
		return
	var types := VesselTypes.fishing_boats()
	var k := sim.map.map_seed
	for q in sim.map.quays:
		var n := 2 if rng.randf() < 0.6 else 1
		for b in n:
			var boat := FishingBoat.new()
			sim.add_child(boat)
			var sp := VesselTypes.pick(types, rng)
			boat.setup(self, FISH_NAMES[k % FISH_NAMES.size()], sp, q, b, rng.randi_range(0, sp.variants - 1))
			k += 1
			fishing_boats.append(boat)
			_register(boat, RANK_FISH)
	for boat in fishing_boats:
		if rng.randf() < 0.75:
			boat.start_at_sea()


## A ground for `boat` to work today, free of other boats, and reserved for it:
## the better grounds more often, the nearer ones more often. Null if none is free.
func reserve_ground(boat: FishingBoat) -> FishingGround:
	var home := boat.pos2()
	var total := 0.0
	var free: Array[FishingGround] = []
	var weights: Array[float] = []
	for g in grounds:
		if g.worked_by != null and g.worked_by != boat and is_instance_valid(g.worked_by):
			continue
		var w := g.richness / (1.0 + g.center.distance_to(home) / 900.0)
		free.append(g)
		weights.append(w)
		total += w
	if free.is_empty():
		return null
	var r := rng.randf() * total
	for i in free.size():
		r -= weights[i]
		if r <= 0.0 or i == free.size() - 1:
			free[i].worked_by = boat
			return free[i]
	return null


func release_ground(g: FishingGround, boat: FishingBoat) -> void:
	if g != null and g.worked_by == boat:
		g.worked_by = null


# --- Anchorages ---------------------------------------------------------------------

## A free spot in a cove for `boat`, reserved for it: the more sheltered coves
## more often, the nearer ones (to `from`) more often. Null if none is free.
func reserve_spot(boat: Vessel, from: Vector2) -> Anchorage.Spot:
	var free: Array[Anchorage.Spot] = []
	var weights: Array[float] = []
	var total := 0.0
	for a in anchorages:
		for sp in a.spots:
			if sp.taken_by != null and is_instance_valid(sp.taken_by) and sp.taken_by != boat:
				continue
			var w := a.shelter * a.shelter / (1.0 + sp.pos.distance_to(from) / 1050.0)
			free.append(sp)
			weights.append(w)
			total += w
	if free.is_empty():
		return null
	var r := rng.randf() * total
	for i in free.size():
		r -= weights[i]
		if r <= 0.0 or i == free.size() - 1:
			free[i].taken_by = boat
			return free[i]
	return null


func release_spot(sp: Anchorage.Spot, boat: Vessel) -> void:
	if sp != null and sp.taken_by == boat:
		sp.taken_by = null


# --- Cargo ships --------------------------------------------------------------------

func _spawn_cargo(midway := false) -> void:
	if lanes != null and not lanes.centrelines.is_empty():
		_spawn_cargo_in_lane(midway)
		return
	var hs := sim.map.half_size
	for attempt in 8:
		# Ships use the passage: in at one open end of the channel, out at the other.
		var ends := [0, 1] if sim.terrain.mainland.axis == 0 else [2, 3]
		var flip := rng.randi_range(0, 1)
		var side_a: int = ends[flip]
		var side_b: int = ends[1 - flip]
		var a := _edge_point(side_a, hs + 240.0)
		var b := _edge_point(side_b, hs + 240.0)
		if not _open_water(a, _edge_normal(side_a)) or not _open_water(b, _edge_normal(side_b)):
			continue
		var pts := nav.find_path(a, b, true)
		if pts.size() < 2:
			continue
		# Run in from (and out to) well beyond the map, into the haze.
		pts.insert(0, a + _edge_normal(side_a) * 480.0)
		pts.append(b + _edge_normal(side_b) * 480.0)
		# Kept right all the way out, so ships coming and going there pass too.
		var sp := VesselTypes.pick(VesselTypes.cargo_ships(), rng)
		pts = nav.finish(pts, 30.0, 42.0, 3, sp.half_beam + 6.0, 0.0)
		# finish() hands back the raw track if no smoothing stays afloat; out past the
		# map's edge that could cut a headland of the mainland.
		if not nav.afloat(pts, sp.half_beam):
			continue
		var path := NavPath.new(pts)
		var s0 := path.length * rng.randf_range(0.3, 0.55) if midway else 0.0
		if not is_clear(path.sample(s0), 270.0) or _meets_head_on(path):
			continue
		var ship := CargoShip.new()
		sim.add_child(ship)
		ship.setup(self, CARGO_NAMES[(sim.map.map_seed + _cargo_named) % CARGO_NAMES.size()], sp, path, s0,
				rng.randi_range(0, sp.variants - 1))
		_cargo_named += 1
		cargo_ships.append(ship)
		_register(ship, RANK_CARGO)
		return


## A cargo ship up or down one of the shipping channels, on her own lane right
## of the buoyed centreline, from far beyond one end of the map to far beyond the other.
func _spawn_cargo_in_lane(midway: bool) -> void:
	for attempt in 8:
		var i := rng.randi_range(0, lanes.centrelines.size() - 1)
		var pts := lanes.track(i, rng.randf() < 0.5)
		var sp := VesselTypes.pick(VesselTypes.cargo_ships(), rng)
		pts = nav.smooth(pts, 2, 30.0)
		var path := NavPath.new(pts)
		var s0 := path.length * rng.randf_range(0.3, 0.6) if midway else 0.0
		if not is_clear(path.sample(s0), 270.0):
			continue
		var ship := CargoShip.new()
		sim.add_child(ship)
		ship.setup(self, CARGO_NAMES[(sim.map.map_seed + _cargo_named) % CARGO_NAMES.size()], sp, path, s0,
				rng.randi_range(0, sp.variants - 1))
		_cargo_named += 1
		cargo_ships.append(ship)
		_register(ship, RANK_CARGO)
		return


## A navy convoy through the western channel: a nuclear submarine with a navy
## tug flanking her on each side; about one time in NAUTILUS_ODDS, the
## Nautilus in her place. Returns false if no clear way through was found.
func spawn_convoy(force_nautilus := false) -> bool:
	var hs := sim.map.half_size
	const SPREAD := 48.0
	for attempt in 8:
		var ends := [0, 1] if sim.terrain.mainland.axis == 0 else [2, 3]
		var flip := rng.randi_range(0, 1)
		var side_a: int = ends[flip]
		var side_b: int = ends[1 - flip]
		var a := _edge_point(side_a, hs + 240.0, true)
		var b := _edge_point(side_b, hs + 240.0, true)
		if not _open_water(a, _edge_normal(side_a)) or not _open_water(b, _edge_normal(side_b)):
			continue
		var pts := nav.find_path(a, b, true)
		if pts.size() < 2:
			continue
		pts.insert(0, a + _edge_normal(side_a) * 480.0)
		pts.append(b + _edge_normal(side_b) * 480.0)
		pts = nav.finish(pts, 30.0, 42.0, 3, SPREAD + 12.0, 0.0)
		# Room for the flankers either side all the way through.
		if not nav.afloat(pts, SPREAD + 12.0):
			continue
		var path := NavPath.new(pts)
		if not is_clear(path.sample(0.0), 270.0):
			continue
		_convoys += 1
		var nautilus := force_nautilus or rng.randi_range(1, NAUTILUS_ODDS) == 1
		var sub := NavalVessel.new()
		sim.add_child(sub)
		sub.setup(
			self,
			"Nautilus" if nautilus else "Submarine %d" % (700 + _convoys),
			"nautilus" if nautilus else "sub",
			path,
			0.0
		)
		convoy.append(sub)
		_register(sub, RANK_CARGO)
		for side: float in [-1.0, 1.0]:
			var tug := NavalVessel.new()
			sim.add_child(tug)
			tug.setup(
				self,
				"Navy tug %d" % (40 + 2 * _convoys + int(side > 0.0)),
				"tug",
				path,
				0.0,
				sub,
				Vector2(side * SPREAD, 20.0)
			)
			convoy.append(tug)
			_register(tug, RANK_CARGO)
		print(
			(
				"Navy convoy %d through the channel%s"
				% [_convoys, " — the Nautilus!" if nautilus else ""]
			)
		)
		return true
	return false


## True if `path` starts where another ship's ends (they'd meet bow to bow out
## beyond the edge, with nowhere to plan round each other).
func _meets_head_on(path: NavPath) -> bool:
	for ship in cargo_ships:
		var end := ship.path.pts[ship.path.pts.size() - 1]
		if end.distance_to(path.pts[0]) < 660.0:
			return true
	return false


func _edge_point(side: int, e: float, west := false) -> Vector2:
	var t := rng.randf_range(-0.7, -0.15 if west else 0.7) * sim.map.half_size
	match side:
		0:
			return Vector2(-e, t)
		1:
			return Vector2(e, t)
		2:
			return Vector2(t, -e)
	return Vector2(t, e)


## True if the run out from `p` along `out`, past the nav grid, stays in deep water.
func _open_water(p: Vector2, out: Vector2) -> bool:
	for k in 13:
		var q := p + out * (k * 45.0)
		if sim.terrain.height_at(q.x, q.y) > -10.5:
			return false
	return true


func _edge_normal(side: int) -> Vector2:
	return [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][side]


## The smallest gap between `v`'s hull, were its centre at `p` heading along `h`
## (unit), and any other hull.
func hull_gap(v: Vessel, p: Vector2, h: Vector2) -> float:
	var a := p - h * v.half_seg
	var b := p + h * v.half_seg
	var best := INF
	var look := v.half_seg + v.hull_radius + 6.0
	var near: Array = vessels if not _grid_built else _movers + _still_in(Rect2(p, Vector2.ZERO).grow(look + _still_reach + 8.0))
	for o: Vessel in near:
		if o == v or not is_instance_valid(o) or Vessel.paired(v, o):
			continue
		var q := o.pos2()
		var r := look + o.half_seg + o.hull_radius
		if absf(q.x - p.x) > r or absf(q.y - p.y) > r:
			continue
		var oh := o.heading2() * o.half_seg
		best = minf(best, _seg_dist(a, b, q - oh, q + oh) - v.hull_radius - o.hull_radius)
	return best


## Where a boat bound for harbour `h` waits its turn to go in: near by, out of
## the harbour's own approaches (Harbour.wait_bounds), and if possible in water
## too close in for cargo ships, so it isn't in their way. One spot per harbour,
## spread a little for each berth.
func wait_spot(h: MapData.Harbour, b: int) -> Vector2:
	if not _wait_spots.has(h):
		var best := Vector2.INF
		var best_score := INF
		var bounds := h.wait_bounds()
		var ap := h.approach()
		var approach := h.at(ap.x, ap.y)
		var a2 := Vector2(approach.x, approach.z)
		for u in range(int(bounds.x), int(bounds.x) + 180, 18):
			for v in range(-210, 213, 18):
				if absf(v) < bounds.y or not h.wait_ok(u, v):
					continue
				var p3 := h.at(u, v)
				var p := Vector2(p3.x, p3.z)
				if not nav.open_at(p, false) or nav.find_path(a2, p, false).is_empty():
					continue
				var score := p.distance_to(a2) + (240.0 if nav.open_at(p, true) else 0.0)
				if score < best_score:
					best_score = score
					best = p
		if best == Vector2.INF:
			var p3 := h.at(ap.x + 60.0, ap.y)
			best = Vector2(p3.x, p3.z)
		_wait_spots[h] = best
	var spot: Vector2 = _wait_spots[h]
	var lat := Vector2(h.lateral().x, h.lateral().z)
	return spot + lat * (b - (h.berths() - 1) * 0.5) * h.wait_spacing()


## True if `p` is within `r` of a harbour: a marina's T-head, a wharf's face, or a
## ferry terminal's slips.
func near_harbour(p: Vector2, r: float) -> bool:
	var map := sim.map
	for m in map.marinas:
		var a := m.at(Layout.MARINA_HEAD_U, 0.0)
		if Vector2(a.x, a.z).distance_squared_to(p) < r * r:
			return true
	for q in map.wharves():
		var a := q.at(Layout.QUAY_FACE_U, 0.0)
		if Vector2(a.x, a.z).distance_squared_to(p) < r * r:
			return true
	for isl in map.dock_towns():
		var a := isl.shore + isl.dock_dir * Layout.DOCK_U
		if Vector2(a.x, a.z).distance_squared_to(p) < r * r:
			return true
	return false


## True if no hull (but `except`'s) is within `radius` of p.
func is_clear(p: Vector2, radius: float, except: Vessel = null) -> bool:
	for v in vessels:
		if v != except and v.pos2().distance_to(p) < radius + v.half_seg + v.hull_radius:
			return false
	return true


## Circles (x, z, radius) covering `o`'s hull and the path it is showing, for a
## boat planning its way round it.
func avoid_circles(o: Vessel, pad: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var p := o.pos2()
	out.append(Vector3(p.x, p.y, o.half_seg + o.hull_radius + pad))
	var look := minf(o.shown_look(), o.path_left()) if o.wants_to_move() else 0.0
	var d := o.half_seg
	while d < look:
		var q := o.ahead(d)
		out.append(Vector3(q.x, q.y, o.hull_radius + pad))
		d += maxf(o.hull_radius, 9.0)
	return out


# --- Right of way -------------------------------------------------------------------

func _process(delta: float) -> void:
	# Paused: nothing moves.
	if delta <= 0.0:
		return
	_cargo_timer -= Units.game_minutes(delta)
	if _cargo_timer <= 0.0:
		_cargo_timer = rng.randf_range(CARGO_GAP.x, CARGO_GAP.y)
		if cargo_ships.size() < MAX_CARGO:
			_spawn_cargo()
	_convoy_timer -= Units.game_minutes(delta)
	if _convoy_timer <= 0.0:
		_convoy_timer = rng.randf_range(CONVOY_GAP.x, CONVOY_GAP.y)
		if convoy.is_empty():
			spawn_convoy()
	pilotage.update(delta)
	_update_clearances()


## The hull at a run of poses along a vessel's path: its current pose, then every
## `claim_step` ahead up to `look`, each as a capsule segment (a[k] → b[k]) with
## the distance its centre has to go to get there.
class Claim:
	var a := PackedVector2Array()
	var b := PackedVector2Array()
	var ds := PackedFloat32Array()
	var box := Rect2()

	func _init(v: Vessel, look: float) -> void:
		var pts := PackedVector2Array()
		var d := 0.0
		while true:
			pts.append(v.ahead(d))
			ds.append(d)
			if d >= look:
				break
			d = minf(d + v.claim_step, look)
		var h0 := v.heading2()
		for k in pts.size():
			var h := h0
			if k > 0 and not v.crabbing():
				var t := pts[mini(k + 1, pts.size() - 1)] - pts[k - 1]
				if t.length_squared() > 1e-6:
					# Either way along the hull: keep the pose's ends where they were.
					h = t.normalized() * signf(t.normalized().dot(h0) + 1e-3)
			a.append(pts[k] - h * v.half_seg)
			b.append(pts[k] + h * v.half_seg)
		box = Rect2(a[0], Vector2.ZERO)
		for k in a.size():
			box = box.expand(a[k]).expand(b[k])

	func size() -> int:
		return a.size()


func _update_clearances() -> void:
	var hulls := {}
	var own := {}
	var shown := {}
	for v in vessels:
		if v.wants_to_move():
			var left := v.path_left()
			var mine := Claim.new(v, minf(v.self_look(), left))
			own[v] = mine
			hulls[v] = mine
			var sl := minf(v.shown_look(), left)
			if sl > 1.5:
				shown[v] = Claim.new(v, sl)
		else:
			hulls[v] = Claim.new(v, 0.0)
	_bucket(hulls, own)
	var dt := get_process_delta_time()
	for v in vessels:
		v.clear = INF
		v.cpa_cap = INF
		v.blocker = null
		v.blocked_by_hull = false
		if not own.has(v):
			v.stuck_t = 0.0
			continue
		# Stuck breaker: barely moving while it wants to, for long enough.
		if v.go_t > 0.0:
			v.go_t -= dt
		elif v.speed < 0.4 and not v.resting() and v.path_left() > 20.0 and v.hold > 20.0:
			v.stuck_t += dt
			if v.stuck_t > STUCK_AFTER:
				v.stuck_t = 0.0
				v.go_t = STUCK_GO
		else:
			v.stuck_t = 0.0
		var asserting := v.go_t > 0.0
		var mine: Claim = own[v]
		# Still hulls only count through the hull check, so only those near enough
		# to touch need looking at; every one under way may cross its path.
		var others: Array = _movers + _still_in(mine.box.grow(v.hull_radius + _still_reach + MARGIN))
		for o: Vessel in others:
			if o == v or Vessel.paired(v, o):
				continue
			var thr := v.hull_radius + o.hull_radius + MARGIN
			var reach := mine.box.grow(thr)
			var hull: Claim = hulls[o]
			if reach.intersects(hull.box):
				var k := _first_hit(mine, hull.a[0], hull.b[0], thr)
				if k > 0:
					_limit(v, o, mine.ds[k - 1], true)
			# Never wait on one that is waiting on you: get out of its way instead.
			# (A vessel steering its own way keeps out of others' paths itself.)
			if asserting:
				continue
			if o.rank > v.rank and not v.free_nav and o.wants_to_move() and not o.waits_for(v):
				_cpa_give_way(v, o)
			if o.rank > v.rank and not v.free_nav and shown.has(o) and not o.waits_for(v):
				var theirs: Claim = shown[o]
				if not reach.grow(1.5).intersects(theirs.box) or _touches(mine.a[0], mine.b[0], theirs, thr):
					continue
				for j in theirs.size():
					var k2 := _first_hit(mine, theirs.a[j], theirs.b[j], thr + 1.5, false)
					if k2 > 0:
						_limit(v, o, mine.ds[k2 - 1], false)


func _bucket(hulls: Dictionary, own: Dictionary) -> void:
	_movers.clear()
	_still.clear()
	_still_reach = 0.0
	for v in vessels:
		if own.has(v):
			_movers.append(v)
			continue
		_still_reach = maxf(_still_reach, v.half_seg + v.hull_radius)
		var box: Rect2 = (hulls[v] as Claim).box
		var c0 := Vector2i((box.position / STILL_CELL).floor())
		var c1 := Vector2i((box.end / STILL_CELL).floor())
		for x in range(c0.x, c1.x + 1):
			for y in range(c0.y, c1.y + 1):
				var k := Vector2i(x, y)
				if not _still.has(k):
					_still[k] = []
				_still[k].append(v)
	_grid_built = true


## The still vessels lying in the cells `box` touches (one may come up twice).
func _still_in(box: Rect2) -> Array:
	var out := []
	var c0 := Vector2i((box.position / STILL_CELL).floor())
	var c1 := Vector2i((box.end / STILL_CELL).floor())
	for x in range(c0.x, c1.x + 1):
		for y in range(c0.y, c1.y + 1):
			var k := Vector2i(x, y)
			if _still.has(k):
				out.append_array(_still[k])
	return out


## Its velocity as a radar would read it; one wanting to get going is reckoned
## to be about to, along its path.
static func _vel(v: Vessel, sp: float) -> Vector2:
	var d := v.ahead(6.0) - v.pos2()
	var h := d.normalized() if d.length_squared() > 1e-4 else v.heading2()
	return h * sp


## Closest point of approach of two tracks: [time, distance].
static func cpa(p: Vector2, vp: Vector2, q: Vector2, vq: Vector2) -> Vector2:
	var r := q - p
	var w := vq - vp
	var ww := w.length_squared()
	var t := 0.0 if ww < 1e-6 else clampf(-r.dot(w) / ww, 0.0, CPA_HORIZON)
	return Vector2(t, (r + w * t).length())


## `v` gives way to `o`: the fastest of CPA_FACTORS of its speed that keeps the
## CPA open (slowing lets `o` cross ahead), capped on v.cpa_cap.
func _cpa_give_way(v: Vessel, o: Vessel) -> void:
	var p := v.pos2()
	var q := o.pos2()
	var reach := CPA_RANGE + v.half_seg + o.half_seg
	if p.distance_squared_to(q) > reach * reach:
		return
	var need := CPA_KEEP + v.hull_radius + o.hull_radius + v.half_seg + o.half_seg
	var vq := _vel(o, maxf(o.speed, o.cruise * 0.4))
	var base := maxf(v.speed, v.cruise * 0.6)
	var now := cpa(p, _vel(v, base), q, vq)
	if now.y >= need or now.x <= 0.0:
		return
	for f: float in CPA_FACTORS:
		var c := cpa(p, _vel(v, base * f), q, vq)
		if c.y >= need or c.x <= 0.0:
			if base * f < v.cpa_cap:
				v.cpa_cap = base * f
				if f < 1.0 and v.clear > 30.0:
					v.blocker = o
			return
	v.cpa_cap = 0.0
	v.blocker = o


func _limit(v: Vessel, o: Vessel, c: float, by_hull: bool) -> void:
	if c < v.clear:
		v.clear = c
		v.blocker = o
		v.blocked_by_hull = by_hull


## First pose (from 1) in `mine` within `thr` of the segment c → d, or -1. With
## `closing`, a pose only counts if it is also nearer than the current one, so a
## vessel already too close to something can always move away from it.
static func _first_hit(mine: Claim, c: Vector2, d: Vector2, thr: float, closing := true) -> int:
	var sbox := Rect2(c, Vector2.ZERO).expand(d).grow(thr)
	var now := _seg_dist(mine.a[0], mine.b[0], c, d) if closing else INF
	for k in range(1, mine.size()):
		if not sbox.intersects(Rect2(mine.a[k], Vector2.ZERO).expand(mine.b[k])):
			continue
		var dk := _seg_dist(mine.a[k], mine.b[k], c, d)
		if dk < thr and dk < now - 0.03:
			return k
	return -1


## True if the segment a → b comes within `thr` of any pose in `other`.
static func _touches(a: Vector2, b: Vector2, other: Claim, thr: float) -> bool:
	for j in other.size():
		if _seg_dist(a, b, other.a[j], other.b[j]) < thr:
			return true
	return false


static func _seg_dist(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(_pt_seg(a, c, d), _pt_seg(b, c, d)), minf(_pt_seg(c, a, b), _pt_seg(d, a, b)))


static func _pt_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
