extends RefCounted
## Open lanes, gravel reserves and the short paved connection to the booth row.
const ASPHALT := Color(0.26, 0.27, 0.29)
const READER_RUN := 11.7


static func build(mb: MeshBuilder, isl: MapData.Town, open: Array[float]) -> void:
	var hw := isl.lot_half_width
	var ly := Layout.LOT_Y
	var mid_u := (Layout.LOT_FRONT + Layout.LOT_BACK) * .5
	if isl.open_lanes > 0:
		# Only the lanes in use are paved; the rest of the site is graded gravel.
		mb.box(
			Vector3(0, ly - 0.95, mid_u),
			Vector3(hw * 2.0, 1.8, Layout.LOT_LENGTH),
			PavingCrew.GRAVEL.darkened(0.1)
		)
		var lo := minf(
			open.front() - Layout.LANE_WIDTH * 0.5, -Layout.EXIT_CLEAR + Layout.LANE_WIDTH * 0.5
		)
		var hi := maxf(
			open.back() + Layout.LANE_WIDTH * 0.5, Layout.EXIT_CLEAR - Layout.LANE_WIDTH * 0.5
		)
		if isl.plaza and isl.plaza.trial_approach:
			var width := Layout.LANE_WIDTH * .5
			var run := READER_RUN
			for x in [
				Vector2(maxf(-hw, isl.plaza.apron.readers[0] - width), lo),
				Vector2(hi, minf(hw, isl.plaza.apron.readers[-1] + width))
			]:
				if x.y > x.x:
					mb.box(
						Vector3((x.x + x.y) * .5, ly - .9, Layout.LOT_BACK + run * .5),
						Vector3(x.y - x.x, 1.8, run),
						ASPHALT
					)
		mb.box(
			Vector3((lo + hi) * 0.5, ly - 0.9, mid_u),
			Vector3(hi - lo, 1.8, Layout.LOT_LENGTH),
			ASPHALT
		)
	else:
		mb.box(Vector3(0, ly - 0.9, mid_u), Vector3(hw * 2.0, 1.8, Layout.LOT_LENGTH), ASPHALT)
