extends SceneTree
## Measure one seeded company using the normal simulation clock. Run twice per setting:
## godot --headless --fixed-fps 30 --path . --script tools/company_cadence_probe.gd -- --speed=8
## Use 30/60 fps and 1/8 speed. Add --until-noon --trace-service for a short diagnosis.

var sim: Simulation
var ferry: Ferry
var speed: int
var until_noon: bool
var trace_service: bool
var first_day: int
var previous_state := -1
var checkpoint := -1
var began: int
var initial_trips: int
var start_cash: float


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var options := SessionLaunchOptions.new(OS.get_cmdline_user_args()).values
	var speed_arg := str(options.get("speed", "1"))
	if speed_arg not in ["1", "8"]:
		push_error("Expected --speed=1 or --speed=8")
		quit(2)
		return
	speed = speed_arg.to_int()
	trace_service = options.has("trace-service")
	until_noon = options.has("until-noon")
	seed(TinyRegion.SEED)
	sim = TinyRegion.build().start(root)
	first_day = sim.day
	ferry = sim.ferries[0]
	began = Time.get_ticks_msec()
	Engine.time_scale = speed
	process_frame.connect(_observe)


func _observe() -> void:
	if trace_service and ferry.state != previous_state:
		previous_state = ferry.state
		print(
			"SERVICE ",
			(
				JSON
				. stringify(
					{
						"state": FerryVoyage.State.keys()[ferry.state],
						"minute": sim.minutes,
						"trips": ferry.trips,
						"cars": ferry.aboard.size(),
						"walk_ons": ferry.passengers_aboard.size(),
						"fares": sim.ledger.today.fares,
						"terminal": ferry.here().town.name,
					}
				)
			)
		)
	var quarter_day := sim.day * 4 + floori(sim.minutes / 360.0)
	if quarter_day != checkpoint:
		checkpoint = quarter_day
		print(
			"CHECKPOINT day=",
			sim.day,
			" minutes=",
			sim.minutes,
			" trips=",
			ferry.trips,
			" nodes=",
			get_node_count(),
			" elapsed_ms=",
			Time.get_ticks_msec() - began
		)
		if sim.day == first_day + 1 and sim.minutes < 360.0:
			initial_trips = ferry.trips
			start_cash = sim.ledger.cash
	if until_noon and sim.minutes >= 720.0:
		print(
			"NOON ",
			(
				JSON
				. stringify(
					{
						"trips": ferry.trips,
						"cash": sim.ledger.cash,
						"ledger": sim.ledger.today,
						"cars": sim.ledger.cars_today,
						"walk_ons": sim.ledger.passengers_today,
					}
				)
			)
		)
		_finish()
	elif sim.day == first_day + 2:
		var ledger := sim.ledger
		var totals := {}
		for category in ledger.yesterday:
			totals[category] = roundi(100 * ledger.yesterday[category])
		print(
			"CADENCE ",
			(
				JSON
				. stringify(
					{
						"hull_size": ferry.fc.size,
						"seed": TinyRegion.SEED,
						"speed": speed,
						"day": sim.day - 1,
						"ledger_cents": totals,
						"cars": ledger.cars_yesterday,
						"walk_ons": ledger.passengers_yesterday,
						"trips": ferry.trips - initial_trips,
						"cash_change_cents": roundi(100 * (ledger.cash - start_cash)),
					}
				)
			)
		)
		_finish()


func _finish() -> void:
	process_frame.disconnect(_observe)
	sim.free()
	Engine.time_scale = 1.0
	quit()
