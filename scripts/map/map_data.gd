class_name MapData
extends RefCounted
## Pure data describing a map: islands, terminals, towns and routes.
## Produced by MapGenerator today (and by a map editor later); WorldBuilder and
## Simulation only read from it, so hand-authored maps can plug straight in.

## Provisional construction price for seven additional holding spaces.
const HOLDING_LANE_PRICE := 2500
const TALL_SHIP_ISLAND := "Eagle Island"

## Lane groups are keyed by route id; an idle terminal's one group by this.
const NO_ROUTE := -1


class Island:
	var key := ""  # durable within this region; shared by its terminal
	var id := 0
	var name := ""
	var center := Vector2.ZERO  # x, z
	var airstrip := false  # an authored, graded airstrip (see MapLayout.IslandSpec)
	var airstrip_at := Vector3.ZERO  # runway centre, y = its graded height
	var airstrip_dir := Vector3.RIGHT  # along the runway
	var airstrip_slope := 0.0  # its grade: height gained per metre along airstrip_dir
	var service_road := PackedVector3Array()
	# [foot, top] of the coast guard cliff ramp, ground cut clear of it  # graded road to a
	# site off the town (the coast guard station)
	var service_ramp := PackedVector3Array()
	var radius := 120.0
	var strength := 1.0  # elevation multiplier
	var inhabited := true
	var is_mainland := false
	var mainland_port := false  # set against the mainland's shore (the layout's `mainland`)
	var population := 0
	var growth := 0.0  # base % per year
	var wildlife_appeal := 1.0  # how strongly it pulls marine wildlife visits
	var community_type := "residential"  # "rural", "residential", or "industrial"
	var radio_tower_built := false  # Madrona starts with one; others unlock at 6k island pop
	var radio_tower_lot: TownLot  # high-ground pad reserved for this island's radio tower

	# Shape (see Terrain.Stamp): 0 shape_seed samples the noise where the island stands.
	var shape_seed := 0
	var stretch := 1.0
	var angle := 0.0  # radians
	var roughness := 1.0
	var hills := 1.0
	var peak := 0.0
	var lakes := 1.0
	# Cover: how thick the woods are, and how much is open fields instead.
	var forest := 1.0
	var fields := 0.4

	var ferry := true  # with no scenario: built at its first dock site
	## Dock sites locked by hand in the layout (MapLayout.DockSpec), in the world.
	## On an authored map a terminal can only stand at one of them, and every one
	## is its own town (MapData.Town). Empty on a generated map.
	var dock_sites: Array[DockSite] = []
	## Its towns (ids into MapData.towns): one per dock site, or one with no dock.
	var towns: Array[int] = []


