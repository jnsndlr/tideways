class_name MarineClearance
extends RefCounted
## Moving-vessel clearance, hull queries and the stationary-vessel index.

# Kept between hulls (their capsules already stand a little proud of the hulls).
const BERTHING_MARGIN := 0.25
const MARGIN := 1.2
# Radar-style give way (path-following vessels): any higher-ranked vessel within
# CPA_RANGE whose closest point of approach comes inside CPA_KEEP (plus both hulls)
# within CPA_HORIZON seconds makes the lower one slow, letting it pass ahead (so
# it passes astern of it), down to a stop if it has to.
const CPA_RANGE := 400.0
const CPA_HORIZON := 90.0
const CPA_KEEP := 40.0
const CPA_FACTORS := [1.0, 0.7, 0.45, 0.25, 0.1, 0.0]
# Sidesteps (m to starboard, then port) a vessel on rails tries before slowing to
# keep a CPA open, and how long it holds one before easing back to its path.
const DODGE_OFFSETS := [25.0, 50.0, 75.0, 100.0, -25.0, -50.0, -75.0]
# Passing abeam on a sidestep the lengths don't count, only the beams and this.
const DODGE_KEEP := 24.0
const DODGE_HOLD := 25.0
# Held up close by another vessel without making way this long, a vessel on
# rails sidesteps clear of it.
const CONTACT_AFTER := 3.0

# Rebuilt each frame before the vessels move (_update_clearances): the vessels
# under way, and the still ones (at a berth, at anchor) bucketed by where they lie,
# so a check against hulls nearby needn't look at every boat in every marina.
const STILL_CELL := 64.0
const MOVING_STRIP_WIDTH := 256.0
var native_current := false
var _movers: Array[Vessel] = []
var _moving_strips := {}  # x strip -> moving vessels in their original order
var _still := {}  # Vector2i cell -> Array[Vessel] lying (partly) in it
## Scratch slots are refilled in fleet order each update and hold no vessel references.
var _stationary_hulls: Array[Hull] = []
var _still_reach := 0.0  # the most any still hull reaches from its centre
var _batch_rows := PackedVector2Array()
var _grid_built := false
var _roster_ready := false
var _working: Array[Vessel] = []
var _slot := {}


## The smallest gap between `v`'s hull, were its centre at `p` heading along `h`
## (unit), and any other hull.
func hull_gap(
	vessels: Array[Vessel],
	v: Vessel,
	p: Vector2,
	h: Vector2,
	neighborhood: VesselNeighborhood = null
) -> float:
	if neighborhood and native_current:
		var gap := FleetKernel.hull_gap(v.get_instance_id(), p, h, v.half_seg, v.hull_radius)
		if not is_nan(gap):
			return gap
	var a := p - h * v.half_seg
	var b := p + h * v.half_seg
	var best := INF
	var look := v.half_seg + v.hull_radius + 6.0
	var near: Array = vessels
	if neighborhood:
		near = neighborhood.candidates(vessels, p, look)
	elif _grid_built:
		near = _movers + _still_in(Rect2(p, Vector2.ZERO).grow(look + _still_reach + 8.0))
	for o: Vessel in near:
		if o == v or not is_instance_valid(o):
			continue
		var q := o.pos2()
		var r := look + o.half_seg + o.hull_radius
		if absf(q.x - p.x) > r or absf(q.y - p.y) > r:
			continue
		if VesselYield.paired(v, o):
			continue
		var oh := o.heading2() * o.half_seg
		best = minf(best, segment_distance(a, b, q - oh, q + oh) - v.hull_radius - o.hull_radius)
	return best


## Current capsule endpoints and bounds used to reject distant checks.
## Only moving vessels extend this with a sampled path.
class Hull:
	var stern: Vector2
	var bow: Vector2
	var box: Rect2

	func place(v: Vessel) -> void:
		var centre := v.ahead(0.0)
		var along := v.heading2() * v.half_seg
		stern = centre - along
		bow = centre + along
		box = Rect2(stern, Vector2.ZERO).expand(bow)


## The hull at a run of poses along a vessel's path: its current pose, then every
## `claim_step` ahead up to `look`, each as a capsule segment (a[k] → b[k]) with
## the distance its centre has to go to get there.
class Claim:
	extends Hull

	var a := PackedVector2Array()
	var b := PackedVector2Array()
	var ds := PackedFloat32Array()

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
		var crabbing := v.crabbing()
		for k in pts.size():
			var h := h0
			if k > 0 and not crabbing:
				var t := pts[mini(k + 1, pts.size() - 1)] - pts[k - 1]
				if t.length_squared() > 1e-6:
					# Either way along the hull: keep the pose's ends where they were.
					h = t.normalized()
					h *= signf(h.dot(h0) + 1e-3)
			a.append(pts[k] - h * v.half_seg)
			b.append(pts[k] + h * v.half_seg)
		stern = a[0]
		bow = b[0]
		box = Rect2(stern, Vector2.ZERO)
		for k in a.size():
			box = box.expand(a[k]).expand(b[k])

	func size() -> int:
		return a.size()


