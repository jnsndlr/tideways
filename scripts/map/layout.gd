class_name Layout
extends RefCounted
## Shared dimensions for terminals, ferries and vehicles. Units are metres.
##
## Terminal-local frame: origin where the pier meets the shore, +Z ("u") points out to
## sea along the pier, +X ("v") is lateral. The holding lot sits at negative u.

const LOT_Y := 3.15  # top surface of lot, piers and ferry car deck
const RAMP_HINGE_U := 2.0  # transfer span hinge along the dock axis
const LOT_FRONT := -6.0  # seaward edge of the holding lot
const LOT_LENGTH := 72.0
const LOT_BACK := LOT_FRONT - LOT_LENGTH  # road entrance edge
const PIER_END := 30.0  # end of the pier / transfer span
const LANE_HEAD := -15.0  # first queue slot in each lane
const LANE_WIDTH := 7.2
const EXIT_CLEAR := 8.7  # lanes keep clear of the central exit lane
const EXIT_V := 2.4  # lateral position of the exit lane
# Ticket-plaza model origin, vehicle centres and extent of its tapered approach.
const TICKET_U := LOT_BACK - 6.0
const TICKET_LANES := [-14.4, -8.4, -EXIT_V]
const TICKET_EXTRA_WIDTH := 12.8
const TICKET_FAN_LENGTH := 30.0
const SLOT := 7.8  # spacing between queued cars
# Far enough apart that ferries at neighbouring slips, lying alongside or
# coming and going straight in and out, never come near each other.
const MAX_WORKING_SLIPS := 3
const MAX_TIE_UPS := 2
const SLIP_SPACING := 60.0
# Tie-ups lie side by side, closer than working slips (as at Eagle Harbor): boats
# berth there slowly and one at a time, so the widest hull (a Jumbo, 39 m across as
# modelled) and a few metres between neighbours, with shared dolphins.
const TIE_UP_SPACING := 45.0
const FERRY_HALF := 45.0
const DOCK_U := PIER_END + FERRY_HALF + 0.4  # centre of a 90 m hull docked (route ends)
const CHANNEL_BUOY_U := PIER_END + 138.0  # each slip's pair of channel buoys
# Each slip's wing walls (u, v of the starboard one's ends, mirrored to port): one
# straight wall either side, splayed WING_ANGLE off the centreline, that takes
# any size of hull's end.
const WING_ANGLE := deg_to_rad(38.0)
const WING_LENGTH := 24.0
const WING_WALL := [
	Vector2(PIER_END + 0.9, 9.0),
	Vector2(PIER_END + 0.9 + WING_LENGTH * cos(WING_ANGLE), 9.0 + WING_LENGTH * sin(WING_ANGLE))
]
# Guide dolphins either side of each slip (u, v off the centreline, cluster
# radius): an inner pair the longer hulls lie against, and a lit outer pair that
# lines ferries up coming in.
const DOLPHIN_INNER := Vector3(PIER_END + 51.0, 17.7, 3.15)
const DOLPHIN_OUTER := Vector3(PIER_END + 87.0, 20.7, 4.05)
# Maximum fender face offset and depth behind it, in metres.
const SLIP_FACE_MAX := 20.7
const DOLPHIN_DEPTH := 5.8

const DECK_Y := LOT_Y

# The approach (art/trestle_mid.py): the holding lot stands on the ground behind the
# shore, at the island's lot_y, and a trestle of whole TRESTLE_BAYs runs down from its
# seaward edge to the transfer span's hinge (Layout.RAMP_HINGE_U, at LOT_Y). The road's
# height along it is approach_y(): level at the lot, a vertical curve TRESTLE_VC long
# into a steady grade, another out of it, level again at the hinge, so the lot, the
# trestle and the span meet without a step or a kink. The lot keeps its own frame
# (Island.lot_offset()): this terminal frame moved inland and up.
const TRESTLE_BAY := 12.0
# Room for the trailing axle on the inside and rear overhang on the outside.
const TRESTLE_FLARE := 21.25
const TRESTLE_OUTER_FLARE := 0.75
const TRESTLE_ROAD_HALF := 6.6
const TRESTLE_VC := 18.0
const TRESTLE_MAX_GRADE := 0.075
const TRESTLE_MAX_BAYS := 8
const TRESTLE_SLAB := 0.7  # deck top to the underside of its slab
# The trestle's deck edges across its slip's centreline (walkway on -v, barrier on +v).
const TRESTLE_V_WALK := -9.2
const TRESTLE_V_OUT := 7.55
const TRESTLE_LAMP_V := 7.41  # the light poles stand on the barrier
const TRESTLE_LAMP_Y := 0.85

# Marina frame, like a terminal's: origin where the pier meets the shore, +Z ("u")
# out along the pier. The pier ends in a T-head; sailboats lie bow-in against its
# seaward face, side by side, and back straight out to MARINA_BACKOUT_U to leave.
const MARINA_PIER_END := 48.0
const MARINA_HEAD_U := 51.0  # centre of the T-head float
const MARINA_HEAD_HALF := 21.6  # its half length along v
const MARINA_BERTHS := 4
const MARINA_BERTH_SPACING := 9.0
const MARINA_BERTH_U := 61.8  # moored hull centre (bow just off the float)
const MARINA_BACKOUT_U := 87.0  # where a departing boat stops reversing
const MARINA_REACH := 156.0  # how far off the shore its boats manoeuvre, and across
const MARINA_APPROACH_U := 99.0  # where an arriving boat lines up for its berth
# Fish quay frame, like a marina's. A jetty runs out to a wharf along v whose
# seaward face (at QUAY_FACE_U) the boats lie alongside, bow to stern, pointing
# the quay's `side` along v. They come and go along the lane QUAY_LANE_U out,
# running QUAY_RUN either side of the wharf, crabbing between it and the berth.
const QUAY_JETTY_END := 21.0
const QUAY_FACE_U := 39.0
const QUAY_HALF := 72.0  # the wharf's half length along v
const QUAY_BERTHS := 2
const QUAY_BERTH_SPACING := 69.0
const QUAY_FENDER := 1.5  # between the face and a hull lying alongside
const QUAY_LANE_U := 90.0
const QUAY_RUN := 180.0
# A pilot station is laid out like a fish quay, with a berth more for its
# shorter boats.
const STATION_BERTHS := 3
const STATION_BERTH_SPACING := 48.0


