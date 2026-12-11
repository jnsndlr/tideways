extends "res://tests/rule_test_case.gd"
## A reason is also the decision to give way. Pin which rule wins when a
## single encounter qualifies for more than one.

const CROSSING := "Giving way to Ranger"
const FISHING := "Giving way to Ranger, fishing"
const SAILING := "Giving way to Ranger, under sail"
const OVERTAKING := "Overtaking Ranger"


class Contact:
	extends HelmVessel
	var role := Vessel.Road.POWER

	func road() -> Road:
		return role

	func restricted_text() -> String:
		return "towing Hiyu"


class Sail:
	extends Sailboat

	func face(yaw: float) -> void:
		_yaw = yaw
		rotation.y = yaw


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var boat := Contact.new()
	var other := Contact.new()
	other.vessel_name = "Ranger"
	root.add_child(boat)
	root.add_child(other)
	check_fixed_contacts(boat, other)
	check_open_water(boat, other)
	boat.free()
	other.free()
	check_sail()
	finish()


func expect(boat: HelmVessel, other: Variant, reason: String, context: String) -> void:
	var actual := boat.helm_role(other)
	check(actual == reason, "%s expected '%s', got '%s'" % [context, reason, actual])


func check_fixed_contacts(boat: Contact, other: Contact) -> void:
	var visit := Wildlife.Visit.new()
	visit.species = Wildlife.Species.new(
		"orca", "Orca", "Orcas", 1.0, Vector2i.ONE, 1.0, 1.0, Wildlife.Behavior.FORAGE, 1.0
	)
	# From astern and faster, but these contacts take priority over overtaking.
	other.position = Vector3(0, 0, 20)
	boat.speed = 5.0
	for role: Vessel.Road in [Vessel.Road.POWER, Vessel.Road.SHIP, Vessel.Road.RESTRICTED]:
		boat.role = role
		expect(boat, visit, "Keeping clear of the orcas", "wildlife")
		expect(boat, null, "Keeping clear", "unknown contact")
		other.role = Vessel.Road.MOORED
		expect(boat, other, "", "moored")
		other.role = Vessel.Road.MANOEUVRING
		expect(boat, other, "Giving way to Ranger, manoeuvring", "berthing")
		other.role = Vessel.Road.RESTRICTED
		expect(boat, other, "Giving way to Ranger, towing Hiyu", "restricted")
		other.role = Vessel.Road.SHIP
		expect(boat, other, CROSSING, "ship")
		other.role = Vessel.Road.FISHING
		expect(boat, other, OVERTAKING if role == Vessel.Road.POWER else "", "own restrictions")


func check_open_water(boat: Contact, other: Contact) -> void:
	var roles := [Vessel.Road.POWER, Vessel.Road.SAIL, Vessel.Road.FISHING]
	# Contact on starboard. Equal roles use the crossing rule.
	var reasons := [[CROSSING, SAILING, FISHING], ["", CROSSING, FISHING], ["", "", CROSSING]]
	other.position = Vector3(-20, 0, 0)
	for i in roles.size():
		boat.role = roles[i]
		for j in roles.size():
			other.role = roles[j]
			expect(boat, other, reasons[i][j], "row %d column %d" % [i, j])
	other.position = Vector3(20, 0, 0)
	expect(boat, other, "", "two fishing boats, contact on port")
	other.role = Vessel.Road.POWER
	other.speed = 2.0
	other.position = Vector3(0, 0, 20)
	boat.speed = other.speed + 0.3
	expect(boat, other, "", "speed advantage at threshold")
	boat.speed += 0.01
	expect(boat, other, OVERTAKING, "overtaking outranks fishing")
	other.position = Vector3(10, 0, 4)
	expect(boat, other, "", "outside the overtaking sector")
	other.position.z = 4.2
	expect(boat, other, OVERTAKING, "inside the overtaking sector")


func check_sail() -> void:
	var sim := Simulation.new(Callable())
	sim.wind_dir = "E"
	var traffic := MarineTraffic.new()
	traffic.sim = sim
	var boat := Sail.new()
	var other := Sail.new()
	for sail: Sail in [boat, other]:
		root.add_child(sail)
		sail.traffic = traffic
		sail.state = Sailboat.State.SAILING
		sail.motoring = false
	other.vessel_name = "Ranger"
	boat.vessel_name = "Tern"
	other.position = Vector3(-20, 0, 0)
	other.face(PI)
	expect(boat, other, "Giving way to Ranger on starboard tack", "opposite tacks")
	expect(other, boat, "", "stand on starboard tack")
	other.face(0.0)
	expect(boat, other, "Giving way to Ranger to leeward", "same tack")
	expect(other, boat, "", "stand on to leeward")
	other.position = Vector3(-2, 0, 20)
	boat.speed = 3.0
	expect(boat, other, OVERTAKING, "overtaking outranks leeward")
	boat.motoring = true
	boat.speed = 0.0
	expect(boat, other, SAILING, "motoring yields to sail")
	other.motoring = true
	expect(boat, other, CROSSING, "both motoring")
	boat.free()
	other.free()
	traffic.free()
	sim.free()
