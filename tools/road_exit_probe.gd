extends SceneTree
## Diagnostic only. See docs/road-audit.md for the seed 123 Northpoint camera.
const GAP := Vector3(-1728.375, 13.3398, 201.0746)
const ENDPOINT := Vector3(-1722.005, 12.72477, 159.1972)
var main: Node
var frame := 0
var entries := {}
var nearest := {}


func _initialize() -> void:
	main = load("res://scenes/sandbox.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 5:
		Engine.time_scale = 4.0
	for car: Vehicle in main.sim.moving_vehicles:
		if car.path.is_empty() or car.entering_lot or car.path[-1].distance_to(ENDPOINT) >= 1.0:
			continue
		var id := car.get_instance_id()
		var first: int = entries.get_or_add(id, frame)
		var distance := car.global_position.distance_to(GAP)
		if distance < nearest.get(id, INF):
			nearest[id] = distance
			if distance < 6.0:
				print("EXIT|123|Northpoint|7|", car.model, "|", first, "|", frame, "|", distance)
	if frame == 6000:
		print("Tracked Northpoint departures: ", entries.size())
		if entries.is_empty():
			push_error("No matching departure. Check the seed, service and exit endpoint.")
		quit(int(entries.is_empty()))
	return false
