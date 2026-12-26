class_name Simulation
extends Node3D
## Owns the game clock, demand model, economy and all terminals/ferries/vehicles,
## plus the other traffic afloat (MarineTraffic).
## Two real seconds = one game minute at 1x speed (Units.MINUTES_PER_SECOND;
## Engine.time_scale scales clock and movement together).

## A terminal changed its holding queue or lane allocation.
signal queues_changed
## A ferry changes berth during a lay-up, return or delivery.
signal berths_changed
## A dock site was bought and its terminal is being built (buy_dock).
signal slip_sites_changed
signal dock_bought(town: MapData.Town)
## A terminal bought in play opened (open_terminal).
signal terminal_opened(term: Terminal)
## A boat's running costs went on the ledger (`trip`: as she docked).
signal running_costs_posted(ferry: Ferry, fuel: float, crew: float, trip: bool)
## Which routes are in service changed (a schedule was edited).
signal routes_changed
## A boat was bought (buy_ferry): she is in `ferries`, under tow.
signal ferry_added(ferry: Ferry)
## The tug has her where she'll lie, laid up until she is given stops.
signal ferry_delivered(ferry: Ferry)
## A boat was sold (sell_ferry); she leaves `ferries` and the scene after this.
signal ferry_removed(ferry: Ferry)

const TimetableLanes := preload("res://scripts/sim/timetable_lanes.gd")
const WIND_DIRECTIONS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
const SEASON_DAYS := 30
const FERRY_NAMES := [
	"Cedar Star",
	"Orca Spirit",
	"Madrona Belle",
	"Tidewater",
	"Salish Dawn",
	"Heron",
	"Sea Lark",
	"Kelp Runner",
	"Evergreen",
	"Cormorant",
	"Island Pride",
	"Driftwood Queen"
]

## A dock site's terminal takes this long to build once bought (TID-319: at least 12 h).
const DOCK_BUILD_MINUTES := 12.0 * 60.0

const ARRIVAL_TICKS_PER_MINUTE := 4

var launch_settings: SimulationLaunchSettings
var map: MapData
var terrain: Terrain
var rng := RandomNumberGenerator.new()
var minutes := 6.0 * 60.0
var day := 12
## Whether working slips use an operated transfer span or a fixed landing.
var uses_transfer_spans: bool
var uses_slip_guides: bool
var includes_tall_ship := true
var working_slips := WorkingSlipHistory.new()
var terminals := {}  # town id -> Terminal
## Terminals being built: town id -> game minutes until they open.
var docks_building := {}
var ferries: Array[Ferry] = []
## Tugs delivering boats bought, or taking sold ones away (DeliveryTow).
var tows: Array[DeliveryTow] = []
var fleet_market := FleetMarket.new(self)
var captains := CaptainPool.new(self)
## How the company started; its schedules are the only links between terminals.
var scenario: Scenario
var road_traffic := RoadTraffic.new()
var moving_vehicles: Array[Vehicle]:
	get:
		return road_traffic.moving
var traffic: Node3D
var passengers: Node3D
var wildlife: Wildlife
var marine: MarineTraffic
var town_growth := TownGrowth.new()
var ledger := CompanyLedger.new()
var dwell := FerryDwell.new(ProjectSettings.get_setting(FerryDwell.SETTING, {}))
var operating_costs := FerryOperatingCosts.new(
	ProjectSettings.get_setting(FerryOperatingCosts.SETTING, {})
)
var available_cash: float:
	get:
		return ledger.cash
var revenue_today: float:
	get:
		return ledger.revenue_today
var revenue_total: float:
	get:
		return ledger.revenue_total
var cars_today: int:
	get:
		return ledger.cars_today
var passengers_today: int:
	get:
		return ledger.passengers_today
var weather := Weather.new()
var wind_dir := "SW"
var wind_speed := 12
## Research projects finished (stage 8 fills this; nothing is researched yet).
var research_done: Array[String] = []

var _wind_source := ""
var _wind_heading := 0.0
var _wind_vector := Vector2.ZERO
var _create_vehicle: Callable
var _create_passenger: Callable

var _tide_phase := 0.0


func _init(
	create_vehicle: Callable,
	transfer_spans := true,
	slip_guides := true,
	create_passenger := Passenger.create,
	settings := SimulationLaunchSettings.new()
) -> void:
	launch_settings = SimulationLaunchSettings.new(
		settings.rough_landings, settings.ferry_sizes, settings.hulls, settings.traffic_profile
	)
	uses_transfer_spans = transfer_spans
	uses_slip_guides = slip_guides
	_create_vehicle = create_vehicle
	_create_passenger = create_passenger