func invalidate_roster() -> void:
	# Use the live fleet until the next service tick rebuilds the hull index.
	_grid_built = false
	_roster_ready = false
	native_current = false


func _prepare_roster(vessels: Array[Vessel]) -> void:
	if _roster_ready:
		return
	_working.clear()
	_slot.clear()
	_batch_rows.resize(vessels.size() * 11)
	for i in vessels.size():
		var v := vessels[i]
		_slot[v] = i
		var id := v.get_instance_id()
		_batch_rows[i * 11 + 10] = Vector2(id >> 22, id & 0x3fffff)
		if v is MarinaBoat and v._moored() and v.path == null:
			_batch_rows[i * 11 + 4] = Vector2(v.hull_radius, -1)
			_batch_rows[i * 11 + 5] = _batch_rows[i * 11 + 10]
			_batch_rows[i * 11 + 8] = Vector2(
				v.half_seg, vessels.find(v.consort) if v.consort else -1
			)
			v.clear = INF
			v.cpa_cap = INF
			v.blocker = null
			v.blocked_by_hull = false
			v.yielding.stuck_t = 0.0
		else:
			_working.append(v)
	_roster_ready = true


func update(vessels: Array[Vessel], dt: float, neighborhood: VesselNeighborhood = null) -> void:
	if not FleetKernel.available:
		neighborhood = null
	var working := vessels
	if neighborhood:
		_prepare_roster(vessels)
		working = _working
	var stationary_count := 0
	var pending: Dictionary[Vessel,float] = {}
	var hulls: Dictionary[Vessel, Hull] = {}
	var own := {}
	var shown_lengths: Dictionary[Vessel, float] = {}
	var shown: Dictionary[Vessel, Claim] = {}
	for v in working:
		if v.wants_to_move():
			var left := v.path_left()
			var look := minf(v.self_look(), left)
			# Open-water helms test current hulls only. When their entire
			# stopping corridor is empty, other vessels only need their current pose.
			var direction := (
				v.straight_prediction_direction() if neighborhood and v.free_nav else Vector2.ZERO
			)
			if direction != Vector2.ZERO:
				var start := v.ahead(0.0)
				var heading := v.heading2()
				var along := heading * v.half_seg
				var i: int = _slot[v] * 11
				var box := Rect2(start, Vector2.ZERO).expand(start + direction * look).grow(
					v.half_seg + 0.05
				)
				_batch_rows[i] = start - along
				_batch_rows[i + 1] = start + along
				_batch_rows[i + 2] = box.position
				_batch_rows[i + 3] = box.end
				_batch_rows[i + 4] = Vector2(v.hull_radius, 3)
				_batch_rows[i + 5] = start
				_batch_rows[i + 6] = direction
				_batch_rows[i + 7] = Vector2(look, v.claim_step)
				_batch_rows[i + 8] = Vector2(
					v.half_seg, _slot[v.consort] if v.consort and _slot.has(v.consort) else -1
				)
				_batch_rows[i + 9] = heading
				pending[v] = look
				own[v] = null
			else:
				var mine := Claim.new(v, look)
				own[v] = mine
				hulls[v] = mine
			var sl := minf(v.shown_look(), left)
			if sl > 1.5:
				# Clearance can change below, so freeze the distance before resolving conflicts.
				shown_lengths[v] = sl
		else:
			if stationary_count == _stationary_hulls.size():
				_stationary_hulls.append(Hull.new())
			var hull := _stationary_hulls[stationary_count]
			hull.place(v)
			hulls[v] = hull
			stationary_count += 1
	_stationary_hulls.resize(stationary_count)
	var neighbors := {}
	var limits := {}
	if neighborhood:
		_grid_built = false
		for v in working:
			if pending.has(v):
				continue
			var i: int = _slot[v]
			var h := hulls[v]
			var box := h.box
			if own.has(v):
				neighbors[v] = []
			_batch_rows[i * 11] = h.stern
			_batch_rows[i * 11 + 1] = h.bow
			_batch_rows[i * 11 + 2] = box.position
			_batch_rows[i * 11 + 3] = box.end
			_batch_rows[i * 11 + 4] = Vector2(
				v.hull_radius, (2 if v.free_nav else 1) if own.has(v) else 0
			)
			_batch_rows[i * 11 + 8] = Vector2(
				v.half_seg, vessels.find(v.consort) if v.consort else -1
			)
		var results := FleetKernel.candidates(_batch_rows)
		native_current = true
		var j := 0
		while j < results.size():
			var pair := results[j]
			if pair.x < 0:
				j += 1
				limits[vessels[int(-pair.x) - 1]] = [vessels[int(pair.y)], results[j].y]
			else:
				neighbors[vessels[int(pair.x)]].append(vessels[int(pair.y)])
			j += 1
	else:
		_bucket(vessels, hulls, own)
	for v in working:
		v.clear = INF
		v.cpa_cap = INF
		v.blocker = null
		v.blocked_by_hull = false
		if not v is Ferry:
			v.yielding.advance_timer(dt)
		if not own.has(v):
			continue
		var asserting := v.yielding.go_t > 0.0
		var mine: Claim = own[v]
		# The helm and the stuck breaker check only current hulls. Path-followers
		# still need every mover for their separate path and CPA horizons.
		if pending.has(v):
			if limits.has(v):
				var hit: Array = limits[v]
				_limit(v, hit[0], hit[1], true)
			continue
		var others: Array
		if neighborhood:
			others = neighbors[v]
		else:
			var movers := (
				_hull_movers(mine.box, v.hull_radius) if v.free_nav or asserting else _movers
			)
			others = movers + _still_in(mine.box.grow(v.hull_radius + _still_reach + MARGIN))
		for o: Vessel in others:
			if o == v or VesselYield.paired(v, o):
				continue
			# Straight-course boats already supplied their live position and
			# direction. Keep all CPA checks and all possible hull contacts.
			if pending.has(o) and _distant(mine.box, v, o, shown_lengths.get(o, 0.0)):
				continue
			var margin := MARGIN
			if v is MarinaBoat and o is MarinaBoat and v.entering_finger_beside(o):
				margin = BERTHING_MARGIN
			var thr := v.hull_radius + o.hull_radius + margin
			var reach := mine.box.grow(thr)
			var hull: Hull = hulls.get(o)
			if hull == null:
				hull = Hull.new()
				hull.place(o)
				hulls[o] = hull
			if reach.intersects(hull.box):
				var k := _first_hit(mine, hull.stern, hull.bow, thr)
				if k > 0:
					_limit(v, o, mine.ds[k - 1], true)
			# Never wait on one that is waiting on you: get out of its way instead.
			# (A vessel steering its own way keeps out of others' paths itself.)
			if asserting:
				continue
			if o.rank > v.rank and not v.free_nav and o.wants_to_move():
				_cpa_give_way(v, o)
			if o.rank > v.rank and not v.free_nav and shown_lengths.has(o):
				var theirs: Claim = shown.get(o)
				if theirs == null:
					theirs = Claim.new(o, shown_lengths[o])
					shown[o] = theirs
				if (
					not reach.grow(1.5).intersects(theirs.box)
					or _touches(mine.a[0], mine.b[0], theirs, thr)
					or o.yielding.waits_for(v)
				):
					continue
				for j in theirs.size():
					var k2 := _first_hit(mine, theirs.a[j], theirs.b[j], thr + 1.5, false)
					if k2 > 0:
						_limit(v, o, mine.ds[k2 - 1], false)
		if v is RailVessel:
			_contact_breaker(v, dt)