## A town and the ferry terminal that serves it (TID-319). On an authored map
## every locked dock site is a town of its own, and everything it needs (the
## lot's ground, the town, its roads and a route to every other dock) is built
## with the map, whether the company owns the terminal yet or not. Buying one
## builds it in place: `built` turns on when it opens. A town with no dock
## site (`has_dock` false) is just houses.
class Town:
	const PURCHASED_SITE_LANES := 2

	var key := ""  # "<island key>/<n>": n is its dock site (or 0)
	var id := 0
	var island := 0  # island id
	var name := ""
	var population := 0
	var community_type := "residential"  # "rural", "residential", or "industrial"
	## Pre-planned lots built or reserved for town growth (WorldBuilder populates).
	var growth_lots: Array[TownLot] = []
	var initial_houses := 0
	var initial_commercial := 0

	# Ferry terminal (when has_dock)
	var has_dock := false
	## The company's terminal stands here and is open (bought and finished).
	var built := false
	var site := -1  # which of its island's dock_sites (-1: generated)
	var center := Vector2.ZERO  # where planning measures from (island centre or shore)
	var shore := Vector3.ZERO  # where the pier meets land, y = 0
	var dock_dir := Vector3.FORWARD  # horizontal unit vector pointing out to sea
	var slips: Array[Slip] = []  # left → right along lateral()
	var lot_half_width := 36.0
	# The approach: the lot stands at lot_y on the ground behind the shore, a trestle of
	# approach_bays (Layout.TRESTLE_BAY each, the last landing on the span's hinge)
	# running down from it. Fitted to the ground by MapGenerator._fit_approaches().
	var approach_bays := 1
	var lot_y := Layout.LOT_Y
	var open_lanes := 0  # lanes paved at the start (more are bought); 0: the whole lot
	## A positive quote reserves one expansion site on the left of this lot.
	var lane_extension_price := 0
	## Contiguous holding lanes needed alongside the extension for materials and machines.
	var construction_staging_lanes := 1

	# Town
	var town_center := Vector3.ZERO
	var town_axis := Vector3.RIGHT
	var plaza: RefCounted
	var freight_entry: RefCounted
	var trial_merge := false
	var trial_local_exits := false
	var trial_slip_flare := false
	var trial_exit_bends := false
	var trial_gate_yield := false
	var trial_exit_fold := false
	var trial_inbound_merge := false
	var trial_turn_clearance := false
	var trial_opposing_gap := false
	var trial_bend_following := false
	var trial_street_entry := false
	var trial_trim_approach := false
	var trial_trim_fold := false
	var trial_ticket_curve := false
	var trial_store_access := false
	var exit_connector: RefCounted
	var road_main_a := PackedVector3Array()  # lot entrance → town centre
	var road_main_b := PackedVector3Array()  # town centre → inland end
	var road_cross: Array[PackedVector3Array] = []  # from the square: the front street, each way
	# lanes climbing off the front street (no traffic yet)
	var road_lanes: Array[PackedVector3Array] = []
	var street_plan: StreetPlan  # the planned street network (step 1: overlay only)
	var town_lots: TownLots  # blocks + ranked frontage lots from street_plan
	var street_lots := {}  # plan edge → lots placed or reserved along it
	var street_built := {}  # plan edge → buildings standing along it (reveals and paves it)
	var street_pinned := {}  # plan edge → true: shown paved from the start (the airport road joins it)
	var label_pos := Vector3.ZERO

	func wide_exit() -> bool:
		return plaza != null or trial_slip_flare

	func lateral() -> Vector3:
		return Vector3.UP.cross(dock_dir)

	func complete_lot(lot: TownLot) -> void:
		if lot.completed:
			return
		lot.occupied = true
		lot.completed = true
		if lot.street >= 0:
			street_built[lot.street] = int(street_built.get(lot.street, 0)) + 1
			if lot.kind == TownLot.Kind.BIG_BOX:
				street_pinned[lot.street] = true

	func terminal_xform() -> Transform3D:
		return Transform3D(Basis(lateral(), Vector3.UP, dock_dir), shore)

	## How far inland of where it used to stand the lot is set back, for the trestle.
	func lot_shift() -> float:
		return Layout.TRESTLE_BAY * approach_bays - (Layout.RAMP_HINGE_U - Layout.LOT_FRONT)

	## The lot's frame within the terminal's: everything Layout puts on the lot (lanes,
	## queue slots, the building, the toll plaza) at LOT_Y and LOT_* in this frame comes
	## out on the raised lot behind the trestle.
	func lot_offset() -> Transform3D:
		return Transform3D(Basis.IDENTITY, Vector3(0.0, lot_y - Layout.LOT_Y, -lot_shift()))

	func lot_xform() -> Transform3D:
		return terminal_xform() * lot_offset()

	## The lot's seaward edge, along the terminal frame's u (where the trestle starts).
	func lot_front_u() -> float:
		return Layout.RAMP_HINGE_U - Layout.TRESTLE_BAY * approach_bays

	## The road's height at `u` (terminal frame) from the lot's edge out to the span's hinge.
	func road_y(u: float) -> float:
		return Layout.approach_y(u, lot_front_u(), lot_y, Layout.RAMP_HINGE_U, Layout.LOT_Y)

	## Lateral offset of slip `i`. The working slips sit centred on the lot; tie-up
	## slips come after them in `slips` and carry on along the shore to the right.
	## A slip bought in play keeps the place it was built at (Slip.v), and so do
	## the ones already there (freeze_slip_offsets).
	func slip_offset(i: int) -> float:
		if not is_nan(slips[i].v):
			return slips[i].v
		var working := 0
		for slip in slips:
			if not slip.tie_up:
				working += 1
		if not slips[i].tie_up or i < working:
			return (i - (working - 1) * 0.5) * Layout.SLIP_SPACING
		# Tie-ups: the first a slip spacing on from the last working slip, then side by side.
		var last_working := (working - 1) * 0.5 * Layout.SLIP_SPACING
		return last_working + Layout.SLIP_SPACING + (i - working) * Layout.TIE_UP_SPACING

	## Pins every slip where it lies now, so adding one moves none of the others.
	func freeze_slip_offsets() -> void:
		for i in slips.size():
			slips[i].v = slip_offset(i)

	## Working slips in use (not one still being built).
	func working_slips() -> int:
		var n := 0
		for slip in slips:
			if not slip.tie_up and not slip.building:
				n += 1
		return n

	## Indices into `slips` of the tie-up slips in use.
	func tie_ups() -> Array[int]:
		var out: Array[int] = []
		for i in slips.size():
			if slips[i].tie_up and not slips[i].building:
				out.append(i)
		return out

	## Where a hull lies centred at slip `i`, in the world (y = 0).
	func berth_center(i: int) -> Vector3:
		return shore + dock_dir * Layout.DOCK_U + lateral() * slip_offset(i)

	## Which slip `route_id` calls at (-1 if it doesn't call here).
	func slip_index(route_id: int) -> int:
		for i in slips.size():
			if route_id in slips[i].routes:
				return i
		return -1

	## Adds a slip of its own for `route_id` (a planned network's way).
	func add_route_slip(route_id: int, size := 3) -> void:
		var slip := Slip.new(size)
		slip.routes.append(route_id)
		slips.append(slip)

	## The routes calling here, slip by slip from left to right.
	func route_ids() -> Array[int]:
		var out: Array[int] = []
		for slip in slips:
			out.append_array(slip.routes)
		return out

	func dock_center(route_id: int) -> Vector3:
		return shore + dock_dir * Layout.DOCK_U + lateral() * slip_offset(slip_index(route_id))


