class_name QuayModel
extends RefCounted
## A timber jetty out to a wharf the boats lie alongside (the boats themselves
## are MarineTraffic's): bollards and tyre fenders along its face, and
## floodlights for working in the dark. A fish quay has a fish shed and stacked
## totes on it and a hoist over the water; the pilot station its pilot house,
## with a lookout and radar mast.


static func build(
	q: MapData.Wharf, r: RandomNumberGenerator, glows: GlowBuilder, perch: Callable
) -> ArrayMesh:
	var plank := Color(0.5, 0.42, 0.33)
	var cap := Color(0.6, 0.6, 0.57)
	var tyre := Color(0.1, 0.1, 0.11)
	var steel := Color(0.35, 0.36, 0.38)
	var fish := q is MapData.FishQuay
	var mb := MeshBuilder.new()
	mb.xform = q.xform()
	glows.xform = mb.xform
	var deck := 3.6
	var face := Layout.QUAY_FACE_U
	var back := Layout.QUAY_JETTY_END - 6.0
	var hh := Layout.QUAY_HALF
	# The jetty, on its pilings.
	mb.box(Vector3(0, deck - 0.45, (back - 6.0) * 0.5), Vector3(12.0, 0.9, back + 6.0), plank)
	var u := 0.0
	while u < back:
		for side: float in [-5.4, 5.4]:
			mb.box(Vector3(side, -4.8, u), Vector3(0.9, 16.2, 0.9), ModelPalette.WOOD)
		u += 9.0
	# The wharf: a heavy timber deck with a concrete cap along its face.
	var mid := (back + face) * 0.5
	mb.box(Vector3(0, deck - 0.6, mid), Vector3(hh * 2.0, 1.2, face - back), plank)
	# The cap starts on the deck and the lower facing ends at its underside.
	# All three fronts share a plane, so their height bands must meet edge to edge.
	mb.box(Vector3(0, deck + 0.135, face - 1.05), Vector3(hh * 2.0, 0.27, 2.1), cap)
	mb.box(Vector3(0, deck - 2.85, face - 0.24), Vector3(hh * 2.0, 3.3, 0.48), ModelPalette.WOOD)
	var v := -hh + 1.2
	while v <= hh - 0.9:
		mb.box(Vector3(v, -5.4, face - 0.6), Vector3(1.08, 16.8, 1.08), ModelPalette.WOOD)
		mb.box(Vector3(v, -4.8, back + 0.9), Vector3(0.96, 16.2, 0.96), ModelPalette.WOOD)
		v += 9.6
	# Tyre fenders hung along the face, and bollards for the boats' lines.
	v = -hh + 4.5
	while v < hh - 3.0:
		mb.box(Vector3(v, 0.9, face + 0.36), Vector3(2.25, 2.25, 0.78), tyre)
		mb.box(Vector3(v, 0.9, face + 0.78), Vector3(1.2, 1.2, 0.12), Color(0.03, 0.03, 0.03))
		v += 10.8 + r.randf() * 3.6
	var spread := (Layout.QUAY_BERTH_SPACING if fish else Layout.STATION_BERTH_SPACING) * 0.37
	for b in q.berths():
		for o: float in [-spread, 0.0, spread]:
			var bp := Vector3(q.berth_v(b) + o, deck + 0.27, face - 1.35)
			mb.cylinder(bp, 0.51, 0.45, 1.2, 8, Color(0.16, 0.17, 0.18))
			mb.cylinder(bp + Vector3(0, 1.2, 0), 0.72, 0.72, 0.21, 8, Color(0.16, 0.17, 0.18))
	if fish:
		_fish_quay_props(mb, q, r, deck, back, face, hh, perch)
	else:
		_pilot_station_props(mb, q, deck, back, face, hh, glows, perch)
	# Floodlights on poles, lighting the wharf and the boats alongside (at the
	# pilot station, only at the end away from the pilot house).
	for fv: float in [-hh + 12.0, hh - 12.0]:
		if not fish and signf(fv) == -q.side:
			continue
		var pole := Vector3(fv, deck, back + 1.8)
		mb.box(pole + Vector3(0, 10.5, 0), Vector3(0.6, 21.0, 0.6), steel)
		mb.box(pole + Vector3(0, 21.0, 0.9), Vector3(2.7, 1.05, 1.5), Color(0.25, 0.26, 0.27))
		mb.box(
			pole + Vector3(0, 20.58, 1.26),
			Vector3(2.25, 0.24, 0.9),
			ModelLights.lamp_glass(GlowBuilder.LED)
		)
		glows.glow(
			pole + Vector3(0, 20.55, 1.35),
			GlowBuilder.LED,
			0.96,
			7.0,
			true,
			0.0,
			Vector3(0, 0, 1),
			ModelLights.LAMP_ON_AT
		)
		glows.pool(
			Vector3(fv * 0.85, deck + 0.15, (back + face) * 0.5 + 3.0), GlowBuilder.LED, 22.5, 0.22
		)
		var top := mb.xform * (pole + Vector3(0, 21.6, 0.9))
		perch.call(top, top, 0.0, Seagulls.Kind.LAMP)
	perch.call(
		mb.xform * Vector3(-hh + 3.0, deck + 0.48, face - 1.05),
		mb.xform * Vector3(hh - 3.0, deck + 0.48, face - 1.05),
		0.0,
		Seagulls.Kind.DOLPHIN
	)
	return mb.commit()