## The advertised path may be longer than the stopping distance. Expand
## by both hulls, the path margin and rounding slack at map coordinates.
func _distant(box: Rect2, viewer: Vessel, other: Vessel, shown: float) -> bool:
	var row: int = _slot[other] * 11
	var start := _batch_rows[row + 5]
	if other.rank > viewer.rank and not viewer.free_nav:
		var range_m := CPA_RANGE + viewer.half_seg + other.half_seg
		if viewer.pos2().distance_squared_to(start) <= range_m * range_m:
			return false
	var end := start + _batch_rows[row + 6] * shown
	var pad := viewer.hull_radius + other.hull_radius + MARGIN + other.half_seg + 1.55
	return not Rect2(start, Vector2.ZERO).expand(end).grow(pad).intersects(box)


## Jammed against a hull: sidestep away from it, as far as clears both hulls.
func _contact_breaker(v: RailVessel, dt: float) -> void:
	if not (v.speed < 0.3 and v.clear < 4.0 and is_instance_valid(v.blocker)):
		v.contact_t = 0.0
		return
	v.contact_t += dt
	if v.contact_t < CONTACT_AFTER or not v.can_dodge():
		return
	v.contact_t = 0.0
	var o := v.blocker
	var t := (v.ahead(1.0) - v.pos2()).normalized()
	# A ship moving sideways keeps its hull along the channel. Measuring from
	# the diagonal travel direction can reverse the escape into the other boat.
	if v.crabbing() or t == Vector2.ZERO:
		t = v.heading2()
	var lateral := RailVessel.starboard(t).dot(o.pos2() - v.pos2())
	# Exactly bow to bow, choose starboard. A zero sign gives three zero offsets.
	var side := 1.0 if lateral > 0.0 else -1.0
	var need := v.hull_radius + o.hull_radius + o.half_seg + MARGIN + 6.0
	for want: float in [-side * need, side * need, -side * need * 2.0]:
		var off := v.dodge + want
		if v.dodge_room(off):
			v.dodge_want = off
			v.dodge_hold = DODGE_HOLD
			return


