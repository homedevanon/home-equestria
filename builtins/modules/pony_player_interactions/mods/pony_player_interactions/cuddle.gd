extends Node
## The game's C cuddle for the player's pony. The game's cuddle input (world/relationships/cuddle/player_input.gd) turns
## itself off for a pony (_available); this does what its C and its upkeep do, for the pony only, on the game's own
## sessions: its nearest pony (_nearest: a pony settled to cuddle on a couch, willing, in view), her can_begin / begin
## and end, her lying down first when she stands, the couch's own start when both share it, and the session ended when
## the player walks off. Her choice, her pose and the events of the cuddle stay the game's. The hand posing (drag) is
## the human's only.

const TYPING := preload("res://world/ui/typing_guard.gd")
const FLIGHT_INPUT := preload("res://player/wing_flight.gd")
## player_input.gd: the player walks off the cuddle past this speed (m/s); a stood pony asked to lie down is waited on
## this long (s) within PENDING_GAP (m).
const WALK_OFF := 0.3
const PENDING_SECONDS := 5.0
const PENDING_GAP := 2.5

var rig: Node3D
var form: Node
var _pending: Node
var _pending_time := 0.0
var _scan := 0.0
## For tests and debugging: the last C and what it did.
var last_cuddle := {}


func _ready() -> void:
	add_to_group("interaction_hint_sources")


func _input_node() -> Node:
	return get_tree().get_first_node_in_group("cuddle_input")


func _camera() -> Camera3D:
	var value: Variant = rig.get("camera") if is_instance_valid(rig) else null
	return value as Camera3D if value is Camera3D and is_instance_valid(value) else null


## player_input.gd _available without its form gate.
func _available() -> bool:
	if not is_instance_valid(rig) or _camera() == null or get_tree().paused: return false
	return rig.get("controls_locked") != true and rig.get("flying") != true and not rig.get_meta("knocked_down", false)


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo or (event as InputEventKey).physical_keycode != KEY_C: return
	if TYPING.active() or FLIGHT_INPUT.reserves_mouse(event, rig) or not _available(): return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var cuddle := _input_node()
	if cuddle == null or not cuddle.has_method("_nearest"): return
	var current: Variant = cuddle.get("current")
	if current is Node and is_instance_valid(current):
		(current as Node).call("end")
		cuddle.call("_release")
		cuddle.set("current", null)
		last_cuddle = {"ended": true}
		get_viewport().set_input_as_handled()
		return
	var candidate: Node = cuddle.call("_nearest")
	if candidate == null: return
	var mare: Node = candidate.get("mare")
	if bool(candidate.call("can_begin", rig)):
		var began: bool = candidate.call("begin", rig)
		if began: cuddle.set("current", candidate)
		last_cuddle = {"began": began, "pony": str(mare.name)}
	elif mare.call("is_held") != true and mare.call("grounded") == true and str((mare.call("posture_status") as Dictionary).get("requested", "")) == "stand":
		var nav: Node = mare.get_node_or_null("Navigator")
		if nav != null: nav.call("stay")
		if mare.call("request_posture", "lie_down") == true:
			_pending = candidate
			_pending_time = PENDING_SECONDS
			last_cuddle = {"asked_to_lie": true, "pony": str(mare.name)}
	get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	var cuddle := _input_node()
	if cuddle == null or not _available(): return
	var current: Variant = cuddle.get("current")
	if current is Node and is_instance_valid(current):
		var velocity: Variant = rig.get("velocity")
		if not bool((current as Node).get("enabled")) or (velocity is Vector3 and (velocity as Vector3).length() > WALK_OFF):
			(current as Node).call("end")
			cuddle.call("_release")
			cuddle.set("current", null)
		return
	if is_instance_valid(_pending):
		_pending_time -= delta
		var mare: Node3D = _pending.get("mare")
		if _pending_time <= 0.0 or mare.global_position.distance_to(rig.global_position) > PENDING_GAP:
			_pending = null
		elif bool((mare.call("posture_status") as Dictionary).get("settled", false)):
			if bool(_pending.call("begin", rig)): cuddle.set("current", _pending)
			_pending = null
		return
	# Both on one couch: the game's couch start (player_input.gd _physics_process).
	_scan -= delta
	if _scan > 0.0: return
	_scan = 0.25
	var seat: Node3D = rig.get("seat") as Node3D
	if seat == null or not seat.has_meta("couch"): return
	for session: Variant in cuddle.get("sessions"):
		if not (session is Node) or not is_instance_valid(session): continue
		var her: Node = (session as Node).get("mare")
		if not is_instance_valid(her) or not her.get_meta("couch_cuddle", false) or not bool((session as Node).call("can_begin", rig)): continue
		if bool((session as Node).call("begin", rig, seat.get_meta("couch"))):
			cuddle.set("current", session)
			break


func interaction_hint() -> Dictionary:
	if not _available() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return {}
	var cuddle := _input_node()
	if cuddle == null or not cuddle.has_method("_nearest"): return {}
	var current: Variant = cuddle.get("current")
	if current is Node and is_instance_valid(current): return {}
	var candidate: Node = cuddle.call("_nearest")
	if candidate == null: return {}
	var mare: Node3D = candidate.get("mare")
	return {"target": mare, "point": mare.call("listen_point"), "text": "C · Settle together", "outline": null}


## The cuddle ends with the pony form (switched off, the form gone).
func _exit_tree() -> void:
	var cuddle := _input_node()
	if cuddle == null: return
	var current: Variant = cuddle.get("current")
	if current is Node and is_instance_valid(current):
		(current as Node).call("end")
		cuddle.call("_release")
		cuddle.set("current", null)
