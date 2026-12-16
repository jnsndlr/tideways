extends "res://tests/rule_test_case.gd"
## Follow the live Bramble Bay tankers through the street mouth, including
## the negative-Z side of the square beyond the ordinary apron sweep.
const Tyres = preload("res://tools/tyre_samples.gd")
const SurfaceAudit = preload("res://tools/road_audit_surface.gd")
const CENTRE := Vector3(-467, 9, -280)
const REPLAY_FRAMES := 6000
var main: Node
var frame := 0
var surface: SurfaceAudit
var wheels := PackedVector3Array()
var misses := 0
var samples := 0
var inbound := false
var outbound := false


func _initialize() -> void:
	main = load(Scenes.SANDBOX).instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		Engine.time_scale = 4.0
	# Arrival and departure times shift with the queue. Cover the whole replay.
	if frame < 5:
		return false
	for car: Vehicle in main.sim.moving_vehicles:
		if car.model == "truck_tank" and car.global_position.distance_to(CENTRE) < 20:
			if not surface:
				surface = SurfaceAudit.new(main.map, main.terrain)
			inspect(car)
	if frame == REPLAY_FRAMES:
		print("Bramble Bay tanker patches ", samples, " misses ", misses)
		check(inbound and outbound, "Sample both tanker directions")
		check(misses == 0, "Tanker tyres stay on pavement through the square")
		finish()
	return false


func inspect(car: Vehicle) -> void:
	var body := car.get_child(0) as MeshInstance3D
	if wheels.is_empty():
		wheels = Tyres.patches(body.mesh)
	for point in wheels:
		var world := body.global_transform * point
		if world.distance_to(CENTRE) > 12:
			continue
		inbound = inbound or car.entering_lot
		outbound = outbound or car.is_leaving_terminal()
		samples += 1
		var kind := surface.classify(world)
		if kind != "road":
			if misses < 10:
				print(frame, " ", kind, " ", world)
			misses += 1