## A place a ferry terminal can be built: where the pier meets the shore, the
## way it points out to sea, and what it costs to build (MapLayout.DOCK_TIERS).
class DockSite:
	var key := ""  # "<island key>/<index>", as scenarios name it
	var town := ""  # its town's name, as Jon wrote it ("": the island's)
	var community_type := ""  # optional per-town override
	var beach_half_width := 0.0
	var shore := Vector3.ZERO
	var dir := Vector3.FORWARD
	var tier := "standard"

	func price() -> int:
		return MapLayout.dock_price(tier)


## A buildable lot planned around a town (or on an island ridge for a radio tower).
## WorldBuilder places initial buildings up to the starting ratios and reserves
## the remaining lots clear of trees so growth can construct into them cleanly.
class TownLot:
	enum Kind { HOUSE, COMMERCIAL, LANDMARK, RADIO_TOWER, BIG_BOX }
	var pos := Vector3.ZERO
	var yaw := 0.0
	var scale := 1.0
	var lot_y := 0.0
	var kind := Kind.HOUSE
	var variant := 0
	var occupied := false  # Reserved or completed.
	var completed := false  # Only a finished store can generate trips.
	var waterfront := false
	var yard_half := 0.0  # see WorldBuilder._yard_extent; yard_back 0 = no yard
	var yard_back := 0.0
	var street := -1  # StreetPlan edge it fronts (-1: a grid lot)
	var model := ""  # BIG_BOX: store model (WorldBuilder.BIG_BOXES)
	var store_drive := PackedVector3Array()
	var need_pop := 0  # BIG_BOX: town population it's built at


