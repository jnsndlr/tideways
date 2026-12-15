extends RefCounted
## Shared scenarios for movement inventory and full trailer sweeps.
const LAYOUTS: Array[String] = [
	"123",
	"opening",
	"full-network",
	"lane_sharing",
	"shared_slip",
	"slip_move",
	"tie_up_pier",
	"two_boats",
	"mission_sandbox",
	"mission_trial",
	"7",
	"42",
	"32395",
	"4242",
	"777",
	"121"
]


static func region(label: String, generator: MapGenerator) -> MapData:
	if label.is_valid_int():
		seed(int(label))
		return generator.generate(int(label))
	var sc := scenario(label)
	var plan := sc.region_plan() if sc else null
	generator.route_cache_path = "res://maps/routes/main_story-%s.json" % label
	generator.town_lots_cache_path = "user://plaza-audit-%s.bin" % label
	return generator.generate_from(MapLayout.load_file(MapLayout.MAIN_STORY), plan)


static func scenario(label: String) -> Scenario:
	if label.is_valid_int() or label == "full-network":
		return null
	return Scenario.load_file("res://maps/%s.json" % label)
