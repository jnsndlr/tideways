extends "res://tests/rule_test_case.gd"
## Recheck the finished terrain, independently of the shore survey. On seed
## 4242 terminal fill used to bury Driftwood's four visitor berths.


func _initialize() -> void:
	var generator := MapGenerator.new()
	var region := generator.generate(4242)
	var driftwood := 0
	for marina in region.marinas:
		var town := region.islands[marina.island].name
		if town == "Driftwood":
			driftwood += 1
			check(marina.slips.is_empty(), "Moving the visitor pier adds no resident fleet")
			check(marina.berths() == 4, "All four visitor berths remain available")
		for berth in marina.berths():
			var v := marina.berth_v(berth)
			# Sample beyond both ends of a visitor, from mooring to approach.
			var u := Layout.MARINA_BERTH_U - 8.0
			while u <= Layout.MARINA_APPROACH_U + 18.0:
				var at := marina.at(u, v)
				var depth := -generator.terrain.height_v(at)
				if depth < 6.0:
					check(false, "%s berth %d has %.2f m depth at %s" % [town, berth, depth, at])
					break
				u += 1.0
	check(driftwood == 1, "Driftwood keeps its marina after terminal grading")
	finish()
