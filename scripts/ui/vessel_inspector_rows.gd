class_name VesselInspectorRows
extends RefCounted
## Text displayed by the ambient vessel inspector for the current selection.

var title: String
var subtitle: String
var follow_label: String
var rows: Array


func _init(vessel: Vessel, following: bool) -> void:
	title = vessel.vessel_name.to_upper()
	follow_label = "Stop following" if following else "Follow"
	rows = [["Status", vessel.status_text()], ["Speed", "%.1f kn" % Units.knots(vessel.speed)]]
	if vessel is MarinaBoat:
		subtitle = _home(vessel, vessel.marina_name(vessel.marina))
		if vessel is Sailboat:
			rows.append(["Passages", str(vessel.trips)])
		elif vessel is MotorYacht:
			rows.append(["Outings", str(vessel.trips)])
	elif vessel is FishingBoat:
		subtitle = _home(vessel, vessel.quay_name())
		rows.append(["Hold", "%d%% full" % roundi(vessel.fish_hold * 100.0)])
		rows.append(["Trips", str(vessel.trips)])
	elif vessel is ShipTender:
		subtitle = _home(vessel, vessel.wharf_name())
		if vessel is PilotBoat:
			rows.append(["Ships met", str(vessel.jobs)])
		elif vessel is Tug:
			rows.append(["Escorts", str(vessel.jobs)])
	else:
		subtitle = "%s · transiting" % vessel.type_text()
		rows.append(["Distance to go", "%.1f km" % (vessel.path_left() / 1000.0)])
		if vessel is CargoShip:
			rows.append(["Pilot", vessel.pilot_text()])
			if vessel.needs_escort():
				var escort := "Escorted" if vessel.escorted else "Awaiting a tug"
				if is_instance_valid(vessel.escort):
					escort = vessel.escort.vessel_name
				rows.append(["Escort", escort])


func _home(vessel: Vessel, port_name: String) -> String:
	return "%s · out of %s" % [vessel.type_text(), port_name]
