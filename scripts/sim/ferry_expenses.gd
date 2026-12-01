class_name FerryExpenses
extends RefCounted
## One hull's metered costs. The company ledger receives them at docking, midnight or sale.

var pending_fuel := 0.0
var pending_crew := 0.0
var fuel_today := 0.0
var crew_today := 0.0
var last_crossing_fuel := 0.0


func post() -> void:
	fuel_today += pending_fuel
	crew_today += pending_crew
	pending_fuel = 0.0
	pending_crew = 0.0


func start_day() -> void:
	fuel_today = 0.0
	crew_today = 0.0


func write_record(record: Dictionary) -> void:
	record.crossing_fuel = pending_fuel
	record.crew_owed = pending_crew
	record.fuel_today = fuel_today
	record.crew_today = crew_today
	record.last_fuel = last_crossing_fuel


static func supports(record: Dictionary) -> bool:
	for key in ["crossing_fuel", "crew_owed", "fuel_today", "crew_today", "last_fuel"]:
		var value: Variant = record.get(key)
		if not (value is int or value is float) or not is_finite(value) or value < 0:
			return false
	return true


## Called after the whole voyage record passes validation.
func install(record: Dictionary) -> void:
	pending_fuel = record.crossing_fuel
	pending_crew = record.crew_owed
	fuel_today = record.fuel_today
	crew_today = record.crew_today
	last_crossing_fuel = record.last_fuel