## Somewhere boats tie up along a shore. Its frame is like a terminal's: origin
## where the pier meets the shore, +Z ("u") out to sea, +X ("v") lateral.
class Harbour:
	var id := 0
	var island := 0  # island id
	var shore := Vector3.ZERO  # where the pier meets land, y = 0
	var dir := Vector3.FORWARD  # horizontal unit vector pointing out to sea

	func lateral() -> Vector3:
		return Vector3.UP.cross(dir)

	func xform() -> Transform3D:
		return Transform3D(Basis(lateral(), Vector3.UP, dir), shore)

	func at(u: float, v: float) -> Vector3:
		return shore + dir * u + lateral() * v

	func berths() -> int:
		return 0

	## Berth `i`'s place along v.
	func berth_v(_i: int) -> float:
		return 0.0

	## Where a boat lines up to come in (u, v).
	func approach() -> Vector2:
		return Vector2.ZERO

	## Where boats waiting to come in may hold: no nearer the shore than `x`, and
	## no nearer the centre line than `y` (to keep out of the approach).
	func wait_bounds() -> Vector2:
		return Vector2.ZERO

	## How far apart boats waiting here hold station.
	func wait_spacing() -> float:
		return 21.0

	## Whether a boat may wait its turn at (u, v) (out of the way in).
	func wait_ok(_u: float, _v: float) -> bool:
		return true


## A small-boat pier with a T-head (see Layout's marina frame).
class Marina:
	extends Harbour
	## Regional expansion arm: lateral position and the resident sail/yacht counts.
	var extra_arm := Vector3i.ZERO
	var dock_plan: MarinaBerthPlan
	## Moving a visitor pier must not add new fleets of resident boats.
	var visitors_only := false
	## Generated resident slips along the seaward branches, in berth order: each
	## Each record stores at/out/mouth, yaw, sail, the hull model ID and hull_bounds. Boats kept
	## there are berth numbers Layout.MARINA_BERTHS + i (see MarinaBoat).
	var slips: Array = []
	## The tall ship's berth, along an extra-long head (filled in by WorldBuilder
	## at the tall-ship marina): its centre, y = 0, and her heading there.
	var tall_ship := false
	var tall_ship_at := Vector3.ZERO
	var tall_ship_yaw := 0.0

	static func visitor_offset(i: int) -> float:
		return (i - (Layout.MARINA_BERTHS - 1) * 0.5) * Layout.MARINA_BERTH_SPACING

	func berth_v(i: int) -> float:
		return visitor_offset(i)

	func berths() -> int:
		return Layout.MARINA_BERTHS

	func approach() -> Vector2:
		return Vector2(Layout.MARINA_APPROACH_U, 0.0)

	func wait_bounds() -> Vector2:
		return Vector2(120.0, Layout.MARINA_HEAD_HALF + 36.0)


## A wharf boats lie alongside (see Layout's quay frame): a jetty out to a wharf
## whose seaward face the boats lie against, bow to stern, all pointing `side`
## along v. They come in along the lane off the face from astern and crab in
## sideways, and leave the same way round: crab out, then ahead along the lane.
class Wharf:
	extends Harbour
	var side := 1.0

	func approach() -> Vector2:
		return Vector2(Layout.QUAY_LANE_U, -side * Layout.QUAY_RUN)

	func wait_bounds() -> Vector2:
		return Vector2(Layout.QUAY_LANE_U + 60.0, 0.0)

	func wait_spacing() -> float:
		return 96.0

	## Not off the end of the lane where boats run in.
	func wait_ok(_u: float, v: float) -> bool:
		return absf(v + side * Layout.QUAY_RUN) > 90.0

	## Its name, as the HUD shows it.
	func title(map: MapData) -> String:
		return map.islands[island].name


## The fishing boats' wharf.
class FishQuay:
	extends Wharf

	func berth_v(i: int) -> float:
		return (i - (Layout.QUAY_BERTHS - 1) * 0.5) * Layout.QUAY_BERTH_SPACING

	func berths() -> int:
		return Layout.QUAY_BERTHS

	func title(map: MapData) -> String:
		return map.islands[island].name + " fish quay"


## Where the pilot boats and tugs that work with the ships are based.
class PilotStation:
	extends Wharf

	func berth_v(i: int) -> float:
		return (i - (Layout.STATION_BERTHS - 1) * 0.5) * Layout.STATION_BERTH_SPACING

	func berths() -> int:
		return Layout.STATION_BERTHS

	func title(map: MapData) -> String:
		return map.islands[island].name + " pilot station"


