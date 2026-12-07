class_name TallShipView
extends Node3D
## The authored brig's textured hull and sail clips.

const ART := "res://assets/models/lady_washington.glb"

var _ship: TallShip
var _player: AnimationPlayer


func _init(ship: TallShip) -> void:
	_ship = ship
	var art: Node3D = (load(ART) as PackedScene).instantiate()
	art.rotation.y = PI  # The authored bow points toward -Z.
	add_child(art)
	var players := art.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		_player = players.front()


func _ready() -> void:
	if not _player:
		return
	if _player.has_animation("SailBillow"):
		_player.get_animation("SailBillow").loop_mode = Animation.LOOP_LINEAR
	_player.play("SailFurl")
	_player.seek(_player.current_animation_length, true)
	_ship.state_changed.connect(_sync_sails)
	_player.animation_finished.connect(_clip_finished)
	_sync_sails()


func _exit_tree() -> void:
	if not _player or not _ship.state_changed.is_connected(_sync_sails):
		return
	_ship.state_changed.disconnect(_sync_sails)
	_player.animation_finished.disconnect(_clip_finished)
	request_ready()


func _sync_sails() -> void:
	if _ship.state == TallShip.State.SAILING or _ship.state == TallShip.State.COMING_IN:
		if _player.assigned_animation == &"SailFurl":
			_player.play("SailUnfurl")
	elif _player.assigned_animation != &"SailFurl":
		_player.play("SailFurl")


func _clip_finished(clip: StringName) -> void:
	if clip == &"SailUnfurl":
		_player.play("SailBillow")