## Starts from `sc`, or with no scenario puts a boat on every route of the map.
func setup(
	m: MapData,
	t: Terrain,
	sc: Scenario = null,
	charts: MarineCharts = null,
	frames: BuildFrameBudget = null
) -> void:
	scenario = sc
	await _start(m, t, null, charts, frames if frames else BuildFrameBudget.new())


## Restore just the fleet and route identities into a fresh simulation.
## Voyage progress, economics and queues are outside this save slice.
func setup_from_network(m: MapData, t: Terrain, saved_json: String) -> String:
	if map != null:
		return "Network restore needs a fresh simulation"
	var network := CompanyNetwork.new()
	var error := network.read(saved_json, m)
	if not error.is_empty():
		return error
	_start(m, t, network, null, BuildFrameBudget.new())
	return ""


func _start(
	m: MapData, t: Terrain, network: CompanyNetwork, charts: MarineCharts, frames: BuildFrameBudget
) -> void:
	map = m
	terrain = t
	rng.seed = m.map_seed + 99
	wind_dir = WIND_DIRECTIONS[rng.randi_range(0, WIND_DIRECTIONS.size() - 1)]
	wind_speed = rng.randi_range(4, 24)
	weather.setup(m.map_seed + 7)
	_tide_phase = rng.randf() * TAU
	traffic = Node3D.new()
	traffic.name = "Traffic"
	add_child(traffic)
	passengers = Node3D.new()
	passengers.name = "Passengers"
	add_child(passengers)
	for town in map.terminal_towns():
		_add_terminal(town)
		if not await frames.can_continue():
			return
	if network == null:
		if scenario == null:
			scenario = Scenario.from_network(map, FERRY_NAMES, _ferry_sizes())
		ledger.cash = scenario.cash
		_spawn_scheduled()
	else:
		for hull in network.fleet:
			_spawn_ferry(hull.key, hull.route, hull.display_name, hull.size)
			ferries[-1].purchased = hull.purchased
	captains.staff(ferries, day)
	if not await frames.can_continue():
		return
	_build_lanes()
	_mark_routes_in_service()
	for term: Terminal in terminals.values():
		await term.prefill(frames)
		if not await frames.can_continue():
			return
	for i in ferries.size():
		ferries[i].start_staggered(i)
	_tie_up_laid_up()
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	add_child(wildlife)
	wildlife.setup(self)
	town_growth.setup(self)
	if not await frames.can_continue():
		return
	if marine == null:
		marine = MarineTraffic.new()
	add_child(marine)
	await marine.setup(self, charts, frames)
	if frames.cancelled:
		return
	working_slips.remember(map)


func _add_terminal(town: MapData.Town) -> Terminal:
	var term := Terminal.new()
	add_child(term)
	term.queue_changed.connect(queues_changed.emit)
	term.setup(self, town)
	terminals[town.id] = term
	return term


## Opens the terminal at `town` once it is built (TID-319): everything it needs
## is in the map already, so it starts with its lanes idle until a schedule
## calls there. Returns it, or null if it was open already.
func open_terminal(town: MapData.Town) -> Terminal:
	if terminals.has(town.id) or not town.has_dock:
		return null
	town.built = true
	if not scenario.terminals.has(town.key):
		scenario.terminals.append(town.key)
	var term := _add_terminal(town)
	term.build_lanes(_lane_destinations(term))
	term.prefill()
	town_growth.refresh_metrics()
	terminal_opened.emit(term)
	return term


