class_name Vehicle
extends Node3D
## A car or truck that follows a list of waypoints (in its parent's space) and calls
## back when it arrives. Terminals and ferries decide where it goes next. A tractor
## tows a trailer that pivots on its fifth wheel: the trailer's axles
## are dragged along after the hitch, so a rig cuts inside on the turns.

signal road_pose_cleared

const StreetTurn = preload("res://scripts/sim/street_turn.gd")
const StreetPriority = preload("res://scripts/sim/street_priority.gd")
const Crossing = preload("res://scripts/sim/plaza_priority.gd")

## Spacing of queued and parked vehicles (ferry rows; terminal queues are a little
## roomier): a vehicle takes as many as its length needs.
const SLOT := FerryClass.ROW_SPACING
## Radius (game units) the corners of a driven path are rounded to; long rigs swing
## wider. Each corner gives up at most half of either leg, so tight doglegs stay tight.
const TURN_RADIUS := 6.0
## Bumper-to-bumper gap (game units) a vehicle keeps behind its leader, and how far
## to the side of its own line the leader's tail can be and still be in its way.
const FOLLOW_GAP := 2.0
const FOLLOW_WIDTH := 2.4
## Held up this long (a knot of traffic waiting on itself), it edges on regardless
## for a second.
const MAX_HOLD := 4.0
## Any other vehicle under way within this much of its heading (cos) it also keeps
## behind: traffic on the same road, whoever sent it.
const SAME_WAY := 0.7

var plaza: RefCounted
var trial_merge := false
var trial_turn_clearance := false
var trial_opposing_gap := false
var bend_site: MapData.Town
var exit_site: MapData.Town
var road_site := ""
var fare_paid := 0.0

## Vehicles under way in the same simulation. Shared before entering the scene tree.
var road_traffic: RoadTraffic:
	get:
		if road_traffic == null:
			road_traffic = RoadTraffic.new()
		return road_traffic

var path := PackedVector3Array()
var speed := 24.0
var delay := 0.0
var pending_entry := false
var is_truck := false
var is_tall := false  # wants a ferry lane with headroom: trucks and high-roof vans
var model := ""  # VehicleData key ("" for the code-built car and truck)
var lane_v := 0.0  # lateral lane position while queued at a terminal
## Absolute game minute when this vehicle joined the queue.
var lot_arrival := 0.0
var missed_sailing := false
## True while driving from the road to a reserved holding lane.
var entering_lot := false:
	set(value):
		entering_lot = value
		if value and is_inside_tree():
			_ground_visual()
var length := 0.0  # bumper to bumper, rig included (game units)
var slots := 1  # queue / deck slots it takes
var dest := -1  # island id it is travelling to (-1: not set)
var center_offset := 0.0  # where the middle of the whole rig lies along its own z
var trailer: Node3D  # pivots at the fifth wheel (null for anything else)
## Palette choices made when this vehicle was built, including fixed-color trailers
## that can share their mesh across several paint indices.
var body_paint := -1
var trailer_paint := -1
var trailer_model := ""
## The vehicle it follows (the one sent off just before it, or the one ahead in its
## queue): while that is on the move it holds back behind its tail.
var leader: Vehicle
var front_position: Vector3:
	get:
		return global_transform * Vector3(0.0, 0.0, (center_offset + length * 0.5) / scale.z)
var _timed_turn := false
var _queue_following := false
var _paired_readers := false
var _exit_frame := Transform3D.IDENTITY
var _exit_guard := false
var _hitch := Vector3.ZERO  # the fifth wheel, in the tractor's frame (model units)
var _trailer_axle := Vector3.ZERO  # the trailer's axle centre, in the parent's space
var _trailer_reach := 0.0  # fifth wheel to that, in the parent's space
var _on_arrive := Callable()
var _drive_pitch := 0.0
var _grounded := false
var _body: Node3D  # visual body, pitched to follow the ramp grade
var _parking_yaw := NAN
var _listed := false
var _g_front := Vector3.ZERO  # global bumper, tail and heading as of its last move
var _g_tail := Vector3.ZERO
var _g_fwd := Vector3.FORWARD
var _held := 0.0  # seconds held up behind traffic
var _creep := 0.0  # seconds left edging on regardless


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON


## Real bumper-to-bumper metres for a model-backed vehicle, including a trailer.
func length_metres() -> float:
	return length / Units.VEHICLE_MODEL_SCALE


## Whether this vehicle is a van or small/straight truck (2x slots & 2x fare).
func is_van_or_small_truck() -> bool:
	return trailer == null and (is_truck or model.begins_with("van_"))


## Whether this vehicle is a large truck / tractor-trailer rig (~3x slots & 3x fare).
func is_large_truck() -> bool:
	return trailer != null or slots >= 3


## Ticket fare multiplier: 1x standard car, 2x van/small truck, 3x large truck.
func fare_multiplier() -> int:
	if is_large_truck():
		return FareSchedule.VehicleTier.LARGE_TRUCK
	if is_van_or_small_truck() or slots >= 2:
		return FareSchedule.VehicleTier.VAN_OR_SMALL_TRUCK
	return FareSchedule.VehicleTier.STANDARD


