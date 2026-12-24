extends RefCounted
## An active arm retains its original street and mouth indices through growth.
## A dirt to gravel change only affects shading. Paving can add sidewalks.
var arms := PackedInt32Array()
var edges := PackedInt32Array()
var paved := PackedByteArray()
var points := PackedVector3Array()
var directions := PackedVector3Array()
var widths := PackedFloat32Array()


func _init(
	indices: Array,
	stages: PackedInt32Array,
	ends: PackedVector3Array,
	headings: PackedVector3Array,
	shoulders: PackedFloat32Array
) -> void:
	for i in indices.size():
		var edge: int = indices[i]
		if stages[edge] < 0:
			continue
		arms.append(i)
		edges.append(edge)
		paved.append(int(stages[edge] == TownStreetSurface.Stage.PAVED))
		points.append(ends[i])
		directions.append(headings[i])
		widths.append(shoulders[i])


func same_shape(other: RefCounted) -> bool:
	return other != null and edges == other.edges and paved == other.paved


## A reserved turn exists only when both of its original arms are open.
func turn(pair: Vector2i) -> Vector2i:
	var a := arms.find(pair.x)
	var b := arms.find(pair.y)
	return Vector2i(a, b) if a >= 0 and b >= 0 else Vector2i(-1, -1)


## Select the paved inside corner on a downhill freight approach.
func freight_corner() -> Vector2i:
	var pair := Vector2i(-1, -1)
	for i in arms.size():
		if not paved[i]:
			continue
		for j in arms.size():
			if paved[j] and directions[i].cross(Vector3.UP).dot(directions[j]) > .4:
				pair = Vector2i(i, j)
	return pair
