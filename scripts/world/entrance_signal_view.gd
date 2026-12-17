extends MeshInstance3D
## The mast stands beside the approach. Tilt the lenses toward the town
## so the phase is legible from the road and the raised game camera.

const Gate = preload("res://scripts/sim/entrance_signal.gd")
const STEEL := Color("465461")
const HOUSING := Color("222d36")
var _gate: Gate
var _red: MeshInstance3D
var _green: MeshInstance3D


func _init(port: Terminal) -> void:
	_gate = port.sim.road_traffic.signals[port.town.key]
	transform = port.town.lot_offset().translated_local(Vector3(0, _height(port.town), Gate.STOP))
	var mb := MeshBuilder.new()
	var edge := -RoadMesh.ASPHALT_HALF - 1.5
	mb.cylinder(Vector3(edge, -1., 0), .24, .16, 9.4, 10, STEEL)
	mb.box(Vector3((edge - 2.) * .5, 8.2, 0), Vector3(-edge - 2., .28, .28), STEEL)
	for x: float in [-2.4]:
		mb.box(Vector3(x, 7.45, 0), Vector3(1.05, 1.94, .42), HOUSING)
	mesh = mb.commit()
	_red = _lights(7.88, Color("ff3425"))
	_green = _lights(7.03, Color("31ef93"))
	_process(0.)


func _height(town: MapData.Town) -> float:
	var local := town.lot_xform().affine_inverse()
	var near := Vector3(0, Layout.LOT_Y, Layout.LOT_BACK)
	for point in town.road_main_a + town.road_main_b:
		var far := local * point
		if far.z <= Gate.STOP:
			return remap(Gate.STOP, near.z, far.z, near.y, far.y)
		near = far
	return near.y


func _lights(y: float, color: Color) -> MeshInstance3D:
	var mb := MeshBuilder.new()
	for x: float in [-2.4]:
		mb.xform = Transform3D(Basis(Vector3.RIGHT, -PI / 3.), Vector3(x, y, -.24))
		mb.cylinder(Vector3.ZERO, .36, .36, .16, 12, color, color, 0., true)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.vertex_color_use_as_albedo = true
	var lenses := MeshInstance3D.new()
	lenses.mesh = mb.commit(lit)
	lenses.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lenses)
	return lenses


func _process(_delta: float) -> void:
	var stop := _gate.red()
	_red.visible = stop
	_green.visible = not stop
