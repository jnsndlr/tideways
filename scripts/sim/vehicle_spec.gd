class_name VehicleSpec
extends RefCounted
## Road traffic identity and motion, independent of available meshes and palettes.

enum Profile { CLASSIC, AUTHORED }

const TALL := 2.2  # Metres. Taller vehicles require a high-clearance lane.
# Seeded classic traffic historically reserved a bounded draw with nine outcomes.
const CLASSIC_DRAW_MAX := 8
# The cars (VehicleData keys) and how common each is on the road: sedans and SUVs
# (100 each), pickups (45, full-size first), minivans (25) and vans (20), work vans first.
const VEHICLES := {
	"sedan_modern": 25,
	"sedan_compact": 18,
	"sedan_nineties": 15,
	"sedan_ev": 10,
	"sedan_boxy": 8,
	"sedan_exec": 8,
	"sedan_luxury": 8,
	"sedan_sport": 8,
	"suv_crossover": 30,
	"suv_threerow": 20,
	"suv_nineties": 10,
	"suv_offroad": 10,
	"suv_luxury": 9,
	"suv_ev": 9,
	"suv_cherokee": 8,
	"suv_coupe": 4,
	"minivan_family": 6,
	"minivan_modern": 5,
	"minivan_bold": 4,
	"minivan_nineties": 3,
	"minivan_suvish": 3,
	"minivan_boxy": 2,
	"minivan_compact": 1,
	"minivan_ev": 1,
	"van_cargo": 6,
	"van_hightop": 3,
	"van_compact": 3,
	"van_passenger": 2,
	"van_shuttle": 2,
	"van_camper": 2,
	"van_retro": 1,
	"van_overland": 1,
	"pickup_fullsize": 14,
	"pickup_midsize": 8,
	"pickup_compact": 5,
	"pickup_trail": 5,
	"pickup_dually": 4,
	"pickup_squarebody": 4,
	"pickup_rock": 3,
	"pickup_sport": 2,
	"pickup_princess": 1
}
# Trucks (Vehicle.is_truck: a share of the traffic, see Simulation) and how common:
# box trucks and step vans on their rounds first; "rig" is a tractor-trailer, its
# tractor and trailer picked from TRACTORS and TRAILERS.
const TRUCKS := {"truck_box": 30, "truck_step": 20, "truck_reefer": 14, "truck_tank": 10, "rig": 26}
const TRACTORS := {
	"tractor_day": 30,
	"tractor_aero": 25,
	"tractor_midroof": 20,
	"tractor_longnose": 15,
	"tractor_classic": 10
}
const TRAILERS := {
	"trailer_van": 25,
	"trailer_reefer": 15,
	"trailer_container": 15,
	"trailer_flatbed": 12,
	"trailer_logs": 10,
	"trailer_dump": 10,
	"trailer_tank": 8,
	"trailer_carhauler": 5
}

var truck: bool
var model: String
var trailer: String
var length: float
var center_offset := 0.0
var tall: bool
var speed := 24.0
var model_scale := Units.VEHICLE_MODEL_SCALE


## Maintain the historical draw schedule for destinations, approaches and deck loads.
## The view gets its own cursor at the reserved draw and can consume it freely.
static func draw(
	source: RandomNumberGenerator, share: float, profile: Profile, appearance: RandomNumberGenerator
) -> VehicleSpec:
	var is_truck := source.randf() < clampf(share, 0.0, 1.0)
	if profile == Profile.CLASSIC:
		appearance.state = source.state
		source.randi_range(0, CLASSIC_DRAW_MAX)
		return from_parts(is_truck, "")
	var body := pick_weighted(TRUCKS if is_truck else VEHICLES, source.randf())
	if body == "rig":
		body = pick_weighted(TRACTORS, source.randf())
	appearance.state = source.state
	source.randf()
	var tow := ""
	if TRACTORS.has(body):
		tow = pick_weighted(TRAILERS, source.randf())
		source.randf()
	return from_parts(is_truck, body, tow)


## Saved vehicles take this same path without any random draws.
static func from_parts(is_truck: bool, body: String, tow := "") -> VehicleSpec:
	if not _valid_parts(is_truck, body, tow):
		return null
	var spec := VehicleSpec.new()
	spec.truck = is_truck
	spec.model = body
	spec.trailer = tow
	spec.tall = is_truck
	if body.is_empty():
		spec.length = FerryClass.ROW_SPACING * (1.6 if is_truck else 0.8)
		spec.model_scale = Units.LEGACY_SCALE
		return spec
	var data: Dictionary = VehicleData.VARIANTS[body]
	spec.tall = is_truck or data.size.y > TALL
	spec.speed = 20.0 if is_truck else 24.0
	spec.length = data.size.z * spec.model_scale
	if not tow.is_empty():
		var td: Dictionary = VehicleData.VARIANTS[tow]
		var front: float = data.size.z * 0.5
		var back: float = data.hitch.z - (td.pin.z + td.size.z * 0.5)
		# Match the precision of the node scale used for rig placement.
		var scale_x := (Vector3.ONE * spec.model_scale).x
		spec.length = (front - back) * scale_x
		spec.center_offset = ((front + back) * 0.5) * scale_x
	return spec


static func _valid_parts(is_truck: bool, body: String, tow: String) -> bool:
	if TRACTORS.has(body):
		return is_truck and TRAILERS.has(tow)
	if not tow.is_empty():
		return false
	if body.is_empty():
		return true
	return (TRUCKS.has(body) and body != "rig") if is_truck else VEHICLES.has(body)


## A car picked by how common each is, from `u` in [0, 1).
static func pick_vehicle(u: float) -> String:
	return pick_weighted(VEHICLES, u)


## A key of `table` (key -> weight) picked by weight, from `u` in [0, 1).
static func pick_weighted(table: Dictionary, u: float) -> String:
	var total := 0
	for n: String in table:
		total += table[n]
	var x := u * total
	for n: String in table:
		x -= table[n]
		if x < 0.0:
			return n
	return table.keys()[0]
