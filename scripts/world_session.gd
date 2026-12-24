@abstract class_name WorldSession
extends Node3D
## Owns construction, live presentation and cancellation of one region.

signal world_ready

const GENERATION_END := 0.30
const WORLD_END := 0.71
const SCENERY_BATCHES := 4
const AUTOSAVE_SECONDS := 120.0
## Frame caps: the sim is slow-paced, so 60 fps is plenty, and nobody is watching
## when the window is in the background. Headless runs (soak tests) stay uncapped.
const MAX_FPS := 60
# By path, so the editor resolves it even before its class list catches up.
const RefitCrew := preload("res://scripts/world/slip_refit_crew.gd")
const BACKGROUND_FPS := 15

## The stage being built runs from build_from to build_to (0..1 of the whole
## build); the loading screen sails the ferry between them.
var build_from := 0.0
var build_to := 0.0
## A generated region has no scenario path. Only the authored entry supplies one.
var save_scenario := ""
var map: MapData
var terrain: Terrain
var builder: WorldBuilder
var sim: Simulation
## How the company starts (null: a boat on every planned route).
var scenario: Scenario
var rig: CameraRig
var hud: Hud
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var day_cycle: DayCycle
var clouds: CloudLayer
var water_mat: ShaderMaterial
var route_overlay: MeshInstance3D
## Optional layer for regions that draw named water zones.
var area_overlay: Node3D
var air_traffic: AirTraffic
var cetaceans: Cetaceans
var pinnipeds: Pinnipeds
var eagles: Eagles
var cam_attr: CameraAttributesPractical
var tree_shadows: Array[MultiMeshInstance3D] = []
## Benchmarks render flat out regardless of focus.
var uncapped := false
## Set by LoadingScreen before the scene enters the tree: build the world over
## several frames, the heavy parts on a worker thread, so the loading screen keeps
## animating. Left off, startup builds everything at once (tools rely on that).
var async_build := false
## The world is fully built.
var built := false

var _building_backdrop: Backdrop
var _slip_guide_parts := SlipGuidesView.MeshParts.new()
var _wave_time := 0.0
var _tree_shadow_reach := -1.0
var _ipad_render_scale: IpadRenderScale
var _previous_max_fps: int
var _previous_frame_usec := 0
var _previous_3d_scale := 1.0
var _previous_aa := Viewport.SCREEN_SPACE_AA_DISABLED
## Data workers are joined before the scene releases their inputs.
var _data_thread: Thread
var _generating: MapGenerator
var _building_charts: MarineCharts
var _setup_frames := BuildFrameBudget.new()
var _save_game := SaveGame.new()
var _autosave_timer: Timer
var _resume_data: Dictionary = {}

@abstract func intro(islands: int) -> Array[String]
@abstract func regenerate() -> void


func _enter_tree() -> void:
	_previous_max_fps = Engine.max_fps
	Scenes.launch_options.take_initial_entry()


func start_generated(seed_value: int) -> void:
	var generator := MapGenerator.new()
	Scenes.launch_options.prepare_roads(generator, seed_value)
	await _start_region(generator, generator.generate.bind(seed_value))


func start_authored(
	layout: MapLayout, opening: Scenario, route_cache_path: String, town_lots_cache_path := ""
) -> void:
	var generator := MapGenerator.new()
	generator.route_cache_path = route_cache_path
	generator.town_lots_cache_path = town_lots_cache_path
	Scenes.launch_options.prepare_roads(generator, layout.world_seed, true)
	scenario = opening
	var plan := opening.region_plan() if opening else null
	var scenery := (
		OpeningScenery.for_layout(layout, plan) if not route_cache_path.is_empty() else null
	)
	if scenery:
		generator.terrain_base_key = scenery.layout_key
	await _start_region(generator, generator.generate_from.bind(layout, plan), scenery)