func setup(spec: VehicleSpec, body: Node3D, tow: Node3D = null) -> void:
	is_truck = spec.truck
	model = spec.model
	is_tall = spec.tall
	speed = spec.speed
	length = spec.length
	center_offset = spec.center_offset
	scale = Vector3.ONE * spec.model_scale
	_body = body
	add_child(body)
	slots = maxi(1, ceili((length - 0.4) / SLOT))
	if not spec.trailer.is_empty():
		_attach_trailer(spec.trailer, tow)
		slots = maxi(3, slots)
	elif is_van_or_small_truck():
		slots = maxi(2, slots)


func _attach_trailer(key: String, body: Node3D) -> void:
	trailer_model = key
	_hitch = VehicleData.VARIANTS[model].hitch
	trailer = Node3D.new()
	trailer.position = _hitch
	var pin: Vector3 = VehicleData.VARIANTS[key].pin
	body.position = Vector3(0, -pin.y, -pin.z)
	trailer.add_child(body)
	add_child(trailer)
	_reset_trailer()


## The trailer's frame in the parent's space (lights follow it).
func trailer_xform() -> Transform3D:
	var td: Dictionary = VehicleData.VARIANTS[trailer_model]
	var pin: Vector3 = td.pin
	return transform * trailer.transform * Transform3D(Basis(), Vector3(0, -pin.y, -pin.z))


## Settle a boarded vehicle into its assigned space without interpolating across decks.
func park_on_deck(park: Transform3D) -> void:
	# Near the ramp the body can still be easing out of its climb.
	_drive_pitch = 0.0
	if _body:
		_body.rotation.x = 0.0
	position = park.origin
	rotation = Vector3(0.0, park.basis.get_euler().y, 0.0)
	straighten()
	reset_physics_interpolation()


## Lines the trailer up behind the tractor (placed, not driven).
func straighten() -> void:
	if trailer:
		trailer.rotation.y = 0.0
		_reset_trailer()


## Picks up the trailer's axle from where the trailer lies now (after being placed or
## moved to another parent).
func _reset_trailer() -> void:
	var td: Dictionary = VehicleData.VARIANTS[trailer_model]
	var axle: Vector3 = td.axle
	var pin: Vector3 = td.pin
	var t := transform * trailer.transform
	_trailer_axle = t * Vector3(0, 0, axle.z - pin.z)
	var h := transform * _hitch
	_trailer_reach = Vector2(h.x - _trailer_axle.x, h.z - _trailer_axle.z).length()


## Drags the trailer's axle after the fifth wheel (tractrix: the axle heads straight
## for the hitch), and turns the trailer to match.
func _drag_trailer() -> void:
	var h := transform * _hitch
	var d := Vector2(h.x - _trailer_axle.x, h.z - _trailer_axle.z)
	if d.length_squared() < 1e-8:
		return
	d = d.normalized()
	_trailer_axle = Vector3(h.x - d.x * _trailer_reach, _trailer_axle.y, h.z - d.y * _trailer_reach)
	trailer.rotation.y = wrapf(atan2(d.x, d.y) - rotation.y, -PI, PI)


func _ready() -> void:
	# Parked and queued cars are most of the traffic; only moving ones need a tick.
	_set_moving(not path.is_empty())
	# Continue attaches the shared road surface after restoring the drive.
	if not path.is_empty():
		_ground_visual()


## The road owner differs from the ticket destination for turned-away traffic.
func approach(site: MapData.Town, inbound := false) -> void:
	_timed_turn = (
		inbound and ((site.trial_trim_approach and site.plaza != null) or site.trial_trim_fold)
	)
	trial_turn_clearance = inbound and site.trial_turn_clearance
	bend_site = site if not inbound and site.trial_bend_following and site.trial_merge else null
	trial_opposing_gap = inbound and site.trial_opposing_gap
	trial_merge = site.trial_merge or (inbound and site.trial_inbound_merge)
	_exit_guard = not inbound and site.trial_queue_following
	if _exit_guard:
		_exit_frame = site.lot_xform().affine_inverse()
	exit_site = site if not inbound and site.trial_exit_bends else null
	plaza = null if site.trial_paired_readers else site.plaza
	_queue_following = inbound and site.trial_queue_following
	_paired_readers = inbound and site.trial_paired_readers
	var guarded := _exit_guard or site.trial_signal
	road_site = site.key if plaza or trial_merge or exit_site or guarded else ""


func drive(points: PackedVector3Array, on_arrive := Callable(), start_delay := 0.0) -> void:
	if entering_lot:
		road_traffic.booth_aisle.release(get_instance_id())
	entering_lot = false
	_parking_yaw = NAN
	trial_turn_clearance = false
	trial_opposing_gap = false
	bend_site = null
	trial_merge = false
	_queue_following = false
	_paired_readers = false
	_exit_guard = false
	_timed_turn = false
	exit_site = null
	plaza = null
	road_site = ""
	path = StreetTurn.rounded(position, points, maxf(TURN_RADIUS, length * .5))
	_on_arrive = on_arrive
	delay = start_delay
	if trailer:
		_reset_trailer()
	_set_moving(not path.is_empty())


