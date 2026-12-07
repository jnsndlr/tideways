class_name FerryLanding
extends RefCounted
## Hull angles and one-shot guide contacts for the current approach.

const BOUNCE_EASE := deg_to_rad(3.0)

var lie := 0.0
var askew := 0.0
var side := 0.0  # which way (her x) her landing end comes in off centre; 0 until chosen
var approach_angle := 0.0  # how far askew (radians)
var bounce := 0.0  # rebound off a dolphin, added to _askew (radians)
var struck := false  # already hit a dolphin this landing
var kicked := false  # already kicked off a wing wall this landing
var bob_time := 0.0


func reset_approach() -> void:
	side = 0.0
	askew = 0.0
	struck = false
	kicked = false


func ease_bounce(delta: float) -> void:
	bounce = move_toward(bounce, 0.0, delta * maxf(BOUNCE_EASE, absf(bounce) * 1.5))
