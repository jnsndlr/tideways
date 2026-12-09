class_name HudStyle
extends RefCounted
## Shared panel colors and display text for the HUD and its panels.

const DESKTOP_HELP := (
	"Drag: pan · Right-drag / Q E: rotate & tilt · Wheel / pinch: zoom · "
	+ "Click: select (or photograph wildlife)\n"
	+ "Space: pause · 1-4: speed · 5: 4x · Tab: next ferry · Esc: deselect · "
	+ "G: new map · [ ]: time of day · T: follow clock · V: weather"
)
const TOUCH_HELP := (
	"Drag: pan · Two fingers: pinch to zoom, twist to rotate · "
	+ "Three fingers up/down: tilt · Tap: select"
)

const PANEL_BG := Color(0.07, 0.11, 0.13, 0.9)
const TEXT := Color(0.9, 0.94, 0.95)
const MUTED := Color(0.58, 0.66, 0.68)
const WILD := Color(0.98, 0.78, 0.42)
const ACCENT := Color(0.47, 0.86, 0.6)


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


## "12 h" or "3 h 20 min" of game time.
static func hours_text(minutes: float) -> String:
	var m := ceili(minutes)
	if m < 60:
		return "%d min" % m
	return "%d h" % (m / 60) if m % 60 == 0 else "%d h %d min" % [m / 60, m % 60]


static func wildlife_draw_text(wildlife: Wildlife, isl: MapData.Island) -> String:
	var r := wildlife.standing(isl)
	if r == null or r.value < 0.05:
		return "-"
	return "+%.1f · %s" % [r.value, r.last_species]
