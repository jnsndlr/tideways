class_name FerryDockService
extends RefCounted
## Dispatch, boarding and ramp progress at the current port call.

var casting_off := false  # loaded, waiting for the apron to come up
var ramp_synced := false
var vehicle_dispatch := 0.0
var loading_since := 0.0  # game minute (Simulation.abs_minutes) she began loading
var dispatch_leader: Vehicle  # Last vehicle sent on or off, followed by the next one.


func resume_outbound_leader(car: Vehicle) -> bool:
	if is_instance_valid(dispatch_leader):
		return false
	dispatch_leader = car
	return true