## Both disembarked vehicles and traffic turned away from a full lot leave
## the simulation at the end of the road. This also identifies their saved duty.
func finish_road_exit(_vehicle: Vehicle) -> void:
	queue_free()


func is_leaving_terminal() -> bool:
	return _on_arrive == finish_road_exit and not path.is_empty()


## The drive path has already been rounded. Restoring its remaining points directly
## avoids rounding a turn twice or firing the original dispatch a second time.
func drive_motion() -> Dictionary:
	return {
		"path": path,
		"delay": delay,
		"held": _held,
		"creep": _creep,
		"body_pitch": _drive_pitch,
		"axle": _trailer_axle,
		"reach": _trailer_reach,
		"trailer_yaw": trailer.rotation.y if trailer else 0.0,
	}


func restore_drive_motion(motion: Dictionary) -> void:
	path = motion.path
	delay = motion.delay
	_held = motion.held
	_creep = motion.creep
	_drive_pitch = motion.body_pitch
	_body.rotation.x = _drive_pitch
	if trailer:
		_trailer_axle = motion.axle
		_trailer_reach = motion.reach
		trailer.rotation.y = motion.trailer_yaw


func resume_drive(on_arrive: Callable) -> void:
	_on_arrive = on_arrive
	if is_inside_tree():
		_ground_visual()


## Tips the body to a steep `slope` (rise over run: a ferry's tween-deck ramp), level
## on anything gentler. Only the mesh turns, so the vehicle's frame stays level.
func _tip(slope: float, delta: float) -> void:
	if _body == null:
		return
	var want := -atan(slope) if absf(slope) > 0.08 else 0.0
	_drive_pitch = lerp_angle(_drive_pitch, want, minf(1.0, delta * 8.0))
	_body.rotation.x = _drive_pitch


func _ground_visual() -> void:
	if (
		not path.is_empty()
		and road_traffic.fit_wheels.is_valid()
		and not model.is_empty()
		and (entering_lot or is_leaving_terminal())
	):
		if road_traffic.fit_wheels.call(self, _body):
			_grounded = true
			return
	if _grounded:
		_body.position.y = 0
		_body.rotation.x = _drive_pitch
		if trailer:
			var tow: Node3D = trailer.get_child(0)
			tow.rotation.x = 0
			tow.position = -VehicleData.VARIANTS[trailer_model].pin
		road_pose_cleared.emit()
		_grounded = false


## The final straight maneuver into a reserved holding lane. Long trailers need
## to settle parallel to the lane even when the turn into a busy lot was tight.
func park_in_lane(spot: Vector3, heading: float) -> void:
	drive(PackedVector3Array([spot]))
	_parking_yaw = heading


## The remaining path is already rounded and the rig is already articulated.
func resume_parking(heading: float) -> void:
	_parking_yaw = heading


func _align_in_lane(weight: float) -> void:
	rotation.y = lerp_angle(rotation.y, _parking_yaw, weight)
	if trailer:
		trailer.rotation.y = lerp_angle(trailer.rotation.y, 0.0, weight)
		_reset_trailer()


## The global point at the tail (the trailer's, for a rig).
func tail_position() -> Vector3:
	var p := get_parent() as Node3D
	var t := p.global_transform if p else Transform3D()
	if trailer:
		var td: Dictionary = VehicleData.VARIANTS[trailer_model]
		return t * trailer_xform() * Vector3(0.0, 0.0, -td.size.z * 0.5)
	return t * transform * Vector3(0.0, 0.0, (center_offset - length * 0.5) / scale.z)


## Caches where its bumper, tail and heading lie (globally) for others to follow.
func _cache_ends() -> void:
	_g_front = front_position
	_g_tail = tail_position()
	if _listed:
		road_traffic.relocate(self, _g_tail)
	var f := global_transform.basis.z
	f.y = 0.0
	_g_fwd = f.normalized() if f.length_squared() > 1e-8 else Vector3.FORWARD


## How far its bumper can go before closing within FOLLOW_GAP of `o`'s tail (INF when
## `o` is off its line or not ahead of it). Which is ahead goes by their middles, so of
## two that overlap (spawned together, say) the one behind waits.
func _room_to(o: Vehicle) -> float:
	var right := _g_fwd.cross(Vector3.UP)
	var rel := o._g_tail - _g_front
	var mid := (o._g_front + o._g_tail - _g_front - _g_tail) * 0.5
	if minf(absf(rel.dot(right)), absf(mid.dot(right))) > FOLLOW_WIDTH:
		return INF
	# Ahead of it, and (side by side at a merge, each might look ahead of the other)
	# not also behind it as `o` sees it. In a tie the assigned leader goes first,
	# then creation order decides between unrelated vehicles.
	if mid.dot(_g_fwd) <= 0.0:
		return INF
	if mid.dot(o._g_fwd) <= 0.0 and o != leader:
		if o.leader == self or o.get_instance_id() > get_instance_id():
			return INF
	return maxf(0.0, rel.dot(_g_fwd) - FOLLOW_GAP)