func _start_region(gen: MapGenerator, generate: Callable, scenery: OpeningScenery = null) -> void:
	_resume_data = RegionEntryState.pending_save
	RegionEntryState.pending_save = {}
	if not uncapped and DisplayServer.get_name() != "headless":
		Engine.max_fps = MAX_FPS
	set_process(false)
	var t0 := Time.get_ticks_msec()
	# The main thread consumes these resources after joining the generation worker.
	var horizon: Array[BackdropBake] = []
	var nav_aids: Dictionary[String, PackedScene] = {}
	var prepare_marks := async_build and scenery != null
	var prepare := func() -> void:
		generate.call()
		if gen.map and scenery and ResourceLoader.exists(BackdropBake.PATH):
			horizon.append(load(BackdropBake.PATH) as BackdropBake)
		if gen.map and prepare_marks:
			NavigationAidModels.prepare(nav_aids, gen.is_cancelled)
	if not await _generate_region(gen, prepare):
		return
	if not _accept_region(gen):
		return
	var bake: BackdropBake = horizon.front() if not horizon.is_empty() else null
	_setup_environment()
	# Render the sky and camera effects while the near shore is assembled.
	rig = CameraRig.new()
	rig.terrain = terrain
	rig.bounds = map.half_size * 0.8
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(rig)
	_setup_camera_rendering()
	builder = WorldBuilder.new(map, terrain, nav_aids)
	builder.store_grades = (
		Scenes.launch_options.values.has("store-grades") and map.map_seed in [32395, 4242]
	)
	builder.grade_trial = preload("res://scripts/world/street_grade_trial.gd").select(
		map.map_seed, Scenes.launch_options.values
	)
	builder.gravel_streets = (
		Scenes.launch_options.values.has("lumber-gravel") and map.map_seed == 123
	)
	if not builder.grade_trial and not builder.store_grades:
		builder.active_town = Scenes.launch_options.values.get("active-junctions", "")
	builder.show_routes = Scenes.launch_options.values.has("street-approaches")
	builder.scenery = scenery
	if async_build:
		builder.progress_range.connect(_world_build_progress)
	var world := await builder.build(get_tree().process_frame if async_build else Signal())
	if world == null:
		return
	# WorldBuilder has finished grading the terrain. The chart worker and the
	# backdrop can now read the same final heights while the world is detached.
	var charts := MarineCharts.new(map, terrain)
	_building_charts = charts
	var terrain_key := builder.scenery.terrain_key if builder.scenery else ""
	_start_data_work(charts.build.bind(terrain_key))
	build_from = WORLD_END
	build_to = 0.95
	var backdrop := Backdrop.new()
	_building_backdrop = backdrop
	var backdrop_ready := await backdrop.setup(
		terrain, builder, get_tree().process_frame if async_build else Signal(), bake
	)
	_building_backdrop = null
	if not backdrop_ready:
		world.free()
		return
	route_overlay = builder.route_overlay
	tree_shadows = builder.tree_shadows
	water_mat = builder.water_material
	await _attach_scenery(world, backdrop)
	print(
		(
			"Map %d built in %d ms: %d islands, %d routes"
			% [map.map_seed, Time.get_ticks_msec() - t0, map.islands.size(), map.routes.size()]
		)
	)

	await _finish_data_work()
	_building_charts = null
	if not is_inside_tree():
		return
	# Scene-owned nodes can now be attached in batches without advancing the
	# clock, vessels or presentation before the first playable frame.
	build_from = build_to
	build_to = 0.99
	var previous_mode := process_mode
	process_mode = Node.PROCESS_MODE_DISABLED
	_setup_frames.start(get_tree().process_frame if async_build else Signal())
	await _setup_simulation(charts)
	_setup_frames.finish()
	if _setup_frames.cancelled or not is_instance_valid(sim):
		return
	sim.reset_physics_interpolation()
	process_mode = previous_mode
	var town_dev := TownDevPanel.new()
	town_dev.name = "TownDevPanel"
	add_child(town_dev)
	town_dev.setup(sim, rig)
	rig.process_mode = Node.PROCESS_MODE_INHERIT
	set_process(true)
	build_from = 1.0
	build_to = 1.0
	built = true
	if RegionEntryState.player_company:
		_start_autosaves()
	_finish_slot_load(true)
	world_ready.emit()
	Music.set_mood(get_tree(), Music.Mood.SOFT)
	RadioChatter.on_game(get_tree())
	UiSounds.install(get_tree())


