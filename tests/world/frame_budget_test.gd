extends SceneTree
## Fails when the game's own per-frame work on seed 123 grows past a budget.
##
## Headless, so nothing is drawn: this watches scripts and scene updates only,
## which is the part a code change can slow down without anyone seeing it on a
## fast desk machine. Rendering cost is measured on a device (tools/perf_probe.gd).
##
## Machines differ, so the frame time is divided by how long this machine takes
## to run a fixed piece of script (the yardstick). The budget is that ratio with
## headroom over the measured baseline; raise it on purpose, in the PR that adds
## the work, rather than to quieten a failure. tools/frame_cost.gd shows which
## system the time went to.
##
##   godot --headless --path . --fixed-fps 30 \
##     --script tests/world/frame_budget_test.gd -- --seed=123

# Median game-frame time divided by the fastest interleaved calibration sample.
const BUDGET := 2.3
const WARM_FRAMES := 300
const MEASURED_FRAMES := 900
const YARDSTICK_EVERY := 90

var main: Node
var frame := 0
var t_last := 0
var frames_us: Array[float] = []
var calibration_us: Array[float] = []


func _initialize() -> void:
	main = load(Scenes.SANDBOX).instantiate()
	root.add_child(main)


## A fixed amount of plain script work: vector maths, a dictionary and a call.
func _yardstick() -> float:
	var t0 := Time.get_ticks_usec()
	var acc := Vector2.ZERO
	var seen := {}
	for i in 20000:
		acc += Vector2(sin(i * 0.1), cos(i * 0.1)).rotated(0.3) * 0.5
		seen[i & 255] = acc.length()
	return float(Time.get_ticks_usec() - t0)


func _process(_delta: float) -> bool:
	frame += 1
	if frame == WARM_FRAMES and main.get("built") != true:
		push_error("The opening failed to start before the CPU budget measurement.")
		quit(1)
		return true
	if frame <= WARM_FRAMES:
		t_last = Time.get_ticks_usec()
		return false
	var measured := frame - WARM_FRAMES
	if measured % YARDSTICK_EVERY == 0:
		# Timed between frames, and kept out of the next frame's reading.
		calibration_us.append(_yardstick())
		t_last = Time.get_ticks_usec()
		return false
	var now := Time.get_ticks_usec()
	frames_us.append(float(now - t_last))
	t_last = now
	if measured < MEASURED_FRAMES:
		return false
	frames_us.sort()
	var median := frames_us[frames_us.size() / 2]
	var p95 := frames_us[int(frames_us.size() * 0.95)]
	calibration_us.sort()
	var yardstick_us := calibration_us[0]
	var ratio := median / yardstick_us
	print("Game code per frame: median %.2f ms, p95 %.2f ms; yardstick %.2f ms; ratio %.2f (budget %.2f)" % [
		median / 1000.0, p95 / 1000.0, yardstick_us / 1000.0, ratio, BUDGET])
	var sim: Simulation = main.sim
	print(
		(
			"Frame budget context: %s; %d sailboats, %d motor yachts; %d measured frames"
			% [
				OS.get_processor_name(),
				sim.marine.sailboats.size(),
				sim.marine.motor_yachts.size(),
				frames_us.size()
			]
		)
	)
	print("Calibration samples in microseconds (ascending): ", calibration_us)
	if ratio > BUDGET:
		push_error("Game code per frame is %.2f times the yardstick, over the budget of %.2f. Run tools/frame_cost.gd to see which system grew." % [ratio, BUDGET])
		quit(1)
		return true
	print("TEST PASSED")
	quit(0)
	return true