## One boat per schedule. Two stops shuttle; more run round in turn, leg by leg.
func _spawn_scheduled() -> void:
	var route_by_pair := {}
	var town_by_key := {}
	for t in map.towns:
		town_by_key[t.key] = t.id
	for r in map.routes:
		var a := map.towns[r.a].key
		var b := map.towns[r.b].key
		route_by_pair[a + "|" + b] = r
		route_by_pair[b + "|" + a] = r
	for schedule in scenario.schedules:
		var boat := scenario.boat(schedule.boat)
		var n := schedule.stops.size()
		var leg_routes: Array[MapData.Route] = []
		for i in n:
			var leg: MapData.Route = route_by_pair.get(
				"%s|%s" % [schedule.stops[i], schedule.stops[(i + 1) % n]]
			)
			if leg != null:
				leg_routes.append(leg)
		if boat == null or n < 2 or leg_routes.size() != n:
			push_warning("Schedule for %s has no boat or a stop with no route" % schedule.boat)
			continue
		if not _schedule_fits(boat, leg_routes):
			continue
		_spawn_ferry(boat.key, leg_routes[0], boat.name, boat.size)
		ferries[-1].schedule = schedule
		var stop_ids: Array[int] = []
		for key in schedule.stops:
			stop_ids.append(town_by_key[key])
		ferries[-1].set_legs(stop_ids, leg_routes)
		ferries[-1].set_timetable(schedule.departures)


## The route between two islands (either way round), or null if none was planned.
func route_between(a: int, b: int) -> MapData.Route:
	for r in map.routes:
		if (r.a == a and r.b == b) or (r.a == b and r.b == a):
			return r
	return null


## Returns the first reason the ferry cannot sail this leg, checking both berths.
func leg_problem(f: Ferry, a: int, b: int) -> String:
	if a < 0 or b < 0 or a >= map.towns.size() or b >= map.towns.size():
		return "Unknown stop"
	for id in [a, b]:
		if not terminals.has(id):
			return "%s has no terminal yet" % map.towns[id].name
	if a == b:
		return "%s is listed twice in a row" % map.towns[a].name
	var route := route_between(a, b)
	if route == null:
		return "No route between %s and %s" % [map.towns[a].name, map.towns[b].name]
	return _berth_problem(f, route, a, b)


func _berth_problem(f: Ferry, route: MapData.Route, a: int, b: int) -> String:
	for id in [a, b]:
		var town := map.towns[id]
		if town.slip_index(route.id) < 0:
			return "%s has no slip for this route" % town.name
		if fitting_slip(id, route, f.fc.size) < 0:
			return "%s has no slip big enough for her" % town.name
	return ""


## The slip at town `id` a boat of `size` can use for `route`: its own if she
## fits, else the first working slip big enough (-1 if none).
func fitting_slip(id: int, route: MapData.Route, size: int) -> int:
	var island := map.towns[id]
	var own := island.slip_index(route.id)
	if own >= 0 and island.slips[own].fits(size):
		return own
	var term: Terminal = terminals.get(id)
	for i in island.slips.size():
		var s := island.slips[i]
		if s.tie_up or s.building or not s.fits(size):
			continue
		if term and term.slip_shut(i):
			continue
		return i
	return -1


## Moves each leg of `routes` onto a slip boat `f` fits at both ends.
func _fit_routes(f: Ferry, routes: Array[MapData.Route]) -> void:
	for route in routes:
		for id in [route.a, route.b]:
			var to := fitting_slip(id, route, f.fc.size)
			if to >= 0 and to != map.towns[id].slip_index(route.id) and terminals.has(id):
				terminals[id].move_route_now(route.id, to)


## Why boat `f` can't run `ids` (island ids in turn), or "" if she can.
func stops_problem(f: Ferry, ids: Array[int]) -> String:
	if ids.size() < 2:
		return "Give her at least two stops"
	for i in ids.size():
		var reason := leg_problem(f, ids[i], ids[(i + 1) % ids.size()])
		if reason != "":
			return reason
	if f.next_dock().town.id not in ids and f.assigned:
		# She sets down there and her crew take her across empty to the new stops.
		var from := f.next_dock().town.id
		if not ids.any(func(id: int) -> bool: return leg_problem(f, from, id).is_empty()):
			return "No route from %s to any of her new stops" % f.next_dock().town.name
	var previous := f.itinerary.service_stops() if f.manual else f.itinerary.planned_stops()
	if f.assigned and ids == previous:
		return ""
	for term: Terminal in terminals.values():
		if term.town.id not in ids and term.town.id not in previous:
			continue
		var plan := TimetableLanes.new(map, term.town, ferries, f, ids)
		var dest := plan.stranded(term)
		if dest != MapData.NO_ROUTE:
			return (
				"%s has no lane for %s. Open another lane or combine stops on one trip."
				% [term.town.name, map.towns[dest].name]
			)
	return ""


## The first of `ids` that boat `f`, lying at a terminal that isn't one of them,
## can sail to empty to start them (-1 if none she can reach directly).
func positioning_stop(f: Ferry, ids: Array[int]) -> int:
	var from := f.here().town.id
	for id in ids:
		if leg_problem(f, from, id).is_empty():
			return id
	return -1


