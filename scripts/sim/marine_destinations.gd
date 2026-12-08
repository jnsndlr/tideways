class_name MarineDestinations
extends RefCounted
## Reservable destinations for the ambient fleet. Each region supplies the
## charts and shares its traffic RNG so trips use the same sequence as spawning.

var grounds: Array[FishingGround] = []
var anchorages: Array[Anchorage] = []
var _marinas: Array[MapData.Marina] = []
var _berths := {}  # marina id -> occupants indexed by berth
var _rng: RandomNumberGenerator


func _init(traffic_rng: RandomNumberGenerator) -> void:
	_rng = traffic_rng


func use_charts(charts: MarineCharts) -> void:
	grounds = charts.grounds
	anchorages = charts.anchorages


func open_berths(marinas: Array[MapData.Marina]) -> void:
	_marinas = marinas
	_berths.clear()
	for marina in marinas:
		var row := []
		row.resize(Layout.MARINA_BERTHS + marina.slips.size())
		_berths[marina.id] = row


func occupy_berth(marina: MapData.Marina, berth: int, boat: MarinaBoat) -> void:
	_berths[marina.id][berth] = boat


## Picks a free berth for `boat` to sail to (another marina if there is one,
## otherwise back home) and reserves it. Returns [marina, berth] or [].
func reserve_berth(boat: MarinaBoat) -> Array:
	if boat.berth >= Layout.MARINA_BERTHS:
		return [boat.marina, boat.berth]  # slip boats go out and come home
	var options: Array = []
	for m in _marinas:
		if m == boat.marina and _marinas.size() > 1 and _rng.randf() < 0.85:
			continue
		var row: Array = _berths[m.id]
		for b in Layout.MARINA_BERTHS:
			if row[b] == null or row[b] == boat:
				options.append([m, b])
	if options.is_empty():
		return []
	var pick: Array = options[_rng.randi_range(0, options.size() - 1)]
	occupy_berth(pick[0], pick[1], boat)
	return pick


func release_berth(m: MapData.Marina, b: int, boat: MarinaBoat) -> void:
	if _berths[m.id][b] == boat:
		_berths[m.id][b] = null


## A ground for `boat` to work today, free of other boats, and reserved for it:
## the better grounds more often, the nearer ones more often. Null if none is free.
func reserve_ground(boat: FishingBoat) -> FishingGround:
	var home := boat.pos2()
	var total := 0.0
	var free: Array[FishingGround] = []
	var weights: Array[float] = []
	for g in grounds:
		if g.worked_by != null and g.worked_by != boat and is_instance_valid(g.worked_by):
			continue
		var w := g.richness / (1.0 + g.center.distance_to(home) / 900.0)
		free.append(g)
		weights.append(w)
		total += w
	if free.is_empty():
		return null
	var r := _rng.randf() * total
	for i in free.size():
		r -= weights[i]
		if r <= 0.0 or i == free.size() - 1:
			free[i].worked_by = boat
			return free[i]
	return null


func release_ground(g: FishingGround, boat: FishingBoat) -> void:
	if g != null and g.worked_by == boat:
		g.worked_by = null


## A free spot in a cove for `boat`, reserved for it: the more sheltered coves
## more often, the nearer ones (to `from`) more often. Null if none is free.
func reserve_spot(boat: Vessel, from: Vector2) -> Anchorage.Spot:
	var free: Array[Anchorage.Spot] = []
	var weights: Array[float] = []
	var total := 0.0
	for a in anchorages:
		for sp in a.spots:
			if sp.taken_by != null and is_instance_valid(sp.taken_by) and sp.taken_by != boat:
				continue
			var w := a.shelter * a.shelter / (1.0 + sp.pos.distance_to(from) / 1050.0)
			free.append(sp)
			weights.append(w)
			total += w
	if free.is_empty():
		return null
	var r := _rng.randf() * total
	for i in free.size():
		r -= weights[i]
		if r <= 0.0 or i == free.size() - 1:
			free[i].taken_by = boat
			return free[i]
	return null


func release_spot(sp: Anchorage.Spot, boat: Vessel) -> void:
	if sp != null and sp.taken_by == boat:
		sp.taken_by = null
