class_name TownLotFit
extends RefCounted
## Ground-plan result for one house or shop. Frontage faces the street along local +Z.

const SETBACK := 1.0
const SIDE_GAP := 0.6
const MIN_SCALE := 0.8
const PAD_MARGIN := 1.5
const PAD_BLEND := 6.0

var variant: int
var scale: float
var position: Vector3


func _init(index: int, size: float, origin: Vector3) -> void:
	variant = index
	scale = size
	position = origin


## Grid lots keep their original location. On a street, prefer the requested model,
## then distribute fallback choices across eligible footprints in catalogue order.
static func choose(
	lot: Dictionary, plans: Array[Rect2], preferred: int, count: int, desired_scale: float
) -> TownLotFit:
	if not lot.has("lot_w"):
		return TownLotFit.new(preferred, desired_scale, lot.p)
	var fits: Array[int] = []
	for i in count:
		if _scale_for(lot, plans[i], desired_scale) >= MIN_SCALE:
			fits.append(i)
	if fits.is_empty():
		return null
	var index := preferred if preferred in fits else fits[preferred % fits.size()]
	var plan := plans[index]
	var size := _scale_for(lot, plan, desired_scale)
	var facing: Vector2 = lot.facing
	var front: Vector2 = lot.front
	var right := Vector2(facing.y, -facing.x)
	var at := front - facing * (SETBACK + plan.end.y * size) - right * (plan.get_center().x * size)
	return TownLotFit.new(index, size, Vector3(at.x, 0.0, at.y))


static func _scale_for(lot: Dictionary, plan: Rect2, desired: float) -> float:
	return minf(
		desired, minf((lot.lot_w - SIDE_GAP) / plan.size.x, (lot.lot_d - SETBACK) / plan.size.y)
	)


static func pad(lot: Dictionary, plan: Rect2, size: float) -> Rect2:
	var bounds := Rect2(plan.position * size, plan.size * size).grow(PAD_MARGIN)
	if lot.has("lot_w"):
		bounds.size.y = plan.end.y * size - bounds.position.y
	return bounds


static func blend(lot: Dictionary) -> float:
	return SETBACK + 0.5 if lot.has("lot_w") else PAD_BLEND
