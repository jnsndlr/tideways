class_name GameSettings
## Player settings, saved to user://settings.cfg. Static so any script (and the
## command-line tools, which compile before autoloads exist) can reach them.
##
## Volumes are linear 0..1 per audio bus. The buses below Master are made here on
## first use, all feeding Master.

const PATH := "user://settings.cfg"
## Bus name -> default volume.
const VOLUMES := {"Master": 0.8, "Music": 0.7, "Radio": 0.8, "Effects": 0.7, "Ambience": 0.7}

## On/off options under [display].
const FLAGS := {
	"floating_costs": false,
	"show_routes": true,
	"show_names": true,
	"show_areas": true,
	"weather_pinned": true
}

static var _cfg: ConfigFile
static var _path := PATH


## Loads the saved settings and applies them, once.
static func ensure() -> void:
	if _cfg:
		return
	_cfg = ConfigFile.new()
	_cfg.load(_path)  # A missing file just leaves the defaults.
	for bus: String in VOLUMES:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")
	for bus: String in VOLUMES:
		_apply(bus)


static func volume(bus: String) -> float:
	ensure()
	var stored: Variant = _cfg.get_value("audio", bus.to_lower(), VOLUMES[bus])
	if (stored is float or stored is int) and is_finite(float(stored)):
		return clampf(float(stored), 0.0, 1.0)
	return VOLUMES[bus]


static func set_volume(bus: String, v: float) -> Error:
	var err := _save("audio", bus.to_lower(), clampf(v, 0.0, 1.0))
	if err == OK:
		_apply(bus)
	return err


static func flag(key: String) -> bool:
	ensure()
	var stored: Variant = _cfg.get_value("display", key, FLAGS[key])
	return stored if stored is bool else FLAGS[key]


static func set_flag(key: String, on: bool) -> Error:
	return _save("display", key, on)


static func hud_positions() -> Dictionary:
	ensure()
	var stored: Variant = _cfg.get_value("display", "hud_positions", {})
	return stored.duplicate() if stored is Dictionary else {}


static func save_hud_positions(positions: Dictionary) -> Error:
	return _save("display", "hud_positions", positions.duplicate())


static func _save(section: String, key: String, value: Variant) -> Error:
	ensure()
	var old: Variant = _cfg.get_value(section, key) if _cfg.has_section_key(section, key) else null
	_cfg.set_value(section, key, value)
	var err := SavedText.replace(_path, _cfg.encode_to_text())
	if err != OK:
		_cfg.set_value(section, key, old)
	return err


static func _apply(bus: String) -> void:
	var i := AudioServer.get_bus_index(bus)
	var v := volume(bus)
	AudioServer.set_bus_volume_linear(i, v)
	var muted := v <= 0.001
	if bus == "Master":
		muted = (
			muted
			or Scenes.launch_options.mute_development_audio(
				OS.is_debug_build(), OS.has_feature("tideways_playtest")
			)
		)
	AudioServer.set_bus_mute(i, muted)