## A turning tractor can face away while the trailer still spans our lane.
func _trailer_clearance(rig: Vehicle) -> float:
	var hitch := rig.global_transform * rig._hitch
	var size: Vector3 = VehicleData.VARIANTS[rig.trailer_model].size
	return _crossing_room(rig._g_tail, hitch, FOLLOW_WIDTH + rig.scale.x * size.x * .5)


func _crossing_room(tail_world: Vector3, nose_world: Vector3, half_width := FOLLOW_WIDTH) -> float:
	return BoothAisleReservations.crossing_room(
		_g_front, _g_fwd, tail_world, nose_world, half_width
	)


## Keep clear of the assigned leader, traffic moving the same way and vehicles
## already crossing a booth exit on the way to their holding lane.
func _room_ahead() -> float:
	var room := INF
	if leader != null:
		if is_instance_valid(leader) and leader.is_physics_processing() and leader.is_inside_tree():
			room = _room_to(leader)
			if bend_site and leader.bend_site == bend_site:
				room = minf(room, StreetPriority.bend_gap(self, leader, _g_fwd, leader._g_fwd))
			# At the aisle exit the nose still points sideways. Reserve the
			# bumper gap along the lane before turning into the queue.
			if not is_nan(_parking_yaw) and lane_v == leader.lane_v:
				var axis := Vector3(sin(_parking_yaw), 0, cos(_parking_yaw))
				var tail := get_parent_node_3d().to_local(leader.tail_position())
				var gap := (tail - position).dot(axis)
				room = minf(room, maxf(0.0, gap - length * 0.5 - center_offset - FOLLOW_GAP))
			if leader.trailer and lane_v != leader.lane_v:
				room = minf(room, _trailer_clearance(leader))
			elif (
				leader.model != ""
				and not leader.trailer
				and (lane_v != leader.lane_v or _following_wide_turn())
			):
				var size: Vector3 = VehicleData.VARIANTS[leader.model].size
				var clearance := FOLLOW_WIDTH + size.x * leader.scale.x * 0.5
				room = minf(room, _crossing_room(leader._g_tail, leader._g_front, clearance))
		else:
			leader = null
	var reach := room if room < INF else 60.0
	var squared_range := reach * reach + 900.0
	for o in road_traffic.nearby(_g_front, squared_range):
		if o == self or o == leader:
			continue
		var d := o._g_tail - _g_front
		if d.x * d.x + d.z * d.z > squared_range:
			continue
		if (
			((plaza and plaza.trial_bend_following) or _paired_readers)
			and entering_lot
			and path.size() == 1
			and not is_nan(o._parking_yaw)
			and not trailer
			and not o.trailer
		):
			var width := FOLLOW_WIDTH + (Layout.SLOT * .5 if _paired_readers else 0.)
			room = minf(room, _crossing_room(o._g_tail, o._g_front, width))
		# Parking clears the rig's approach state before its trailer is clear.
		if (
			plaza
			and entering_lot
			and o.trailer
			and ((o.entering_lot and o.plaza == plaza) or not is_nan(o._parking_yaw))
		):
			room = minf(room, Crossing.swing_room(self, o))
			# The cab can still be approaching its reader while its trailer
			# spans the final leg from a neighbouring compact booth.
			if plaza.compact and path.size() == 1 and not trailer and o.entering_lot:
				room = minf(room, _trailer_clearance(o))
		if (
			plaza
			and plaza.compact
			and entering_lot
			and not trailer
			and not o.trailer
			and path.size() > 1
		):
			if (
				(o.entering_lot and o.plaza == plaza and o.path.size() == 1)
				or not is_nan(o._parking_yaw)
			):
				room = minf(room, _parking_room(o))
		if (trial_merge or exit_site) and is_leaving_terminal() and o.is_leaving_terminal():
			if exit_site and exit_site == o.exit_site and not trailer and o.trailer:
				room = minf(room, _trailer_clearance(o))
			var width := StreetPriority.exit_width(self, o, _g_fwd, o._g_fwd)
			if width > 0.:
				room = minf(room, _crossing_room(o._g_tail, o._g_front, width))
		if (bend_site or exit_site) and o.entering_lot and is_leaving_terminal():
			room = minf(room, StreetPriority.crossing_room(self, o))
		if entering_lot and o.entering_lot:
			if trial_merge and o.trial_merge:
				if not trailer and o.trailer:
					room = minf(room, StreetPriority.trailer_room(self, o))
				else:
					room = minf(room, StreetPriority.inbound_room(self, o))
			room = minf(room, _returning_nose_room(o))
		if (
			plaza
			and entering_lot
			and o.is_leaving_terminal()
			and o.plaza == plaza
			and plaza.trial_approach
		):
			if _timed_turn and StreetPriority.wait_for_passing_car(self, o, _g_fwd, o._g_fwd):
				room = 0.
			room = minf(
				room,
				StreetPriority.tail_room(
					_g_front, _g_fwd, o, o._g_front, o._g_tail, o._g_fwd, length
				)
			)
			if StreetPriority.yield_at_bend(true, _g_front, _g_fwd, o, o._g_fwd):
				room = minf(room, _crossing_room(o._g_tail, o._g_front, 3.6))
		if plaza and entering_lot and o.entering_lot:
			if plaza.trial_bend_following and plaza == o.plaza:
				room = minf(room, StreetPriority.follow_room(self, o))
			room = minf(room, Crossing.reader_room(self, o, _g_fwd))
			room = minf(room, StreetPriority.merge_room(self, o, _g_fwd, o._g_fwd))
		if o._g_fwd.dot(_g_fwd) >= SAME_WAY:
			room = minf(room, _room_to(o))
			if entering_lot and o.entering_lot and path.size() > 1 and o.path.size() > 1:
				room = minf(room, _turn_room(o))
		elif is_nan(_parking_yaw):
			if plaza and o.entering_lot and is_leaving_terminal():
				room = minf(room, StreetPriority.room(self, o, _g_fwd, o._g_fwd))
				if plaza.trial_approach and o.plaza == plaza:
					room = minf(
						room, StreetPriority.bend_room(_g_front, _g_fwd, o, o._g_front, o._g_fwd)
					)
					if trailer and not o.trailer:
						room = minf(
							room, StreetPriority.rig_turn_room(self, o, _g_front, _g_fwd, o._g_fwd)
						)
					if StreetPriority.yield_at_bend(false, _g_front, _g_fwd, o, o._g_fwd):
						room = minf(room, _crossing_room(o._g_tail, o._g_front, 3.6))
			# The final leg of an inbound route crosses from the booths to the reserved lane.
			var approaching := entering_lot and path.size() > 1 and o.entering_lot
			var at_booths := approaching and o.path.size() == 1
			if o.trailer and (at_booths or not is_nan(o._parking_yaw)):
				if _queue_following and not trailer and at_booths:
					room = minf(room, _trailer_clearance(o))
				room = minf(room, _crossing_room(o._g_tail, o.global_transform * o._hitch))
			elif (
				_queue_following and entering_lot and path.size() > 1 and not is_nan(o._parking_yaw)
			):
				# The aisle request ends one step before the body straightens.
				room = minf(room, _crossing_room(o._g_tail, o._g_front))
			elif at_booths:
				room = minf(room, _booth_room(o))
			elif approaching and trailer and o.trailer and plaza and o.plaza == plaza:
				room = minf(room, _turning_trailer_room(o))
			elif approaching and not trailer and o.trailer:
				# A rig can enter a street across an approaching car's path.
				# Only the rigid vehicle yields, even while the trailer bends.
				var pin := o.global_transform * o._hitch
				room = minf(room, _crossing_room(o._g_tail, pin))
				room = minf(room, _crossing_room(pin, o._g_front))
			elif approaching and not trailer and not o.trailer and o.path.size() > 1:
				room = minf(room, _street_turn_room(o))
	return room


