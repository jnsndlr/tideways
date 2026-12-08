class_name GuemesFerryLayout
extends RefCounted
## Deck lanes and fittings measured on the authored Guemes hull.


## A point in the Guemes model (metres, waterline at 0) in the hull's frame.
static func _model_point(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z) * FerryClass.MID_SCALE - Vector3(0, FerryClass.SMALL_DROP, 0)


## The Guemes model's half beam at the deck at |z| (art/guemes_mid.py deck_x).
static func _half_beam_at(z: float) -> float:
	var t := clampf((absf(z) - 6.5) / 12.22, 0.0, 1.0)
	return 7.75 * pow(maxf(0.0, 1.0 - pow(t, 2.6)), 1.0 / 2.6)


static func apply_to(ferry: FerryClass) -> void:
	var k := FerryClass.MID_SCALE
	var d := FerryClass.SMALL_CAR_DECK
	ferry.cols = PackedFloat32Array([-5.2 * k, -1.63 * k, 1.94 * k])
	# The port lane's +Z end slot is the port engine room's; the lane's cars turn
	# in past its last row to clear the box on their way over that end (and the
	# other, alike).
	ferry.blocked = PackedInt32Array([0])
	ferry.net_z = 15.2 * k
	ferry.net_half_w = (_half_beam_at(15.2) - 0.2) * k
	ferry.throat_x = 2.0 * k
	ferry.turn_z = 8.6 * k
	ferry.lanterns.append(_model_point(5.75, d + 13.3, 0))
	for e: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			ferry.sidelights.append([_model_point(5.75 + x * 1.62, d + 5.5, e * 1.6), x, e])
	# Deck lamps on the house's inboard face and the corner panels opposite it.
	for e: float in [-1.0, 1.0]:
		ferry.lamps.append([_model_point(3.95, d + 2.9, e * 9.0), Vector3(-1, 0, 0)])
		ferry.lamps.append(
			[_model_point(-(_half_beam_at(12.6) - 0.2), d + 1.95, e * 12.6), Vector3(1, 0, 0)]
		)
	# Lit windows: the cabin's toward the cars and outboard, the pilothouse's.
	for z: float in [-4.0, -2.0, 0.0, 2.0, 4.0]:
		ferry.windows.append([_model_point(3.9, d + 1.8, z), 0.75, 1.6, Vector3(-1, 0, 0)])
	for e: float in [-1.0, 1.0]:
		for z: float in [0.9, 1.65, 4.6, 5.35, 8.2]:
			ferry.windows.append([_model_point(7.6, d + 1.85, e * z), 0.6, 1.6, Vector3(1, 0, 0)])
		ferry.windows.append([_model_point(5.75, d + 6.4, e * 2.75), 0.9, 1.4, Vector3(0, 0, e)])
	for x: float in [-1.0, 1.0]:
		ferry.windows.append([_model_point(5.75 + x * 1.8, d + 6.4, 0), 0.9, 1.4, Vector3(x, 0, 0)])
	# Perches: the pilothouse roof, the upper deck's rail, the port pipe rail, the
	# corner panels' tops, the stacks.
	ferry.perches.append(
		[_model_point(5.75, d + 7.47, -2.2), _model_point(5.75, d + 7.47, 2.2), 1.4 * k]
	)
	for x: float in [3.4, 7.67]:
		ferry.perches.append([_model_point(x, d + 4.7, -10.9), _model_point(x, d + 4.7, 10.9), 0.0])
	ferry.perches.append(
		[_model_point(-7.6, d + 1.75, -10.6), _model_point(-7.6, d + 1.75, 10.6), 0.0]
	)
	for e: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			ferry.perches.append(
				[
					_model_point(x * (_half_beam_at(12.4) - 0.1), d + 2.2, e * 12.4),
					_model_point(x * (_half_beam_at(14.8) - 0.1), d + 2.2, e * 14.8),
					0.0
				]
			)
	ferry.perches.append(
		[_model_point(-6.25, d + 7.97, 13.4), _model_point(-6.25, d + 7.97, 13.5), 0.0]
	)
	ferry.perches.append(
		[_model_point(6.35, d + 7.97, -12.4), _model_point(6.35, d + 7.97, -12.5), 0.0]
	)