## The first stop on the shortest chain of legs she can sail from where she is to
## any of `ids` (-1 if none reaches). For getting back to service from off her route.
func positioning_hop(f: Ferry, ids: Array[int]) -> int:
	var from := f.here().town.id
	var first := {from: -1}
	var queue: Array[int] = [from]
	while not queue.is_empty():
		var at: int = queue.pop_front()
		if at != from and at in ids:
			return first[at]
		for id: int in terminals.keys():
			if first.has(id) or not leg_problem(f, at, id).is_empty():
				continue
			first[id] = id if at == from else first[at]
			queue.append(id)
	return -1


## A boat other than `except` lying out of service in slip `slip` at `term`, or
## being towed into it or out of it close in (a boat bought, or one sold). Boats
## for that slip hold off until she's gone (FerryRightOfWay).
func occupant(term: Terminal, slip: int, except: Ferry) -> Ferry:
	for boat in ferries:
		if _occupies(boat, term, slip, except):
			return boat
	for tug in tows:
		if tug.outbound and _occupies(tug.ferry, term, slip, except):
			return tug.ferry
	return null


static func _occupies(boat: Ferry, term: Terminal, slip: int, except: Ferry) -> bool:
	if (
		not is_instance_valid(boat)
		or boat == except
		or boat.berth == FerryLayUp.Berth.WORKING
		or boat.berth == FerryLayUp.Berth.FREE
	):
		return false
	if boat.tie_up != slip or boat.here() != term:
		return false
	return boat.berth != FerryLayUp.Berth.DELIVERING or (boat.tow and boat.tow.committed)


## Whether a working boat lies at slip `slip` of `term`, or is coming in to it
## within `near` metres (a tow waits offshore for her to clear).
func slip_busy(term: Terminal, slip: int, near := 500.0) -> bool:
	for f in ferries:
		if f.berth != FerryLayUp.Berth.WORKING or f.slip_at(term) != slip:
			continue
		if f.state != FerryVoyage.State.SAILING and f.here() == term:
			return true
		if (
			f.state == FerryVoyage.State.SAILING
			and f.destination() == term
			and f.path_left() < near
		):
			return true
	return false


## Puts boat `f` on `ids` from her next call (Ferry.plan_stops), and on the
## departures `times` (Timetable; null keeps hers). New times on the stops she
## already runs start at once. False if she can't run them.
func reschedule(f: Ferry, ids: Array[int], times = null) -> bool:
	if stops_problem(f, ids) != "":
		return false
	var new_times: Array[int] = []
	new_times.assign(times if times != null else f.service_times())
	new_times.sort()
	if not new_times.is_empty() and (new_times[0] < 0 or new_times[-1] >= Timetable.DAY):
		return false
	var offsets := f.plan_offsets(ids)
	if Timetable.any_too_soon(new_times, offsets[-1]):
		return false
	var n := ids.size()
	var leg_routes: Array[MapData.Route] = []
	for i in n:
		leg_routes.append(route_between(ids[i], ids[(i + 1) % n]))
	_fit_routes(f, leg_routes)
	if not f.assigned:
		# Bought in play: these are her first stops, from where she lies.
		f.take_first_stops(ids, leg_routes, new_times)
		f.itinerary.edited = true
		if f.schedule:
			f.schedule.stops.assign(ids.map(func(id): return map.towns[id].key))
			f.schedule.departures = new_times
		stops_changed(f)
		town_growth.refresh_metrics()
		return true
	var prev_stops: Array[int] = f.service_stops().duplicate() if f.manual else f.stops.duplicate()
	var prev_times: Array[int] = (
		f.service_times().duplicate() if f.manual else f.timetable.duplicate()
	)
	var stops_edited := ids != prev_stops
	var times_edited := new_times != prev_times
	if stops_edited:
		f.itinerary.edited = true
	if f.manual:
		f.set_manual_service_plan(ids, leg_routes, new_times)
	elif not stops_edited:
		f.itinerary.clear_pending()
		if times_edited:
			f.set_timetable(new_times)
	elif f.berth == FerryLayUp.Berth.TIED_UP and f.here().town.id not in ids:
		var target := positioning_stop(f, ids)
		var to_first: Array[MapData.Route] = [route_between(f.here().town.id, target)]
		_fit_routes(f, to_first)
		f.reposition(target, to_first[0], ids, leg_routes, new_times)
		stops_changed(f)
	else:
		f.plan_stops(ids, leg_routes, new_times)
		f.apply_stops_now()
	if f.schedule:
		f.schedule.stops.assign(ids.map(func(id): return map.towns[id].key))
		f.schedule.departures = new_times
	_mark_routes_in_service()
	if stops_edited or times_edited:
		var affected: Array[int] = []
		affected.append_array(prev_stops)
		affected.append_array(ids)
		town_growth.on_schedule_changed(affected, stops_edited)
	return true