## Where seals and sea lions come out of the water to rest: a stretch of gentle
## beach, a low rock ledge just off a rocky shore, or a marina's float.
class HaulOut:
	enum Kind { BEACH, ROCK, DOCK }
	var id := 0
	var kind := Kind.BEACH
	var island := 0  # island id it's on (may be an islet)
	var near := 0  # nearest inhabited island: its appeal, its name
	var marina := -1  # a DOCK's marina id
	var water := Vector3.ZERO  # where the group waits offshore, y = 0
	var out := Vector3.FORWARD  # horizontal unit vector out to sea
	var top := 0.0  # a ROCK's or DOCK's flat top (beaches follow the ground)
	var ledge := Transform3D()  # a ROCK's slab (+Z out to sea), drawn by WorldBuilder
	var ledge_size := Vector3.ONE
	var spots: Array[HaulSpot] = []

	func kind_name() -> String:
		return ["beach", "rocks", "dock"][kind]


## One animal's place at a haul-out. It swims to `entry`, comes out at `edge`
## (the waterline, or the edge of the rock or float) and lies at `at`, head to
## the water so it can be off quickly.
class HaulSpot:
	var at := Vector3.ZERO
	var edge := Vector3.ZERO
	var entry := Vector3.ZERO
	var yaw := 0.0
	var big := true  # room for a sea lion, not just a seal


## A berth at a terminal. It belongs to the terminal, not to a route: every
## route in `routes` docks here, one boat at a time. A slip with no routes is idle.
## A tie-up slip loads no cars and serves no route: boats out of service park there
## so they never block a working slip.
class Slip:
	const SIZE_NAMES := ["", "small", "medium", "large"]
	## Each size takes boats up to this FerryClass size (small 1–2, medium 3–4, large 5).
	const LARGEST_BOAT := [0, 2, 4, 5]

	var size := 1  # 1 small, 2 medium, 3 large
	var routes: Array[int] = []
	var tie_up := false
	## Its lateral offset in the terminal frame once pinned (Town.slip_offset): NAN
	## while it still lies where the slip count puts it.
	var v := NAN
	## Bought and still being built: no boat may use it yet (Terminal's slip works).
	var building := false

	func _init(slip_size := 1, is_tie_up := false) -> void:
		size = clampi(slip_size, 1, 3)
		tie_up = is_tie_up

	func fits(boat_size: int) -> bool:
		return boat_size <= LARGEST_BOAT[size]

	func size_name() -> String:
		return SIZE_NAMES[size]

	static func size_from_name(text: String) -> int:
		return maxi(SIZE_NAMES.find(text.to_lower()), 1)


## One way through the water between two docks.
class Line:
	## Width in metres of each heading filter. Reserve this distance before the first turn.
	const YAW_EASE_METRES := 16

	var key := ""  # independent of the runtime array position
	var id := 0  # no two lines on the map share one
	var curve: Curve3D
	var length := 0.0
	var clearance := 150.0  # metres a captain must be content to pass off land
	## Stretches too narrow for passing lanes (FerryLanes), or null until looked for.
	var narrows: Variant = null

	func reshape(to: Curve3D) -> void:
		curve = to
		length = to.get_baked_length()
		narrows = null

	## Point `s` along it, carried on straight past its ends (they run square out
	## from the slips).
	func point_at(s: float) -> Vector3:
		if s >= 0.0 and s <= length:
			return curve.sample_baked(s)
		var end := 0.0 if s < 0.0 else length
		var inner := clampf(end + (4.5 if s < 0.0 else -4.5), 0.0, length)
		var p := curve.sample_baked(end)
		var dir := p - curve.sample_baked(inner)
		dir.y = 0.0
		return p + dir.normalized() * absf(s - end)

	## Its smoothed heading every metre (A → B), from `pad` metres before its A end to
	## as far past its B end.
	func headings(pad: float) -> PackedFloat32Array:
		var n := int(ceil(length + 2.0 * pad)) + 1
		var raw := PackedFloat32Array()
		raw.resize(n)
		var prev := 0.0
		for i in n:
			var s := i - pad
			var d := point_at(s + 0.5) - point_at(s - 0.5)
			var y := atan2(d.x, d.z) if Vector2(d.x, d.z).length_squared() > 1e-8 else prev
			if i > 0:
				y = prev + angle_difference(prev, y)
			raw[i] = y
			prev = y
		return _box(_box(raw, YAW_EASE_METRES), YAW_EASE_METRES)

	static func _box(a: PackedFloat32Array, w: int) -> PackedFloat32Array:
		var n := a.size()
		var h := floori(w / 2.0)
		var out := PackedFloat32Array()
		out.resize(n)
		var sum := 0.0
		for i in range(-h, h + 1):
			sum += a[clampi(i, 0, n - 1)]
		for i in n:
			out[i] = sum / (2 * h + 1)
			sum += a[clampi(i + h + 1, 0, n - 1)] - a[clampi(i - h, 0, n - 1)]
		return out


