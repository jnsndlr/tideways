extends "res://tests/rule_test_case.gd"
## Optional full store sweep. Compare actual building triangles to the cab
## and trailer separately. Curbs and the parking model are separate surfaces.
const Layouts = preload("res://tests/support/plaza_layouts.gd")
const Contacts = preload("res://tests/traffic/vehicle_contact_samples.gd")
const Drives = preload("res://scripts/sim/terminal_drives.gd")
const Admissions = preload("res://scripts/sim/plaza_admissions.gd")
const MODELS := [
	"sedan_compact",
	"truck_box",
	"truck_step",
	"truck_reefer",
	"truck_tank",
	"tractor_longnose",
	"tractor_day"
]
var cases := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for key in ["32395", "777", "123", "42", "7", "4242", "opening"]:
		var generator := MapGenerator.new()
		var data := Layouts.region(key, generator)
		await TownOpening.prepare_without_scenery(data, generator.terrain)
		for town in data.towns:
			town.trial_store_access = true
			var occupied := 0
			for lot in town.growth_lots:
				if lot.store_drive.size() < 3:
					continue
				_check_lot(town, lot, occupied, key)
				if lot.completed:
					occupied += 1
		await process_frame
	print("Storefront probes ", cases)
	check(
		cases == 41 * MODELS.size() * 4,
		"All 41 store drives at both frame rates in both directions"
	)
	finish()


func _check_lot(town: MapData.Town, lot: MapData.TownLot, occupied: int, key: String) -> void:
	var routes := Admissions.new()
	var exits: Array[PackedVector3Array] = []
	var completed := lot.completed
	lot.completed = true
	routes.street_count = Drives.new().rebuild(town, routes.paths, exits)
	lot.completed = completed
	var readers := Layout.TICKET_LANES.size()
	var arm := routes.street_count / readers + occupied
	var local := (
		Transform3D(Basis(Vector3.UP, lot.yaw), Vector3(lot.pos.x, lot.lot_y, lot.pos.z))
		. affine_inverse()
	)
	var store := ModelParts.baked("res://assets/models/retail_stores/%s.glb" % lot.model).commit()
	for model in MODELS:
		for fps in [30, 60]:
			for outbound in [false, true]:
				var tow: String = (
					{"tractor_longnose": "trailer_container", "tractor_day": "trailer_reefer"}
					. get(model, "")
				)
				var car := VehicleFactory.from_parts(
					model != "sedan_compact", model, 0, tow, -1 if tow.is_empty() else 0
				)
				root.add_child(car)
				var path := (
					exits[arm] if outbound else routes.arrival_path((arm + 1) * readers - 1, car)
				)
				var label := (
					"%s %s %s %s FPS %d outbound=%s"
					% [key, town.name, lot.model, model, fps, outbound]
				)
				check(_clear(car, path, store, local, 4.0 / fps), label)
				car.free()
				cases += 1


func _clear(
	car: Vehicle, path: PackedVector3Array, store: Mesh, local: Transform3D, dt: float
) -> bool:
	car.position = path[0]
	var forward := path[1] - path[0]
	car.rotation.y = atan2(forward.x, forward.z)
	car.straighten()
	car.drive(path)
	var bodies: Array[MeshInstance3D] = [car.get_child(0)]
	if car.trailer:
		bodies.append(car.trailer.get_child(0))
	for tick in 4000:
		if (local * car.position).length_squared() < 90.0 * 90.0:
			for body in bodies:
				if Contacts.meshes_intersect(body.mesh, local * body.global_transform, store):
					return false
		if car.path.is_empty():
			return true
		car.advance_service(dt)
	return false