func _accept_region(gen: MapGenerator) -> bool:
	if gen.map == null or gen.terrain == null:
		_fail_start.call_deferred("Couldn’t prepare this region. Choose another region.")
		return false
	if (
		scenario
		and _resume_data.has("snapshot")
		and not DockSiteSnapshot.prepare_authored_opening(_resume_data.snapshot, gen.map, scenario)
	):
		_finish_slot_load(false)
		_fail_start.call_deferred(SaveGame.INVALID)
		return false
	map = gen.map
	Scenes.launch_options.prepare_terminal_pilot(map)
	terrain = gen.terrain
	return true


func _fail_start(message: String) -> void:
	if not is_inside_tree() or get_tree().current_scene != self:
		return
	RegionEntryState.pending_save = {}
	RegionEntryState.load_error = message
	Scenes.go(get_tree(), Scenes.MENU)


func _start_autosaves() -> void:
	_autosave_timer = Timer.new()
	_autosave_timer.ignore_time_scale = true
	_autosave_timer.wait_time = AUTOSAVE_SECONDS
	_autosave_timer.timeout.connect(_autosave)
	add_child(_autosave_timer)
	_autosave_timer.start()


func _finish_slot_load(accepted: bool) -> void:
	if _resume_data.has("_source"):
		var slot := CompanySaveSlot.new(SaveGame._path)
		var err := slot.finish_load(_resume_data._source, _resume_data._digest, accepted)
		if err != OK:
			push_warning("Could not preserve the loaded company file (%s)" % error_string(err))
	_resume_data = {}


func _attach_scenery(world: Node3D, backdrop: Backdrop) -> void:
	# Register the completed scene while covered, then submit nearby geometry
	# in batches. Preserve sites, route lines and lights that start hidden.
	var pending: Array[Node3D] = []
	if async_build:
		for child in world.get_children():
			if child is Node3D and child.visible:
				child.hide()
				pending.append(child)
		backdrop.hide()
	add_child(world)
	add_child(backdrop)
	if async_build:
		for batch in SCENERY_BATCHES:
			for index in range(batch, pending.size(), SCENERY_BATCHES):
				pending[index].show()
			await get_tree().process_frame
			if not is_inside_tree():
				return
		backdrop.show()
		# Submit the complete map before the fleet starts to assemble.
		await get_tree().process_frame


## Build the region on its worker while preparing reusable meshes on the main thread.
func _generate_region(gen: MapGenerator, generate: Callable) -> bool:
	_generating = gen
	build_to = GENERATION_END
	_start_data_work(generate)
	if async_build:
		_setup_frames.start(get_tree().process_frame)
		if RoadVehicleModel.authored:
			await ModelParts.prepare_library(RoadVehicleModel.ASSET, _setup_frames)
		if SlipModel.authored_guides and not _setup_frames.cancelled:
			await _slip_guide_parts.prepare(_setup_frames)
		if not _setup_frames.cancelled:
			await TreeModel.prepare(_setup_frames)
		if not _setup_frames.cancelled and CargoShipModel.authored_container:
			await ModelParts.prepare_library(CargoShipModel.CONTAINER_ASSET, _setup_frames)
		# These house meshes use their authored colours on every map. Use spare
		# generation time for them and stop as soon as the region is available.
		for kit: String in Models.KIT_HOUSES:
			if not Models.uses_authored_house_colors(kit):
				continue
			if not await _setup_frames.can_continue():
				break
			if not _data_thread or not _data_thread.is_alive():
				break
			Models.kit_house(kit)
		_setup_frames.finish()
		if _setup_frames.cancelled:
			return false
	await _finish_data_work()
	_generating = null
	return is_inside_tree()


