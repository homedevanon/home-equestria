extends "res://player/pony_kisser.gd"

var _reaching: Node3D
var _start_pitch := NAN
var _looked_away_from_reach := false

func _physics_step(delta: float) -> void:
	super(delta)
	# On desktop there is no tracked carry. Still clear an existing
	# reach once if a controller disappears during a session.
	if controller == null and _reaching == null and is_nan(_start_pitch): return
	if not _down:
		_start_pitch = NAN
		_looked_away_from_reach = false
	if not is_instance_valid(controller) or not is_instance_valid(camera) or not camera.global_transform.is_finite() \
			or (not _down and not is_instance_valid(_active)):
		_clear_reach()
		return
	var grabber := get_node_or_null("../PonyGrabber")
	var actor: Node3D = grabber.wheel_cradled() if grabber != null and grabber.has_method("wheel_cradled") else null
	if actor != _reaching: _clear_reach()
	if actor == null: return
	var kissing: bool = is_instance_valid(_active) and _active.mare == actor and _active.kind == "kiss"
	if not kissing and (_used_hold or is_instance_valid(_active) or not _welcomes_reach(actor)):
		_clear_reach()
		return
	var face := camera.global_basis.orthonormalized()
	var pitch := face.get_euler().x
	if is_nan(_start_pitch): _start_pitch = pitch
	if absf(pitch - _start_pitch) > deg_to_rad(CRADLE_LOOK_AWAY): _looked_away_from_reach = true
	if _looked_away_from_reach:
		_clear_reach()
		return
	_reaching = actor
	var carry: Object = actor.carry
	carry.kiss_reach_eye = camera.global_position
	carry.kiss_reach_side = face.x * 0.032
	carry.kiss_reach_away = -face.z
	carry.kiss_reach_goal = mouth_world() - face.z * CRADLE_LIPS_OUT

func _welcomes_reach(actor: Node3D) -> bool:
	if actor.identity == null or actor.identity.filly or actor.sleeping or _young_player() or actor.has_meta("spa_client"): return false
	var runtime: Node = actor.get_meta("relationship_runtime") if actor.has_meta("relationship_runtime") else null
	return is_instance_valid(runtime) and runtime.get("bonds") != null and runtime.bonds.welcomes(str(actor.get_meta("relationship_id", "")), "kiss")

func _clear_reach() -> void:
	if is_instance_valid(_reaching): _reaching.carry.kiss_reach_goal = Vector3.INF
	_reaching = null

func _exit_tree() -> void:
	_clear_reach()
	super()
