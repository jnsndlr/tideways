class_name CaptainList
extends VBoxContainer
## The captains a boat can be given: the one in command, the rest on the payroll,
## and those looking for work. Shows each one's stats, wage and time on her route.

signal chosen(captain: Captain)
signal dismissed(captain: Captain)

const SHORT_STATS: Array[String] = ["Sea", "Lead", "Eff", "Host", "Safe"]
const STRONG := 8
const WEAK := 3
const WEAK_TINT := Color(0.96, 0.70, 0.48)

var _make_label: Callable
var _card_style: StyleBox
var _current_style: StyleBox
var _button_style: StyleBox
var _hire_style: StyleBox
var _shown := ""


func setup(
	make_label: Callable, card: StyleBox, current: StyleBox, button: StyleBox, hire: StyleBox
) -> void:
	_make_label = make_label
	_card_style = card
	_current_style = current
	_button_style = button
	_hire_style = hire
	add_theme_constant_override("separation", 6)


## Rebuilt only when something it shows has changed, so a press is never lost.
func refresh(boat: Ferry) -> void:
	var pool := boat.sim.captains
	var everyone := pool.available()
	var quickest := pool.quickest(boat)
	var key := (
		"%d|%d|%d" % [boat.get_instance_id(), boat.route.id, pool.next_offers_day - boat.sim.day]
	)
	for c in everyone:
		var other := pool.boat_of(c)
		key += (
			"|%s,%d,%d,%s"
			% [c.id, c.level, roundi(boat.forecast_minutes(c)), other.ferry_name if other else ""]
		)
	key += "|%d" % pool.hired.size()
	if key == _shown:
		return
	_shown = key
	for old in get_children():
		remove_child(old)
		old.queue_free()
	var commanding := boat.next_captain
	if not commanding.vacant:
		_heading("IN COMMAND")
		_card(boat, commanding, quickest)
	var others := pool.hired.filter(func(c: Captain) -> bool: return c != commanding)
	if not others.is_empty():
		_heading("YOUR OTHER CAPTAINS")
		for c: Captain in others:
			_card(boat, c, quickest)
	var days := maxi(pool.next_offers_day - boat.sim.day, 0)
	_heading("LOOKING FOR WORK · NEW FACES IN %d DAY%s" % [days, "" if days == 1 else "S"])
	for c in pool.offers:
		_card(boat, c, quickest)
	if pool.offers.is_empty():
		add_child(
			_make_label.call("Nobody is looking right now.", 12, FerryPanel.CREAM_TEXT, false)
		)


func _heading(text: String) -> void:
	add_child(_make_label.call(text, 11, FerryPanel.SEAFOAM_MUTED, true))


func _card(boat: Ferry, c: Captain, quickest: Captain) -> void:
	var pool := boat.sim.captains
	var current := c == boat.next_captain
	var panel := PanelContainer.new()
	panel.name = "Captain_" + c.id
	panel.add_theme_stylebox_override("panel", _current_style if current else _card_style)
	add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	panel.add_child(row)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)
	col.add_child(
		_make_label.call("%s · %s" % [c.name, c.personality], 13, FerryPanel.CREAM_TEXT, true)
	)
	var blurb: Label = _make_label.call(c.strength, 11, FerryPanel.SEAFOAM_MUTED, false)
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(blurb)
	col.add_child(_stats(c))
	var facts := (
		"$%d / hr · ~%d min a crossing" % [roundi(c.wage), roundi(boat.forecast_minutes(c))]
	)
	if c == quickest:
		facts += " · quickest"
	if c.level > 0:
		facts += " · level %d" % c.level
	if c.shore_clearance < Captain.ORDINARY_CLEARANCE:
		facts += "\n" + _close_in(boat, c)
	var other := pool.boat_of(c)
	if other and not current:
		facts += "\nCommands %s" % other.ferry_name
	elif c in pool.hired and not current:
		facts += "\nAshore, unpaid until given a boat"
	var line: Label = _make_label.call(facts, 11, FerryPanel.CREAM_TEXT, false)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(line)
	var buttons := VBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 4)
	row.add_child(buttons)
	if not current:
		var verb := "Assign"
		if c in pool.offers:
			verb = "Hire"
		elif other:
			verb = "Take" if boat.next_captain.vacant else "Swap"
		var give := _button(verb, _hire_style)
		give.name = "Choose"
		give.pressed.connect(chosen.emit.bind(c))
		buttons.add_child(give)
	if c in pool.hired and (current or other == null):
		var release := _button("Let go", _button_style)
		release.name = "LetGo"
		release.pressed.connect(_confirm_release.bind(release, c))
		buttons.add_child(release)


## How near land the captain goes, and what that is worth on this boat's route.
static func _close_in(boat: Ferry, c: Captain) -> String:
	var text := "Sails within %d m of shore" % roundi(c.shore_clearance)
	var saved := roundi(boat.minutes_saved_close_in(c))
	if saved > 0:
		return text + ": shortcut saves %d min" % saved
	return text + ": no shortcut on this route"


func _stats(c: Captain) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for i in SHORT_STATS.size():
		var value := c.stat(i)
		var tint := FerryPanel.CREAM_TEXT
		if value >= STRONG:
			tint = HudStyle.ACCENT
		elif value <= WEAK:
			tint = WEAK_TINT
		var pair := HBoxContainer.new()
		pair.tooltip_text = Captain.STAT_NAMES[i]
		pair.add_theme_constant_override("separation", 3)
		pair.add_child(_make_label.call(SHORT_STATS[i], 11, FerryPanel.SEAFOAM_MUTED, false))
		pair.add_child(_make_label.call(str(value), 13, tint, true))
		row.add_child(pair)
	return row


func _button(text: String, style: StyleBox) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(72, 36)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", style)
	return b


## The first press asks; the second lets them go.
func _confirm_release(button: Button, c: Captain) -> void:
	if button.text == "Sure?":
		dismissed.emit(c)
	else:
		button.text = "Sure?"
