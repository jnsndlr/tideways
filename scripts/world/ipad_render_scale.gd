class_name IpadRenderScale
extends RefCounted
## Lower only the 3D render resolution during sustained slow presentation.
## Use elapsed wall time so the player's simulation speed never changes the thresholds.

const SHARP := 0.72
const FAST := 0.62
const WINDOW_US := 750000

var scale := SHARP
var _elapsed := 0
var _frames := 0
var _slow := 0
var _quick := 0
var _quick_windows := 0


func reset_samples() -> void:
	_elapsed = 0
	_frames = 0
	_slow = 0
	_quick = 0
	_quick_windows = 0


func record(interval_us: int) -> void:
	if interval_us <= 0 or interval_us >= 200000:
		reset_samples()
		return
	_elapsed += interval_us
	_frames += 1
	if interval_us > 40000:
		_slow += 1
	if interval_us < 25000:
		_quick += 1
	if _elapsed < WINDOW_US:
		return
	if scale == SHARP and _slow >= 2 and _slow * 10 >= _frames:
		scale = FAST
	elif scale == FAST:
		_quick_windows = _quick_windows + 1 if _quick * 10 >= _frames * 9 else 0
		if _quick_windows >= 4:
			scale = SHARP
			_quick_windows = 0
	_elapsed = 0
	_frames = 0
	_slow = 0
	_quick = 0
