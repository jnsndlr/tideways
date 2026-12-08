extends SceneTree
## Verify the CPU bounds sent to the water shader for a turning trail, a partial
## group, and overlapping crumbs. Coordinates are already in water-shader units.

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var field := WakeField.new()
	field._ready()
	var slot := 3
	var positions := PackedVector2Array([
		Vector2(0, 4), Vector2(1, 7), Vector2(3, 6), Vector2(4, 4),
		Vector2(3, 0), Vector2(1, -1), Vector2(-2, 3), Vector2(-3, 8),
	])
	field._info[slot] = Vector4(130, positions.size(), 30, 0)
	field._hull[slot] = Vector4(4, 20, 1, 1)
	for i in positions.size():
		var pos := positions[i]
		field._pts[slot * WakeField.MAX_POINTS + i] = Vector4(pos.x, pos.y, 130 - 5 * i, i)
	field._pack_segment_bounds(slot, positions.size())
	var first := slot * WakeField.GROUPS_PER_SLOT
	var radii := field._group_radius[first / 4]
	var valid := (field._group_box[first] == Vector4(-2, -1, 4, 7)
			and field._group_box[first + 1] == Vector4(-3, 3, -2, 8))
	# The oldest endpoint is 35 units behind. Half-segment extrapolation can
	# widen its wash another 2.5 units along the trail; the end fade adds 5.5.
	var reach := 1.85 * 4.0 * (0.75 + 0.13 * sqrt(37.5)) + 5.5
	valid = valid and radii.x > 0.0 and radii.y >= reach
	field._pts[slot * WakeField.MAX_POINTS + 7] = field._pts[slot * WakeField.MAX_POINTS + 6]
	field._pack_segment_bounds(slot, positions.size())
	radii = field._group_radius[first / 4]
	valid = valid and radii.x > 0.0 and radii.y < 0.0
	# The vessel at x=12 is outside the right edge of the view. Its trail
	# stays until the last crumb (including the edge margin) clears that edge.
	var planes: Array[Plane] = [Plane(Vector3.RIGHT, 10.0)]
	valid = valid and not WakeField._outside_view(Vector2(5, 0), Vector2(12, 2), planes)
	valid = valid and not WakeField._outside_view(Vector2(11, 0), Vector2(12, 2), planes)
	valid = valid and WakeField._outside_view(Vector2(12, 0), Vector2(20, 2), planes)
	valid = valid and not WakeField._outside_view(Vector2(12, 0), Vector2(20, 2), [])
	valid = _check_waterline_profile() and valid
	valid = _check_waterline_changes(field) and valid
	valid = _check_repeated_slots() and valid
	valid = _check_berthed_sources() and valid
	field.free()
	if valid:
		print("TEST PASSED")
	else:
		push_error("Wake bounds must retain visible segments, end wash and trails crossing a camera edge.")
	quit(0 if valid else 1)

# The shader reads 24 half-widths after the bow offset and waterline length.
func _check_waterline_profile() -> bool:
	var profile := HullWaterline.from_shape(Vector4(4, 23, 0, 1), Vector4(4, 0.25, 4, 0.5))
	return (profile.size() == 26 and profile[0] == 0 and profile[1] == 23
			and profile[2] == 1 and is_equal_approx(profile[4], 4.0 - 3.0 * pow(0.5, 2.5))
			and profile[13] == 4 and profile[23] == 3.5 and profile[25] == 2)


func _check_waterline_changes(field: WakeField) -> bool:
	var vessel := Vessel.new()
	var first := vessel.wake_waterline()
	var expected := first.duplicate()
	first[2] = 100.0
	var valid := vessel.wake_waterline() == expected
	vessel.hull_radius += 2.0
	var next := vessel.wake_waterline()
	valid = (
		valid
		and next != expected
		and next == HullWaterline.from_shape(vessel.wake_hull(), vessel.wake_shape())
	)
	vessel.free()
	field._pack_waterline(0, next)
	field._pack_waterline(1, next)
	var original := field._prof[0]
	# A source can update its sampled widths in place, as a submarine dives.
	next[2] *= 0.5
	field._pack_waterline(0, next)
	return (
		valid
		and field._prof[0].x == original.x * 0.5
		and field._prof[WakeField.STATIONS / 4] == original
	)