## A link between two docks. It is itself the ordinary line, which any captain sails.
class Route:
	extends Line

	var a := 0  # town id
	var b := 0
	## Whether a schedule sails it. A scenario map also plans a route between every
	## other pair of its terminals so a schedule can be edited onto it in play.
	var in_service := true
	## Shorter lines nearer land than the ordinary one (CloseLinePlanner).
	var close_lines: Array[Line] = []
	## Keys of the lines the boats on it take now, for the map to show. Empty: the
	## ordinary one.
	var sailed := PackedStringArray()

	## The shortest line for a captain who will pass `nearest` metres off land.
	func line_for(nearest: float) -> Line:
		var best: Line = self
		for line in close_lines:
			if line.clearance >= nearest and line.length < best.length:
				best = line
		return best

	func line_by_key(wanted: String) -> Line:
		if wanted == key:
			return self
		for line in close_lines:
			if line.key == wanted:
				return line
		return null


var map_seed := 0
## Where baked TownLots for an authored map live (WorldBuilder); empty = always build.
var town_lots_cache_path := ""
var half_size := 3300.0
## Cargo shipping channels (ShippingLanes): name -> where each crosses the middle
## row of the passage. Empty: cargo ships find their own way through.
var shipping_channels := {}
var islands: Array[Island] = []
## Every town, each with its dock (if any) and terminal (once built).
var towns: Array[Town] = []
var routes: Array[Route] = []

var marinas: Array[Marina] = []
var quays: Array[FishQuay] = []
var stations: Array[PilotStation] = []
var haul_outs: Array[HaulOut] = []
## Sandy beaches cut into the shore (MapGenerator._place_beaches).
var beaches: Array[Beach] = []


static func is_route(key: int) -> bool:
	return key >= 0


## The towns with a terminal open, in id order.
func terminal_towns() -> Array[Town]:
	var out: Array[Town] = []
	for t in towns:
		if t.built:
			out.append(t)
	return out


## The towns with a dock site, built or not.
func dock_towns() -> Array[Town]:
	var out: Array[Town] = []
	for t in towns:
		if t.has_dock:
			out.append(t)
	return out


func town_by_key(key: String) -> Town:
	for t in towns:
		if t.key == key:
			return t
	return null


## The island a town stands on.
func island_of(t: Town) -> Island:
	return islands[t.island]


class Beach:
	var shore := Vector3.ZERO  # the middle of its waterline, y = 0
	var dir := Vector3.FORWARD  # out to sea
	var half_width := 40.0
	var beside := false  # next to a ferry lot or marina


## Every wharf on the map: fish quays and pilot stations.
func wharves() -> Array[Wharf]:
	var out: Array[Wharf] = []
	out.append_array(quays)
	out.append_array(stations)
	return out


## The island the Lady Washington berths at. WorldBuilder gives the first of its
## marinas with room the long head she lies along (Marina.tall_ship).


func tall_ship_candidate(m: Marina) -> bool:
	return islands[m.island].name == TALL_SHIP_ISLAND


## The marina that keeps her, or null.
func tall_ship_marina() -> Marina:
	for m in marinas:
		if m.tall_ship:
			return m
	return null
