class_name HiyuFerryLayout
extends RefCounted
## Deck lanes and fittings measured on the authored Hiyu hull.

# The Hiyu model's half beam at the deck every 0.5 m of |z| from midships (the
# user's deck outline, art/hiyu_mid.py deck_x); it closes to her nose at 26.5.
const HIYU_BEAM := [
	9.6,
	9.6,
	9.6,
	9.6,
	9.6,
	9.6,
	9.6,
	9.6,
	9.6,
	9.59,
	9.57,
	9.55,
	9.52,
	9.49,
	9.45,
	9.41,
	9.36,
	9.31,
	9.25,
	9.19,
	9.12,
	9.04,
	8.96,
	8.88,
	8.78,
	8.68,
	8.57,
	8.46,
	8.33,
	8.19,
	8.05,
	7.89,
	7.72,
	7.54,
	7.34,
	7.13,
	6.92,
	6.69,
	6.46,
	6.22,
	5.97,
	5.72,
	5.45,
	5.18,
	4.89,
	4.6,
	4.29,
	3.97,
	3.63,
	3.26,
	2.87,
	2.42,
	1.83,
]


## A point in the Hiyu model (metres, waterline at 0) in the hull's frame.
static func _model_point(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z) * FerryClass.MID_SCALE - Vector3(0, FerryClass.HIYU_DROP, 0)


## The Hiyu model's half beam at the deck at |z| (metres).
static func half_beam_at(z: float) -> float:
	var f := absf(z) / 0.5
	var i := mini(floori(f), HIYU_BEAM.size() - 1)
	if i == HIYU_BEAM.size() - 1:
		return lerpf(HIYU_BEAM[i], 0.0, clampf((absf(z) - i * 0.5) / (26.5 - i * 0.5), 0.0, 1.0))
	return lerpf(HIYU_BEAM[i], HIYU_BEAM[i + 1], f - i)


static func apply_to(ferry: FerryClass) -> void:
	ferry.ribs = FerryClass.HIYU_RIBS
	var k := FerryClass.MID_SCALE
	var d := FerryClass.HIYU_CAR_DECK
	# Wing, the tunnel's two, wing; trucks keep to the tunnel, the wings having only
	# 2.75 m under the cabins. Her ends taper too far in for the wings' end rows, so those
	# slots stay empty, and the wing lanes arc in with her side to the nose (arc_x). The
	# nets (the apron line, where the ramps will meet her) are where the bulwarks stop,
	# too close for eight rows in the tunnel: its lanes have seven, shifted half a row
	# toward -Z, their last row blocked.
	ferry.cols = PackedFloat32Array([-6.6 * k, -2.0 * k, 2.0 * k, 6.6 * k])
	ferry.tall = PackedInt32Array([1, 2])
	ferry.lane_shift = PackedFloat32Array(
		[0.0, -0.5 * FerryClass.ROW_SPACING, -0.5 * FerryClass.ROW_SPACING, 0.0]
	)
	var last := (ferry.rows - 1) * ferry.lanes
	ferry.blocked = PackedInt32Array([0, 3, last, last + 1, last + 2, last + 3])
	ferry.throat_x = 3.0 * k
	ferry.net_z = FerryClass.HIYU_NET_Z * k
	ferry.net_half_w = (half_beam_at(FerryClass.HIYU_NET_Z) - 0.17) * k
	var cab_bot := d + 2.75
	var upper := d + 5.6
	var sill := upper + 1.35
	var roof := upper + 2.85
	# Masthead lanterns on the two masts (set diagonally), sidelights on the
	# pilothouse's sides toward each end.
	for e: float in [-1.0, 1.0]:
		ferry.lanterns.append(_model_point(-e * 1.4, d + 14.05, e * 1.2))
		for x: float in [-1.0, 1.0]:
			ferry.sidelights.append([_model_point(x * 3.95, sill - 0.45, e * 1.5), x, e])
	# Deck lamps on the cabins' ends over the wings, and on the bridge's over the tunnel.
	for e: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			ferry.lamps.append([_model_point(x * 6.6, cab_bot + 0.6, e * 8.87), Vector3(0, 0, e)])
			ferry.lamps.append([_model_point(x * 1.6, d + 4.65 + 0.75, e * 4.62), Vector3(0, 0, e)])
	# Lights filling the tunnel under the bridge and the wings under the cabins.
	ferry.deck_lights.append(_model_point(0, d + 4.25, 0))
	for x: float in [-1.0, 1.0]:
		for z: float in [-4.5, 4.5]:
			ferry.deck_lights.append(_model_point(x * 6.6, cab_bot - 0.4, z))
	# Lit windows: the cabins' down the sides and on the ends, the pilothouse's.
	for x: float in [-1.0, 1.0]:
		for z: float in [-6.0, -2.0, 2.0, 6.0]:
			ferry.windows.append(
				[
					_model_point(x * (half_beam_at(z) - 0.05), cab_bot + 1.5, z),
					1.0,
					2.0,
					Vector3(x, 0, 0)
				]
			)
		for e: float in [-1.0, 1.0]:
			for cx: float in [5.3, 7.6]:
				ferry.windows.append(
					[_model_point(x * cx, cab_bot + 1.5, e * 8.95), 0.95, 2.0, Vector3(0, 0, e)]
				)
			ferry.windows.append(
				[_model_point(x * 2.0, sill + 0.6, e * 2.65), 0.9, 1.4, Vector3(0, 0, e)]
			)
		ferry.windows.append([_model_point(x * 4.05, sill + 0.6, 0), 0.9, 1.4, Vector3(x, 0, 0)])
	# Perches: the pilothouse roof, the upper deck's rails (outboard and at the
	# cabins' ends), the rails on the bulwark's corners, the stack tops.
	ferry.perches.append(
		[_model_point(0, roof + 0.02, -1.8), _model_point(0, roof + 0.02, 1.8), 3.0 * k]
	)
	for x: float in [-1.0, 1.0]:
		var zs := [-8.5, -4.5, 4.5, 8.5]
		for j in zs.size() - 1:
			var z0: float = zs[j]
			var z1: float = zs[j + 1]
			ferry.perches.append(
				[
					_model_point(x * (half_beam_at(z0) - 0.17), upper + 1.0, z0),
					_model_point(x * (half_beam_at(z1) - 0.17), upper + 1.0, z1),
					0.0
				]
			)
		ferry.perches.append(
			[_model_point(x * 4.85, roof + 1.0, -0.1), _model_point(x * 4.85, roof + 1.0, 0.1), 0.0]
		)
		for e: float in [-1.0, 1.0]:
			ferry.perches.append(
				[
					_model_point(x * 3.7, upper + 1.0, e * 8.83),
					_model_point(x * (half_beam_at(8.83) - 0.17), upper + 1.0, e * 8.83),
					0.0
				]
			)
			for zz: Array in [[11.5, 16.5], [16.5, 21.5]]:
				ferry.perches.append(
					[
						_model_point(x * (half_beam_at(zz[0]) - 0.1), d + 1.7, e * zz[0]),
						_model_point(x * (half_beam_at(zz[1]) - 0.1), d + 1.7, e * zz[1]),
						0.0
					]
				)
