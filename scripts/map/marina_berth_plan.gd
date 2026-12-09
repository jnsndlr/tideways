class_name MarinaBerthPlan
extends RefCounted
## Region-owned dock geometry and occupied slots, in traversal order.
## The plan contains no references to its region, terrain or marina.


class Slot:
	var fs: float
	var j: int
	var cover := -1  # -1 uncovered, 0 open boathouse, 1 enclosed
	var occupied := false
	var sail := false
	var model := ""
	var yaw := 0.0


class Branch:
	var bv: float
	var dir: float
	var n: int
	var furniture_state: int
	var slots: Array[Slot] = []


var reach: Array[float] = []
var branches: Array[Branch] = []
## Outer branch on each available side, as [lateral position, side, length in runs].
var outer: Array = []
