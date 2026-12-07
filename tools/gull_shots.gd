extends "res://tools/capture_harness.gd"
## Renders a line-up of seagulls in their poses (perched adult / second-year / first-year,
## half-folded, gliding, wings up, wings down) with the real seagull shader, from a few
## angles, for checking the model by eye.
##   godot --path . --script tools/gull_shots.gd -- --out=DIR [--classic-gull]

var cam: Camera3D
var views: Array = []

# fold, flap phase, flap amplitude, age; each row is one gull.
const POSES := [[1.0, 0.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.5], [1.0, 0.0, 0.0, 1.0],
	[0.5, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0], [0.0, PI / 2, 1.0, 0.0], [0.0, -PI / 2, 1.0, 0.0]]
const GAP := 2.6


func _initialize() -> void:
	light_stage(Color(0.55, 0.7, 0.85), Color(0.6, 0.65, 0.7), Vector3(-0.9, 0.6, 0))

	var mat := SeagullModel.wing_material()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = Models.seagull()
	mm.instance_count = POSES.size()
	for i in POSES.size():
		var p: Array = POSES[i]
		var x := (i - (POSES.size() - 1) * 0.5) * GAP
		var y := 0.0 if p[0] > 0.0 else 1.2
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * Seagulls.SCALE), Vector3(x, y, 0)))
		mm.set_instance_custom_data(i, Color(p[1], p[2], p[0], p[3]))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	root.add_child(mmi)
	# A ground plane for the perched ones' feet and the shadows.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 12)
	ground.mesh = pm
	ground.position.y = -0.1 * Seagulls.SCALE
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.45, 0.45, 0.42)
	ground.material_override = gm
	root.add_child(ground)

	cam = Camera3D.new()
	cam.fov = 30
	root.add_child(cam)
	# name, camera position, target
	views = [["side", Vector3(-26, 3, 14), Vector3(0, 0.4, 0)],
		["front", Vector3(4, 4, 30), Vector3(0, 0.4, 0)],
		["above", Vector3(0, 30, 10), Vector3(0, 0.4, 0)],
		["below", Vector3(2, -5, 26), Vector3(0, 1.0, 0)],
		["close_perched", Vector3(-9.5, 1.6, 3.2), Vector3(-6.5, 0.0, 0)],
		["close_back", Vector3(-4.5, 2.4, -3.2), Vector3(-6.5, 0.0, 0)],
		["close_fly", Vector3(3.5, 3.5, 4.0), Vector3(2.6, 1.2, 0)]]

	await wait_frames(1)
	for view: Array in views:
		place_camera(cam, view[1], view[2])
		await wait_frames(2)
		save_frame("gulls_%s.png" % view[0])
		await wait_frames(1)
	finish_capture()