func _world_build_progress(start: float, end: float) -> void:
	build_from = lerpf(GENERATION_END, WORLD_END, start)
	build_to = lerpf(GENERATION_END, WORLD_END, end)


func _setup_simulation(charts: MarineCharts) -> void:
	sim = Simulation.new(
		VehicleFactory.create,
		SlipModel.authored_span,
		SlipModel.authored_guides,
		PassengerView.create_view,
		Scenes.launch_options.simulation
	)
	if builder.grounding:
		sim.road_traffic.fit_wheels = builder.grounding.fit
	sim.includes_tall_ship = ResourceLoader.exists(TallShipView.ART)
	var saved := _resume_data
	if not saved.is_empty() and not saved.has("snapshot"):
		sim.day = int(saved.day)
		sim.minutes = float(saved.minutes)
	sim.name = "Simulation"
	add_child(sim)
	# The rest of the simulation spawns nodes into the live tree, so it stays on the
	# main thread.
	await sim.setup(map, terrain, scenario, charts, _setup_frames)
	if _setup_frames.cancelled:
		return
	_save_game.remember_region(sim)
	if saved.has("snapshot"):
		# The scene is still disabled. Discard the whole candidate if any section fails.
		for terminal: Terminal in sim.terminals.values():
			_watch_dredging(terminal)
		sim.terminal_opened.connect(_watch_dredging)
		var target := sim
		if (
			CompanySnapshot.restore(
				saved.snapshot, func(): return target, VehicleFactory.from_parts
			)
			== null
		):
			sim = null
			_finish_slot_load(false)
			_setup_frames.cancel()
			_fail_start.call_deferred(SaveGame.INVALID)
			return
		sim.terminal_opened.disconnect(_watch_dredging)
		if scenario and scenario.mission:
			scenario.mission.start_day = int(saved.mission_start)
		for terminal: Terminal in sim.terminals.values():
			builder.show_terminal(terminal.town)
			for index in range(terminal.original_slip_count, terminal.town.slips.size()):
				if not terminal.town.slips[index].building:
					builder.build_bought_slip(terminal.town, index)
	await _attach_simulation_views()


func _attach_simulation_views() -> void:
	sim.routes_changed.connect(builder.rebuild_route_overlay)
	if not await _setup_frames.can_continue():
		return
	# A sold hull stays on screen until its tug takes it out of the region.
	var visible_ferries: Array[Ferry] = sim.ferries.duplicate()
	for tow in sim.tows:
		if tow.outbound:
			visible_ferries.append(tow.ferry)
	for ferry in visible_ferries:
		_add_ferry_view(ferry)
		if not await _setup_frames.can_continue():
			return
	sim.ferry_added.connect(_add_ferry_view)
	for terminal: Terminal in sim.terminals.values():
		await _dress_terminal(terminal, _setup_frames)
		if not await _setup_frames.can_continue():
			return
	sim.terminal_opened.connect(_on_terminal_opened)
	clouds = CloudLayer.new()
	clouds.setup(sim.weather, sim.wind_from(), sim.wind_speed)
	add_child(clouds)
	var grass := Grass.new()
	grass.setup(terrain, builder, rig, sim)
	add_child(grass)
	if not await _setup_frames.can_continue():
		return
	day_cycle = DayCycle.new()
	day_cycle.name = "DayCycle"
	day_cycle.sim = sim
	day_cycle.sun = sun
	day_cycle.env = env
	day_cycle.sky_mat = sky_mat
	day_cycle.water_mat = water_mat
	add_child(day_cycle)
	var wakes := WakeField.new()
	wakes.name = "WakeField"
	wakes.sim = sim
	wakes.water_mat = water_mat
	add_child(wakes)
	var lights := NightLights.new()
	add_child(lights)
	lights.setup(sim, rig, day_cycle, builder.night_lights, visible_ferries)
	sim.marine.vessel_registered.connect(_dress_vessel.bind(lights))
	for vessel in sim.marine.vessels:
		_dress_vessel(vessel, lights)
		if not await _setup_frames.can_continue():
			return
	var gulls := Seagulls.new()
	add_child(gulls)
	for terminal: Terminal in sim.terminals.values():
		for guide in terminal.slip_guides:
			if guide:
				builder.add_slip_perches(guide)
	gulls.setup(sim, day_cycle, builder.gull_perches)
	air_traffic = AirTraffic.new()
	air_traffic.name = "AirTraffic"
	add_child(air_traffic)
	air_traffic.day_cycle = day_cycle
	air_traffic.setup(builder.airfields, builder.seaplane_docks)
	if not await _setup_frames.can_continue():
		return
	await _attach_wildlife_and_hud(gulls)


