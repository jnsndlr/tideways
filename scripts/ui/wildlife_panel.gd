class_name WildlifePanel
extends PanelContainer
## Sighting history, island wildlife draw, and notifications for wildlife visits.

signal visit_selected(visit: Wildlife.Visit)
signal island_selected(island: MapData.Island)
signal toast_requested(title: String, body: String, duration: float)

var sim: Simulation
var map: MapData
var wildlife: Wildlife
var _wild_list: VBoxContainer
var _wild_islands: Label
var _wild_empty: Label


func setup(simulation: Simulation, region: MapData, make_label: Callable) -> void:
	sim = simulation
	wildlife = sim.wildlife
	map = region
	wildlife.visit_started.connect(_on_visit_started)
	wildlife.sighted.connect(_on_sighted)
	wildlife.photographed.connect(_on_photographed)
	position = Vector2(132, 112)
	custom_minimum_size = Vector2(340, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	add_child(v)
	v.add_child(make_label.call("RECENT SIGHTINGS", 13, HudStyle.MUTED, true))
	_wild_empty = make_label.call("Nothing yet. Pods turn up once a day.", 13, HudStyle.MUTED)
	v.add_child(_wild_empty)
	_wild_list = VBoxContainer.new()
	_wild_list.name = "SightingRows"
	_wild_list.add_theme_constant_override("separation", 2)
	v.add_child(_wild_list)
	v.add_child(HSeparator.new())
	v.add_child(make_label.call("WILDLIFE DRAW", 13, HudStyle.MUTED, true))
	_wild_islands = make_label.call("", 13)
	v.add_child(_wild_islands)
	visible = false


## Newest first: live visits marked, who saw them, and whether they were photographed.
func refresh() -> void:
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
		b.text = (
			"%s%s · %s%s\n%s · %s"
			% [
				"• " if v.active() else "",
				v.title(),
				v.target.name,
				"  · photo" if v.photographed else "",
				when,
				seen
			]
		)
		b.add_theme_color_override("font_color", HudStyle.WILD if v.active() else HudStyle.TEXT)
		b.set_meta("visit", v)
	var lines := PackedStringArray()
	var ranked: Array = []
	for isl in map.islands:
		if wildlife.reputation(isl) > 0.05:
			ranked.append(isl)
	ranked.sort_custom(func(a, b): return wildlife.reputation(a) > wildlife.reputation(b))
	for isl: MapData.Island in ranked.slice(0, 5):
		lines.append("%s   %s" % [isl.name, HudStyle.wildlife_draw_text(wildlife, isl)])
	_wild_islands.text = (
		"\n".join(lines) if not lines.is_empty() else "No island has had a sighting this season."
	)


func _on_wild_row(i: int) -> void:
	var b := _wild_list.get_child(i)
	if not b.has_meta("visit"):
		return
	var v: Wildlife.Visit = b.get_meta("visit")
	if v.active():
		visit_selected.emit(v)
	else:
		island_selected.emit(v.target)


static func group_word(v: Wildlife.Visit) -> String:
	match v.species.behavior:
		Wildlife.Behavior.HAUL_OUT:
			return "group"
		Wildlife.Behavior.PERCH:
			return "pair" if v.members.size() == 2 else "bird"
	return "pod"


## Only the rarer visitors (Species.callout) are announced; the rest just show up in
## the sightings list.
func _on_visit_started(v: Wildlife.Visit) -> void:
	if visible:
		refresh()
	if not v.species.callout:
		return
	var what := "A %s of %d is heading for %s." % [group_word(v), v.members.size(), v.target.name]
	if v.members.size() == 1:
		what = "One is heading for %s." % v.target.name
	if v.site:
		var where := (
			"the marina"
			if v.site.kind == MapData.HaulOut.Kind.DOCK
			else "the " + v.site.kind_name()
		)
		what = (
			"A %s of %d is coming in to haul out on %s at %s."
			% [group_word(v), v.members.size(), where, v.target.name]
		)
	(
		toast_requested
		. emit(
			"%s REPORTED" % v.species.plural.to_upper(),
			(
				what
				+ " Seen from a dock or a ferry in daylight, it draws tourists. Click one for a photo bonus."
			),
			8.0
		)
	)


func _on_sighted(v: Wildlife.Visit, isl: MapData.Island, seen_from: String) -> void:
	if not v.species.callout:
		return
	toast_requested.emit(
		"%s SIGHTING · %s" % [v.species.name.to_upper(), isl.name.to_upper()],
		(
			"Spotted from %s. Wildlife draw at %s is now +%.1f."
			% [seen_from, isl.name, wildlife.reputation(isl)]
		),
		6.0
	)


func _on_photographed(v: Wildlife.Visit) -> void:
	var where := "every island that sees this %s" % group_word(v)
	if not v.credited.is_empty():
		var names := PackedStringArray()
		for isl in v.credited:
			names.append(isl.name)
		where = ", ".join(names) + " and any island that sees it later"
	toast_requested.emit(
		"PHOTOGRAPHED!",
		(
			"+%d%% wildlife draw from this %s for %s."
			% [roundi(Wildlife.PHOTO_BONUS * 100.0), group_word(v), where]
		),
		6.0
	)
