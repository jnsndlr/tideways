extends SceneTree


func _initialize() -> void:
	var profile := IpadRenderScale.new()
	for i in 60:
		profile.record(33333)
	profile.record(66667)
	for i in 32:
		profile.record(33333)
	var valid := profile.scale == IpadRenderScale.SHARP
	for i in 30:
		profile.record(50000)
	valid = valid and profile.scale == IpadRenderScale.FAST
	for i in 92:
		profile.record(16667)
	profile.record(2000000)
	# Returning from the background requires fresh evidence of headroom.
	for i in 100:
		profile.record(16667)
	valid = valid and profile.scale == IpadRenderScale.FAST
	for i in 100:
		profile.record(16667)
	valid = valid and profile.scale == IpadRenderScale.SHARP
	if not valid:
		push_error(
			"iPad 3D scale must ignore isolated stalls and recover only after sustained headroom."
		)
	else:
		print("TEST PASSED")
	quit(0 if valid else 1)
