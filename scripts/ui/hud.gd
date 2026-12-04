class_name Hud
extends CanvasLayer
## Screen-space UI, built in code: top stats bar, sidebar, floating island labels,
## selection panel, terminal status bar, fleet list, wildlife sightings, toasts,
## a minimap and the map controls at the screen edge.

## Emitted for the authored map to show the selected site or clear its pins.
signal dock_site_selected(town: MapData.Town)

# Speed IDs are also used by launch options and device probes.
enum Speed { PAUSED, NORMAL, FAST, FASTER, MAXIMUM, REAL_TIME, FOUR_X }

const PANEL_BG := Color(0.07, 0.11, 0.13, 0.9)
# By path, so the editor resolves it even before its class list catches up.
const RefitCrew := preload("res://scripts/world/slip_refit_crew.gd")
const TEXT := Color(0.9, 0.94, 0.95)
const MUTED := Color(0.58, 0.66, 0.68)
const ACCENT := Color(0.47, 0.86, 0.6)
const SLIDER_SPEEDS := [
	Speed.PAUSED,
	Speed.REAL_TIME,
	Speed.NORMAL,
	Speed.FOUR_X,
	Speed.FAST,
	Speed.FASTER,
	Speed.MAXIMUM
]
const SPEEDS := [0.0, 1.0, 8.0, 16.0, 32.0, Units.REAL_TIME_SCALE, 4.0]
const SPEED_LABELS := ["Paused", "1x", "8x", "16x", "32x", "Real time", "4x"]
const WILD := Color(0.98, 0.78, 0.42)

const COST_TAG_SECONDS := 2.6
var selected_plane: AirTraffic.Craft
var _leave_dialog: ConfirmationDialog
var _game_menu: PopupMenu
var _layout_editor := preload("res://scripts/ui/hud_layout_editor.gd").new()
var _menu_button: Button
var _clash_cache := {}  # ferry -> [msec checked, text]
var _session: WorldSession
var _offers_dock_sites := false
var sim: Simulation
var wildlife: Wildlife
var rig: CameraRig
var map: MapData
var route_overlay: Node3D
## Optional map layer supplied by a region that draws water zones.
var area_overlay: Node3D
var map_controls: MapControls
## The town selected (its terminal, or its dock site for sale).
var selected_town: MapData.Town
## The selected town's island.
var selected_island: MapData.Island:
	get: return map.island_of(selected_town) if selected_town else null
var selected_ferry: Ferry
var selected_vessel: Vessel   # anything afloat but a ferry

var root: Control
var _label_layer: Control
var font: SystemFont
var bold: SystemFont
var _labels := {}
var _stat := {}
var _queue_total_dirty := true
var _terminal_rows: TerminalInspectorRows
var _speed_slider: HSlider
var _speed_label: Label
var _speed_index: int = Speed.NORMAL
var _last_running_speed: int = Speed.NORMAL
var _info_panel: PanelContainer
var _ferry_panel: FerryPanel
var _info_scroll: ScrollContainer
var _info_title: Label
var _info_sub: Label
var _info_grid: GridContainer
## The left-hand menu (COMPANY … MENU); the island editor sits its toggle below it.
var sidebar: PanelContainer
var _upgrades_box := TerminalUpgradesPanel.new()
## Buys the shown locked dock site on an island with no terminal yet (main map).
var _dock_button := Button.new()
var _info_button: Button
var _crossings_seen := -1
var _terminal_bar: PanelContainer
var _tb := {}
var _port_conditions := Label.new()
var _port_page := ""
var _port_tabs := {}
var _fleet_panel: FleetPanel
var _finance_panel: FinancePanel
var _cost_tags: Array = []      # [label, ferry, real seconds shown]
var _wild_panel: PanelContainer
var _wild_list: VBoxContainer
var _wild_islands: Label
var _wild_empty: Label
var _toast: PanelContainer
var _toast_title: Label
var _toast_body: Label
var _toast_time := 0.0
var _minimap_rect: TextureRect
var _minimap_panel: PanelContainer
var _top_bar: PanelContainer
var _help: Label
var _minimap_overlay: Control
var _minimap_markers: Control
var _marker_refresh := 0.0
var _refresh := 0.0
var _last_hour := -1.0

var _select_ring: MeshInstance3D
var _hover_ring: MeshInstance3D
var _ghost: Node3D  # see-through copy of the selected ferry where an order would put her
var _ghost_of: Ferry
var _path_line: MeshInstance3D  # dotted line from her to the ghost
var _path_pts := PackedVector2Array()  # last planned way there (nav grid), reused between plans
var _path_key := Vector2i(1 << 30, 0)
var _path_from := Vector3.INF
var _path_of: Ferry
var _path_at := -100000


func setup(session: WorldSession, offers_dock_sites := false) -> void:
	_session = session
	_offers_dock_sites = offers_dock_sites
	sim = session.sim
	sim.routes_changed.connect(_invalidate_slip_clashes)
	wildlife = sim.wildlife
	rig = session.rig
	map = session.map
	route_overlay = session.route_overlay
	area_overlay = session.area_overlay
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# Place labels live in their own layer under every panel (rebuilt labels too).
	_label_layer = Control.new()
	_label_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_label_layer)
	_build_theme()
	_build_labels()
	_build_top_bar()
	_build_sidebar()
	_build_info_panel()
	_ferry_panel = FerryPanel.new()
	root.add_child(_ferry_panel)
	_ferry_panel.setup(sim, _label)
	_ferry_panel.follow_toggled.connect(_on_info_button)
	_ferry_panel.pace_changed.connect(_set_pace)
	_ferry_panel.captain_chosen.connect(_on_captain_chosen)
	_ferry_panel.service_toggled.connect(_toggle_service)
	_ferry_panel.sell_requested.connect(_sell_selected)
	_ferry_panel.move_requested.connect(_move_selected)
	_build_terminal_bar()
	_build_fleet_panel()
	_build_finance_panel()
	_build_wildlife_panel()
	_build_minimap(session.env)
	_build_help()
	_build_toast()
	_build_map_controls()
	root.add_child(_layout_editor)
	var movable_panels := {
		"company_stats": _top_bar,
		"sidebar": sidebar,
		"minimap": _minimap_panel,
		"weather": map_controls,
		"terminal": _terminal_bar,
		"ferry": _ferry_panel,
		"fleet": _fleet_panel,
		"finances": _finance_panel,
		"wildlife": _wild_panel,
	}
	_layout_editor.setup(movable_panels)
	_layout_editor.save_failed.connect(
		func(err: Error) -> void:
			show_toast("LAYOUT", "Couldn’t save the layout (%s)." % error_string(err))
	)
	rig.ground_clicked.connect(_on_ground_clicked)
	rig.ground_right_clicked.connect(_on_ground_right_clicked)
	wildlife.visit_started.connect(_on_visit_started)
	wildlife.sighted.connect(_on_sighted)
	wildlife.photographed.connect(_on_photographed)
	sim.queues_changed.connect(func() -> void: _queue_total_dirty = true)
	sim.running_costs_posted.connect(_on_running_costs)
	sim.ferry_delivered.connect(_on_ferry_delivered)
	sim.ferry_removed.connect(_on_ferry_removed)
	set_speed(Speed.NORMAL)
	var intro := session.intro(_labels.size())
	show_toast(intro[0], intro[1])


# --- Theme & helpers ----------------------------------------------------------------

func _build_theme() -> void:
	var names := PackedStringArray(["Avenir Next", "Helvetica Neue", "Segoe UI", "Arial"])
	font = SystemFont.new()
	font.font_names = names
	font.font_weight = 500
	bold = SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	var th := Theme.new()
	th.default_font = font
	th.default_font_size = 14
	th.set_stylebox("panel", "PanelContainer", _panel_style(PANEL_BG, 10, 14, 10))
	th.set_color("font_color", "Label", TEXT)
	var bn := StyleBoxFlat.new()
	bn.bg_color = Color(1, 1, 1, 0.0)
	bn.set_corner_radius_all(6)
	bn.set_content_margin_all(6)
	var bh := bn.duplicate() as StyleBoxFlat
	bh.bg_color = Color(1, 1, 1, 0.08)
	var bp := bn.duplicate() as StyleBoxFlat
	bp.bg_color = Color(ACCENT, 0.22)
	th.set_stylebox("normal", "Button", bn)
	th.set_stylebox("hover", "Button", bh)
	th.set_stylebox("pressed", "Button", bp)
	th.set_stylebox("hover_pressed", "Button", bp)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", Color.WHITE)
	th.set_color("font_pressed_color", "Button", ACCENT)
	th.set_color("font_hover_pressed_color", "Button", ACCENT)
	var sep := StyleBoxLine.new()
	sep.color = Color(1, 1, 1, 0.1)
	sep.vertical = true
	th.set_stylebox("separator", "VSeparator", sep)
	root.theme = th