## A boat took new stops: the lanes divide again among the new destinations.
func stops_changed(_f: Ferry) -> void:
	for term: Terminal in terminals.values():
		term.relane(_lane_destinations(term))
	# And the water she shares with other boats is found afresh for her new routes.
	if marine:
		marine.refresh_corridors()
	_mark_routes_in_service()
	# A route newly in service may share a slip while another stands free.
	for term: Terminal in terminals.values():
		term.spread_routes()
	town_growth.refresh_metrics()


## A boat may take another line of her route (a new captain, or a better one).
func lines_changed() -> void:
	if marine and marine.shared_water.refresh_lines():
		_mark_routes_in_service()


## Routes a boat sails, or will once she takes her planned stops, are in service.
func _mark_routes_in_service() -> void:
	for r in map.routes:
		r.in_service = false
	for f in ferries:
		if not f.assigned:
			continue
		for r in f.legs + f.itinerary.pending.legs:
			r.in_service = true
	if marine:
		for r in map.routes:
			r.sailed = marine.shared_water.lines_on(r).map(func(way): return way.key)
	routes_changed.emit()


## A multi-stop schedule can call at a different slip on each leg.
func _schedule_fits(boat: Scenario.Boat, legs: Array[MapData.Route]) -> bool:
	for route in legs:
		for id in [route.a, route.b]:
			var island := map.towns[id]
			var berth := island.slip_index(route.id)
			if berth < 0 or not island.slips[berth].fits(boat.size):
				push_warning(
					(
						"Cannot schedule %s (size %d) at %s: no suitable slip for this leg"
						% [boat.name, boat.size, island.name]
					)
				)
				return false
	return true


## Each terminal's lanes, divided among the destinations its boats serve from
## there: first the far ends of its routes in slip order (so a plain shuttle
## network lays out as before), then anywhere further a boat carries cars to.
func _build_lanes() -> void:
	for term: Terminal in terminals.values():
		term.build_lanes(_lane_destinations(term))


func _lane_destinations(term: Terminal) -> Array[int]:
	return TimetableLanes.new(map, term.town, ferries).destinations


## Boats whose schedule starts laid up lie at a tie-up slip at its first stop.
func _tie_up_laid_up() -> void:
	for f in ferries:
		if f.schedule == null or not f.schedule.laid_up:
			continue
		var term: Terminal = f.term_a if f.term_a.town.key == f.schedule.stops[0] else f.term_b
		if not f.start_tied_up(term):
			push_warning(
				(
					"%s starts laid up but %s has no free tie-up slip for her"
					% [f.ferry_name, term.town.name]
				)
			)


func delivery_slip(size: int) -> Array:
	return fleet_market.delivery_slip(size)


func purchase_problem(size: int) -> String:
	return fleet_market.offer_problem(size, delivery_slip(size))


func buy_ferry(size: int) -> Ferry:
	return fleet_market.buy_ferry(size)


func sell_ferry(f: Ferry) -> bool:
	return fleet_market.sell_ferry(f)


func _spawn_ferry(key: String, route: MapData.Route, display_name: String, size: int) -> void:
	ferries.append(create_ferry_actor(key, route, display_name, size))


## A sold ferry remains a physical actor until her tug clears the region.
func create_ferry_actor(
	key: String, route: MapData.Route, display_name: String, size: int
) -> Ferry:
	var ferry := Ferry.new(operating_costs, dwell)
	ferry.fleet_key = key
	add_child(ferry)
	ferry.setup(self, route, display_name, size)
	return ferry


