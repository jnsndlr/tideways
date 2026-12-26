class_name CaptainCast
extends RefCounted
## The authored captains, in the order an opening fleet is staffed.
## Stats: seamanship, leadership, efficiency, hospitality, safety (Captain.Stat).

## Open-water speed by personality, times the class's cruise.
const PERSONALITIES := {
	"Lead Foot": 1.12,
	"Old Salt": 1.02,
	"Strict": 1.0,
	"Mentor": 1.0,
	"Host": 0.97,
	"Greenhorn": 0.95,
	"Steady Hand": 0.94,
	"Penny Pincher": 0.92,
}

const PEOPLE := [
	[
		"haugland",
		"Nils Haugland",
		"Lead Foot",
		[5, 6, 3, 5, 4],
		28,
		"Fast in open water, and burns the fuel to prove it"
	],
	[
		"tran",
		"Bo Tran",
		"Steady Hand",
		[9, 5, 6, 5, 7],
		36,
		"Quick, sure dockings, easy pace at sea"
	],
	[
		"pruitt",
		"Dot Pruitt",
		"Old Salt",
		[9, 6, 7, 3, 8],
		38,
		"Forty years on these waters, short with passengers"
	],
	[
		"babich",
		"Ray Babich",
		"Penny Pincher",
		[5, 4, 9, 3, 5],
		29,
		"Counts every gallon and never hurries"
	],
	[
		"agbayani",
		"Connie Agbayani",
		"Host",
		[5, 7, 5, 9, 6],
		36,
		"Knows the regulars by name, and they come back"
	],
	[
		"stubbs",
		"Merle Stubbs",
		"Old Salt",
		[7, 3, 5, 2, 6],
		25,
		"Handles a boat well and a crew badly"
	],
	["hamada", "Yuki Hamada", "Strict", [7, 8, 7, 4, 9], 40, "By the book, and the boat shows it"],
	[
		"zuvich",
		"Teresa Zuvich",
		"Mentor",
		[6, 9, 5, 7, 7],
		39,
		"Runs the smoothest car deck in the islands"
	],
	[
		"fenske",
		"Lyle Fenske",
		"Greenhorn",
		[3, 3, 4, 5, 4],
		18,
		"New to command, cheap and willing"
	],
	["dooley", "Pat Dooley", "Host", [4, 5, 3, 8, 3], 23, "Great company, hard on the paintwork"],
	["gill", "Sunny Gill", "Greenhorn", [4, 5, 5, 6, 5], 22, "Newly licensed and learning fast"],
	["kvamme", "Arne Kvamme", "Lead Foot", [7, 4, 2, 4, 3], 25, "Quick everywhere, gentle nowhere"],
]


## Fresh captains for one company. Experience belongs to that company's copies.
static func build() -> Array[Captain]:
	var cast: Array[Captain] = []
	for row: Array in PEOPLE:
		var person := Captain.new()
		person.id = row[0]
		person.name = row[1]
		person.personality = row[2]
		person.sea = PERSONALITIES[row[2]]
		person.base_stats.assign(row[3])
		person.base_wage = row[4]
		person.strength = row[5]
		cast.append(person)
	return cast