func _attach_wildlife_and_hud(gulls: Seagulls) -> void:
	var separation := SeparationBuoys.new()
	separation.name = "Separation Buoys"
	separation.setup(sim, builder.night_lights)
	add_child(separation)
	var lanes_png := str(Scenes.launch_options.values.get("lanes-png", ""))
	if lanes_png != "" and sim.marine.lanes != null:
		sim.marine.lanes.save_debug(terrain, map.half_size, lanes_png)
	var ambience := Ambience.new()
	ambience.name = "Ambience"
	ambience.setup(rig, gulls, day_cycle, builder)
	add_child(ambience)
	if not await _setup_frames.can_continue():
		return
	eagles = Eagles.new()
	add_child(eagles)
	eagles.setup(sim.wildlife, day_cycle, builder.eagle_perches, gulls)
	cetaceans = Cetaceans.new()
	add_child(cetaceans)
	cetaceans.setup(sim.wildlife, terrain)
	if not await _setup_frames.can_continue():
		return
	pinnipeds = Pinnipeds.new()
	add_child(pinnipeds)
	pinnipeds.setup(sim.wildlife, terrain, water_mat)
	var construction := TownConstruction.new()
	construction.name = "TownConstruction"
	add_child(construction)
	construction.setup(sim, builder)
	day_cycle.apply(sim.hour())
	if not await _setup_frames.can_continue():
		return
	hud = Hud.new()
	add_child(hud)
	_setup_hud()
	sim.town_growth.milestone_unlocked.connect(
		func(_town: MapData.Town, _id: String, title: String, detail: String):
			hud.show_toast("TOWN MILESTONE · %s" % title.to_upper(), detail, 5.5)
	)
	sim.town_growth.island_radio_tower_unlocked.connect(
		func(isl: MapData.Island):
			(
				hud
				. show_toast(
					"ISLAND MILESTONE · RADIO TOWER",
					(
						"%s reached %d residents and is constructing an island radio tower (+15%% base growth)."
						% [isl.name, TownGrowth.RADIO_TOWER_ISLAND_POP]
					),
					5.5
				)
			)
	)


func can_quick_save() -> bool:
	return true


func save_company() -> Error:
	if not built or not can_quick_save():
		return ERR_UNAVAILABLE
	var generated := save_scenario.is_empty()
	var result := _save_game.save_company(
		sim,
		save_scenario,
		"Sandbox" if generated else RegionEntryState.company_name,
		false if generated else RegionEntryState.unlimited_cash
	)
	if result == OK and _autosave_timer:
		_autosave_timer.start()
	return result


func _autosave() -> void:
	if Engine.time_scale <= 0.0 or not can_quick_save():
		return
	var result := save_company()
	if result != OK and result != ERR_UNAVAILABLE:
		hud.show_toast("AUTOSAVE FAILED", "Couldn’t write the company save.", 3.0)


func quick_save() -> void:
	var result := save_company()
	if result == OK:
		hud.show_toast("GAME SAVED", "Day %d · %s" % [sim.day, sim.clock_text(sim.minutes)], 3.0)
	elif result == ERR_UNAVAILABLE:
		hud.show_toast(
			"SAVE UNAVAILABLE",
			"This service state can’t be saved yet. Your previous save is safe.",
			4.0
		)
	else:
		hud.show_toast("SAVE FAILED", "Couldn't write the save file.", 3.0)