## The fish shed at one end, its big door onto the wharf, totes stacked about,
## and a hoist for landing the catch.
static func _fish_quay_props(
	mb: MeshBuilder,
	q: MapData.Wharf,
	r: RandomNumberGenerator,
	deck: float,
	back: float,
	face: float,
	hh: float,
	perch: Callable
) -> void:
	var shed_wall := Color(0.6, 0.24, 0.19)
	var trim := Color(0.9, 0.89, 0.84)
	var totes := [Color(0.18, 0.38, 0.66), Color(0.9, 0.48, 0.14), Color(0.86, 0.86, 0.82)]
	# The fish shed at one end, its big door onto the wharf.
	var sv := -q.side * (hh - 24.0)
	var sz := Vector3(33.0, 9.0, 13.8)
	var sc := Vector3(sv, deck + sz.y * 0.5, back + sz.z * 0.5 + 0.9)
	mb.box(sc, sz, shed_wall)
	mb.box(
		sc + Vector3(0, -1.05, sz.z * 0.5 + 0.03), Vector3(9.6, 6.9, 0.12), shed_wall.darkened(0.45)
	)
	for wv: float in [-11.4, 11.4]:
		mb.box(
			sc + Vector3(wv, 1.2, sz.z * 0.5 + 0.03), Vector3(3.0, 2.1, 0.12), ModelPalette.WINDOW
		)
	mb.box(sc + Vector3(0, sz.y * 0.5 - 0.18, 0), Vector3(sz.x + 0.3, 0.36, sz.z + 0.3), trim)
	var ry := deck + sz.y
	var rx := sz.x * 0.5 + 0.75
	var rz := sz.z * 0.5 + 1.05
	var roof := Color(0.3, 0.31, 0.33)
	var l0 := sc + Vector3(-rx, ry - sc.y, -rz)
	var l1 := sc + Vector3(rx, ry - sc.y, -rz)
	var f0 := sc + Vector3(-rx, ry - sc.y, rz)
	var f1 := sc + Vector3(rx, ry - sc.y, rz)
	var t0 := sc + Vector3(-rx, ry - sc.y + 4.5, 0)
	var t1 := sc + Vector3(rx, ry - sc.y + 4.5, 0)
	mb.quad(l0, t0, t1, l1, roof, Vector3(0, 1, -1))
	mb.quad(f0, f1, t1, t0, roof, Vector3(0, 1, 1))
	mb.quad(l0, l1, f1, f0, roof.darkened(0.4), Vector3.DOWN)
	for e: float in [-1.0, 1.0]:
		var ex := sc.x + e * sz.x * 0.5
		mb.tri(
			Vector3(ex, ry, sc.z - sz.z * 0.5),
			Vector3(ex, ry, sc.z + sz.z * 0.5),
			Vector3(ex, ry + 4.2, sc.z),
			shed_wall,
			Vector3(e, 0, 0)
		)
	perch.call(
		mb.xform * Vector3(sc.x - rx + 1.8, ry + 4.5, sc.z),
		mb.xform * Vector3(sc.x + rx - 1.8, ry + 4.5, sc.z),
		0.0,
		Seagulls.Kind.ROOF
	)
	# Fish totes stacked about the wharf.
	for k in 9:
		var tv := r.randf_range(-hh + 9.0, hh - 9.0)
		if absf(tv - sv) < sz.x * 0.5 + 4.5:
			continue
		var tu := r.randf_range(back + 3.0, face - 6.6)
		var high := r.randi_range(1, 4)
		var col: Color = totes[r.randi_range(0, totes.size() - 1)]
		for t in high:
			mb.box(
				Vector3(tv, deck + 0.9 + t * 1.65, tu),
				Vector3(3.6, 1.56, 2.4),
				col.darkened(r.randf() * 0.15)
			)
	# A hoist for landing the catch, its boom out over the berths.
	var hv := q.side * 6.0
	mb.box(Vector3(hv, deck + 7.8, face - 3.6), Vector3(1.05, 15.6, 1.05), Color(0.85, 0.72, 0.18))
	var saved := mb.xform
	mb.xform = saved * Transform3D(Basis(Vector3.RIGHT, -0.55), Vector3(hv, deck + 1.0, face - 1.2))
	mb.box(Vector3(0, 0, 9.0), Vector3(0.72, 0.72, 19.2), Color(0.85, 0.72, 0.18))
	mb.xform = saved
	mb.box(Vector3(hv, deck + 8.4, face + 12.0), Vector3(0.09, 4.2, 0.09), Color(0.2, 0.2, 0.2))
	var hook := mb.xform * Vector3(hv, deck + 15.6, face - 3.6)
	perch.call(hook, hook, 0.0, Seagulls.Kind.LAMP)


