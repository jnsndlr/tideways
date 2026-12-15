extends RefCounted
## A milestone may use a reserved pad or a shop site. Both can predate
## the pavement. Leave rejected lots and their identities intact.
const KIND = MapData.TownLot.Kind
# Local XZ bounds including foundation and overhangs, rounded out to 10 cm.
# Keep the simulation art-free. The mesh check guards these dimensions.
const BOUNDS := {
	"sound_fish_market": Rect2(-3.4, -3, 6.8, 7.3),
	"harbor_inn": Rect2(-6.1, -3.8, 12.2, 9.6),
	"crab_wharf_shack": Rect2(-3.8, -5.5, 7.6, 8.6),
	"waterfront_depot": Rect2(-6.9, -4.8, 13.8, 9.6),
	"glass_hall": Rect2(-6, -3.9, 12.2, 9.5),
	"harbor_office": Rect2(-5.6, -3.3, 11.1, 8.6),
	"observatory": Rect2(-4.7, -4.7, 10.3, 9.4),
}


static func claim_landmark(town: MapData.Town, model: String) -> MapData.TownLot:
	var bounds: Rect2 = BOUNDS.get(model, Rect2(-8.5, -8.5, 17, 17))
	var pad := claim(town, KIND.LANDMARK, bounds)
	return pad if pad else claim(town, KIND.COMMERCIAL, bounds)


static func claim(town: MapData.Town, kind: int, bounds := Rect2()) -> MapData.TownLot:
	for lot in town.growth_lots:
		if lot.occupied or lot.kind != kind:
			continue
		if town.plaza and bounds.has_area() and _on_apron(town.plaza, lot, bounds):
			continue
		lot.occupied = true
		return lot
	return null


static func _on_apron(plan: RefCounted, lot: MapData.TownLot, bounds: Rect2) -> bool:
	var pose := Transform3D(Basis(Vector3.UP, lot.yaw), lot.pos)
	var local: Transform3D = plan.square_frame * pose
	var corners := PackedVector2Array()
	var a := bounds.position
	var b := bounds.end
	for point: Vector2 in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		var p := local * (Vector3(point.x, 0, point.y) * lot.scale)
		corners.append(Vector2(p.x, p.z))
	return plan.apron.overlaps_footprint(corners)
