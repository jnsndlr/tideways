class_name TownHousePlacement
extends RefCounted
## Accepted sites fill the town's initial housing target, then become growth lots.

const YARD_MIN := 4.0
const YARD_MAX := 11.0

var initial_count := 0
var _target: int
var _plans: Array[Rect2]
var _rng: RandomNumberGenerator


func _init(population: int, plans: Array[Rect2], rng: RandomNumberGenerator) -> void:
	_target = TownGrowth.target_houses_for(population)
	_plans = plans
	_rng = rng


func choose_fit(candidate: Dictionary) -> TownLotFit:
	var preferred := _rng.randi_range(0, _plans.size() - 1)
	return TownLotFit.choose(candidate, _plans, preferred, _plans.size(), 1.0)


func claim_initial() -> bool:
	if initial_count >= _target:
		return false
	initial_count += 1
	return true


## [half width, back z] of a house's yard in its own frame (+Z toward the street);
## back z is 0 when there's no yard.
static func yard_extent(c: Dictionary, plan: Rect2, sc: float) -> Vector2:
	if not c.has("lot_w"):
		return Vector2.ZERO
	var front_z := plan.end.y * sc + TownLotFit.SETBACK
	var lot_back := front_z - float(c["lot_d"]) + 0.6
	var house_back := plan.position.y * sc
	if house_back - lot_back < YARD_MIN:
		return Vector2.ZERO
	var half := maxf(float(c["lot_w"]) * 0.5 - 0.4, plan.size.x * sc * 0.5)
	return Vector2(half, maxf(lot_back, house_back - YARD_MAX))