# Both vessels have identical geometry and coordinates. Reuse is valid only
# for consecutive slots owned by the same instance, even when trails overlap.
func _check_repeated_slots() -> bool:
	var field := WakeField.new()
	var simulation := Simulation.new(Vehicle.new.unbind(2))
	var traffic := MarineTraffic.new()
	simulation.marine = traffic
	field.sim = simulation
	field.water_mat = ShaderMaterial.new()
	field.water_mat.shader = preload("res://shaders/water.gdshader")
	root.add_child(field)
	var a := Vessel.new()
	var b := Vessel.new()
	for v: Vessel in [a, b]:
		field.add_child(v)
		v.wake = WakeTrail.new(8, 4, 30, 16)
		v.wake.update(0.1, Vector3.ZERO, Vector3.FORWARD, 4, 1, true)
	var valid := true
	for row: Array in [[[a], 0], [[a, b], 0], [[a, a, b], 2], [[a, b, a], 0], [[b, a, a], 4], [[b], 0]]:
		traffic.vessels.assign(row[0])
		field._process(0.0)
		if field.water_mat.get_shader_parameter("wake_repeat_mask") != row[1] or field.water_mat.get_shader_parameter("wake_count") != traffic.vessels.size():
			push_error("Unexpected repeat mask or wake count for slot case %s" % [row])
			valid = false
	traffic.vessels.clear()
	valid = _check_refit_wake(field) and valid
	field.free()
	simulation.free()
	traffic.free()
	return valid


func _check_berthed_sources() -> bool:
	var world := Node3D.new()
	root.add_child(world)
	var traffic := MarineTraffic.new()
	var sail := Sailboat.new()
	sail.traffic = traffic
	sail.wake = WakeTrail.new(8, 4, 30, 16)
	world.add_child(sail)
	traffic._neighborhood = VesselNeighborhood.new(world)
	traffic.register(sail, 1)
	var valid := traffic.wake_candidates().is_empty()
	sail.state = Sailboat.State.LEAVING
	valid = valid and traffic.wake_candidates() == [sail]
	sail.wake.update(0.1, Vector3.ZERO, Vector3.FORWARD, 4, 1, true)
	sail.state = Sailboat.State.MOORED
	valid = valid and traffic.wake_candidates() == [sail]
	traffic.remove(sail)
	valid = valid and traffic.wake_candidates().is_empty()
	world.free()
	traffic.free()
	return valid


## The refit craft enters through the wake group rather than the traffic roster.
## Its full hull, waterline and thrust use the same shader contract as a ferry.
func _check_refit_wake(field: WakeField) -> bool:
	var shape := Vector4(4.0, 0.25, 3.0, 0.5)
	var crew := SlipRefitCrew.WakeSource.new(8, 2, 0.3, 0.5, shape, 4, 30)
	field.add_child(crew)
	crew.step(0.1, 5.0, true)
	crew.position.z += 6.0
	crew.step(0.1, 5.0, true)
	field.notification(Node.NOTIFICATION_PROCESS)
	var hulls: PackedVector4Array = field.water_mat.get_shader_parameter("wake_hull")
	var hull := Vector4(2.0, 16.0, 0.3, 0.5)
	var valid: bool = (
		field.water_mat.get_shader_parameter("wake_count") == 1
		and hulls[0].is_equal_approx(
			Vector4(hull.x / WakeField.UNIT, hull.y / WakeField.UNIT, hull.z, hull.w)
		)
		and crew.wake_waterline() == HullWaterline.from_shape(hull, shape)
		and crew.front_thrust() == 0.0
		and crew.stern_push() == 0.0
	)
	crew.free()
	return valid
