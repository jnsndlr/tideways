@abstract class_name WaterborneBody
extends Node3D
## World pose and waterline of a body that can leave a wake. Fleet vessels and
## smaller work craft share this contract with the water renderer.

var wake: WakeTrail
var _waterline_dimensions := Vector2.ZERO
var _waterline_shape := Vector4.ZERO
var _generated_waterline := PackedFloat32Array()


func pos2() -> Vector2:
	var p := global_position
	return Vector2(p.x, p.z)


func heading2() -> Vector2:
	var z := global_transform.basis.z
	var h := Vector2(z.x, z.z)
	return h.normalized() if h.length_squared() > 1e-8 else Vector2.DOWN


@abstract func wake_hull() -> Vector4

@abstract func wake_shape() -> Vector4


## Its outline where the water meets the hull, as the water shader draws the foam
## hugging it: how far back from the bow end of its wake trail (half its length ahead
## of it) the waterline starts, its length at the waterline, then HullWaterline.STATIONS
## half-widths evenly spaced from stem to stern (metres). By default, the outline
## wake_hull and wake_shape describe.
func wake_waterline() -> PackedFloat32Array:
	var hull := wake_hull()
	var dimensions := Vector2(hull.x, hull.y)
	var shape := wake_shape()
	# Prop wash and Kelvin strength vary with speed, while these widths depend
	# only on the beam, length and the bow and stern shape.
	if (
		dimensions != _waterline_dimensions
		or shape != _waterline_shape
		or _generated_waterline.is_empty()
	):
		_generated_waterline = HullWaterline.from_shape(hull, shape)
		_waterline_dimensions = dimensions
		_waterline_shape = shape
	return _generated_waterline.duplicate()


## Reverse thrust thrown out ahead of the bow, 0..1.
func front_thrust() -> float:
	return 0.0


## Ahead throttle (0..1) held lying alongside, pushing her in: wash astern of her.
func stern_push() -> float:
	return 0.0
