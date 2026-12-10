class_name VehicleFactory
extends RefCounted
## Paint and assemble a resolved vehicle. Only this private copy of the random
## stream is visible here. The simulation has already selected any trailer.


static func create(spec: VehicleSpec, appearance: RandomNumberGenerator) -> Vehicle:
	if spec.model.is_empty():
		return _build(spec, appearance.randi_range(0, RoadVehicleModel.CAR_COLORS.size() - 1), -1)
	var paint := RoadVehicleModel.pick_paint(appearance.randf())
	var trailer_paint := -1
	if not spec.trailer.is_empty():
		appearance.randf()  # Skip the historical trailer choice to preserve seeded liveries.
		trailer_paint = RoadVehicleModel.pick_paint(appearance.randf())
	return _build(spec, paint, trailer_paint)


static func from_parts(
	truck: bool, model: String, paint: int, trailer := "", trailer_paint := -1
) -> Vehicle:
	var spec := VehicleSpec.from_parts(truck, model, trailer)
	if spec == null:
		return null
	if not model.is_empty() and not ResourceLoader.exists(RoadVehicleModel.ASSET):
		return null
	var count := (
		RoadVehicleModel.CAR_COLORS.size() if model.is_empty() else RoadVehicleModel.PAINTS.size()
	)
	if paint < 0 or paint >= count:
		return null
	if trailer.is_empty():
		if trailer_paint != -1:
			return null
	elif trailer_paint < 0 or trailer_paint >= count:
		return null
	return _build(spec, paint, trailer_paint)


static func _build(spec: VehicleSpec, paint: int, trailer_paint: int) -> Vehicle:
	var mesh: Mesh
	var tow: MeshInstance3D
	if spec.model.is_empty():
		mesh = (
			RoadVehicleModel.classic_truck(paint)
			if spec.truck
			else RoadVehicleModel.classic_car(paint)
		)
	else:
		mesh = RoadVehicleModel.body_mesh(spec.model, paint)
		if not spec.trailer.is_empty():
			tow = _body(RoadVehicleModel.body_mesh(spec.trailer, trailer_paint))
	var vehicle := Vehicle.new()
	vehicle.setup(spec, _body(mesh), tow)
	vehicle.body_paint = paint
	vehicle.trailer_paint = trailer_paint
	return vehicle


static func _body(mesh: Mesh) -> MeshInstance3D:
	var body := MeshInstance3D.new()
	body.mesh = mesh
	return body
