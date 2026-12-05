extends SceneTree
## A rendered map includes offscreen texture viewports beside its 3D scenery.


class ScenerySession:
	extends WorldSession

	func intro(_islands: int) -> Array[String]:
		return []

	func regenerate() -> void:
		pass


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var session := ScenerySession.new()
	session.async_build = true
	root.add_child(session)
	session.set_process(false)
	var world := Node3D.new()
	var cache := SubViewport.new()
	var visible_site := Node3D.new()
	var hidden_site := Node3D.new()
	hidden_site.hide()
	for node: Node in [cache, visible_site, hidden_site]:
		world.add_child(node)
	var backdrop := Backdrop.new()
	await session._attach_scenery(world, backdrop)
	var attached := (
		cache.is_inside_tree()
		and visible_site.is_visible_in_tree()
		and not hidden_site.is_visible_in_tree()
		and backdrop.is_visible_in_tree()
	)
	if attached:
		print("TEST PASSED")
	else:
		push_error("Staging must attach the viewport and preserve scenery visibility")
	session.free()
	if is_instance_valid(world):
		world.free()
	if is_instance_valid(backdrop):
		backdrop.free()
	quit(0 if attached else 1)