## Use the same hull snapshots as conflict resolution, including scripted
## vessels whose predicted centre can differ from their current transform.
func _occupied_corridor(v: Vessel, corridor: Rect2, hulls: Dictionary[Vessel, Hull]) -> bool:
	var movers := _hull_movers(corridor, v.hull_radius)
	var still := _still_in(corridor.grow(v.hull_radius + _still_reach + MARGIN))
	for o: Vessel in movers + still:
		if (
			o != v
			and corridor.grow(v.hull_radius + o.hull_radius + MARGIN).intersects(hulls[o].box)
		):
			return true
	return false


## If the checking path fits in one strip, that strip contains every moving
## hull it can touch. On a boundary, use the full list to preserve blocker ties.
func _hull_movers(box: Rect2, radius: float) -> Array:
	var left := floori((box.position.x - radius - MARGIN) / MOVING_STRIP_WIDTH)
	var right := floori((box.end.x + radius + MARGIN) / MOVING_STRIP_WIDTH)
	if left != right:
		return _movers
	return _moving_strips.get(left, [])


func _bucket(vessels: Array[Vessel], hulls: Dictionary[Vessel, Hull], own: Dictionary) -> void:
	_movers.clear()
	_moving_strips.clear()
	_still.clear()
	_still_reach = 0.0
	for v in vessels:
		if own.has(v):
			_movers.append(v)
			var hull: Claim = own[v]
			# Only its present capsule matters to a hull check. Round outwards
			# before bucketing so floating-point boundaries stay conservative.
			var left := floori(
				floorf(minf(hull.a[0].x, hull.b[0].x) - v.hull_radius) / MOVING_STRIP_WIDTH
			)
			var right := floori(
				ceilf(maxf(hull.a[0].x, hull.b[0].x) + v.hull_radius) / MOVING_STRIP_WIDTH
			)
			for strip in range(left, right + 1):
				if not _moving_strips.has(strip):
					_moving_strips[strip] = []
				_moving_strips[strip].append(v)
			continue
		_still_reach = maxf(_still_reach, v.half_seg + v.hull_radius)
		var box := hulls[v].box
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
	if now.y >= need or now.x <= 0.0 or o.yielding.waits_for(v):
		return
	var abeam := DODGE_KEEP + v.hull_radius + o.hull_radius
	if v is RailVessel and v.can_dodge() and _dodge_clear(v, p, base, q, vq, abeam):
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


## Sidesteps `v` (starboard first) at speed `base` far enough to keep the CPA
## with `o` open, if there is water for it; true if it did.
func _dodge_clear(
	v: RailVessel, p: Vector2, base: float, q: Vector2, vq: Vector2, need: float
) -> bool:
	var t := _vel(v, 1.0)
	var right := RailVessel.starboard(t)
	# Already sidestepping this way and still clear: keep it.
	var tries: Array = [v.dodge_want] if absf(v.dodge_want) > 0.1 else []
	tries.append_array(DODGE_OFFSETS)
	for off: float in tries:
		# Where it will be by the time the sidestep is made, reckoned as if
		# made at once (slightly optimistic, hence the extra margin).
		var c := cpa(p + right * (off - v.dodge), t * base, q, vq)
		if c.y >= need and v.dodge_room(off):
			v.dodge_want = off
			v.dodge_hold = DODGE_HOLD
			return true
	return false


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
	var now := segment_distance(mine.a[0], mine.b[0], c, d) if closing else INF
	for k in range(1, mine.size()):
		if not sbox.intersects(Rect2(mine.a[k], Vector2.ZERO).expand(mine.b[k])):
			continue
		var dk := segment_distance(mine.a[k], mine.b[k], c, d)
		if dk < thr and dk < now - 0.03:
			return k
	return -1


## True if the segment a → b comes within `thr` of any pose in `other`.
static func _touches(a: Vector2, b: Vector2, other: Claim, thr: float) -> bool:
	for j in other.size():
		if segment_distance(a, b, other.a[j], other.b[j]) < thr:
			return true
	return false


static func segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(_pt_seg(a, c, d), _pt_seg(b, c, d)), minf(_pt_seg(c, a, b), _pt_seg(d, a, b)))


static func _pt_seg(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
