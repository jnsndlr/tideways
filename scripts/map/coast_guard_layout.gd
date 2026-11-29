class_name CoastGuardLayout
extends RefCounted

const ISLAND := "Port Rosario"
const WEST := -PI * 0.5
## [model, x, z, yaw]: the cutter alongside the pier, the boats in the lifeboat houses.
const MOORED := [
	["national_security_cutter", 2482.6, -790.0, PI],
	["motor_lifeboat_47", 2506.0, -673.0, WEST],
	["response_boat_small", 2506.0, -645.0, WEST],
]