## The size of ferry each route gets (FerryClass), by how busy it is: the mean
## population of the islands it links, the mainland counting as busy as the
## busiest island can be. `--ferry-sizes=1,3,5` on the command line hands sizes
## out to the routes in turn instead.
func _ferry_sizes() -> Array[int]:
	var demand: Array[float] = []
	for r in map.routes:
		var pop := 0.0
		for id in [r.a, r.b]:
			var town: MapData.Town = map.towns[id]
			pop += 8000.0 if map.island_of(town).is_mainland else float(town.population)
		demand.append(pop * 0.5)
	var sizes := FerryClass.sizes_by_demand(demand)
	var forced := launch_settings.ferry_sizes
	if not forced.is_empty():
		for i in sizes.size():
			sizes[i] = forced[i % forced.size()]
	return sizes


func _physics_process(_delta: float) -> void:
	if FerryServiceClock.step_seconds > 0.0:
		advance_service(FerryServiceClock.step_seconds)


func advance_service(delta: float) -> void:
	var dmin := Units.game_minutes(delta)
	weather.step(dmin)
	const DAY_MINUTES := 24.0 * 60.0
	while minutes + dmin >= DAY_MINUTES:
		var to_midnight := DAY_MINUTES - minutes
		_advance_arrivals(minutes, DAY_MINUTES)
		for ferry in ferries:
			ferry.pay_crew(to_midnight)
		_advance_docks(to_midnight)
		town_growth.step(to_midnight)
		dmin -= to_midnight
		minutes = 0.0
		day += 1
		for ferry in ferries:
			ferry.post_costs(false)
		ledger.start_day()
		for ferry in ferries:
			ferry.start_day()
		captains.start_day(day)
		for term: Terminal in terminals.values():
			term.admissions.left_today = 0
			term.served_today = 0
			term.passengers_served_today = 0
		town_growth.start_day()
	_advance_arrivals(minutes, minutes + dmin)
	minutes += dmin
	for ferry in ferries:
		ferry.pay_crew(dmin)
	_advance_docks(dmin)
	town_growth.step(dmin)


## Both ends use the saved company clock, so resuming between ticks needs no extra cursor.
func _advance_arrivals(start_minute: float, end_minute: float) -> void:
	var first := floori(start_minute * ARRIVAL_TICKS_PER_MINUTE) + 1
	var last := floori(end_minute * ARRIVAL_TICKS_PER_MINUTE)
	for tick in range(first, last + 1):
		var absolute_tick := day * 1440 * ARRIVAL_TICKS_PER_MINUTE + tick
		for term: Terminal in terminals.values():
			term.advance_arrivals(absolute_tick)


## What building a terminal at `town`'s dock site costs (its tier), or 0 if it can't be bought.
func dock_price(town: MapData.Town) -> int:
	if not town.has_dock or town.built or town.site < 0 or town.route_ids().is_empty():
		return 0
	return map.island_of(town).dock_sites[town.site].price()


## Game minutes until `town`'s terminal opens, or -1 if it isn't being built.
func dock_building(town: MapData.Town) -> float:
	return docks_building.get(town.id, -1.0)


## Buys `town`'s dock site and starts building its terminal there. It opens
## DOCK_BUILD_MINUTES later, whatever the hour (open_terminal). False if it
## can't be bought or the company can't afford it.
func buy_dock(town: MapData.Town) -> bool:
	var price := dock_price(town)
	if price <= 0 or docks_building.has(town.id) or available_cash < price:
		return false
	ledger.spend("purchases", price)
	docks_building[town.id] = DOCK_BUILD_MINUTES
	dock_bought.emit(town)
	return true


func _advance_docks(delta: float) -> void:
	for id in docks_building.keys():
		docks_building[id] -= delta
		if docks_building[id] <= 0.0:
			docks_building.erase(id)
			open_terminal(map.towns[id])


## Whether research `key` is done ("" needs none). Upgrades ask before they are bought.
func has_research(key: String) -> bool:
	return key == "" or key in research_done


func post_running_costs(ferry: Ferry, fuel: float, crew: float, trip: bool) -> void:
	ledger.spend("fuel", fuel)
	ledger.spend("crew", crew)
	running_costs_posted.emit(ferry, fuel, crew, trip)


func make_vehicle(
	parent: Node3D = null,
	truck_share := TrafficDemand.DEFAULT_TRUCK_SHARE,
	source: RandomNumberGenerator = null
) -> Vehicle:
	var appearance := RandomNumberGenerator.new()
	var spec := VehicleSpec.draw(
		source if source else rng, truck_share, launch_settings.traffic_profile, appearance
	)
	var vehicle: Vehicle = _create_vehicle.call(spec, appearance)
	vehicle.road_traffic = road_traffic
	(parent if parent else traffic).add_child(vehicle)
	return vehicle