func _panel_style(bg: Color, radius: int, hm: int, vm: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = hm
	sb.content_margin_right = hm
	sb.content_margin_top = vm
	sb.content_margin_bottom = vm
	sb.border_color = Color(1, 1, 1, 0.07)
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 6
	return sb


func _label(text: String, size := 14, color := TEXT, is_bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if is_bold:
		l.add_theme_font_override("font", bold)
	return l


static func fmt_int(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


static func fmt_money(v: float) -> String:
	if v < 0.0:
		return "-" + fmt_money(-v)
	if v >= 1e6:
		return "$%.2fM" % (v / 1e6)
	if v >= 1e3:
		return "$%.1fK" % (v / 1e3)
	return "$%d" % int(v)


# --- Top bar, sidebar, help ---------------------------------------------------------

func _build_top_bar() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(20, 16)
	root.add_child(panel)
	_top_bar = panel
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	for item in [["cash", "CASH"], ["revenue", "FARES TODAY"], ["vessels", "VESSELS"], ["routes", "ROUTES"],
			["sat", "SATISFACTION"], ["queue", "CARS WAITING"]]:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", -2)
		var v := _label("-", 22, TEXT, true)
		box.add_child(v)
		box.add_child(_label(item[1], 11, MUTED))
		row.add_child(box)
		row.add_child(VSeparator.new())
		_stat[item[0]] = v
	var clock := VBoxContainer.new()
	clock.add_theme_constant_override("separation", 0)
	var date_row := HBoxContainer.new()
	_stat["date"] = _label("", 13, MUTED)
	_stat["time"] = _label("", 15, TEXT, true)
	date_row.add_child(_stat["date"])
	date_row.add_child(_stat["time"])
	date_row.add_theme_constant_override("separation", 10)
	clock.add_child(date_row)
	var speeds := HBoxContainer.new()
	_speed_slider = HSlider.new()
	_speed_slider.max_value = SLIDER_SPEEDS.size() - 1
	_speed_slider.step = 1
	_speed_slider.tick_count = SLIDER_SPEEDS.size()
	_speed_slider.ticks_on_borders = true
	_speed_slider.scrollable = false
	_speed_slider.focus_mode = Control.FOCUS_NONE
	_speed_slider.custom_minimum_size = Vector2(158, 40)
	_speed_slider.tooltip_text = "Game speed"
	_speed_slider.value_changed.connect(
		func(stop: float) -> void: set_speed(SLIDER_SPEEDS[int(stop)])
	)
	speeds.add_child(_speed_slider)
	_speed_label = _label("", 13, ACCENT, true)
	_speed_label.custom_minimum_size.x = 60
	speeds.add_child(_speed_label)
	clock.add_child(speeds)
	row.add_child(clock)


func _build_sidebar() -> void:
	sidebar = PanelContainer.new()
	sidebar.position = Vector2(20, 112)
	sidebar.add_theme_stylebox_override("panel", _panel_style(PANEL_BG, 10, 6, 6))
	root.add_child(sidebar)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	sidebar.add_child(col)
	for item in [
		["COMPANY", "company"],
		["RESEARCH", "research"],
		["FLEET", "fleet"],
		["WILDLIFE", "wildlife"],
		["FINANCES", "finances"],
		["WEATHER", "weather"],
		["MAP", "map"],
		["MENU", "menu"]
	]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(96, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", bold)
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(_on_sidebar.bind(item[1]))
		col.add_child(b)
		if item[1] == "menu":
			_menu_button = b
	_game_menu = PopupMenu.new()
	_game_menu.add_item("Save game  (F5)", 0)
	_game_menu.add_item("Settings", 1)
	_game_menu.add_item("Edit layout", 3)
	_game_menu.add_separator()
	_game_menu.add_item("Main menu", 2)
	_game_menu.id_pressed.connect(_on_game_menu)
	root.add_child(_game_menu)


func _on_game_menu(id: int) -> void:
	match id:
		0:
			_session.quick_save()
		1:
			SettingsPanel.open(get_tree())
		2:
			_return_to_menu()
		3:
			_layout_editor.begin()


func _return_to_menu() -> void:
	if is_instance_valid(_leave_dialog):
		return
	if not RegionEntryState.player_company or not _session.built or not _session.can_quick_save():
		Scenes.go(get_tree(), Scenes.MENU)
		return
	var result := _session.save_company()
	if result == OK:
		Scenes.go(get_tree(), Scenes.MENU)
		return
	var dialog := ConfirmationDialog.new()
	_leave_dialog = dialog
	dialog.title = "Leave without saving?"
	dialog.dialog_text = (
		"This service state can’t be saved yet."
		if result == ERR_UNAVAILABLE
		else "The company save could not be written."
	)
	dialog.ok_button_text = "Leave without saving"
	dialog.cancel_button_text = "Keep playing"
	dialog.exclusive = true
	dialog.confirmed.connect(func(): Scenes.go(get_tree(), Scenes.MENU))
	dialog.canceled.connect(dialog.queue_free)
	root.add_child(dialog)
	dialog.popup_centered()
	dialog.get_cancel_button().grab_focus()


func _build_help() -> void:
	var text := (
		"Drag: pan · Right-drag / Q E: rotate & tilt · Wheel / pinch: zoom · "
		+ "Click: select (or photograph wildlife)\n"
		+ "Space: pause · 1-4: speed · 5: 4x · Tab: next ferry · Esc: deselect · "
		+ "G: new map · [ ]: time of day · T: follow clock · V: weather"
	)
	if DisplayServer.is_touchscreen_available() and OS.has_feature("mobile"):
		text = "Drag: pan · Two fingers: pinch to zoom, twist to rotate · Three fingers up/down: tilt · Tap: select"
	var l := _label(text, 12, Color(1, 1, 1, 0.75))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.anchor_top = 1.0
	l.anchor_bottom = 1.0
	l.offset_left = 20
	l.offset_top = -52
	l.offset_bottom = -14
	root.add_child(l)
	_help = l


func _on_sidebar(id: String) -> void:
	if id != "weather":
		map_controls.dismiss()
	match id:
		"weather":
			map_controls.toggle_open()
		"fleet":
			_fleet_panel.visible = not _fleet_panel.visible
			_wild_panel.visible = false
			_finance_panel.visible = false
			_fleet_panel.refresh(sim.ferries)
		"wildlife":
			_wild_panel.visible = not _wild_panel.visible
			_fleet_panel.visible = false
			_finance_panel.visible = false
			_rebuild_wildlife()
		"finances":
			_finance_panel.visible = not _finance_panel.visible
			_fleet_panel.visible = false
			_wild_panel.visible = false
			_finance_panel.refresh(sim)
		"map":
			rig.focus_on(Vector3.ZERO, 1680.0)
		"menu":
			_game_menu.set_item_disabled(0, not _session.can_quick_save())
			var r := _menu_button.get_global_rect()
			_game_menu.popup(Rect2i(Vector2i(r.end.x + 6, r.position.y), Vector2i.ZERO))
		_:
			show_toast(id.to_upper(), "Coming soon: this screen is a placeholder in the preview.")


func set_speed(i: int) -> void:
	_speed_index = i
	if i > 0:
		_last_running_speed = i
	Engine.time_scale = SPEEDS[i]
	_speed_slider.set_value_no_signal(SLIDER_SPEEDS.find(i))
	_speed_label.text = SPEED_LABELS[i]


# --- Island labels ------------------------------------------------------------------

func _build_labels() -> void:
	for isl in map.towns:
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", _panel_style(Color(0.06, 0.09, 0.11, 0.86), 6, 10, 5))
		p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -3)
		var title := HBoxContainer.new()
		title.add_theme_constant_override("separation", 6)
		if isl.built:
			title.add_child(_label("•", 13, ACCENT))
		title.add_child(_label(isl.name.to_upper(), 13, TEXT, true))
		v.add_child(title)
		var pop_label := _label("pop. " + fmt_int(isl.population), 12, MUTED)
		v.add_child(pop_label)
		p.add_child(v)
		p.set_meta("pop_label", pop_label)
		p.set_meta("pop", isl.population)
		p.gui_input.connect(_on_label_input.bind(isl))
		_label_layer.add_child(p)
		_labels[isl.id] = p


func _on_label_input(event: InputEvent, isl: MapData.Town) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_town(isl, true)


## A terminal opened in play: its label gets the dot (rebuilt with the rest).
func refresh_labels() -> void:
	for p in _labels.values():
		p.queue_free()
	_labels.clear()
	_build_labels()


func _update_labels() -> void:
	var cam := rig.camera
	var named := MapControls.shows("names")
	for isl in map.towns:
		if not _labels.has(isl.id):
			continue
		var p: PanelContainer = _labels[isl.id]
		var off := not named or cam.is_position_behind(isl.label_pos) or (rig.distance < 135.0 and isl != selected_town)
		p.visible = not off
		if off:
			continue
		if int(p.get_meta("pop")) != isl.population:
			p.set_meta("pop", isl.population)
			(p.get_meta("pop_label") as Label).text = "pop. " + fmt_int(isl.population)
		p.position = cam.unproject_position(isl.label_pos) - Vector2(p.size.x * 0.5, p.size.y)
		p.modulate = Color(1.15, 1.25, 1.15) if isl == selected_town else Color.WHITE


# --- Selection ----------------------------------------------------------------------

func _on_ground_clicked(screen_pos: Vector2) -> void:
	map_controls.dismiss()
	var cam := rig.camera
	var visit: Wildlife.Visit = _session.pick_wildlife(screen_pos, cam)
	if visit:
		if not wildlife.photograph(visit):
			show_toast(visit.species.plural.to_upper(), "Already photographed this %s." % _group_word(visit), 3.0)
		return
	var air := _session.get_node_or_null("AirTraffic") as AirTraffic
	if air:
		var plane := air.pick(screen_pos, cam, clampf(9000.0 / rig.distance, 24.0, 120.0))
		if plane:
			select_plane(plane)
			return
	var best: Vessel = null
	var best_d := clampf(9000.0 / rig.distance, 24.0, 220.0)
	for v in sim.marine.vessels:
		var wp := v.global_position + Vector3(0, 9, 0)
		if cam.is_position_behind(wp):
			continue
		var d := cam.unproject_position(wp).distance_to(screen_pos)
		# Small boats only when actually clicked on, so they don't steal ferry clicks.
		if v.spec and v.spec.half_length < 10.5:
			d *= 2.0
		if d < best_d:
			best_d = d
			best = v
	if best:
		if best is Ferry:
			select_ferry(best)
		else:
			select_vessel(best)
		return
	var hit: Variant = rig.pick_terrain(screen_pos)
	if hit == null:
		clear_selection()
		return
	var hp: Vector3 = hit
	if hp.y < 0.6:
		clear_selection()
		return
	var nearest: MapData.Island = null
	var nearest_d := 1.4
	for isl in map.islands:
		if not isl.inhabited or isl.is_mainland:
			continue
		var d := Vector2(hp.x, hp.z).distance_to(isl.center) / isl.radius
		if d < nearest_d:
			nearest_d = d
			nearest = isl
	if nearest == null or nearest.towns.is_empty():
		clear_selection()
		return
	# The island's town nearest where it was clicked.
	var town: MapData.Town = null
	for id in nearest.towns:
		var t := map.towns[id]
		if town == null or t.town_center.distance_to(hp) < town.town_center.distance_to(hp):
			town = t
	select_town(town, false)


## Selects `isl`'s town with a terminal (else its first).
func select_island(isl: MapData.Island, focus: bool) -> void:
	if isl.towns.is_empty():
		return
	var town := map.towns[isl.towns[0]]
	for id in isl.towns:
		if map.towns[id].built:
			town = map.towns[id]
			break
	select_town(town, focus)


func select_town(town: MapData.Town, focus: bool) -> void:
	_reset_selection()
	selected_town = town
	if focus and town.has_dock and not town.built and _offers_dock_sites:
		_focus_site()
	elif focus:
		rig.focus_on(town.town_center, 390.0)
	_refresh_panels()


func select_ferry(f: Ferry) -> void:
	_reset_selection()
	selected_ferry = f
	_crossings_seen = -1
	selected_town = null
	selected_vessel = null
	rig.follow = f
	if rig.target_dist > 540.0:
		rig.target_dist = 330.0
	_refresh_panels()


## Anything afloat but a ferry: shows its panel and follows it, from closer in
## the smaller it is.
func select_vessel(v: Vessel) -> void:
	_reset_selection()
	selected_vessel = v
	rig.follow = v
	var near := clampf(120.0 + v.spec.half_length * 5.0, 165.0, 420.0) if v.spec else 420.0
	if rig.target_dist > near * 1.6:
		rig.target_dist = near
	_refresh_panels()


## A light plane: shows its panel and follows it.
func select_plane(c: AirTraffic.Craft) -> void:
	_reset_selection()
	selected_plane = c
	rig.follow = c.node
	if rig.target_dist > 400.0:
		rig.target_dist = 220.0
	_refresh_panels()


func clear_selection() -> void:
	_reset_selection()
	_refresh_panels()


func _reset_selection() -> void:
	_port_page = ""
	_terminal_rows = null
	selected_town = null
	selected_ferry = null
	selected_vessel = null
	selected_plane = null
	rig.follow = null


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action(&"hud_toggle_pause"):
		set_speed(_last_running_speed if _speed_index == Speed.PAUSED else Speed.PAUSED)
	elif event.is_action(&"hud_speed_normal"):
		set_speed(Speed.NORMAL)
	elif event.is_action(&"hud_speed_four_x"):
		set_speed(Speed.FOUR_X)
	elif event.is_action(&"hud_speed_fast"):
		set_speed(Speed.FAST)
	elif event.is_action(&"hud_speed_fastest"):
		set_speed(Speed.FASTER)
	elif event.is_action(&"hud_speed_max"):
		set_speed(Speed.MAXIMUM)
	elif event.is_action(&"hud_clear_selection"):
		clear_selection()
	elif event.is_action(&"hud_next_ferry"):
		if not sim.ferries.is_empty():
			var i := sim.ferries.find(selected_ferry)
			select_ferry(sim.ferries[(i + 1) % sim.ferries.size()])
	elif event.is_action(&"hud_regenerate_map"):
		_session.regenerate()
	elif event.is_action(&"hud_quick_save"):
		if _session.can_quick_save():
			_session.quick_save()
	elif event.is_action(&"hud_return_to_menu"):
		_return_to_menu()
	elif event.is_action(&"hud_light_previous_hour"):
		_step_light_hour(-1.0)
	elif event.is_action(&"hud_light_next_hour"):
		_step_light_hour(1.0)
	elif event.is_action(&"hud_light_follow_clock"):
		_session.day_cycle.follow_clock()
		show_toast("TIME OF DAY", "Lighting follows the game clock.", 3.0)
	# The modified shortcut takes precedence because V also accepts extra modifiers.
	elif event.is_action(&"hud_weather_resume"):
		sim.weather.resume()
		show_toast("WEATHER", "Weather changes on its own again.", 3.0)
	elif event.is_action(&"hud_weather_cycle"):
		sim.weather.set_kind(sim.weather.next_kind(), 10.0)
		show_toast("WEATHER", "Pinned to %s. Shift+V lets it change on its own." % sim.weather.kind, 3.0)


func _step_light_hour(step: float) -> void:
	_session.day_cycle.set_hour(roundf(_session.day_cycle.hour()) + step)
	show_toast("TIME OF DAY", "Lighting pinned to %s. Press T to follow the clock." % sim.clock_text(_session.day_cycle.hour() * 60.0), 3.0)


# --- Info panel (top right) ---------------------------------------------------------

func _build_info_panel() -> void:
	_info_panel = PanelContainer.new()
	_info_panel.anchor_left = 1.0
	_info_panel.anchor_right = 1.0
	_info_panel.offset_left = -300
	_info_panel.offset_right = -20
	_info_panel.offset_top = 16
	_info_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(_info_panel)
	# Scrolls when the inspector is taller than the room above the minimap.
	_info_scroll = ScrollContainer.new()
	_info_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_info_panel.add_child(_info_scroll)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_scroll.add_child(v)
	_info_title = _label("", 19, TEXT, true)
	_info_sub = _label("", 12, MUTED)
	v.add_child(_info_title)
	v.add_child(_info_sub)
	v.add_child(HSeparator.new())
	_info_grid = GridContainer.new()
	_info_grid.columns = 2
	_info_grid.add_theme_constant_override("h_separation", 24)
	_info_grid.add_theme_constant_override("v_separation", 4)
	v.add_child(_info_grid)
	v.add_child(_port_conditions)
	_port_conditions.add_theme_color_override("font_color", MUTED)
	_port_conditions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_button = Button.new()
	_info_button.focus_mode = Control.FOCUS_NONE
	_info_button.add_theme_stylebox_override("normal", _panel_style(Color(1, 1, 1, 0.06), 6, 8, 5))
	_info_button.pressed.connect(_on_info_button)
	v.add_child(_info_button)
	_upgrades_box.setup(_label("TERMINAL UPGRADES", 11, MUTED, true))
	_upgrades_box.purchase_requested.connect(_buy_upgrade)
	_upgrades_box.visible = false
	v.add_child(_upgrades_box)
	_dock_button.custom_minimum_size.y = 48
	_dock_button.pressed.connect(_buy_dock)
	v.add_child(_dock_button)
	_info_panel.visible = false


## RTS orders for the selected ferry (TID-329): right-click a dock to send her
## there (everyone gets off; she lies there out of service), open water to sail
## her straight to that point, whatever she was doing.
func _on_ground_right_clicked(screen_pos: Vector2) -> void:
	var f := selected_ferry
	if f == null or not is_instance_valid(f):
		return
	var pick := _dock_under(screen_pos)
	if not pick.is_empty():
		var term: Terminal = pick[0]
		var slip: int = pick[1]
		var id := term.town.id
		if not term.town.slips[slip].fits(f.fc.size) or term.town.slips[slip].building:
			slip = f.best_slip(id)
		if slip < 0 or not f.order_move(id, slip):
			show_toast(f.ferry_name.to_upper(), "No route in to %s she fits." % term.town.name, 3.0)
			return
		show_toast(
			f.ferry_name.to_upper(), "Bound for %s · everyone gets off there." % term.town.name, 3.0
		)
		_refresh_panels()
		return
	var p := _water_point(screen_pos)
	if p.is_finite() and f.order_sail_to(p):
		show_toast(
			f.ferry_name.to_upper(), "Under way to that spot · Return to service to carry on.", 3.0
		)
		_refresh_panels()


## Where the pointer meets the sea (y = 0); INF if it points above the horizon.
func _water_point(screen_pos: Vector2) -> Vector3:
	var cam := rig.camera
	var o := cam.project_ray_origin(screen_pos)
	var d := cam.project_ray_normal(screen_pos)
	if absf(d.y) < 1e-4 or (o.y / -d.y) < 0.0:
		return Vector3.INF
	return o + d * (o.y / -d.y)


## The slip of a built terminal under the pointer, as [terminal, slip index], or [].
## Picks along each slip's whole length (berth out past the dolphins), not just the shore.
func _dock_under(screen_pos: Vector2) -> Array:
	var cam := rig.camera
	var best: Array = []
	var best_d := 60.0
	for term: Terminal in sim.terminals.values():
		var xf := term.global_transform
		for i in term.town.slips.size():
			if term.town.slips[i].building:
				continue
			for z in [0.0, 25.0, 50.0, 75.0, -25.0, -50.0, -75.0]:
				var c: Vector3 = xf * Vector3(term.town.slip_offset(i), 0.0, z)
				if cam.is_position_behind(c):
					continue
				var d := cam.unproject_position(c).distance_to(screen_pos)
				if d < best_d:
					best_d = d
					best = [term, i]
	return best


func _ring(color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.92
	t.outer_radius = 1.0
	t.rings = 64
	t.ring_segments = 6
	m.mesh = t
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Depth-tested so hulls, dolphins and piers hide it; drawn after the water so the sea never does.
	mat.render_priority = 10
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.visible = false
	m.top_level = true
	sim.add_child(m)
	return m


## Selection ring under the selected ferry; hover ring on the slip a right-click would send her to.
func _update_order_rings() -> void:
	if sim == null or rig == null:
		return
	if _select_ring == null:
		_select_ring = _ring(Color(0.45, 1.0, 0.55, 0.9))
		_hover_ring = _ring(Color(1.0, 0.85, 0.3, 0.95))
	var f := selected_ferry
	var on := f != null and is_instance_valid(f)
	_select_ring.visible = on
	_hover_ring.visible = false
	if _ghost and (not on or _ghost_of != f):
		_ghost.queue_free()
		_ghost = null
	if _ghost:
		_ghost.visible = false
	if _path_line:
		_path_line.visible = false
	if not on:
		return
	var r := f.fc.half_length + 6.0
	_select_ring.global_transform = Transform3D(
		Basis().scaled(Vector3(r, 2.0, r)), Vector3(f.global_position.x, 0.4, f.global_position.z)
	)
	if get_viewport().gui_get_hovered_control() != null:
		return
	var mouse := get_viewport().get_mouse_position()
	var pick := _dock_under(mouse)
	var c: Vector3
	var yaw: Basis
	if not pick.is_empty():
		# Where she'd lie on that slip: on its axis, hull centre in from the route's end.
		var term: Terminal = pick[0]
		var txf := term.global_transform
		c = txf * Vector3(term.town.slip_offset(pick[1]), 0.0, Layout.DOCK_U - f.dock_inset())
		yaw = Basis(Vector3.UP, txf.basis.get_euler().y)
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	else:
		# Open water: she sails straight there, so she'd lie along the line from here.
		c = _water_point(mouse)
		if not c.is_finite():
			return
		var d := c - f.global_position
		yaw = (
			Basis(Vector3.UP, atan2(d.x, d.z))
			if Vector2(d.x, d.z).length() > 1.0
			else f.global_basis
		)
	var hr := f.fc.half_length + 6.0
	_hover_ring.global_transform = Transform3D(
		Basis().scaled(Vector3(hr, 2.0, hr)), Vector3(c.x, 0.4, c.z)
	)
	_hover_ring.visible = true
	if _ghost == null:
		_ghost = _make_ghost(f)
		_ghost_of = f
	_ghost.global_transform = Transform3D(yaw.orthonormalized(), Vector3(c.x, 0.0, c.z))
	_ghost.visible = true
	_draw_order_path(f, c)


## A dotted yellow line on the water from the ferry to where the order would put
## her, bowed gently: it leaves along her heading, the way she'd actually turn.
func _draw_order_path(f: Ferry, to: Vector3) -> void:
	if _path_line == null:
		_path_line = MeshInstance3D.new()
		_path_line.mesh = ImmediateMesh.new()
		_path_line.top_level = true
		_path_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.85, 0.3, 0.8)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.render_priority = 10
		_path_line.material_override = mat
		sim.add_child(_path_line)
	var im := _path_line.mesh as ImmediateMesh
	im.clear_surfaces()
	var a := Vector3(f.global_position.x, 0.0, f.global_position.z)
	var b := Vector3(to.x, 0.0, to.z)
	var span := a.distance_to(b)
	if span < 2.0 * (f.fc.half_length + 6.0) + 15.0:  # too close for any dash to show
		_path_line.visible = false
		return
	# Her real way there round the land, re-planned only when the pointer moves to
	# another nav cell or she has come a fair way, and at most a couple of times a
	# second; in between the last plan is reused with its ends pinned to her and to b.
	var key := Vector2i((b / NavGrid.CELL).round().x, (b / NavGrid.CELL).round().z)
	var now := Time.get_ticks_msec()
	var stale := key != _path_key or a.distance_to(_path_from) > 60.0 or _path_of != f
	if stale and now - _path_at >= 450:
		_path_key = key
		_path_from = a
		_path_of = f
		_path_at = now
		var found := sim.marine.nav.find_path(Vector2(a.x, a.z), Vector2(b.x, b.z), true)
		_path_pts = NavGrid.smooth(found, 2) if found.size() >= 2 else PackedVector2Array()
	var pts := PackedVector3Array([Vector3(a.x, 0.45, a.z)])
	if _path_pts.size() > 2 and _path_of == f:
		for i in range(1, _path_pts.size() - 1):
			pts.append(Vector3(_path_pts[i].x, 0.45, _path_pts[i].y))
	pts.append(Vector3(b.x, 0.45, b.z))
	_dash_along(im, pts, f.fc.half_length + 6.0)
	_path_line.visible = true


## Even dashes along polyline `pts`, measured back from its far end so they stay put
## on the water as the near end moves; `clear` metres left bare at each end.
func _dash_along(im: ImmediateMesh, pts: PackedVector3Array, clear: float) -> void:
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		cum.append(cum[i - 1] + pts[i - 1].distance_to(pts[i]))
	var total := cum[cum.size() - 1]
	var dash := 9.0
	var gap := 7.0
	var w := 1.1
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var e := total - clear
	var any := false
	while e - dash > clear:
		var s := e - dash
		# The dash as a short strip through every corner it spans.
		var strip := PackedVector3Array([_at(pts, cum, s)])
		for i in pts.size():
			if cum[i] > s and cum[i] < e:
				strip.append(pts[i])
		strip.append(_at(pts, cum, e))
		for j in strip.size() - 1:
			var p0 := strip[j]
			var p1 := strip[j + 1]
			if p0.distance_squared_to(p1) < 1e-4:
				continue
			var side := (p1 - p0).cross(Vector3.UP).normalized() * w * 0.5
			im.surface_add_vertex(p0 - side)
			im.surface_add_vertex(p0 + side)
			im.surface_add_vertex(p1 + side)
			im.surface_add_vertex(p0 - side)
			im.surface_add_vertex(p1 + side)
			im.surface_add_vertex(p1 - side)
			any = true
		e -= dash + gap
	if not any:  # an empty surface is an error; one degenerate triangle is not
		for k in 3:
			im.surface_add_vertex(pts[0])
	im.surface_end()


static func _at(pts: PackedVector3Array, cum: PackedFloat32Array, d: float) -> Vector3:
	for i in range(1, pts.size()):
		if cum[i] >= d:
			var seg := cum[i] - cum[i - 1]
			return pts[i - 1].lerp(pts[i], (d - cum[i - 1]) / seg if seg > 0.0 else 0.0)
	return pts[pts.size() - 1]


## A see-through copy of the ferry's hull and cabins (her own meshes, not the cars
## aboard), to show where an order would put her.
func _make_ghost(f: Ferry) -> Node3D:
	var g := Node3D.new()
	g.top_level = true
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.9, 0.45, 0.2)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = 10
	var inv := f.global_transform.affine_inverse()
	var stack: Array[Node] = [f]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Vehicle:
			continue
		if n is MeshInstance3D and n.visible and n.mesh:
			var m := MeshInstance3D.new()
			m.mesh = n.mesh
			m.material_override = mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.transform = inv * (n as MeshInstance3D).global_transform
			g.add_child(m)
		stack.append_array(n.get_children())
	sim.add_child(g)
	return g


## Send the selected ferry by hand to `slip` at `town_id` (TID-328).
func _move_selected(town_id: int, slip: int) -> void:
	if selected_ferry and selected_ferry.order_move(town_id, slip):
		_refresh_panels()


## Lay the selected ferry up at a tie-up slip, or bring her back into service.
func _toggle_service() -> void:
	if not selected_ferry:
		return
	if selected_ferry.in_service():
		selected_ferry.request_lay_up()
	else:
		selected_ferry.request_return()


func _set_pace(i: int) -> void:
	if selected_ferry:
		selected_ferry.set_pace(i)
		_refresh_panels()


func _on_captain_chosen(c: Captain) -> void:
	if selected_ferry:
		selected_ferry.assign_captain(c)
		_refresh_panels()


## "As loading allows", or her sailings from her first stop, with any she can't
## make at her pace now (Ferry.late_sailings).
func _timetable_text(f: Ferry) -> String:
	if f.timetable.is_empty():
		return "As loading allows"
	var text := "%d sailing%s from %s" % [f.timetable.size(), "" if f.timetable.size() == 1 else "s", Timetable.text(f.timetable[0])]
	var late := f.late_sailings().count(true)
	if late > 0:
		text += " · %d late at this pace" % late
	var cost := f.daily_cost(f.stops, f.timetable)
	if not cost.is_empty():
		text += " · ~%s a day" % fmt_money(cost.fuel + cost.crew)
	return text



func _invalidate_slip_clashes() -> void:
	_clash_cache.clear()


## A short line when her timetable and another boat's want one slip at once
## (SlipConflicts), checked once a second; "" if they don't.
func _slip_clash_text(f: Ferry) -> String:
	var now := Time.get_ticks_msec()
	var hit: Array = _clash_cache.get(f, [-INF, ""])
	if now - hit[0] < 1000.0:
		return hit[1]
	var text := ""
	var plan := SlipConflicts.plan_of(f)
	if not plan.is_empty() and not plan.times.is_empty():
		text = SlipConflictText.short_text(SlipConflicts.check(f, plan.ids, plan.times, plan.pace))
	_clash_cache[f] = [now, text]
	return text


func _buy_upgrade(terminal: Terminal, u: TerminalUpgrade) -> void:
	if selected_town == null or terminal != sim.terminals.get(selected_town.id):
		return
	if terminal == null or not terminal.buy(u):
		return
	if u.kind == TerminalUpgrade.Kind.LANE:
		rig.focus_on(terminal.lot_point(terminal.extension_offset(), -40), 180.0)
	else:
		rig.focus_on(terminal.to_global(Vector3(selected_town.slip_offset(terminal.refit_slip), 0.0, RefitCrew.WORK_U)), 260.0)
	_refresh_panels()


## Starts building a terminal at the selected town's dock site (Simulation.buy_dock).
func _buy_dock() -> void:
	if selected_town == null or not _offers_dock_sites:
		return
	if sim.buy_dock(selected_town):
		show_toast("NEW TERMINAL", "Building %s's terminal. It opens in %d hours." % [selected_town.name, int(Simulation.DOCK_BUILD_MINUTES / 60.0)], 4.0)
	_refresh_panels()


## Frames the selected town's dock site with the town it would serve.
func _focus_site() -> void:
	var shore := selected_town.shore
	var t := Vector3(selected_town.town_center.x, 0.0, selected_town.town_center.z)
	rig.focus_on(shore.lerp(t, 0.3), clampf(shore.distance_to(t) * 1.7, 520.0, 1600.0))


func _on_info_button() -> void:
	if selected_ferry:
		rig.follow = null if rig.follow == selected_ferry else selected_ferry
	elif selected_vessel:
		rig.follow = null if rig.follow == selected_vessel else selected_vessel
	elif selected_plane:
		rig.follow = null if rig.follow == selected_plane.node else selected_plane.node
	elif selected_town:
		rig.focus_on(selected_town.town_center, 390.0)
	_refresh_panels()


## Refreshed four times a second, so existing labels are reused and only retexted.
func _set_rows(rows: Array) -> void:
	var need := rows.size() * 2
	while _info_grid.get_child_count() > need:
		var c := _info_grid.get_child(_info_grid.get_child_count() - 1)
		_info_grid.remove_child(c)
		c.queue_free()
	while _info_grid.get_child_count() < need:
		var name_l := _label("", 13, MUTED)
		var val := _label("", 13, TEXT, true)
		val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_info_grid.add_child(name_l)
		_info_grid.add_child(val)
	for i in rows.size():
		var caption := _info_grid.get_child(i * 2) as Label
		if caption.text != rows[i][0]:
			caption.text = rows[i][0]
		var value := _info_grid.get_child(i * 2 + 1) as Label
		if value.text != rows[i][1]:
			value.text = rows[i][1]


func _set_row_value(index: int, text: String) -> void:
	(_info_grid.get_child(index * 2 + 1) as Label).text = text


func _refresh_panels() -> void:
	# Cargo ships leave the map.
	if selected_vessel and not is_instance_valid(selected_vessel):
		selected_vessel = null
	# Planes that fly off the map are gone.
	if selected_plane and not is_instance_valid(selected_plane.node):
		selected_plane = null
	var offer_dock := false
	var offer_upgrades := false
	_ferry_panel.visible = selected_ferry != null
	_info_panel.visible = (
		selected_ferry == null
		and (selected_town != null or selected_vessel != null or selected_plane != null)
	)
	_terminal_bar.visible = selected_town != null and sim.terminals.has(selected_town.id)
	if _terminal_bar.visible:
		_info_panel.visible = _port_page != ""
	_info_grid.visible = not _terminal_bar.visible or _port_page == "Details"
	_port_conditions.visible = _terminal_bar.visible and _port_page == "Details"
	_info_button.visible = _info_grid.visible
	_info_title.visible = not _terminal_bar.visible
	_info_sub.visible = not _terminal_bar.visible
	_help.visible = not _terminal_bar.visible
	if selected_ferry:
		var f := selected_ferry
		_ferry_panel.refresh(
			f, rig.follow == f, _timetable_text(f), _slip_clash_text(f), hours_text
		)
		if f.trips != _crossings_seen:
			if _crossings_seen >= 0 and f.last_crossing >= 0.0 and f.last_crossing_captain == f.captain:
				var body := "%d min under Captain %s." % [roundi(f.last_crossing), f.captain.surname()]
				if f.previous_crossing >= 0.0 and f.previous_crossing_captain != f.captain:
					body += "\nThe crossing before took %d min under Captain %s." % [roundi(f.previous_crossing), f.previous_crossing_captain.surname()]
				show_toast("%s DOCKED AT %s" % [f.ferry_name.to_upper(), f.here().town.name.to_upper()], body, 8.0)
			_crossings_seen = f.trips
	elif selected_vessel:
		var v := selected_vessel
		_info_title.text = v.vessel_name.to_upper()
		var rows := [["Status", v.status_text()], ["Speed", "%.1f kn" % Units.knots(v.speed)]]
		if v is Sailboat:
			_info_sub.text = "%s · out of %s" % [v.type_text(), (v as Sailboat).marina_name((v as Sailboat).marina)]
			rows.append(["Passages", str((v as Sailboat).trips)])
		elif v is MotorYacht:
			var y := v as MotorYacht
			_info_sub.text = "%s · out of %s" % [v.type_text(), y.marina_name(y.marina)]
			rows.append(["Outings", str(y.trips)])
		elif v is FishingBoat:
			var f := v as FishingBoat
			_info_sub.text = "%s · out of %s" % [v.type_text(), f.quay_name()]
			rows.append(["Hold", "%d%% full" % roundi(f.fish_hold * 100.0)])
			rows.append(["Trips", str(f.trips)])
		elif v is PilotBoat:
			var pb := v as PilotBoat
			_info_sub.text = "%s · out of %s" % [v.type_text(), pb.wharf_name()]
			rows.append(["Ships met", str(pb.jobs)])
		elif v is Tug:
			var tg := v as Tug
			_info_sub.text = "%s · out of %s" % [v.type_text(), tg.wharf_name()]
			rows.append(["Escorts", str(tg.jobs)])
		else:
			_info_sub.text = "%s · transiting" % v.type_text()
			rows.append(["Distance to go", "%.1f km" % (v.path_left() / 1000.0)])
			if v is CargoShip:
				var cs := v as CargoShip
				rows.append(["Pilot", cs.pilot_text()])
				if cs.needs_escort():
					var esc := cs.escort.vessel_name if is_instance_valid(cs.escort) else ("Escorted" if cs.escorted else "Awaiting a tug")
					rows.append(["Escort", esc])
		_set_rows(rows)
		_info_button.text = "Stop following" if rig.follow == v else "Follow"
	elif selected_plane:
		var c := selected_plane
		_info_title.text = c.tail
		_info_sub.text = (
			"DHC-2 Beaver · floatplane" if selected_plane.water else "Cessna 172 · light aircraft"
		)
		var rows := [["Status", c.status_text()], ["Speed", "%d kn" % roundi(Units.knots(c.speed))]]
		if c.airborne:
			rows.append(["Altitude", "%d ft" % roundi(maxf(c.node.global_position.y, 0.0) * 3.28)])
		_set_rows(rows)
		_info_button.text = "Stop following" if rig.follow == c.node else "Follow"
	elif selected_town:
		var isl := selected_town
		var term: Terminal = sim.terminals.get(isl.id)
		var building := sim.dock_building(isl)
		if not term:
			_info_title.text = isl.name.to_upper()
			_info_sub.text = (
				"Terminal under construction" if building >= 0.0 else "No ferry service yet"
			)
		if _info_grid.visible:
			if _terminal_rows == null or _terminal_rows.term != term:
				_terminal_rows = TerminalInspectorRows.new(
					isl, term, sim, wildlife, _offers_dock_sites
				)
				_terminal_rows.layout_changed.connect(_set_rows)
				_terminal_rows.value_changed.connect(_set_row_value)
			_terminal_rows.refresh()
		if not term and _offers_dock_sites and isl.has_dock and building < 0.0:
			var price := sim.dock_price(isl)
			if price > 0:
				_dock_button.text = "Build terminal · %s" % fmt_money(price)
				_dock_button.disabled = sim.available_cash < price
				offer_dock = true
		_info_button.text = "Center view"
		if term:
			_update_terminal_bar(term)
			if _port_page == "Upgrades":
				_upgrades_box.refresh(term)
				offer_upgrades = true
	_upgrades_box.visible = offer_upgrades
	_dock_button.visible = offer_dock
	if _offers_dock_sites:
		dock_site_selected.emit(selected_town if selected_town and selected_town.has_dock and not selected_town.built else null)


# --- Terminal bar (bottom) ----------------------------------------------------------

func _build_terminal_bar() -> void:
	_terminal_bar = PanelContainer.new()
	_terminal_bar.anchor_left = 0.5
	_terminal_bar.anchor_right = 0.5
	_terminal_bar.anchor_top = 1.0
	_terminal_bar.anchor_bottom = 1.0
	_terminal_bar.offset_left = -430
	_terminal_bar.offset_right = 430
	_terminal_bar.offset_top = -100
	_terminal_bar.offset_bottom = -18
	_terminal_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_terminal_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	_terminal_bar.add_child(row)
	for key in ["terminal", "departure", "capacity"]:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		var a := _label("", 11, MUTED, true)
		var b := _label("", 17, TEXT, true)
		var c := _label("", 13, MUTED)
		v.add_child(a)
		v.add_child(b)
		v.add_child(c)
		if key == "terminal":
			v.custom_minimum_size.x = 210
		row.add_child(v)
		row.add_child(VSeparator.new())
		_tb[key] = [a, b, c]
	for page: String in ["Details", "Upgrades"]:
		var button := Button.new()
		button.text = page
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(96, 44)
		button.pressed.connect(_toggle_port_page.bind(page))
		row.add_child(button)
		_port_tabs[page] = button
	_terminal_bar.visible = false


func _toggle_port_page(page: String) -> void:
	_port_page = "" if _port_page == page else page
	_info_scroll.scroll_vertical = 0
	_refresh_panels()
	_fit_info_panel()


func _tb_set(key: String, a: String, b: String, c: String) -> void:
	var l: Array = _tb[key]
	l[0].text = a
	l[1].text = b
	l[2].text = c


func _update_terminal_bar(term: Terminal) -> void:
	_tb_set("terminal", term.town.name.to_upper() + " TERMINAL",
		"Queue: %d cars · %d walk-ons" % [term.queue_summary().waiting, term.passengers_queued()],
		"Wait: %d min" % roundi(term.avg_wait) if term.has_service() else "No scheduled service")
	var nd := term.next_departure()
	var f: Ferry = nd[1]
	if f:
		var mins: float = nd[0]
		var when := "Boarding now" if f.state == Ferry.State.LOADING and f.here() == term else sim.clock_text(sim.minutes + mins)
		var dest := f.term_b if f.term_a == term else f.term_a
		_tb_set("departure", "NEXT DEPARTURE", when, "%s to %s" % [f.ferry_name, dest.town.name])
	else:
		_tb_set("departure", "NEXT DEPARTURE", "-", "")
	var queue := term.queue_summary()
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
	_tb_set("capacity", "HOLDING CAPACITY", "%d car spaces" % term.capacity(), detail)
	if _port_conditions.visible:
		var tide := sim.tide()
		_port_conditions.text = (
			"%s · %d°C   /   Wind %s %d km/h   /   Tide %s %.1f m"
			% [
				sim.weather.label(),
				sim.temperature(),
				sim.wind_dir,
				sim.wind_speed,
				"rising" if tide.y > 0 else "falling",
				tide.x
			]
		)
	for page: String in _port_tabs:
		_port_tabs[page].set_pressed_no_signal(page == _port_page)


# --- Fleet list ---------------------------------------------------------------------

func _build_finance_panel() -> void:
	_finance_panel = FinancePanel.new()
	root.add_child(_finance_panel)
	_finance_panel.setup(_label)
	_finance_panel.ferry_selected.connect(select_ferry)


func _build_fleet_panel() -> void:
	_fleet_panel = FleetPanel.new()
	root.add_child(_fleet_panel)
	_fleet_panel.setup(_label("FLEET", 13, MUTED, true), sim)
	_fleet_panel.ferry_selected.connect(select_ferry)
	_fleet_panel.buy_requested.connect(_buy_ferry)


## Buys a boat of `size`, and follows her in under tow.
func _buy_ferry(size: int) -> void:
	var f := sim.buy_ferry(size)
	if f == null:
		var reason := sim.purchase_problem(size)
		show_toast("COULDN'T BUY HER", reason if reason != "" else "No safe towing route to the berth.", 5.0)
		return
	var term := f.here()
	select_ferry(f)
	show_toast("%s BOUGHT" % f.ferry_name.to_upper(), "%s for %s. A tug is towing her in to %s, about %s." % [
		f.fc.label, "$" + fmt_int(f.fc.price()), term.town.name, hours_text(f.tow.minutes_left())], 8.0)


func _on_ferry_delivered(f: Ferry) -> void:
	show_toast("%s DELIVERED" % f.ferry_name.to_upper(),
		"She lies laid up at %s. Give her stops with Edit stops to put her in service." % f.here().town.name, 8.0)


func _on_ferry_removed(f: Ferry) -> void:
	if selected_ferry == f or rig.follow == f:
		clear_selection()
	if _fleet_panel.visible:
		_fleet_panel.refresh(sim.ferries)


func _sell_selected() -> void:
	var f := selected_ferry
	if f == null:
		return
	var value := f.resale_value()
	var nm := f.ferry_name
	var share := roundi(value * 100.0 / f.fc.price())
	if sim.sell_ferry(f):
		show_toast("%s SOLD" % nm.to_upper(), "For %s, %d%% of her price new. A tug is coming to tow her away." % ["$" + fmt_int(value), share], 6.0)


# --- Floating running costs ----------------------------------------------------------

## A trip's fuel and wages, floated up off the boat as she docks (a Settings option).
func _on_running_costs(ferry: Ferry, fuel: float, crew: float, trip: bool) -> void:
	if not trip or not GameSettings.flag("floating_costs"):
		return
	var tag := _label("-%s fuel  ·  -%s crew" % [fmt_money(fuel), fmt_money(crew)], 16, FinancePanel.LOSS, true)
	tag.add_theme_color_override("font_outline_color", Color(0.05, 0.07, 0.08, 0.9))
	tag.add_theme_constant_override("outline_size", 6)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tag)
	_cost_tags.append([tag, ferry, 0.0])


func _float_cost_tags(real_dt: float) -> void:
	var cam := rig.camera
	for i in range(_cost_tags.size() - 1, -1, -1):
		var entry: Array = _cost_tags[i]
		var tag: Label = entry[0]
		var ferry: Ferry = entry[1]
		entry[2] += real_dt
		var age: float = entry[2]
		if age > COST_TAG_SECONDS or not is_instance_valid(ferry):
			tag.queue_free()
			_cost_tags.remove_at(i)
			continue
		var above := ferry.global_position + Vector3(0.0, 24.0, 0.0)
		tag.visible = not cam.is_position_behind(above)
		tag.position = cam.unproject_position(above) - Vector2(tag.size.x * 0.5, tag.size.y + age * 22.0)
		tag.modulate.a = clampf((COST_TAG_SECONDS - age) / 0.8, 0.0, 1.0)


# --- Wildlife ----------------------------------------------------------------------

func _build_wildlife_panel() -> void:
	_wild_panel = PanelContainer.new()
	_wild_panel.position = Vector2(132, 112)
	_wild_panel.custom_minimum_size = Vector2(340, 0)
	root.add_child(_wild_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_wild_panel.add_child(v)
	v.add_child(_label("RECENT SIGHTINGS", 13, MUTED, true))
	_wild_empty = _label("Nothing yet. Pods turn up once a day.", 13, MUTED)
	v.add_child(_wild_empty)
	_wild_list = VBoxContainer.new()
	_wild_list.add_theme_constant_override("separation", 2)
	v.add_child(_wild_list)
	v.add_child(HSeparator.new())
	v.add_child(_label("WILDLIFE DRAW", 13, MUTED, true))
	_wild_islands = _label("", 13)
	v.add_child(_wild_islands)
	_wild_panel.visible = false


## Newest first: live visits marked, who saw them, and whether they were photographed.
func _rebuild_wildlife() -> void:
	var shown: Array[Wildlife.Visit] = []
	for i in range(wildlife.visits.size() - 1, -1, -1):
		shown.append(wildlife.visits[i])
		if shown.size() >= 6:
			break
	_wild_empty.visible = shown.is_empty()
	if _wild_list.get_child_count() != shown.size():
		for c in _wild_list.get_children():
			_wild_list.remove_child(c)
			c.queue_free()
		for i in shown.size():
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.add_theme_font_size_override("font_size", 13)
			b.pressed.connect(_on_wild_row.bind(i))
			_wild_list.add_child(b)
	for i in shown.size():
		var v := shown[i]
		var b := _wild_list.get_child(i) as Button
		var when := "Day %d, %s" % [v.day, sim.clock_text(v.start)]
		var seen := "not seen yet" if v.active() else "nobody saw them"
		if not v.credited.is_empty():
			var names := PackedStringArray()
			for isl in v.credited:
				names.append(isl.name)
			seen = "seen from " + ", ".join(names)
		b.text = "%s%s · %s%s\n%s · %s" % ["• " if v.active() else "", v.title(), v.target.name,
			"  · photo" if v.photographed else "", when, seen]
		b.add_theme_color_override("font_color", WILD if v.active() else TEXT)
		b.set_meta("visit", v)
	var lines := PackedStringArray()
	var ranked: Array = []
	for isl in map.islands:
		if wildlife.reputation(isl) > 0.05:
			ranked.append(isl)
	ranked.sort_custom(func(a, b): return wildlife.reputation(a) > wildlife.reputation(b))
	for isl: MapData.Island in ranked.slice(0, 5):
		lines.append("%s   %s" % [isl.name, wildlife_draw_text(wildlife, isl)])
	_wild_islands.text = "\n".join(lines) if not lines.is_empty() else "No island has had a sighting this season."


func _on_wild_row(i: int) -> void:
	var b := _wild_list.get_child(i)
	if not b.has_meta("visit"):
		return
	var v: Wildlife.Visit = b.get_meta("visit")
	if v.active():
		follow_visit(v)
	else:
		select_island(v.target, true)


## Points the camera at a visit's group and keeps it there.
func follow_visit(v: Wildlife.Visit) -> void:
	clear_selection()
	if is_instance_valid(v.marker):
		rig.target_pos = Vector3(v.pos.x, 0.0, v.pos.z)
		rig.follow = v.marker
		if rig.target_dist > 180.0:
			rig.target_dist = 120.0


func _group_word(v: Wildlife.Visit) -> String:
	match v.species.behavior:
		Wildlife.Behavior.HAUL_OUT:
			return "group"
		Wildlife.Behavior.PERCH:
			return "pair" if v.members.size() == 2 else "bird"
	return "pod"


static func wildlife_draw_text(wildlife: Wildlife, isl: MapData.Island) -> String:
	var r := wildlife.standing(isl)
	if r == null or r.value < 0.05:
		return "-"
	return "+%.1f · %s" % [r.value, r.last_species]


## Only the rarer visitors (Species.callout) are announced; the rest just show up in
## the sightings list.
func _on_visit_started(v: Wildlife.Visit) -> void:
	if _wild_panel.visible:
		_rebuild_wildlife()
	if not v.species.callout:
		return
	var what := "A %s of %d is heading for %s." % [_group_word(v), v.members.size(), v.target.name]
	if v.members.size() == 1:
		what = "One is heading for %s." % v.target.name
	if v.site:
		var where := "the marina" if v.site.kind == MapData.HaulOut.Kind.DOCK else "the " + v.site.kind_name()
		what = "A %s of %d is coming in to haul out on %s at %s." % [_group_word(v), v.members.size(), where, v.target.name]
	show_toast("%s REPORTED" % v.species.plural.to_upper(),
		what + " Seen from a dock or a ferry in daylight, it draws tourists. Click one for a photo bonus.", 8.0)


func _on_sighted(v: Wildlife.Visit, isl: MapData.Island, seen_from: String) -> void:
	if not v.species.callout:
		return
	show_toast("%s SIGHTING · %s" % [v.species.name.to_upper(), isl.name.to_upper()],
		"Spotted from %s. Wildlife draw at %s is now +%.1f." % [seen_from, isl.name, wildlife.reputation(isl)])


func _on_photographed(v: Wildlife.Visit) -> void:
	var where := "every island that sees this %s" % _group_word(v)
	if not v.credited.is_empty():
		var names := PackedStringArray()
		for isl in v.credited:
			names.append(isl.name)
		where = ", ".join(names) + " and any island that sees it later"
	show_toast("PHOTOGRAPHED!", "+%d%% wildlife draw from this %s for %s." % [
		roundi(Wildlife.PHOTO_BONUS * 100.0), _group_word(v), where])


# --- Toast --------------------------------------------------------------------------

func _build_toast() -> void:
	_toast = PanelContainer.new()
	# A finger meant for the panel under it goes through.
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_child(v)
	_toast_title = _label("", 15, TEXT, true)
	_toast_body = _label("", 13, MUTED)
	_toast_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_body.custom_minimum_size.x = 300
	v.add_child(_toast_title)
	v.add_child(_toast_body)
	_toast.visible = false


func show_toast(title: String, body: String, seconds := 6.0) -> void:
	_toast_title.text = title
	_toast_body.text = body
	_toast.visible = true
	_toast_time = seconds


## Bottom right above the minimap, stepped left past any open panel it would cover.
func _place_toast() -> void:
	var usable := _usable_rect()
	var sz := _toast.get_combined_minimum_size()
	_toast.size = sz
	var pos := Vector2(usable.end.x - sz.x, root.size.y - 262.0 - sz.y)
	var panels: Array[Control] = [
		_top_bar,
		sidebar,
		_info_panel,
		_ferry_panel,
		_fleet_panel,
		_finance_panel,
		_wild_panel,
		_terminal_bar,
		_minimap_panel,
		map_controls
	]
	for _pass in panels.size():
		var moved := false
		for panel in panels:
			var r := panel.get_rect().grow(10.0)
			if panel.visible and r.intersects(Rect2(pos, sz)):
				pos.x = r.position.x - sz.x
				moved = true
		if not moved:
			break
	pos.x = maxf(pos.x, usable.position.x)
	_toast.position = pos


# --- Map controls (screen edge) ----------------------------------------------------

func _build_map_controls() -> void:
	map_controls = MapControls.new()
	map_controls.add_theme_stylebox_override("panel", _panel_style(PANEL_BG, 10, 4, 4))
	root.add_child(map_controls)
	map_controls.setup(sim, _session.day_cycle, font)
	map_controls.weather_toggled.connect(_on_weather_toggled)
	map_controls.pin_save_failed.connect(func(err: Error) -> void:
		show_toast("WEATHER PIN", "Couldn’t save the pin (%s). Try again." % error_string(err)))


## Hides the cloud deck and its shadows. The weather itself carries on.
func _on_weather_toggled(shown: bool) -> void:
	_session.clouds.set_shown(shown)
	show_toast("WEATHER", "Map weather shown." if shown else "Map weather hidden. Conditions keep changing.", 2.5)


## The inspector and the minimap share the right edge: the inspector stops a gap
## above the minimap and scrolls the rest, so neither covers the other.
func _fit_info_panel() -> void:
	var bottom := (
		_minimap_panel.get_rect().position.y - 10.0
		if _minimap_panel.visible
		else _usable_rect().end.y
	)
	if _ferry_panel.visible:
		var f_frame := _ferry_panel.get_theme_stylebox("panel").get_minimum_size().y
		var f_room := maxf(220.0, bottom - _ferry_panel.position.y - f_frame)
		_ferry_panel.fit_height(f_room)
		_ferry_panel.size.y = 0.0
	if not _info_panel.visible:
		return
	if _terminal_bar.visible:
		# Both views share the same bottom edge. Leave the harbor visible above them.
		var bar := _terminal_bar.get_rect()
		var height := minf(root.size.y * 0.31, 290.0)
		if _info_panel.anchor_right != 0.0:
			_info_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		_info_scroll.custom_minimum_size.y = (
			height - _info_panel.get_theme_stylebox("panel").get_minimum_size().y
		)
		_info_panel.size = Vector2(bar.size.x, height)
		var y := bar.position.y - height - 4.0
		if y < _usable_rect(true).position.y:
			y = bar.end.y + 4.0
		_info_panel.position = Vector2(bar.position.x, y)
		return
	if _info_panel.anchor_right != 1.0:
		_info_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_info_panel.offset_left = -300
		_info_panel.offset_right = -20
		_info_panel.offset_top = 16
	var content := _info_scroll.get_child(0) as Control
	var frame := _info_panel.get_theme_stylebox("panel").get_minimum_size().y
	var room := maxf(120.0, bottom - _info_panel.position.y - frame)
	var height := minf(content.get_combined_minimum_size().y, room)
	if not is_equal_approx(_info_scroll.custom_minimum_size.y, height):
		_info_scroll.custom_minimum_size.y = height
		_info_panel.size.y = 0.0


## Keeps the group inside the screen's safe area and clear of whichever panels are
## open, so it stays reachable beside the inspector.
func _place_map_controls() -> void:
	var obstacles: Array[Rect2] = []
	for panel: Control in [
		_top_bar,
		sidebar,
		_info_panel,
		_ferry_panel,
		_fleet_panel,
		_wild_panel,
		_terminal_bar,
		_minimap_panel
	]:
		if panel.visible:
			obstacles.append(panel.get_rect())
	map_controls.place(_usable_rect(true), obstacles)


## The canvas inside the HUD's usual margins and, on a device, the display's safe area.
func _usable_rect(flush_to_edge := false) -> Rect2:
	var usable := Rect2(Vector2.ZERO, root.size)
	if not flush_to_edge:
		usable = usable.grow_individual(-20, -16, -20, -16)
	if not OS.has_feature("mobile"):
		return usable
	var window := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if window.x <= 0.0 or window.y <= 0.0 or not safe.has_area():
		return usable
	var to_canvas := root.size / window
	var inset := Rect2(safe.position * to_canvas, safe.size * to_canvas).intersection(usable)
	return inset if inset.size.x > 200.0 and inset.size.y > 200.0 else usable


# --- Minimap ------------------------------------------------------------------------

func _build_minimap(env: Environment) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(440, 440)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = map.half_size * 2.0
	cam.near = 3.0
	cam.far = 3000.0
	cam.position = Vector3(0, 1200, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	cam.cull_mask = 1 # skip the visible cloud layer
	var mini_env := env.duplicate() as Environment
	mini_env.fog_enabled = false
	mini_env.ssao_enabled = false
	mini_env.volumetric_fog_enabled = false
	# Rendered once, so give it flat daylight regardless of the time of day it starts at.
	mini_env.ambient_light_color = Color(0.85, 0.9, 1.0)
	mini_env.ambient_light_energy = 1.0
	mini_env.tonemap_exposure = 1.0
	cam.environment = mini_env
	vp.add_child(cam)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(PANEL_BG, 10, 6, 6))
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -242
	panel.offset_top = -242
	panel.offset_right = -20
	panel.offset_bottom = -20
	root.add_child(panel)
	_minimap_panel = panel
	_minimap_rect = TextureRect.new()
	_minimap_rect.texture = vp.get_texture()
	_minimap_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_minimap_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_minimap_rect.custom_minimum_size = Vector2(210, 210)
	_minimap_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_minimap_rect.gui_input.connect(_on_minimap_input)
	panel.add_child(_minimap_rect)
	_minimap_overlay = Control.new()
	_minimap_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_minimap_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_overlay.draw.connect(_draw_minimap)
	_minimap_rect.add_child(_minimap_overlay)
	_minimap_markers = Control.new()
	_minimap_markers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_minimap_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap_markers.draw.connect(_draw_minimap_markers)
	_minimap_overlay.add_child(_minimap_markers)


func _to_minimap(p: Vector3) -> Vector2:
	var hs := map.half_size
	var sz := _minimap_overlay.size
	return Vector2((p.x + hs) / (2.0 * hs) * sz.x, (p.z + hs) / (2.0 * hs) * sz.y)


func _draw_minimap() -> void:
	var o := _minimap_overlay
	var vr := get_viewport().get_visible_rect().size
	var pts := PackedVector2Array()
	for c: Vector2 in [Vector2.ZERO, Vector2(vr.x, 0), vr, Vector2(0, vr.y)]:
		var g: Variant = rig.ground_at(c)
		if g == null:
			pts.clear()
			break
		pts.append(_to_minimap(g).clamp(Vector2.ZERO, o.size))
	if pts.size() == 4:
		pts.append(pts[0])
		o.draw_polyline(pts, Color(1, 1, 1, 0.9), 1.5)
	o.draw_circle(_to_minimap(rig.position), 2.5, Color(1, 1, 1, 0.9))


func _draw_minimap_markers() -> void:
	var o := _minimap_markers
	for v in sim.marine.vessels:
		if v is Ferry:
			continue
		# Small craft lying at a berth or at anchor are left off.
		var small := v.spec != null and v.spec.half_length < 10.5
		if small and not v.wants_to_move() and v != selected_vessel:
			continue
		var at := _to_minimap(v.global_position)
		# Ships entering or leaving the map sail beyond its edge.
		if not Rect2(Vector2.ZERO, o.size).has_point(at):
			continue
		var vc := ACCENT if v == selected_vessel else (Color(0.85, 0.9, 0.95, 0.8) if small else Color(0.95, 0.6, 0.35))
		var r := 1.5 if small else (2.2 if v.spec and v.spec.half_length < 36.0 else 3.0)
		o.draw_circle(at, r, vc)
	for f in sim.ferries:
		var col := ACCENT if f == selected_ferry else Color(1, 1, 1)
		o.draw_circle(_to_minimap(f.global_position), 3.5, Color(0, 0, 0, 0.5))
		o.draw_circle(_to_minimap(f.global_position), 2.5, col)
	for v in wildlife.active_visits():
		var at := _to_minimap(v.pos)
		o.draw_circle(at, 4.0, Color(0.05, 0.06, 0.07, 0.9))
		o.draw_arc(at, 5.5, 0, TAU, 16, WILD, 1.5)
	if selected_town:
		o.draw_arc(_to_minimap(selected_town.town_center), 9.0, 0, TAU, 24, ACCENT, 1.5)


func _on_minimap_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position / _minimap_rect.size
		var hs := map.half_size
		rig.focus_on(Vector3(p.x * 2.0 * hs - hs, 0, p.y * 2.0 * hs - hs))


# --- Per frame ----------------------------------------------------------------------

func _process(delta: float) -> void:
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	_update_order_rings()
	_update_labels()
	_minimap_overlay.queue_redraw()
	if route_overlay:
		route_overlay.visible = MapControls.shows("routes")
	if area_overlay:
		area_overlay.visible = MapControls.shows("areas")
	_layout_editor.place(_usable_rect(true))
	_fit_info_panel()
	if map_controls.visible and not _layout_editor.positions.has("weather"):
		_place_map_controls()

	var real_dt := delta / maxf(Engine.time_scale, 0.001) if Engine.time_scale > 0.0 else 1.0 / 60.0
	# The camera footprint follows every frame. Fleet dots cross the regional chart slowly.
	_marker_refresh -= real_dt
	if _marker_refresh <= 0.0:
		_marker_refresh = 0.1
		_minimap_markers.queue_redraw()
	if _toast.visible:
		_place_toast()
		_toast_time -= real_dt
		if _toast_time <= 0.0:
			_toast.visible = false

	_float_cost_tags(real_dt)

	var h := sim.hour()
	if _last_hour >= 0.0:
		if _last_hour < 6.5 and h >= 6.5:
			show_toast("MORNING RUSH", "Peak demand on most routes runs from 6:30 to 8:00 AM.")
		elif _last_hour < 16.5 and h >= 16.5:
			show_toast("EVENING COMMUTE", "Expect long queues heading home until about 6:30 PM.")
	_last_hour = h

	_refresh -= real_dt
	if _refresh > 0.0:
		return
	_refresh = 0.25
	_stat["cash"].text = fmt_money(sim.available_cash)
	_stat["cash"].add_theme_color_override("font_color", FinancePanel.LOSS if sim.available_cash < 0.0 else TEXT)
	_stat["revenue"].text = fmt_money(sim.revenue_today)
	_stat["vessels"].text = str(sim.ferries.size())
	_stat["routes"].text = str(map.routes.filter(func(r): return r.in_service).size())
	_stat["sat"].text = "%d%%" % roundi(sim.satisfaction())
	if _queue_total_dirty:
		_stat["queue"].text = fmt_int(sim.total_queued())
		_queue_total_dirty = false
	_stat["date"].text = sim.date_text()
	_stat["time"].text = sim.clock_text()
	_refresh_panels()
	if _fleet_panel.visible:
		_fleet_panel.refresh(sim.ferries)
	if _wild_panel.visible:
		_rebuild_wildlife()
	if _finance_panel.visible:
		_finance_panel.refresh(sim)


## "12 h" or "3 h 20 min" of game time.
static func hours_text(minutes: float) -> String:
	var m := ceili(minutes)
	if m < 60:
		return "%d min" % m
	return "%d h" % (m / 60) if m % 60 == 0 else "%d h %d min" % [m / 60, m % 60]
