class_name HarborTerrainSurvey
extends RefCounted
## Measures land and underwater clearance for a proposed harbor. Returns its
## surveyed shoreline position, or Vector3.INF when the footprint cannot fit.

const QUAY_DEPTH := -8.7  # the shallowest water a fish quay's boats come and go through


static func marina_shore(terrain: Terrain, island: MapData.Island, direction: Vector3) -> Vector3:
	var shore := _shore(terrain, island, direction)
	if shore == Vector3.INF:
		return Vector3.INF
	if (
		terrain.height_v(shore - direction * 12.0) < 0.9
		or terrain.height_v(shore - direction * 24.0) < 1.5
	):
		return Vector3.INF
	var lateral := Vector3.UP.cross(direction)
	if terrain.height_v(shore + direction * 18.0) > -0.9:
		return Vector3.INF
	for u in range(36, 150, 12):
		for v: float in [-33.0, -15.0, 0.0, 15.0, 33.0]:
			if terrain.height_v(shore + direction * float(u) + lateral * v) > -6.0:
				return Vector3.INF
	return shore if visitor_tracks_clear(terrain, shore, direction) else Vector3.INF


## Only the visitor tracks are fixed. On finished terrain, the dock planner
## trims optional branches independently, so dry land beside them is fine.
static func visitor_tracks_clear(terrain: Terrain, shore: Vector3, direction: Vector3) -> bool:
	var lateral := Vector3.UP.cross(direction)
	for i in Layout.MARINA_BERTHS:
		var v := MapData.Marina.visitor_offset(i)
		var u := Layout.MARINA_HEAD_U
		while u <= Layout.MARINA_APPROACH_U + 18.0:
			if terrain.height_v(shore + direction * u + lateral * v) > -6.0:
				return false
			u += 3.0
	return true


static func quay_shore(terrain: Terrain, island: MapData.Island, direction: Vector3) -> Vector3:
	var shore := _shore(terrain, island, direction)
	if shore == Vector3.INF:
		return Vector3.INF
	var lateral := Vector3.UP.cross(direction)
	for v: float in [-18.0, 0.0, 18.0]:
		if terrain.height_v(shore - direction * 15.0 + lateral * v) < 1.2:
			return Vector3.INF
	# The wharf stands over the water (or the foreshore), not dug into the hill.
	var wv := -Layout.QUAY_HALF
	while wv <= Layout.QUAY_HALF:
		if terrain.height_v(shore + direction * (Layout.QUAY_JETTY_END - 6.0) + lateral * wv) > 1.8:
			return Vector3.INF
		wv += 12.0
	# Deep enough for a trawler along the face, the lane and the runs either side.
	for u in range(int(Layout.QUAY_FACE_U) + 6, int(Layout.QUAY_LANE_U) + 42, 12):
		var v := -Layout.QUAY_RUN - 24.0
		while v <= Layout.QUAY_RUN + 24.0:
			if terrain.height_v(shore + direction * float(u) + lateral * v) > QUAY_DEPTH:
				return Vector3.INF
			v += 18.0
	return shore


static func _shore(terrain: Terrain, island: MapData.Island, direction: Vector3) -> Vector3:
	var center := Vector3(island.center.x, 0.0, island.center.y)
	var radius := 0.0
	while radius < island.radius * 1.8:
		var point := center + direction * radius
		if terrain.height_v(point) < 0.9:
			return point if radius >= 24.0 else Vector3.INF
		radius += 1.5
	return Vector3.INF
