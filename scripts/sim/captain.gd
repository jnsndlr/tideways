class_name Captain
extends RefCounted
## A ferry's master. Each handles the boat differently in the two parts of a
## crossing: the open-water run at cruise, and the run-in to the slip. Which
## captain suits a route depends on how much of it is open water, so a long
## crossing favours one and a short hop the other.
##
## This owns the rule for how fast a ferry may go at each point of a crossing
## (speed_limit). Ferry sails by it and the HUD's forecast integrates the same
## function, so what the player is shown is what the boat does.

enum Stat { SEAMANSHIP, LEADERSHIP, EFFICIENCY, HOSPITALITY, SAFETY }

const STAT_NAMES: Array[String] = [
	"Seamanship", "Leadership", "Efficiency", "Hospitality", "Safety"
]
## A 5 in every stat handles a boat exactly as her class is rated.
const AVERAGE := 5
const BEST := 10
const CROSSINGS_PER_LEVEL := 40
const MAX_LEVEL := 10
const RAISE_PER_LEVEL := 1.0  # $ an hour
## How many metres off land a captain will pass, by the least seamanship it takes.
const CLOSE_QUARTERS := [[9, 50.0], [7, 100.0]]
const ORDINARY_CLEARANCE := 150.0

static var _relief: Captain
static var _unassigned: Captain

var id := ""
var name := ""
var personality := ""
var strength := ""  # a few words for the HUD
var sea := 1.0  # times the class's cruise speed in open water
var base_stats: Array[int] = [AVERAGE, AVERAGE, AVERAGE, AVERAGE, AVERAGE]
var base_wage := 0.0  # $ an hour; below 0, whatever the rest of the crew earn
## Holds the place of a captain on a boat that has none.
var vacant := false
var crossings := 0
var level: int:
	get:
		return mini(floori(float(crossings) / CROSSINGS_PER_LEVEL), MAX_LEVEL)
var wage: float:
	get:
		return base_wage + level * RAISE_PER_LEVEL
## Times the approach speed and braking coming in to the slip.
var harbour: float:
	get:
		return 1.0 + (stat(Stat.SEAMANSHIP) - AVERAGE) * 0.125
## How surely she lands centred in the slip (0..1); the rest of the time she comes
## in off centre and rides a wing wall in.
var landing: float:
	get:
		return 0.5 + (stat(Stat.SEAMANSHIP) - AVERAGE) * 0.09
## The nearest she is taken to land, in metres. Decides her line (MapData.Route.line_for).
var shore_clearance: float:
	get:
		for tier: Array in CLOSE_QUARTERS:
			if stat(Stat.SEAMANSHIP) >= tier[0]:
				return tier[1]
		return ORDINARY_CLEARANCE
## Times the time between cars and walk-ons sent on or off.
var loading_gap: float:
	get:
		return 1.0 - (stat(Stat.LEADERSHIP) - AVERAGE) * 0.04
## Changes whenever the captain would handle a boat differently.
var handling_key: String:
	get:
		return "%s|%d" % [id, level]
## Times the fuel burnt.
var fuel: float:
	get:
		return 1.0 - (stat(Stat.EFFICIENCY) - AVERAGE) * 0.03
## Points of satisfaction at the terminals she serves.
var welcome: float:
	get:
		return (stat(Stat.HOSPITALITY) - AVERAGE) * 1.2
## Times the wear of each mile.
var wear: float:
	get:
		return 1.0 - (stat(Stat.SAFETY) - AVERAGE) * 0.06
## Times the chance that a rough landing strikes the dolphins.
var knocks: float:
	get:
		return 1.0 - (stat(Stat.SAFETY) - AVERAGE) * 0.1


## An average captain on ordinary crew pay, for a hull outside a staffed company.
static func relief() -> Captain:
	if _relief == null:
		_relief = Captain.new()
		_relief.name = "Relief captain"
		_relief.base_wage = -1.0
	return _relief


## Stands in for the missing captain, so estimates still have average handling.
static func unassigned() -> Captain:
	if _unassigned == null:
		_unassigned = Captain.new()
		_unassigned.name = "No captain"
		_unassigned.strength = "She waits at the dock until you give her one"
		_unassigned.vacant = true
	return _unassigned


## Seconds to hold the next car: the crew's `shortest` gap, or the time the car ahead
## needs to pull `length` away. A good crew can't send one before that.
func car_gap(shortest: float, length: float, speed: float) -> float:
	var clear := length / speed
	return maxf(shortest * loading_gap, clear * maxf(1.0, loading_gap))


## Each level adds a point, going round the stats from the strongest down.
func stat(which: Stat) -> int:
	var value := base_stats[which]
	if level == 0:
		return value
	var order := range(base_stats.size())
	order.sort_custom(
		func(a: int, b: int) -> bool:
			return base_stats[a] > base_stats[b] or (base_stats[a] == base_stats[b] and a < b)
	)
	var turns := floori(float(level) / order.size())
	var extra := 1 if order.find(which) < level % order.size() else 0
	return mini(value + turns + extra, BEST)


## Credits a finished crossing. True if it raised a level.
func finish_crossing() -> bool:
	if id.is_empty():
		return false
	var was := level
	crossings += 1
	return level > was


func surname() -> String:
	return name.get_slice(" ", name.get_slice_count(" ") - 1)


## Open-water speed in a ferry whose class cruises at `class_cruise`.
func cruise(class_cruise: float) -> float:
	return class_cruise * sea


## The fastest this captain takes a ferry `remaining` metres from being docked:
## cruise in open water, easing to the approach speed along the run-in, then
## braking to a stop from the outer dolphins.
func speed_limit(remaining: float, class_cruise: float) -> float:
	return FerryVoyage.speed_limit(remaining, cruise(class_cruise), harbour)


## Game minutes for an unhindered crossing of `run` metres dock to dock (other
## traffic can still hold a ferry up). Steps the same rule Ferry sails by.
func crossing_minutes(run: float, class_cruise: float) -> float:
	return _step_crossing(run, class_cruise).x


## The sum of speed² × distance over an unhindered crossing of `run` metres
## (m³/s²): fuel burnt per mile goes as speed², so Ferry.leg_fuel scales this.
func crossing_burn(run: float, class_cruise: float) -> float:
	return _step_crossing(run, class_cruise).y


## [game minutes, Σ v² ds] for an unhindered crossing, stepped as Ferry sails it.
func _step_crossing(run: float, class_cruise: float) -> Vector2:
	const STEP := 0.05
	var t := 0.0
	var gone := 0.0
	var v := 0.0
	var burn := 0.0
	while gone < run - 0.03 and t < 3600.0:
		v = minf(speed_limit(run - gone, class_cruise), v + FerryVoyage.ACCEL * STEP)
		var ds := minf(v * STEP, run - gone)
		gone += v * STEP
		burn += v * v * ds
		t += STEP
	return Vector2(Units.game_minutes(t), burn)


## Whichever of `candidates` makes the quickest unhindered crossing of `run`.
static func best_for(run: float, class_cruise: float, candidates: Array[Captain]) -> Captain:
	var best: Captain = null
	var best_t := INF
	for c in candidates:
		var t := c.crossing_minutes(run, class_cruise)
		if t < best_t:
			best_t = t
			best = c
	return best
