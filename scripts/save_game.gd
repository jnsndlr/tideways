class_name SaveGame
## The player's single slot. Unversioned files retain their original date-only replay.

const PATH := "user://quicksave.json"
const VERSION := 2
const INVALID := "Couldn’t load this company. Its save file has been kept."
static var _path := PATH


var _opening_service := {}


## Remember the initial service so a paid sale can be distinguished from a missing hull.
func remember_region(sim: Simulation) -> void:
	_opening_service = _fleet_service(sim)


static func _fleet_service(sim: Simulation) -> Dictionary:
	var service := {}
	for ferry in sim.ferries:
		if not ferry.purchased:
			service[ferry.fleet_key] = [
				ferry.route.key, ferry.fc.size, ferry.itinerary.service_stops().duplicate()
			]
	return service


func _accounts_for_opening_fleet(sim: Simulation, snapshot: Dictionary) -> bool:
	var remaining := _opening_service.duplicate()
	for key in sim.fleet_market.sold_opening:
		if not remaining.has(key) or remaining[key][1] != sim.fleet_market.sold_opening[key]:
			return false
		remaining.erase(key)
	var current := _fleet_service(sim)
	if current.size() != remaining.size():
		return false
	for key in current:
		if not remaining.has(key) or current[key][1] != remaining[key][1]:
			return false
		if current[key] != remaining[key] and not snapshot.voyages[key].has("circuit"):
			return false
	return true


func save_company(sim: Simulation, scenario: String, company: String, unlimited: bool) -> Error:
	var snapshot := CompanySnapshot.capture(sim)
	if snapshot.is_empty() or not _accounts_for_opening_fleet(sim, snapshot):
		return ERR_UNAVAILABLE
	var data := {
		"version": VERSION,
		"region": "generated" if scenario.is_empty() else "authored",
		"scenario": scenario,
		"company": company,
		"unlimited": unlimited,
		"day": sim.day,
		"minutes": sim.minutes,
		"snapshot": snapshot,
		"mission_start": sim.scenario.mission.start_day if sim.scenario.mission else -1,
		"saved_at": Time.get_datetime_string_from_system(false, true),
	}
	if not _valid(data):
		return ERR_INVALID_DATA
	return CompanySaveSlot.new(_path).replace(JSON.stringify(data, "", true, true))


static func read() -> Dictionary:
	return read_at(_path)


static func read_at(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return {}
	return decode_bytes(file.get_buffer(file.get_length()))


static func decode_bytes(bytes: PackedByteArray) -> Dictionary:
	# A raw NUL truncates the engine's UTF-8 conversion. An invalid sequence can
	# become a replacement character inside otherwise valid company JSON.
	if bytes.has(0):
		return {}
	if bytes.size() >= 3 and bytes[0] == 0xef and bytes[1] == 0xbb and bytes[2] == 0xbf:
		bytes = bytes.slice(3)
	var contents := bytes.get_string_from_utf8()
	if contents.to_utf8_buffer() != bytes:
		return {}
	return decode(contents)


static func decode(contents: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(contents) != OK or not json.data is Dictionary:
		return {}
	var data: Dictionary = json.data
	if not _valid(data):
		return {}
	if not data.has("version"):
		# Original saves carry the authored region and date only. Migrate in
		# memory so Continue can still preserve the exact historical file.
		data.region = "authored"
		data.company = data.get("company", "")
	return data


static func _valid(data: Dictionary) -> bool:
	var path = data.get("scenario")
	var day = data.get("day")
	var minutes = data.get("minutes")
	if not (
		path is String
		and data.get("company", "") is String
		and data.get("unlimited") is bool
		and _integer(day)
		and day >= 1
		and day <= CompanyClockSnapshot.MAX_JSON_INTEGER
		and (minutes is int or minutes is float)
		and minutes >= 0
		and minutes < 1440
	):
		return false
	var authored: bool = (
		path.get_base_dir() == "res://maps"
		and path.get_extension() == "json"
		and FileAccess.file_exists(path)
	)
	if not data.has("version"):
		return authored and not data.has("region") and not data.has("snapshot")
	if data.version != VERSION or not CompanySnapshot.supports(data.get("snapshot")):
		return false
	var snapshot: Dictionary = data.snapshot
	var seed_text = snapshot.network.get("seed")
	if (
		not seed_text is String
		or not seed_text.is_valid_int()
		or str(seed_text.to_int()) != seed_text
	):
		return false
	return (
		(
			(data.get("region") == "authored" and authored)
			or (data.get("region") == "generated" and path == "" and not data.unlimited)
		)
		and snapshot.clock.get("day") == day
		and snapshot.clock.get("minutes") == minutes
		and _integer(data.get("mission_start"))
		and data.mission_start >= -1
		and data.mission_start <= day
	)


static func _integer(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value) and floor(value) == value
