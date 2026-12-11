class_name FerryLayUp
extends RefCounted
## The berth, manual orders and scheduled return for one ferry.
## The ferry supplies available slips and the clearance to begin a physical shift.

signal berth_changed

# FREE: sailing on her own, off every route
enum Berth { WORKING, TO_TIE_UP, TIED_UP, TO_WORKING, DELIVERING, FREE }

## Minutes between sailings that justify freeing the working slip.
const GAP_TIE_UP := 150.0
## Minutes to spare on return, before boarding opens.
const GAP_MARGIN := 5.0

var shift := SlipShift.new()
var berth := Berth.WORKING:
	set(value):
		if value != berth:
			berth = value
			berth_changed.emit()
var tie_up := -1
var lay_up_requested := false
var return_requested := false
var gap_due := -1.0  # Next scheduled sailing during a gap; negative for a manual lay-up.


func request_lay_up() -> void:
	if berth == Berth.DELIVERING:
		return
	return_requested = false
	gap_due = -1.0
	if berth == Berth.WORKING:
		lay_up_requested = true


func request_return() -> void:
	if berth == Berth.DELIVERING:
		return
	lay_up_requested = false
	if berth != Berth.WORKING:
		return_requested = true


func between_sailings() -> bool:
	return gap_due >= 0.0


func in_service() -> bool:
	return (berth == Berth.WORKING or between_sailings()) and not lay_up_requested


func can_sell() -> bool:
	return is_laid_up()


func is_laid_up() -> bool:
	return berth == Berth.TIED_UP and not between_sailings() and not return_requested


func reschedule_gap(departure: float) -> void:
	gap_due = departure
	return_requested = false


static func long_enough_gap(departure: float, now: float) -> bool:
	return departure >= 0.0 and departure - now >= GAP_TIE_UP


func check_return_time(now: float, boarding_minutes: float, shift_minutes: float) -> void:
	if between_sailings() and now >= gap_due - boarding_minutes - GAP_MARGIN - shift_minutes:
		return_requested = true


func leave_working_slip(slip: int, departure := -1.0) -> void:
	tie_up = slip
	gap_due = departure
	lay_up_requested = false
	berth = Berth.TO_TIE_UP


func leave_tie_up() -> void:
	return_requested = false
	berth = Berth.TO_WORKING


## Install the validated berth, publishing the change after its associated orders are ready.
func restore_berth(
	location: Berth, slip: int, requested: bool, returning: bool, departure: float
) -> void:
	tie_up = slip
	lay_up_requested = requested
	return_requested = returning
	gap_due = departure
	berth = location


func finish_shift() -> void:
	if berth == Berth.TO_TIE_UP:
		berth = Berth.TIED_UP
	elif berth == Berth.TO_WORKING:
		berth = Berth.WORKING
		gap_due = -1.0


## The approach and progress of an active maneuver between slips at the same terminal.
class SlipShift:
	var path: SlipShiftPath
	var start_basis := Basis()  # her basis as she set off
	var shoreward := Vector3.ZERO  # her shoreward heading as she set off
	var yaw := 0.0  # how far she has turned from _shift_basis (eased)
	var churn := 0.0  # how hard her props work moving slips, 0..1
	var distance := 0.0

	func begin(pose: Transform3D, to: Vector3, town: MapData.Town, half_length: float) -> void:
		path = SlipShiftPath.build(pose.origin, to, town, half_length)
		start_basis = pose.basis
		shoreward = -town.dock_dir
		shoreward.y = 0.0
		shoreward = shoreward.normalized()
		distance = 0.0
		yaw = 0.0
		churn = 0.0

	func advance_pose(current_pose: Transform3D, delta: float) -> Transform3D:
		var s := distance
		var points := path.points
		var pos := points[-1]
		var tangent := Vector3.ZERO
		for k in range(1, points.size()):
			var seg := points[k].distance_to(points[k - 1])
			if s <= seg or k == points.size() - 1:
				pos = points[k - 1].lerp(points[k], clampf(s / maxf(seg, 0.001), 0.0, 1.0))
				# Look a little ahead along the path so the heading doesn't kink at each point.
				var j := mini(k + 2, points.size() - 1)
				var i := maxi(k - 3, 0)
				if k < path.back_count:
					j = mini(j, path.back_count - 1)
					tangent = points[i] - points[j]  # going astern: her bow points away from her way
				else:
					i = maxi(i, path.back_count - 1)
					tangent = points[j] - points[i]
				break
			s -= seg
		tangent.y = 0.0
		var xf := current_pose
		xf.origin = pos
		if tangent.length_squared() > 1e-6 and shoreward != Vector3.ZERO:
			var t := tangent.normalized()
			var target := atan2(shoreward.cross(t).y, shoreward.dot(t))
			yaw = lerp_angle(yaw, target, 1.0 - exp(-delta * 10.0))
			if distance >= path.length - 0.01:
				yaw = 0.0
			xf.basis = Basis(Vector3.UP, yaw) * start_basis
		return xf
