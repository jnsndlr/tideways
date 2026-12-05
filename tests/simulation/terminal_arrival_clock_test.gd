extends SceneTree
## Only advance the company clock. Holding traffic stationary isolates arrivals
## from the separate question of which cars have reached the booth at boarding.


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var slow := arrivals(30)
	var fast := arrivals(60)
	if slow != fast or slow.cars.is_empty() or slow.passengers.is_empty():
		push_error("The same clock interval must generate identical vehicles and walk-ons")
		quit(1)
		return
	print("TEST PASSED")
	quit()


func arrivals(fps: int) -> Dictionary:
	seed(TinyRegion.SEED)
	var sim := TinyRegion.build().start(root)
	var cars := []
	var passengers := []
	var prior_counts := {}
	for term: Terminal in sim.terminals.values():
		prior_counts[term] = term.passenger_queue.size()
	var record_vehicle := func(node: Node) -> void:
		if node is Vehicle:
			cars.append(VehiclePartsSnapshot.capture(node))
	sim.traffic.child_entered_tree.connect(record_vehicle)
	# Advance across the 06:42 boundary seen in the opening replay. Perturb the
	# company RNG between frames as unrelated simulation work can do in play.
	for frame in range(12 * fps):
		sim.rng.randi()
		sim.advance_service(8.0 / fps)
	for term: Terminal in sim.terminals.values():
		for pax: Dictionary in term.passenger_queue.slice(prior_counts[term]):
			passengers.append([term.town.key, pax.dest, pax.variant, pax.arrival])
	sim.free()
	return {"cars": cars, "passengers": passengers}
