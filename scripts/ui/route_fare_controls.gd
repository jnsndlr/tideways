class_name RouteFareControls
extends VBoxContainer
## Each panel supplies its own ordered routes and styling. Only the ledger
## decides the quoted amount and whether a requested fare is within bounds.

const TIERS := [FareSchedule.VehicleTier.VAN_OR_SMALL_TRUCK, FareSchedule.VehicleTier.LARGE_TRUCK]

var _make_label: Callable
var _text: Color
var _muted: Color
var _spacing: int
var _button_style: StyleBox
var _empty_text: String
var _rows: Array[Row] = []
var _ledger: CompanyLedger


class Row:
	extends VBoxContainer

	var route_id: int
	var tiers: Label
	var car: Label
	var walk: Label
	var car_effect: Label
	var walk_effect: Label
	var last_car := -1.0
	var last_walk := -1.0

	func show_prices(ledger: CompanyLedger) -> void:
		var vehicle := ledger.vehicle_fare_for(route_id)
		var passenger := ledger.passenger_fare_for(route_id)
		if vehicle != last_car:
			last_car = vehicle
			car.text = "$%d" % roundi(vehicle)
			car_effect.text = _effect(vehicle, FareSchedule.DEFAULT_VEHICLE_FARE)
			var quotes := PackedStringArray()
			for tier: int in TIERS:
				quotes.append("%d× $%d" % [tier, roundi(ledger.vehicle_fare_for(route_id, tier))])
			tiers.text = " · ".join(quotes)
		if passenger != last_walk:
			last_walk = passenger
			walk.text = "$%d" % roundi(passenger)
			walk_effect.text = _effect(passenger, FareSchedule.DEFAULT_PASSENGER_FARE)

	static func _effect(price: float, base: float) -> String:
		var pct := roundi((TrafficDemand.price_multiplier(price, base) - 1.0) * 100.0)
		return "0%" if pct == 0 else "%+d%%" % pct


func setup(
	make_label: Callable,
	text: Color,
	muted: Color,
	spacing: int,
	button_style: StyleBox = null,
	empty_text := ""
) -> void:
	_make_label = make_label
	_text = text
	_muted = muted
	_spacing = spacing
	_button_style = button_style
	_empty_text = empty_text
	add_theme_constant_override("separation", 6)


func refresh(sim: Simulation, routes: Array[MapData.Route]) -> void:
	if _ledger != sim.ledger or not _same_routes(routes):
		_ledger = sim.ledger
		_rows.clear()
		for child in get_children():
			remove_child(child)
			child.queue_free()
		if routes.is_empty() and not _empty_text.is_empty():
			add_child(_make_label.call(_empty_text, 12, _muted, false))
		for route in routes:
			_add_route(route.id, sim.route_label(route))
	for row in _rows:
		row.show_prices(_ledger)


func _same_routes(routes: Array[MapData.Route]) -> bool:
	if routes.size() != _rows.size():
		return false
	for i in routes.size():
		if routes[i].id != _rows[i].route_id:
			return false
	return true


func _add_route(route_id: int, title: String) -> void:
	var row := Row.new()
	row.route_id = route_id
	row.name = "RouteFare%d" % route_id
	row.add_theme_constant_override("separation", 3)
	var header := HBoxContainer.new()
	var label: Label = _make_label.call(title, 12, _text, true)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	row.tiers = _make_label.call("", 11, _muted, false)
	row.tiers.name = "VehicleTiers"
	header.add_child(row.tiers)
	row.add_child(header)
	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", _spacing)
	row.car = _price(34)
	row.car_effect = _make_label.call("", 10, _muted, false)
	_add_stepper(controls, "Car", row.car, row.car_effect, _adjust_vehicle.bind(row))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(spacer)
	row.walk = _price(30)
	row.walk_effect = _make_label.call("", 10, _muted, false)
	_add_stepper(controls, "Walk", row.walk, row.walk_effect, _adjust_passenger.bind(row))
	row.add_child(controls)
	add_child(row)
	_rows.append(row)


func _price(width: int) -> Label:
	var label: Label = _make_label.call("", 13, _text, true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = width
	return label


func _add_stepper(
	box: HBoxContainer, title: String, price: Label, effect: Label, adjust: Callable
) -> void:
	box.add_child(_make_label.call(title, 11, _muted, false))
	price.name = title + "Price"
	effect.name = title + "Demand"
	box.add_child(_button(title + "Down", "−", adjust.bind(-1.0)))
	box.add_child(price)
	box.add_child(_button(title + "Up", "+", adjust.bind(1.0)))
	box.add_child(effect)


func _button(key: String, glyph: String, on_press: Callable) -> Button:
	var button := Button.new()
	button.name = key
	button.text = glyph
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(30, 28)
	button.add_theme_font_size_override("font_size", 14)
	if _button_style:
		button.add_theme_stylebox_override("normal", _button_style)
	button.pressed.connect(on_press)
	return button


func _adjust_vehicle(delta: float, row: Row) -> void:
	_ledger.set_route_vehicle_fare(row.route_id, _ledger.vehicle_fare_for(row.route_id) + delta)
	row.show_prices(_ledger)


func _adjust_passenger(delta: float, row: Row) -> void:
	_ledger.set_route_passenger_fare(row.route_id, _ledger.passenger_fare_for(row.route_id) + delta)
	row.show_prices(_ledger)
