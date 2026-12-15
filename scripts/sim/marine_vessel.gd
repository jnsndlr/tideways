class_name MarineVessel
extends Vessel
## Non-ferry traffic moves once per service step, after clearance has been refreshed.


func _physics_process(_delta: float) -> void:
	if FerryServiceClock.step_seconds > 0.0:
		advance_marine(FerryServiceClock.step_seconds)


func advance_marine(_delta: float) -> void:
	pass
