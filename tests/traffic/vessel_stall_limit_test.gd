extends "res://tests/rule_test_case.gd"

const Soak := preload("res://tests/traffic/vessel_soak_test.gd")


class RenamedSailboat:
	extends Sailboat

	func status_text() -> String:
		return "At the harbour entrance"


func _initialize() -> void:
	var boat := RenamedSailboat.new()
	var other := Ferry.new()
	boat.state = Sailboat.State.WAITING
	check(
		Soak.stall_limit_seconds(boat) == 180.0,
		"A berth queue gets its allowance regardless of wording"
	)
	boat.blocker = other
	boat.clear = 4.0
	check(
		Soak.stall_limit_seconds(boat) == 45.0,
		"A physical obstruction has the ordinary stall limit"
	)
	boat.blocker = null
	boat.state = Sailboat.State.SAILING
	check(Soak.stall_limit_seconds(boat) == 45.0, "An open-water stop has the ordinary limit")
	var ferry := Ferry.new()
	ferry.state = FerryVoyage.State.SAILING
	ferry._waiting_for = other
	check(
		Soak.stall_limit_seconds(ferry) == 180.0,
		"A reserved ferry channel gets the queue allowance"
	)
	ferry._giving_way = true
	check(Soak.stall_limit_seconds(ferry) == 45.0, "Arrival priority is a separate hold")
	ferry.free()
	other.free()
	boat.free()
	finish()
