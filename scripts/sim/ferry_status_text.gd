class_name FerryStatusText
extends RefCounted
## Shared wording for ferry inspectors, fleet rows and diagnostic status lines.

const REASON := FerryStatus.Reason


static func describe(s: FerryStatus) -> String:
	var line := _line(s)
	match s.lay_up:
		FerryStatus.LayUp.NEXT_TIE_UP:
			return "Laying up at the next tie-up · " + line
		FerryStatus.LayUp.REQUESTED:
			return "Laying up · " + line
	return line


static func _line(s: FerryStatus) -> String:
	match s.reason:
		REASON.PULLED_ASIDE:
			return (
				"Pulled aside, bound for %s · %d min · Return to service when ready"
				% [s.town, s.minutes]
			)
		REASON.SOLD:
			return "Sold · under tow out to sea"
		REASON.TOW_WAITING:
			return "Under tow · holding off %s until the slip is clear" % s.town
		REASON.UNDER_TOW:
			return (
				"Under tow to %s · ~%d min" % [s.town, s.minutes] if s.minutes >= 0 else "Under tow"
			)
		REASON.MOVING_TO_TIE_UP:
			return "Moving to the tie-up slip at " + s.town
		REASON.WAIT_WORKING_SLIP:
			if s.blocker:
				return (
					"Tied up at %s · waiting for %s to clear her slip"
					% [s.town, (s.blocker as Ferry).ferry_name]
				)
			return "Tied up at %s · waiting for her slip" % s.town
		REASON.BETWEEN_SAILINGS:
			return "Tied up at %s until her %s sailing" % [s.town, Timetable.text(s.due)]
		REASON.UNASSIGNED:
			return "Laid up at %s · give her stops" % s.town
		REASON.TIED_UP:
			return "Tied up at " + s.town
		REASON.LAID_UP:
			return "Laid up in her slip at " + s.town
		REASON.RETURNING:
			return "Returning to service at " + s.town
		REASON.POSITIONING:
			return "Casting off empty at %s for her new stops" % s.town
		REASON.OCCUPIED_SLIP:
			return (
				"Holding off %s · %s lies in her slip" % [s.town, (s.blocker as Ferry).ferry_name]
			)
		REASON.REFIT:
			return "Holding off %s while her slip is refitted" % s.town
		REASON.GIVE_WAY:
			return "Holding in for %s to come in" % (s.blocker as Ferry).ferry_name
		REASON.CHANNEL:
			return "Waiting for %s to clear the channel" % (s.blocker as Ferry).ferry_name
		REASON.CLEARANCE:
			return "Holding for " + s.blocker.vessel_name
		REASON.UNLOADING:
			return "Unloading at " + s.town
		REASON.OFF_SHIFT:
			return "Alongside at %s, crew off · first sailing %s" % [s.town, Timetable.text(s.due)]
		REASON.EARLY:
			return "Alongside at %s · sails %s" % [s.town, Timetable.text(s.due)]
		REASON.BOARDING_PASSENGERS, REASON.BOARDING_VEHICLES:
			var phase := (
				"Loading vehicles" if s.reason == REASON.BOARDING_VEHICLES else "Boarding walk-ons"
			)
			var schedule := " · sails %s" % Timetable.text(s.due) if s.due >= 0 else ""
			return "%s at %s%s" % [phase, s.town, schedule]
		REASON.NO_CAPTAIN:
			return "Waiting at %s for a captain" % s.town
		REASON.CAPTAIN_STILL_OUT:
			return (
				"Loading at %s · her captain is still bringing in %s"
				% [s.town, (s.blocker as Ferry).ferry_name]
			)
		REASON.EN_ROUTE:
			var text := "En route to %s (%d min)" % [s.town, s.minutes]
			if s.empty_positioning:
				text += " · empty, to start her new stops"
			if s.late_minutes:
				text += " · %d min late" % s.late_minutes
			return text
	return _manual_line(s)


static func _manual_line(s: FerryStatus) -> String:
	var back := " · back in service once she's there" if s.resume_due else ""
	var slip := s.slip.to_lower() + " at " if not s.slip.is_empty() else ""
	match s.reason:
		REASON.FREE_SAILING:
			return "Manual · free sailing"
		REASON.MANUAL_HEADING:
			return "Manual · heading for %s%s" % [s.town, back]
		REASON.MANUAL_MOVING:
			return "Manual · moving to %s%s%s" % [slip, s.town, back]
		REASON.MANUAL_LEAVING:
			return "Manual · leaving the tie-up for %s%s" % [s.town, back]
		REASON.MANUAL_LYING:
			return "Manual · lying at %s%s · Return to service when ready" % [slip, s.town]
		REASON.MANUAL_WAIT_WATER:
			return "Manual · waiting for clear water to leave for %s" % s.town
		REASON.MANUAL_UNDER_WAY:
			var via := " via %s" % s.via if not s.via.is_empty() else ""
			return "Manual · under way to %s%s (%d min)%s" % [s.town, via, s.minutes, back]
		REASON.MANUAL_CASTING_OFF:
			return "Manual · casting off for %s" % s.town
		REASON.MANUAL_UNLOADING:
			return "Manual · setting everyone down at %s" % s.town
		REASON.MANUAL_WAIT_SLIP:
			return (
				"Manual · alongside at %s · waiting for %sto clear"
				% [s.town, slip.trim_suffix("at ")]
			)
		REASON.MANUAL_NO_ROUTE:
			return "Manual · alongside at %s · no way back to her stops from here" % s.town
		REASON.MANUAL_ALONGSIDE:
			return "Manual · alongside at %s · Return to service when ready" % s.town
	assert(false, "Unhandled ferry status")
	return ""