## The road's height at `u` from the lot's edge (u0, h0) to the span's hinge (u1, h1).
static func approach_y(u: float, u0: float, h0: float, u1: float, h1: float) -> float:
	var length := u1 - u0
	if length <= 0.0:
		return h1
	var t := clampf((u - u0) / length, 0.0, 1.0)
	var a := minf(TRESTLE_VC / length, 0.5)
	var m := 1.0 / (1.0 - a)
	var f: float
	if t < a:
		f = m * t * t / (2.0 * a)
	elif t < 1.0 - a:
		f = m * (t - a * 0.5)
	else:
		f = 1.0 - m * (1.0 - t) * (1.0 - t) / (2.0 * a)
	return lerpf(h0, h1, f)


## How far above the hinge a lot may stand behind a trestle of `bays`, at the steepest
## grade allowed.
static func approach_rise(bays: int) -> float:
	var length := TRESTLE_BAY * bays
	return TRESTLE_MAX_GRADE * length * (1.0 - minf(TRESTLE_VC / length, 0.5))


## Lateral lane positions grouped per slip (left → right), clear of the exit lane.
## Every lane position on a lot, in the order they are paved: out from the middle,
## the extension side (-v) first.
static func lane_opening_order(half_width: float) -> Array[float]:
	var all: Array[float] = []
	for chunk in lane_positions(half_width, 1):
		for v in chunk:
			all.append(v)
	all.sort_custom(func(a, b): return absf(a) < absf(b) or (absf(a) == absf(b) and a < b))
	return all


## The first `count` lanes paved on a lot (all of them when `count` is 0), left to right.
static func open_lanes(half_width: float, count: int) -> Array[float]:
	var order := lane_opening_order(half_width)
	var out := order.slice(0, count) if count > 0 else order
	out.sort()
	return out


static func lane_positions(half_width: float, slip_count: int) -> Array[PackedFloat32Array]:
	var all: Array[float] = []
	var v := EXIT_CLEAR
	while v <= half_width - 3.9:
		all.append(v)
		all.append(-v)
		v += LANE_WIDTH
	all.sort()
	var result: Array[PackedFloat32Array] = []
	var per := floori(float(all.size()) / maxi(slip_count, 1))
	for s in slip_count:
		var chunk := PackedFloat32Array()
		for k in per:
			chunk.append(all[s * per + k])
		result.append(chunk)
	return result


static func slots_per_lane() -> int:
	return int((LANE_HEAD - (LOT_BACK + 10.5)) / SLOT) + 1


## Fraction of the full ticket-lane spread at this distance inland from the lot.
static func ticket_spread(inland: float, road_length: float) -> float:
	return 1.0 - smoothstep(10.0, minf(TICKET_FAN_LENGTH, maxf(road_length, 11.0)), inland)


## How far either side of a terminal's axis a bought slip can reach, plus room for
## a big ferry's beam and her swing coming in.
static func slip_reach() -> float:
	return (MAX_WORKING_SLIPS + MAX_TIE_UPS - 1) * SLIP_SPACING + 40.0


## Inside the water a ferry could need to reach a terminal or dock site, counting
## every slip that could ever be bought there. Marinas and the like stay out of it.
static func in_slip_approach(map: MapData, p: Vector3) -> bool:
	var spots: Array = []
	for t in map.towns:
		if t.has_dock:
			spots.append([t.shore, t.dock_dir])
	for isl in map.islands:
		for s in isl.dock_sites:
			spots.append([s.shore, s.dir])
	var reach := slip_reach()
	for sp: Array in spots:
		var d: Vector3 = p - sp[0]
		d.y = 0.0
		var a: float = d.dot(sp[1])
		var lat: float = absf(d.dot(Vector3.UP.cross(sp[1])))
		if a > -30.0 and a < 280.0 and lat < reach:
			return true
	return false


## The paired working slips straddle the exit aisle. Their inside edges
## widen at the lot, then meet the unmodified second bay or span hinge.
static func paired_approach(v: float) -> bool:
	return is_equal_approx(absf(v), SLIP_SPACING * 0.5)


## An outer slip feeds the same central exit as the original pair.
static func flared_approach(v: float, pilot: bool) -> bool:
	return paired_approach(v) or (pilot and absf(v) >= SLIP_SPACING)


static func trestle_edge(v: float, x: float, distance: float, pilot := false) -> float:
	if not flared_approach(v, pilot) or absf(x) < TRESTLE_ROAD_HALF - 0.5:
		return x
	var taper := clampf(1.0 - distance / TRESTLE_BAY, 0.0, 1.0)
	var width := TRESTLE_FLARE if v * x < 0.0 else TRESTLE_OUTER_FLARE
	if absf(v) >= SLIP_SPACING and v * x < 0.0:
		width = 35.0
	return x + signf(x) * width * taper
