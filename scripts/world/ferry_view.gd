class_name FerryView
extends Node3D
## The hull, thin shadow geometry and car deck nets of one ferry.

const CAUTION_ICON := preload("res://assets/models/warning_icon.glb")

var hull := MeshInstance3D.new()
var nets: Array[MeshInstance3D] = []
var _ferry: Ferry
var _caution: Node3D
var _caution_t := 0.0


func _init(ferry: Ferry) -> void:
	name = "FerryView"
	_ferry = ferry
	var fc := ferry.fc
	hull.mesh = Models.ferry(fc)
	hull.material_override = Models.hull_material()
	hull.set_instance_shader_parameter("room_seed", ferry.room_seed)
	add_child(hull)
	var thin_shadow := Models.ferry_thin_shadow(fc)
	if thin_shadow:
		var shadow := MeshInstance3D.new()
		shadow.mesh = thin_shadow
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		hull.add_child(shadow)
	for end: float in [-1.0, 1.0]:
		var net := MeshInstance3D.new()
		net.mesh = Models.ferry_net(fc)
		net.position.z = end * fc.net_z
		add_child(net)
		nets.append(net)


func _enter_tree() -> void:
	_ferry.net_state_changed.connect(_sync_nets)
	_sync_nets()
	_ferry.held_aboard_updated.connect(_sync_caution)
	_sync_caution(_ferry.held_aboard(), 0.0)


func _exit_tree() -> void:
	_ferry.net_state_changed.disconnect(_sync_nets)
	_ferry.held_aboard_updated.disconnect(_sync_caution)


func _sync_nets() -> void:
	nets[0].visible = _ferry.open_net_end != -1
	nets[1].visible = _ferry.open_net_end != 1
	for net in nets:
		net.set_instance_shader_parameter("wind", _ferry.net_wind)


func _sync_caution(held: bool, delta: float) -> void:
	if not held:
		if _caution:
			_caution.visible = false
		return
	if _caution == null:
		_caution = CAUTION_ICON.instantiate()
		_caution.top_level = true
		add_child(_caution)
	_caution.visible = true
	# Rocks slowly 20 degrees either way and bobs, turned to face the camera.
	_caution_t += delta
	var cam := get_viewport().get_camera_3d()
	var yaw := 0.0
	if cam:
		var to := cam.global_position - _ferry.global_position
		yaw = atan2(to.x, to.z)
	yaw += deg_to_rad(20.0) * sin(_caution_t * 0.9)
	var size := maxf(_ferry.fc.half_beam * 0.9, 4.0)
	var at := (
		_ferry.global_position
		+ Vector3(0.0, _ferry.fc.half_length * 0.35 + 15.0 + sin(_caution_t * 1.4) * 0.6, 0.0)
	)
	_caution.global_transform = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * size), at)