## At a compact reader the next driver can reach the swinging rear bumper
## before the parking callback. Reserve the turn on both sides of that callback.
func _parking_room(other: Vehicle) -> float:
	var pivot := (
		other.get_parent_node_3d().to_global(other.path[0])
		if other.entering_lot
		else other.global_position
	)
	var back: Vector3 = pivot - plaza.square_frame.basis.transposed().z * (other.length * .5)
	var room := _crossing_room(back, pivot, FOLLOW_WIDTH + 1.5)
	if other.global_position.distance_squared_to(pivot) <= FOLLOW_WIDTH * FOLLOW_WIDTH:
		room = minf(room, _crossing_room(other._g_tail, back, FOLLOW_WIDTH + 1.5))
	return room


## A cab turning into a reader can still have its trailer across
## the next rig's approach. Only the cab farther from the readers waits.
func _turning_trailer_room(other: Vehicle) -> float:
	var frame: Transform3D = plaza.square_frame
	var nose := frame * _g_front
	if nose.z >= plaza.depth or nose.z >= (frame * other._g_front).z:
		return INF
	if absf(nose.x) > plaza.SETBACK + FOLLOW_GAP or nose.z < -plaza.SETBACK:
		return INF
	return _trailer_clearance(other)


## Only a rigid follower on the straight reserves room for a returning nose.
## The committed car must not yield back to a straight oncoming approach.
func _returning_nose_room(other: Vehicle) -> float:
	const REACH := TURN_RADIUS * 4.0
	const NEARBY := REACH + TURN_RADIUS
	if other.path.size() < 2 or path.size() < 2 or other.trailer or trailer:
		return INF
	if (
		other.position.distance_squared_to(other.path[-2]) > REACH * REACH
		or _g_front.distance_squared_to(other._g_front) > NEARBY * NEARBY
	):
		return INF
	if (
		absf((other.global_position - global_position).dot(_g_fwd.cross(Vector3.UP)))
		> FOLLOW_WIDTH * 2.0
	):
		return INF
	if _g_fwd.dot(other._g_tail - _g_front) < 0.0 or not _on_straight():
		return INF
	if other._g_fwd.dot(_g_fwd) < -0.95 and other._on_straight():
		return INF
	return _swing_room(other, REACH)