func _setup_hud() -> void:
	hud.setup(self)


## Run data preparation on the worker during Play, or inline for direct loads.
func _start_data_work(work: Callable) -> void:
	if not async_build:
		work.call()
		return
	_data_thread = Thread.new()
	if _data_thread.start(work) != OK:
		_data_thread = null
		work.call()


func _finish_data_work() -> void:
	var thread := _data_thread
	if thread == null:
		return
	while thread.is_alive():
		await get_tree().process_frame
	if thread.is_started():
		thread.wait_to_finish()
	_data_thread = null


func _exit_tree() -> void:
	air_traffic = null
	Engine.max_fps = _previous_max_fps
	if _ipad_render_scale:
		get_viewport().scaling_3d_scale = _previous_3d_scale
		get_viewport().screen_space_aa = _previous_aa
	_setup_frames.cancel()
	if _building_backdrop != null:
		# Let setup unwind before disposing of the node receiving cancel_build.
		var pending := _building_backdrop
		pending.cancel_build()
		pending.free()
	if builder != null:
		builder.cancel_build()
	if _generating != null:
		_generating.cancel()
	if _building_charts != null:
		_building_charts.cancel()
	if _data_thread != null and _data_thread.is_started():
		_data_thread.wait_to_finish()


func pick_aircraft(screen: Vector2, cam: Camera3D, radius: float) -> AirTraffic.Craft:
	if not is_instance_valid(air_traffic):
		return null
	return air_traffic.pick(screen, cam, radius)


## The wildlife group whose animal is nearest `screen` (and showing), if any.
func pick_wildlife(screen: Vector2, cam: Camera3D) -> Wildlife.Visit:
	var v := cetaceans.pick(screen, cam)
	if v == null:
		v = pinnipeds.pick(screen, cam)
	return v if v else eagles.pick(screen, cam)


func _setup_environment() -> void:
	# Colours, ambient, fog and sun direction are driven per frame by DayCycle.
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	# DayCycle changes the sky every game minute or so; spread each radiance
	# re-render over several frames instead of doing it all at once.
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 7.5
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color(0.74, 0.82, 0.88)
	env.fog_density = 0.85
	env.fog_depth_begin = 1800.0
	env.fog_depth_end = 4800.0
	# The sky draws its own haze (sky.gdshader); fogging it over washed out the
	# horizon clouds and flattened the gradient.
	env.fog_sky_affect = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	# Thin volumetric haze so sunlight scatters and cloud shadows read as shafts.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.0004
	env.volumetric_fog_anisotropy = 0.6
	env.volumetric_fog_ambient_inject = 0.1
	env.volumetric_fog_sky_affect = 0.15
	env.volumetric_fog_temporal_reprojection_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.shadow_blur = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 1200.0
	# Shadows thin out over the last 40% of their range rather than ending in a line.
	sun.directional_shadow_fade_start = 0.6
	add_child(sun)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and built and can_quick_save():
		quick_save()
	if uncapped or DisplayServer.get_name() == "headless":
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Engine.max_fps = BACKGROUND_FPS
		_previous_frame_usec = 0
		if _ipad_render_scale:
			_ipad_render_scale.reset_samples()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Engine.max_fps = MAX_FPS


func _advance_waves(delta: float) -> void:
	var scale := Engine.time_scale
	if scale <= 0.0:
		return
	var rate := 1.0
	if scale >= 16.0:
		rate = 3.0
	elif scale >= 8.0:
		rate = 2.0
	_wave_time += delta / scale * rate
	water_mat.set_shader_parameter("wave_time", _wave_time)


