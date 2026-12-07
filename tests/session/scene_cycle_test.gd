extends SceneTree
## Opens Sandbox from the menu and returns to the menu several times in one
## process, counting live objects each time the menu is back. Anything a Sandbox
## visit leaves behind shows as the counts climbing from one visit to the next
## (the first visit also fills caches that are meant to stay, so growth is
## measured from the second return on). Fails if objects, resources or orphan
## nodes keep growing. Each return also checks that the region releases its
## slip-guide parts and the scene tree returns to its original menu size.
##
##   godot --headless --path . --fixed-fps 30 --script tests/session/scene_cycle_test.gd
##
## CYCLES (default 4) and SEED (default 123) can be set in the environment; the
## menu skips itself when there are command-line arguments, so none are used.
## MIXED_REGIONS=1 alternates authored and generated regions over six visits.

const SETTLE_FRAMES := 12
const PLAY_FRAMES := 90

var cycles := 4
var _map_seed := 123
var _visit := 0
var _wait := 0
var _in_region := false
var _mixed := false
var _region_path := Scenes.SANDBOX
var _samples: Array[Dictionary] = []
var _regional_guide_cache: WeakRef
var _initial_menu_nodes: int
var _initial_orphans: int


func _initialize() -> void:
	_mixed = OS.get_environment("MIXED_REGIONS") == "1"
	if _mixed:
		cycles = 6
	if OS.get_environment("CYCLES") != "":
		cycles = maxi(int(OS.get_environment("CYCLES")), 6 if _mixed else 3)
	if OS.get_environment("SEED") != "":
		_map_seed = int(OS.get_environment("SEED"))
	change_scene_to_file(Scenes.MENU)
	_wait = SETTLE_FRAMES


func _process(_delta: float) -> bool:
	_wait -= 1
	if _wait > 0:
		return false
	if _in_region:
		var world := current_scene as WorldSession
		if world == null or world.scene_file_path != _region_path or not world.built:
			return _fail("%s did not open on visit %d." % [_region_path, _visit])
		_regional_guide_cache = weakref(world._slip_guide_parts)
		_in_region = false
		Scenes.go(self, Scenes.MENU)
		_wait = SETTLE_FRAMES
		return false
	return _at_menu()


func _at_menu() -> bool:
	if current_scene == null or current_scene.scene_file_path != Scenes.MENU:
		return _fail("The menu did not come back after visit %d." % _visit)
	var menu_nodes := get_node_count()
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if _visit == 0:
		_initial_menu_nodes = menu_nodes
		_initial_orphans = orphans
	else:
		if _regional_guide_cache.get_ref() != null:
			return _fail("Visit %d retained its regional slip-guide mesh cache." % _visit)
		if menu_nodes != _initial_menu_nodes or orphans > _initial_orphans:
			var counts := [_visit, menu_nodes, orphans, _initial_menu_nodes, _initial_orphans]
			var message := "Visit %d has %d menu nodes and %d orphans (initially %d and %d)."
			return _fail(message % counts)
		var s := {
			"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
			"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
			"model_meshes": Models._cache.size(),
			"model_libraries": ModelParts._libraries.size(),
			"nodes": menu_nodes,
			"orphans": orphans,
		}
		_samples.append(s)
		print(
			(
				"Back at the menu after %s visit %d: %d objects, %d resources, %d nodes, %d orphan nodes"
				% [_region_path.get_file(), _visit, s.objects, s.resources, s.nodes, s.orphans]
			)
		)
		if _mixed:
			print("Cached model meshes: %d, libraries: %d" % [s.model_meshes, s.model_libraries])
			if _visit >= 5:
				# Both region types have already been loaded twice. Compare like with like.
				var previous: Dictionary = _samples[-3]
				for key in ["objects", "resources", "model_meshes", "model_libraries"]:
					if s[key] > previous[key]:
						return _fail(
							"Visit %d grew %s from %d to %d" % [_visit, key, previous[key], s[key]]
						)
	if _visit == cycles:
		return _report()
	_visit += 1
	_in_region = true
	_region_path = Scenes.MAIN_MAP if _mixed and _visit % 2 == 1 else Scenes.SANDBOX
	if _region_path == Scenes.SANDBOX:
		RegionEntryState.prepare_sandbox(_map_seed)
	Scenes.go(self, _region_path)
	_wait = PLAY_FRAMES
	return false


func _report() -> bool:
	var grew := false
	for key: String in ["objects", "resources", "orphans"]:
		var per_visit: int = roundi(
			(_samples[-1][key] - _samples[1][key]) / float(_samples.size() - 2)
		)
		if not _mixed and per_visit > 0:
			grew = true
			push_error("Each region visit leaves about %d more %s behind." % [per_visit, key])
	if not grew:
		print("TEST PASSED")
		print("Returned to the baseline after warming the regions (%d visits)." % cycles)
	quit(1 if grew else 0)
	return true


func _fail(why: String) -> bool:
	push_error(why)
	quit(1)
	return true