## Check the full arc, since the first returning segment can be well
## behind the outermost swing. Keep one turning radius free for release.
func _swing_room(other: Vehicle, left: float) -> float:
	var previous := other.position
	var room := INF
	var parent := other.get_parent_node_3d()
	var frame := parent.global_transform if parent else Transform3D.IDENTITY
	for point in other.path:
		var segment := point - previous
		var span := segment.length()
		if span < 0.001:
			continue
		var axis := segment / span
		if (frame.basis * axis).dot(_g_fwd) < -0.4:
			var nose := (
				previous + axis * (minf(left, span) + other.length * 0.5 + other.center_offset)
			)
			room = minf(room, _crossing_room(frame * previous, frame * nose, FOLLOW_WIDTH + 1.5))
		left -= span
		if left <= 0.0:
			break
		previous = point
	return maxf(0.0, room - TURN_RADIUS)


func _on_straight() -> bool:
	var last := global_position
	var distance := 0.0
	var parent := get_parent_node_3d()
	var frame := parent.global_transform if parent else Transform3D.IDENTITY
	for point in path:
		var target := frame * point
		var d := target - last
		if d.normalized().dot(_g_fwd) < 0.95:
			return false
		distance += d.length()
		if distance >= TURN_RADIUS:
			return true
		last = target
	return false


## On a tight bend the car ahead can face back across the approach.
## Only the follower still approaching the same waypoint must wait.
func _street_turn_room(other: Vehicle) -> float:
	const REACH := 2.0 * (TURN_RADIUS + FOLLOW_GAP)
	var offset := other._g_front - _g_front
	if offset.length_squared() > REACH * REACH:
		return INF
	if (
		plaza
		and plaza == other.plaza
		and Crossing.opposing_turn(plaza, _g_front, _g_fwd, other._g_tail, other._g_fwd)
	):
		# Leave room for the nose to swing inward between updates.
		return maxf(
			0.0, _crossing_room(other._g_tail, other._g_front, FOLLOW_WIDTH + 1.0) - FOLLOW_GAP * .5
		)
	var index := path.size() - other.path.size()
	if (
		(index > 0 and path[index].is_equal_approx(other.path[0]))
		or StreetPriority.approaching_turn(self, other, _g_fwd, other._g_fwd)
	):
		return _crossing_room(other._g_tail, other._g_front, FOLLOW_WIDTH + 1.0)
	if index <= 0 or not StreetPriority.approaching_shared_bend(self, other, _g_fwd, other._g_fwd):
		return INF
	var room := _crossing_room(other._g_tail, other._g_front, FOLLOW_WIDTH + 1.0)
	return room if room < TURN_RADIUS else INF


## Even a short leader can swing across its follower on a sharp exit bend.
func _following_wide_turn() -> bool:
	if (bend_site or (exit_site and exit_site == leader.exit_site)) and is_leaving_terminal():
		return _g_fwd.dot(leader._g_fwd) < SAME_WAY
	if trial_merge and not is_leaving_terminal() and leader.length > TURN_RADIUS:
		return _g_fwd.dot(leader._g_fwd) < .95
	return (
		leader.length * 0.5 > TURN_RADIUS
		and is_leaving_terminal()
		and _g_fwd.dot(leader._g_fwd) < SAME_WAY
	)


## When both vehicles turn the same way, the car already entering the turn
## gets to cross first, even while its heading still points out of the booth.
func _turn_room(other: Vehicle) -> float:
	if other.trailer or not other._at_turn() or _at_turn():
		return INF
	# A long body can span both approaches before straightening into the aisle.
	var offset := other._g_tail - _g_front
	if absf(offset.dot(_g_fwd.cross(Vector3.UP))) < other.length:
		return INF
	if (path[-1] - path[-2]).dot(other.path[-1] - other.path[-2]) <= 0.0:
		return INF
	var traffic := other.get_parent_node_3d()
	var turn := other.path[-2]
	var nose := turn.move_toward(other.path[-1], other.length)
	return _crossing_room(traffic.to_global(turn), traffic.to_global(nose))


func _at_turn() -> bool:
	return position.distance_to(path[-2]) <= length * 0.5 + center_offset