func _update_berth_view() -> void:
	if not FleetKernel.available or not rig or not rig.camera or not sim or not sim.marine:
		return
	var planes := PackedFloat64Array()
	if sim.global_transform == Transform3D.IDENTITY:
		for plane in rig.camera.get_frustum():
			planes.append_array(
				PackedFloat64Array([plane.normal.x, plane.normal.y, plane.normal.z, plane.d])
			)
		var eye := rig.camera.global_position
		planes.append_array(PackedFloat64Array([eye.x, eye.y, eye.z]))
	FleetKernel.camera_planes(planes)


func _process(delta: float) -> void:
	_update_berth_view()
	if _ipad_render_scale and Engine.max_fps == MAX_FPS:
		var now := Time.get_ticks_usec()
		if _previous_frame_usec > 0:
			var before := _ipad_render_scale.scale
			_ipad_render_scale.record(now - _previous_frame_usec)
			if _ipad_render_scale.scale != before:
				get_viewport().scaling_3d_scale = _ipad_render_scale.scale
		_previous_frame_usec = now
	_advance_waves(delta)
	# Keep shadows crisp and fog sensible at every zoom level. Zoomed in, the first
	# cascade reaches just past the point looked at, so whatever the player is looking
	# at gets the finest shadow texels (~3 cm: fine enough for rails); zoomed out,
	# Godot's default splits.
	var d := rig.distance
	var shadow_far := clampf(d * 2.6, 360.0, 3600.0)
	var close := smoothstep(320.0, 160.0, d)
	var near := lerpf(0.1, clampf(d * 1.3 / shadow_far, 0.1, 0.3), close)
	sun.directional_shadow_max_distance = shadow_far
	sun.directional_shadow_split_1 = near
	sun.directional_shadow_split_2 = lerpf(0.2, near * 2.0, close)
	sun.directional_shadow_split_3 = lerpf(0.5, maxf(0.5, near * 3.5), close)
	if day_cycle:
		day_cycle.shadow_grid.focus(sun, rig, sim.terminals)
	# Tree shadows reach as far as the cascades do, so they fade out with the sun's
	# shadow (directional_shadow_fade_start) instead of popping tile by tile as the
	# camera pans.
	var reach := shadow_far * 1.05
	if absf(reach - _tree_shadow_reach) > _tree_shadow_reach * 0.03:
		_tree_shadow_reach = reach
		for t in tree_shadows:
			t.visibility_range_end = reach
	# Fog by distance past the point looked at, not a multiple of the zoom: the
	# camera's depth to anything out there grows ~1:1 with zoom, so a fixed offset
	# keeps the far shores equally hazy at every zoom instead of fogging them out
	# as the camera comes in. It starts past the far bank, so the shores across the
	# water stay crisp; the Backdrop's blue haze (haze.gdshaderinc) handles the
	# ranges behind.
	env.fog_depth_begin = rig.distance + 4000.0
	env.fog_depth_end = rig.distance + 18000.0
	RenderingServer.global_shader_parameter_set(
		"fog_range", Vector2(env.fog_depth_begin, env.fog_depth_end)
	)
	env.volumetric_fog_length = clampf(rig.distance * 2.4, 750.0, 4800.0)
	_update_dof()


## Miniature-style depth of field: the point the camera looks at is sharp, the
## foreground at the bottom of the screen and the far islands soften a little.
func _setup_camera_rendering() -> void:
	cam_attr = CameraAttributesPractical.new()
	cam_attr.dof_blur_amount = 0.06
	# Keep HUD rendering native while reducing the cost of the 3D docking view.
	var ipad := OS.has_feature("ios") and OS.get_model_name().begins_with("iPad")
	if ipad:
		_previous_3d_scale = get_viewport().scaling_3d_scale
		_previous_aa = get_viewport().screen_space_aa
		_ipad_render_scale = IpadRenderScale.new()
		get_viewport().scaling_3d_scale = _ipad_render_scale.scale
		get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	var on := str(Scenes.launch_options.values.get("dof", "0" if ipad else "1")) != "0"
	cam_attr.dof_blur_near_enabled = on
	cam_attr.dof_blur_far_enabled = on
	rig.camera.attributes = cam_attr


