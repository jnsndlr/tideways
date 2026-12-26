class_name FerryServiceForecast
extends RefCounted
## Timetable estimates for one hull, pace and captain. The actor supplies the
## route lengths and the distance to an available overnight tie-up.

const SHIFT_PACE := 0.6
const SHIFT_ASTERN := 0.45
const SHIFT_ACCEL := 0.07

var hull: FerryClass
var captain: Captain
var cruise: float
var inset: float
var costs: FerryOperatingCosts
var dwell: FerryDwell


func _init(
	fc: FerryClass,
	command: Captain,
	paced_speed: float,
	dock_inset: float,
	rates: FerryOperatingCosts,
	timing: FerryDwell
) -> void:
	hull = fc
	captain = command
	cruise = paced_speed
	inset = dock_inset
	costs = rates
	dwell = timing


## Dock to dock on the line this captain takes.
func _run(route: MapData.Route) -> float:
	return route.line_for(captain.shore_clearance).length + 2.0 * inset


func leg_minutes(route: MapData.Route) -> float:
	return captain.crossing_minutes(_run(route), cruise)


func leg_fuel(route: MapData.Route) -> float:
	var burn := captain.crossing_burn(_run(route), cruise)
	return costs.forecast_fuel(hull, burn) * captain.fuel


func round_fuel(legs: Array[MapData.Route]) -> float:
	var fuel := 0.0
	for route in legs:
		fuel += leg_fuel(route)
	return fuel


func offsets(legs: Array[MapData.Route]) -> Array[float]:
	var result: Array[float] = [0.0]
	for route in legs:
		result.append(result[-1] + leg_minutes(route) + dwell.planned_dwell(hull.capacity))
	return result


## Each half of the movement starts and ends at rest. Short legs never reach top speed.
static func shift_minutes(distance: float, speed: float) -> float:
	var acceleration := speed * SHIFT_ACCEL
	var leg := distance * 0.5
	var seconds := 0.0
	for top: float in [speed * SHIFT_ASTERN, speed * SHIFT_PACE]:
		var ramp := top * top / acceleration
		seconds += (
			2.0 * top / acceleration + (leg - ramp) / top
			if leg > ramp
			else 2.0 * sqrt(leg / acceleration)
		)
	return Units.game_minutes(seconds)


func shift_fuel(distance: float) -> float:
	var speed := captain.cruise(cruise)
	var acceleration := speed * SHIFT_ACCEL
	var leg := distance * 0.5
	var fuel := 0.0
	for fraction: float in [SHIFT_ASTERN, SHIFT_PACE]:
		var top := minf(speed * fraction, sqrt(acceleration * leg))
		var ramps := top * top / acceleration
		fuel += costs.fuel_cost(hull, leg - 0.5 * ramps, top)
	return fuel * captain.fuel


## Minutes from the last scheduled departure until the crew finish unloading at home.
static func shift_tail(round_offsets: Array[float], timing: FerryDwell, capacity: int) -> float:
	return round_offsets[-1] - timing.planned_dwell(capacity) + timing.planned_unload(capacity)


func daily_cost(
	legs: Array[MapData.Route], times: Array[int], available_tie_up_distance: float
) -> Dictionary:
	if legs.is_empty() or times.is_empty():
		return {}
	var tail := shift_tail(offsets(legs), dwell, hull.capacity)
	var departure_span := float(times.max() - times.min())
	var overnight_gap := Timetable.DAY - departure_span - tail
	var overnight_distance := (
		available_tie_up_distance if overnight_gap >= FerryLayUp.GAP_TIE_UP else 0.0
	)
	var night := shift_minutes(overnight_distance, captain.cruise(cruise))
	var move_fuel := shift_fuel(overnight_distance)
	var morning := (
		maxf(0.0, dwell.maximum_loading + FerryLayUp.GAP_MARGIN + night - dwell.crew_call)
		if night > 0.0
		else 0.0
	)
	var span := departure_span + dwell.crew_call + tail
	span += night + morning
	var hours := minf(span, Timetable.DAY) / 60.0
	var wages := costs.crew_per_hour(hull, captain.wage)
	return {
		"fuel": round_fuel(legs) * times.size() + 2.0 * move_fuel,
		"morning_fuel": move_fuel,
		"crew": hours * wages,
		"hours": hours,
		"sailings": times.size(),
		"morning_crew": morning / 60.0 * wages,
	}