## Both inbound paths are in the traffic parent's space. Before an opposing
## turn, allow one body length for the crossing vehicle. Once our nose is at
## the turn, reserving empty space ahead of it can strand us in the aisle.
func _booth_room(crossing: Vehicle) -> float:
	var end := crossing._g_front
	var remaining := crossing.path[0] - crossing.position
	var opposing := (path[-1] - path[-2]).dot(remaining) < 0.0
	if opposing and not _at_turn():
		end += crossing._g_fwd * minf(crossing.length, remaining.length())
	var width := FOLLOW_WIDTH
	if (
		not plaza
		and trial_merge
		and crossing.trial_merge
		and crossing.length > StreetPriority.LONG_RIGID
	):
		width += 1.
	if opposing and not crossing.model.is_empty():
		var size: Vector3 = VehicleData.VARIANTS[crossing.model].size
		var half_width := size.x * crossing.scale.x * .5
		if plaza and crossing.plaza == plaza:
			width += half_width * absf(_g_fwd.dot(crossing._g_fwd))
		# A cab swings back toward the whole bumper while turning out.
		if _queue_following and trailer and not _at_turn():
			width += half_width
	return _crossing_room(crossing._g_tail, end, width)


func _set_moving(on: bool) -> void:
	set_physics_process(on)
	_list(on and is_inside_tree() and not pending_entry)


func _list(on: bool) -> void:
	if _listed == on:
		return
	if on:
		_cache_ends()
		road_traffic.add(self, _g_tail)
	else:
		road_traffic.remove(self)
	_listed = on


# (Reparenting takes it out of the tree and back.)
func _enter_tree() -> void:
	_list(not path.is_empty() and not pending_entry)


func _exit_tree() -> void:
	_list(false)


func _physics_process(_delta: float) -> void:
	if FerryServiceClock.step_seconds > 0.0:
		advance_service(FerryServiceClock.step_seconds)


## Stop with our nose outside the curved aisle until earlier conflicting
## requests clear. The holder keeps its place through the final turn.
func _booth_aisle_step(step: float) -> float:
	if _exit_guard and is_leaving_terminal():
		if is_instance_valid(leader) and leader.is_leaving_terminal():
			step = minf(
				step,
				BoothAisleReservations.follower_room(
					self,
					leader,
					_exit_frame,
					_g_front,
					_g_fwd,
					leader._g_front,
					leader._g_tail,
					leader._g_fwd
				)
			)
		for other in road_traffic.nearby(_g_front, 60.0 * 60.0):
			if not other._queue_following or not other.entering_lot or other.path.is_empty():
				continue
			if not other.trailer:
				if other.path.size() == 1 or other._at_turn():
					var room := BoothAisleReservations.committed_car(
						_g_front, _g_fwd, other._g_front, other._g_tail, other._g_fwd
					)
					step = minf(step, room)
				continue
			var pin := other.global_transform * other._hitch
			step = minf(
				step,
				BoothAisleReservations.committed_turn(
					_g_front, _g_fwd, other._g_front, other._g_fwd, pin, _trailer_clearance(other)
				)
			)
	if not entering_lot or path.is_empty():
		return step
	if _queue_following and path.size() > 1 and position.distance_to(path[-2]) <= 2. * TURN_RADIUS:
		var requested := step
		for other in road_traffic.nearby(_g_front, 60. * 60.):
			if not trailer and other != self and not other.trailer:
				var crossing := other.entering_lot and other.path.size() == 1
				if crossing or not is_nan(other._parking_yaw):
					step = minf(step, BoothAisleReservations.reader_limit(self, other, requested))
			if other._exit_guard and other.is_leaving_terminal():
				step = minf(
					step,
					BoothAisleReservations.before_turn(
						self, other._g_front, other._g_tail, other._g_fwd
					)
				)
	if not plaza and path.size() == 1:
		# A stream of departing vehicles can take longer than MAX_HOLD.
		# Keep the crossing gate active during deadlock recovery, too.
		for other in road_traffic.nearby(_g_front, 70.0 * 70.0):
			if other.is_leaving_terminal():
				var room := BoothAisleReservations.exit_room(
					self,
					_g_front,
					_g_fwd,
					other._g_front,
					other._g_tail,
					other._g_fwd,
					other.speed,
					_queue_following and other._exit_guard
				)
				step = minf(step, room)
	if trailer:
		return step
	var turn := path[-2] if path.size() > 1 else position
	var to_gate := (
		position.distance_to(turn) - length * 0.5 - center_offset - FOLLOW_WIDTH - FOLLOW_GAP
	)
	if to_gate > step:
		return step
	var frame := get_parent_node_3d()
	var allowed := road_traffic.booth_aisle.allows(
		get_instance_id(),
		frame.to_global(turn),
		frame.to_global(path[-1]),
		length * .5 + center_offset + FOLLOW_GAP if _queue_following and path.size() > 1 else 0.
	)
	# A vehicle already inside must clear the aisle. Allow a centimetre of
	# roundoff when a waiting car stops on the line at world coordinates.
	if allowed or to_gate < -0.01:
		return step
	return minf(step, maxf(0.0, to_gate))