func _update_dof() -> void:
	# Focus on the orbit target; distances scale with zoom so the look holds at every height.
	var d := rig.camera.global_position.distance_to(rig.position)
	cam_attr.dof_blur_near_distance = d * 0.6
	cam_attr.dof_blur_near_transition = d * 0.4
	cam_attr.dof_blur_far_distance = d * 1.5
	cam_attr.dof_blur_far_transition = d * 2.0


func _dress_vessel(vessel: Vessel, lights: NightLights) -> void:
	if vessel.spec == null:
		return
	if vessel is NavalVessel:
		NavalVesselView.fit(vessel)
		return
	if vessel is TallShip:
		vessel.add_child(TallShipView.new(vessel))
		lights.fit_vessel(vessel)
		return
	var hull := VesselHullView.new(vessel)
	vessel.add_child(hull)
	var lamps := lights.fit_vessel(vessel)
	if vessel is FishingBoat:
		vessel.add_child(FishingBoatView.new(vessel, lamps))
	elif vessel is MotorYacht:
		vessel.add_child(MotorYachtView.new(vessel, lamps))
	elif vessel is Sailboat:
		hull.add_child(SailboatView.new(vessel, hull))
	elif vessel is PilotBoat:
		hull.add_child(PilotLadder.new(vessel))


func _add_ferry_view(ferry: Ferry) -> void:
	ferry.add_child(FerryView.new(ferry))


## The crews and lane views a terminal's purchases show with.
func _dress_terminal(terminal: Terminal, frames: BuildFrameBudget = null) -> void:
	for i in terminal.slip_ramps.size():
		_dress_slip(terminal, i)
		if frames and not await frames.can_continue():
			return
	var start_crew := _start_refit_crew.bind(terminal)
	terminal.refit_changed.connect(start_crew)
	start_crew.call()
	if terminal.town.lane_extension_price > 0:
		var extension := HoldingLaneView.new()
		terminal.add_child(extension)
		extension.setup(terminal)
	terminal.slip_built.connect(_on_slip_built.bind(terminal))
	_watch_dredging(terminal)


func _start_refit_crew(terminal: Terminal) -> void:
	if terminal.refit_stage == TerminalRefit.Stage.NONE:
		return
	terminal.refit_changed.disconnect(_start_refit_crew.bind(terminal))
	var delivery := RefitCrew.Delivery.new()
	delivery.water = water_mat
	terminal.add_child(delivery)


func _watch_dredging(terminal: Terminal) -> void:
	if not terminal.seabed_dredged.is_connected(builder.rebuild_terrain):
		terminal.seabed_dredged.connect(builder.rebuild_terrain)


## A slip bought at `terminal` is built: it goes into the world where it stands.
func _on_slip_built(i: int, terminal: Terminal) -> void:
	_dress_slip(terminal, i)
	builder.build_bought_slip(terminal.town, i)
	hud.show_toast(
		"SLIP OPEN",
		(
			"%s's new %s is in use."
			% [
				terminal.town.name,
				"tie-up slip" if terminal.town.slips[i].tie_up else "working slip"
			]
		),
		5.0
	)


func _dress_slip(terminal: Terminal, i: int) -> void:
	var ramp := terminal.slip_ramps[i]
	if ramp:
		ramp.add_child(SlipRampView.new(ramp))
	var guide := terminal.slip_guides[i]
	if guide:
		guide.add_child(SlipGuidesView.new(guide, terrain, _slip_guide_parts))
		builder.add_slip_guide_lights(guide)


## A terminal bought in play finished building: it was in the world all along,
## hidden, so it only has to show (TID-319).
func _on_terminal_opened(terminal: Terminal) -> void:
	builder.show_terminal(terminal.town)
	_dress_terminal(terminal)
	hud.refresh_labels()
	hud.show_toast(
		"TERMINAL OPEN",
		"%s's terminal is open. Edit a boat's stops to call there." % terminal.town.name,
		6.0
	)
