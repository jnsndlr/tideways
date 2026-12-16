extends "res://tools/road_grade_probe.gd"
## Controlled coverage for authored approaches with no inbound traffic.
## Reuse the single-site tyre probe without adding passengers or opening ports.


func _initialize() -> void:
	if OS.get_cmdline_user_args() != PackedStringArray(["--opening"]):
		push_error("Use --opening alone for the default authored roads")
		quit(1)
		return
	super()


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 5:
		return false
	var sampled := 0
	for line in FileAccess.get_file_as_string("res://tests/fixtures/road_layouts.txt").split("\n"):
		if not line.begins_with("buried|opening|") or not "|default|in|" in line:
			continue
		if not _probe_site(line):
			push_error("Incomplete approach coverage for " + line)
			quit(1)
			return true
		sampled += 1
	if not sampled:
		push_error("No authored terrain sites found")
	quit(int(sampled == 0))
	return true


func _probe_site(line: String) -> bool:
	buried_site = line.get_slice("|", 5)
	label = ""
	if not _select_site():
		return false
	layers = Layers.new()
	visible_ground = Surface.new()
	_index_roads()
	for town in main.map.towns:
		if town.name != label.get_slice("|", 1):
			continue
		var arrivals: Array[PackedVector3Array] = []
		var exits: Array[PackedVector3Array] = []
		preload("res://scripts/sim/terminal_drives.gd").new().rebuild(town, arrivals, exits)
		var paths := flagged_paths(arrivals, line.get_slice("|", 6))
		return not paths.is_empty() and _drive(paths, "in")
	return false


static func flagged_paths(
	arrivals: Array[PackedVector3Array], indices: String
) -> Array[PackedVector3Array]:
	var paths: Array[PackedVector3Array] = []
	var seen_indices := {}
	for token in indices.split(","):
		var index := token.to_int()
		if str(index) != token or index < 0 or index >= arrivals.size() or seen_indices.has(index):
			return []
		seen_indices[index] = true
		paths.append(arrivals[index])
	return paths
