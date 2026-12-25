extends "res://player/ground_step.gd"
## A pony's motor starts an uphill stride at one millimetre a frame.
## A rounded hoof-height lip can stop move_and_slide on contact before
## that tiny single-frame test sees the riser. Count only the requested
## forward travel that the controller did not achieve on the last move.
## The common sweep still checks the full collision hull and landing.
var _at := Vector3.INF
var _request := Vector3.ZERO
var _frame := 0

func cross(pony: CharacterBody3D, delta: float, height: float, feet: Callable) -> bool:
	var asked := pony.velocity.slide(Vector3.UP) * delta
	var distance := asked.length()
	var now := Engine.get_physics_frames()
	if distance < .00005 or not pony.is_on_floor() or pony.velocity.y > .01:
		_request = Vector3.ZERO
		return false
	var direction := asked / distance
	var due := .0
	if now == _frame+1 and _at.is_finite() and _request.normalized().dot(direction) > .95:
		var advanced := maxf(0., (pony.global_position-_at).dot(direction))
		due = clampf(_request.dot(direction)-advanced,0.,.10)
	_frame = now
	_at = pony.global_position
	_request = direction*(distance+due)
	# The common solver has its own limited credit counter for players.
	# A single request may never be banked by both counters.
	reset()
	if not move(pony, delta*(distance+due)/distance, height, feet): return false
	_request = Vector3.ZERO
	return true