## The pilot house at one end of the wharf (where the pilots wait between ships
## and the boats' crews keep watch), a lookout mast with the radar and a
## windsock, a liferaft and lifebuoys.
static func _pilot_station_props(
	mb: MeshBuilder,
	q: MapData.Wharf,
	deck: float,
	back: float,
	face: float,
	hh: float,
	glows: GlowBuilder,
	perch: Callable
) -> void:
	var wall := Color(0.92, 0.91, 0.87)
	var band := Color(0.86, 0.33, 0.1)
	var roof := Color(0.22, 0.24, 0.27)
	var sv := -q.side * (hh - 21.0)
	var sz := Vector3(27.0, 16.8, 14.4)
	var sc := Vector3(sv, deck + sz.y * 0.5, back + sz.z * 0.5 + 0.9)
	mb.box(sc, sz, wall)
	# An orange band at the eaves and round the ground floor, windows all round,
	# the upper floor's the watch room.
	mb.box(sc + Vector3(0, sz.y * 0.5 - 0.9, 0), Vector3(sz.x + 0.18, 1.8, sz.z + 0.18), band)
	mb.box(
		sc + Vector3(0, -sz.y * 0.5 + 0.75, 0),
		Vector3(sz.x + 0.18, 1.5, sz.z + 0.18),
		band.darkened(0.2)
	)
	mb.box(sc + Vector3(0, 3.6, 0), Vector3(sz.x + 0.12, 3.3, sz.z - 2.4), ModelPalette.WINDOW_LIT)
	mb.box(sc + Vector3(0, 3.6, 0), Vector3(sz.x - 2.4, 3.3, sz.z + 0.12), ModelPalette.WINDOW_LIT)
	for wv: float in [-7.8, 7.8]:
		mb.box(
			sc + Vector3(wv, -3.6, sz.z * 0.5 + 0.03), Vector3(4.2, 2.7, 0.12), ModelPalette.WINDOW
		)
	# Seat the door on the projecting ground-floor band.
	mb.box(sc + Vector3(0, -5.25, sz.z * 0.5 + 0.15), Vector3(3.3, 6.3, 0.12), band.darkened(0.45))
	# A flat roof with a rail, the mast on it.
	var ry := deck + sz.y
	mb.box(Vector3(sc.x, ry + 0.24, sc.z), Vector3(sz.x + 1.5, 0.48, sz.z + 1.5), roof)
	for e: float in [-1.0, 1.0]:
		mb.box(
			Vector3(sc.x, ry + 1.8, sc.z + e * (sz.z * 0.5 + 0.6)),
			Vector3(sz.x + 1.2, 0.18, 0.18),
			wall
		)
		mb.box(
			Vector3(sc.x + e * (sz.x * 0.5 + 0.6), ry + 1.8, sc.z),
			Vector3(0.18, 0.18, sz.z + 1.2),
			wall
		)
	var mast := Vector3(sc.x + q.side * 7.5, ry, sc.z)
	mb.box(mast + Vector3(0, 9.0, 0), Vector3(0.6, 18.0, 0.6), wall)
	mb.box(mast + Vector3(0, 13.8, 0), Vector3(4.8, 0.24, 0.24), wall)
	mb.box(mast + Vector3(0, 15.9, 0), Vector3(0.9, 0.9, 0.9), roof)
	mb.box(mast + Vector3(0, 16.65, 0), Vector3(7.2, 0.36, 1.05), wall)
	ModelLights.add_lantern(mb, mast + Vector3(0, 18.0, 0), GlowBuilder.RED, 2.7)
	glows.glow(
		ModelLights.lantern_glow_at(mast + Vector3(0, 18.0, 0), 2.7),
		GlowBuilder.RED,
		0.48,
		5.0,
		true,
		0.0,
		Vector3.ZERO,
		ModelLights.LAMP_ON_AT
	)
	# The windsock, streaming off the yard.
	var sock := mast + Vector3(2.4, 13.8, 0)
	mb.box(sock + Vector3(1.35, -0.3, 0), Vector3(2.7, 0.9, 0.9), band)
	mb.box(sock + Vector3(3.3, -0.54, 0), Vector3(1.5, 0.6, 0.6), wall)
	var top := mb.xform * (mast + Vector3(0, 19.2, 0))
	perch.call(top, top, 0.0, Seagulls.Kind.LAMP)
	perch.call(
		mb.xform * Vector3(sc.x - sz.x * 0.5 + 1.5, ry + 0.6, sc.z),
		mb.xform * Vector3(sc.x + sz.x * 0.5 - 1.5, ry + 0.6, sc.z),
		0.0,
		Seagulls.Kind.ROOF
	)
	# A liferaft canister in its cradle and lifebuoys on posts along the face.
	var lr := Vector3(-sv * 0.35, deck + 1.2, back + 4.2)
	mb.box(lr, Vector3(4.8, 1.5, 2.7), Color(0.3, 0.32, 0.34))
	mb.cylinder(lr + Vector3(0, 0.75, 0), 1.2, 1.2, 1.5, 8, Color(0.95, 0.95, 0.93))
	for lv: float in [-hh * 0.5, hh * 0.5]:
		mb.box(Vector3(lv, deck + 1.8, face - 3.0), Vector3(0.36, 3.6, 0.36), Color(0.2, 0.2, 0.22))
		mb.box(Vector3(lv, deck + 3.0, face - 2.76), Vector3(2.1, 2.1, 0.3), band)
		mb.box(
			Vector3(lv, deck + 3.0, face - 2.7), Vector3(1.05, 1.05, 0.36), Color(0.2, 0.2, 0.22)
		)