func make_passenger(variant: int, parent: Node3D = null) -> Passenger:
	var pax: Passenger = _create_passenger.call(variant)
	(parent if parent else passengers).add_child(pax)
	return pax


func collect_fare(car: Vehicle, route_id := -1) -> float:
	return ledger.credit_vehicle(car.fare_multiplier(), route_id)


func collect_passenger_fare(route_id := -1) -> float:
	return ledger.credit_passenger(route_id)


## Active routes currently served by at least one scheduled ferry.
func active_routes() -> Array[MapData.Route]:
	var out: Array[MapData.Route] = []
	if map == null:
		return out
	for r in map.routes:
		if r.in_service:
			out.append(r)
	return out


func route_label(r: MapData.Route) -> String:
	var a := map.towns[r.a].name.trim_suffix(" Island")
	var b := map.towns[r.b].name.trim_suffix(" Island")
	return "%s ↔ %s" % [a, b]


func avg_vehicle_fare_at(isl: MapData.Town) -> float:
	var total := 0.0
	var n := 0
	if map != null:
		for rid in isl.route_ids():
			if map.routes[rid].in_service:
				total += ledger.vehicle_fare_for(rid)
				n += 1
	return total / n if n > 0 else ledger.vehicle_fare


func avg_passenger_fare_at(isl: MapData.Town) -> float:
	var total := 0.0
	var n := 0
	if map != null:
		for rid in isl.route_ids():
			if map.routes[rid].in_service:
				total += ledger.passenger_fare_for(rid)
				n += 1
	return total / n if n > 0 else ledger.passenger_fare


## Game minutes since the start of day 0, running on past midnight.
func abs_minutes() -> float:
	return day * 1440.0 + minutes


func hour() -> float:
	return fmod(minutes / 60.0, 24.0)


## Unit vector (x, z) pointing to where the wind blows from (it is named for that;
## -Z is north).
func wind_from() -> Vector2:
	if _wind_source != wind_dir:
		_wind_source = wind_dir
		var a := WIND_DIRECTIONS.find(wind_dir) * TAU / WIND_DIRECTIONS.size()
		_wind_vector = Vector2(sin(a), -cos(a))
		_wind_heading = atan2(_wind_vector.x, _wind_vector.y)
	return _wind_vector


## Rotation about Y for animals or vessels facing into the wind (+Z forward).
func wind_yaw() -> float:
	if _wind_source != wind_dir:
		wind_from()
	return _wind_heading


func demand_rate(isl: MapData.Town, at_hour := hour()) -> float:
	return (
		TrafficDemand.vehicle_arrivals_per_minute(isl.population, at_hour, avg_vehicle_fare_at(isl))
		* town_growth.vehicle_demand_multiplier(isl)
	)


func passenger_demand_rate(isl: MapData.Town, at_hour := hour()) -> float:
	return (
		TrafficDemand.passenger_arrivals_per_minute(
			isl.population, at_hour, avg_passenger_fare_at(isl)
		)
		* town_growth.passenger_demand_multiplier(isl)
	)


func demand_label(isl: MapData.Town) -> String:
	return TrafficDemand.label(demand_rate(isl))


func satisfaction() -> float:
	var total := 0.0
	var weight := 0.0
	for term: Terminal in terminals.values():
		total += term.satisfaction() * term.town.population
		weight += term.town.population
	return total / weight if weight > 0.0 else 0.0


func total_queued() -> int:
	var total := 0
	for term: Terminal in terminals.values():
		total += term.total_queued()
	return total


func clock_text(m: float = -1.0) -> String:
	if m < 0.0:
		m = minutes
	var total := int(m) % 1440
	var h := floori(total / 60.0)
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "%d:%02d %s" % [h12, total % 60, "AM" if h < 12 else "PM"]


func date_text() -> String:
	return "May %d, Year 8" % day


## Seasons since the game began (day 1 opens the first spring).
func season() -> int:
	return floori((day - 1) / float(SEASON_DAYS))


func temperature() -> int:
	return roundi(12.0 + 5.0 * sin((hour() - 9.0) / 24.0 * TAU))


func tide() -> Vector2:
	var t := minutes / (12.42 * 60.0) * TAU + _tide_phase
	return Vector2(1.6 * sin(t), cos(t))  # level (m), rising if y > 0
