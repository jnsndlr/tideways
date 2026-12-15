class_name TerminalBar
extends PanelContainer
## Terminal queue, next departure, capacity and the selected inspector page.

signal page_changed

enum Page { CLOSED, DETAILS, UPGRADES }

var active_page := Page.CLOSED
var _columns := {}
var _port_tabs := {}


func setup(make_label: Callable) -> void:
	name = "TerminalBar"
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -430
	offset_right = 430
	offset_top = -100
	offset_bottom = -18
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	add_child(row)
	for key in ["terminal", "departure", "capacity"]:
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 0)
		var heading: Label = make_label.call("", 11, HudStyle.MUTED, true)
		var value: Label = make_label.call("", 17, HudStyle.TEXT, true)
		var detail: Label = make_label.call("", 13, HudStyle.MUTED)
		column.add_child(heading)
		column.add_child(value)
		column.add_child(detail)
		if key == "terminal":
			column.custom_minimum_size.x = 210
			detail.name = "TerminalServiceStatus"
		row.add_child(column)
		row.add_child(VSeparator.new())
		_columns[key] = [heading, value, detail]
	for page: Page in [Page.DETAILS, Page.UPGRADES]:
		var button := Button.new()
		button.text = "Details" if page == Page.DETAILS else "Upgrades"
		button.name = "Port" + button.text
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(96, 44)
		button.pressed.connect(_toggle_port_page.bind(page))
		row.add_child(button)
		_port_tabs[page] = button
	visible = false


func _toggle_port_page(page: Page) -> void:
	active_page = Page.CLOSED if active_page == page else page
	page_changed.emit()


func close_page() -> void:
	active_page = Page.CLOSED


func _set_column(key: String, heading: String, value: String, detail: String) -> void:
	var labels: Array = _columns[key]
	labels[0].text = heading
	labels[1].text = value
	labels[2].text = detail


func refresh(term: Terminal, sim: Simulation) -> void:
	var queue := term.queue_summary()
	var pending := term.admissions.waiting.size()
	var detail_wait := (
		"Wait: %d min" % roundi(term.avg_wait) if term.has_service() else "No scheduled service"
	)
	if pending > 0:
		detail_wait += " · %d truck%s pending" % [pending, "" if pending == 1 else "s"]
	_set_column(
		"terminal",
		term.town.name.to_upper() + " TERMINAL",
		"Queue: %d cars · %d walk-ons" % [queue.waiting, term.passengers_queued()],
		detail_wait
	)
	var nd := term.next_departure()
	var f: Ferry = nd[1]
	if f:
		var mins: float = nd[0]
		var when := (
			"Boarding now"
			if f.state == FerryVoyage.State.LOADING and f.here() == term
			else sim.clock_text(sim.minutes + mins)
		)
		var dest := f.term_b if f.term_a == term else f.term_a
		_set_column(
			"departure", "NEXT DEPARTURE", when, "%s to %s" % [f.ferry_name, dest.town.name]
		)
	else:
		_set_column("departure", "NEXT DEPARTURE", "-", "")
	var detail := (
		"%d lanes" % term.lanes[term.lane_keys()[0]].size()
		if term.has_service()
		else "No scheduled service"
	)
	if term.work_stage == Terminal.WorkStage.DRAINING:
		detail = "Clearing lanes for construction"
	elif term.build_remaining > 0:
		detail = "New lane opens in %d min" % ceili(term.build_remaining)
	elif queue.has_newest:
		detail = "%d waiting in newest lane" % queue.newest_waiting
	_set_column("capacity", "HOLDING CAPACITY", "%d car spaces" % term.capacity(), detail)
	for page: Page in _port_tabs:
		_port_tabs[page].set_pressed_no_signal(page == active_page)
