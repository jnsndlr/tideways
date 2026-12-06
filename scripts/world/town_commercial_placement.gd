class_name TownCommercialPlacement
extends RefCounted
## Per-town storefront choices. The builder checks terrain and street clearance
## before committing a fit, so rejected sites never consume building quotas.

var initial_count := 0
var _target: int
var _reserve_target: int
var _reserved := 0
var _civics: Array[int] = []
var _has_grocery := false
var _plans: Array[Rect2]
var _regular_count: int
var _rng: RandomNumberGenerator


func _init(
	population: int,
	candidate_count: int,
	plans: Array[Rect2],
	regular_count: int,
	city_hall: int,
	civic_groups: Array,
	rng: RandomNumberGenerator
) -> void:
	_target = TownGrowth.target_commercial_for(population)
	_reserve_target = maxi(0, ceili(candidate_count * 0.24) - _target)
	_plans = plans
	_regular_count = regular_count
	_rng = rng
	_civics.append(city_hall)
	for group: Array in civic_groups:
		_civics.append(group[rng.randi_range(0, group.size() - 1)])


func complete() -> bool:
	return initial_count >= _target and _reserved >= _reserve_target and _civics.is_empty()


func choose_fit(candidate: Dictionary) -> TownLotFit:
	var scale := _rng.randf_range(0.92, 1.08)
	for civic in _civics:
		var one: Array[Rect2] = [_plans[civic]]
		var fit := TownLotFit.choose(candidate, one, 0, 1, 1.0)
		if fit:
			fit.variant = civic
			return fit
	var preferred := _rng.randi_range(0, _regular_count - 1)
	# The grocery immediately follows the regular shops in the catalog.
	if not _has_grocery and int(candidate.get("zone", -1)) == StreetPlan.Zone.CORE:
		preferred = _regular_count
	var fit := TownLotFit.choose(candidate, _plans, preferred, _regular_count, scale)
	if fit and fit.variant == _regular_count:
		_has_grocery = true
	return fit


## A cleared site either starts built or stays available for commercial growth.
func claim_initial(variant: int) -> bool:
	if variant in _civics:
		_civics.erase(variant)
		return true
	if initial_count < _target:
		initial_count += 1
		return true
	_reserved += 1
	return false