## An occupied crossing is its own reservation. Restoring vehicle poses
## restores priority without rebuilding a second queue of object IDs.
func _plaza_step(step: float) -> float:
	var frame: Transform3D = plaza.square_frame
	var gap := Crossing.stop_gap(plaza, entering_lot, frame * _g_front, frame.basis * _g_fwd)
	if gap < -Crossing.EPSILON or gap > step:
		return step
	const RANGE_SQUARED := 70.0 * 70.0
	for other in road_traffic.nearby(_g_front, RANGE_SQUARED):
		if other == self or other.plaza != plaza or other.is_queued_for_deletion():
			continue
		if plaza.trial_approach and entering_lot and plaza.compact and other.entering_lot:
			if Crossing.turning_in(
				frame * other._g_front, frame * other._g_tail, other.path.size()
			):
				return maxf(0, gap)
			continue
		if entering_lot:
			if not other.is_leaving_terminal():
				continue
		elif not other.entering_lot or (not plaza.compact and not other.trailer):
			continue
		# The grid returns whole cells. A parallel street can run at
		# reader depth without either end of the vehicle coming near us.
		if (
			_g_front.distance_squared_to(other._g_tail) > RANGE_SQUARED
			and _g_front.distance_squared_to(other._g_front) > RANGE_SQUARED
		):
			continue
		if Crossing.occupied(
			plaza, entering_lot, frame * other._g_front, frame * other._g_tail, other.delay <= 0
		):
			return maxf(0, gap)
	return step


## A reserved truck still travelling to the freight entrance is not on the road yet.
func defer_entry(seconds: float) -> void:
	delay = seconds
	pending_entry = true
	visible = false
	_list(false)


## Protect the queue before it reaches the reader. An old reservation alone
## must not prevent recovery once crossing traffic has cleared.
func _waiting_in_queue() -> bool:
	if plaza:
		return plaza.compact and (is_leaving_terminal() or entering_lot)
	if not entering_lot or path.size() == 1 or road_traffic.held_at_signal(road_site):
		return entering_lot
	var queued := road_traffic.booth_aisle.has_request(get_instance_id())
	if not queued and not _queue_following:
		return false
	const RANGE_SQ := 30.0 * 30.0
	for car in road_traffic.nearby(_g_front, RANGE_SQ):
		if car == self or not car.entering_lot:
			continue
		if _queue_following and _g_fwd.dot(car._g_fwd) >= SAME_WAY and _room_to(car) < 0.5:
			return true
		if queued and car.path.size() == 1 and _g_front.distance_squared_to(car._g_tail) < RANGE_SQ:
			return true
	return false


func advance_service(delta: float) -> void:
	# Even a stationary step can claim an aisle or reset the queue timer.
	if delta <= 0.0:
		return
	delta = RoadTraffic.driving_interval(delta)
	if delay > 0.0:
		delay -= delta
		if delay >= 0. or not _timed_turn:
			return
		delta = -delay
		delay = 0.
	if pending_entry:
		if not road_traffic.entry_clear(self, position, path[0]):
			return
		pending_entry = false
		visible = true
		_list(true)
	var step := speed * delta
	# The smoother apron shortens the drive. Ease through the junction
	# rather than taking the full street speed into the uphill queue.
	if bend_site and bend_site.trial_ticket_curve and not bend_site.road_main_a.is_empty():
		if position.distance_squared_to(bend_site.road_main_a[-1]) < 4. * TURN_RADIUS * TURN_RADIUS:
			step *= .8
	if _creep > 0.0:
		_creep -= delta
	else:
		var room := _room_ahead()
		_held = _held + delta if room < step * 0.25 else 0.0
		if _held > MAX_HOLD and not _waiting_in_queue():
			_held = 0.0
			_creep = 1.0
		step = minf(step, room)
	if _queue_following:
		step = road_traffic.approach_step(road_site, _g_front, step)
	step = _booth_aisle_step(step)
	if plaza and (is_leaving_terminal() or (entering_lot and (trailer or plaza.compact))):
		step = _plaza_step(step)
	var start := position
	var parking_weight := 0.0
	while step > 0.0 and not path.is_empty():
		var target := path[0]
		var to := target - position
		var dist := to.length()
		if dist <= step:
			position = target
			step -= dist
			path.remove_at(0)
			if path.is_empty():
				if not is_nan(_parking_yaw):
					_align_in_lane(1.0)
					_parking_yaw = NAN
				# Reset visual offsets before arrival.
				_ground_visual()
				_set_moving(false)  # before the callback, which may drive() again
				var cb := _on_arrive
				_on_arrive = Callable()
				if cb.is_valid():
					cb.call(self)
				return
		else:
			var dir := to / dist
			if not is_nan(_parking_yaw):
				# Blend toward the parking pose as the remaining approach is driven.
				parking_weight = step / dist
			position += dir * step
			step = 0.0
			var flat := dir.x * dir.x + dir.z * dir.z
			if flat > 0.0001:
				var heading := dir
				if plaza and entering_lot and path.size() == 1:
					heading = Crossing.reader_heading(self, start, dir)
				rotation.y = lerp_angle(
					rotation.y, atan2(heading.x, heading.z), minf(1.0, delta * 12.0)
				)
				_tip(dir.y / sqrt(flat), delta)
	if trailer:
		_drag_trailer()
	if parking_weight > 0.0:
		_align_in_lane(parking_weight)
	_ground_visual()
	_cache_ends()
