extends Node
## The pony's crouch: while the "ppi_crouch" key is held (V by default, rebound in the mod's Settings tab), the player's
## pony crouches. hoof_pose.gd lowers the body and bends the four legs back to their planted hooves (`crouch`, eased
## here toward 1 while the key is held and back to 0); the view drops with the head (view_lift.gd). She walks at the
## pony walk while crouched: the game's own "move_walk" action is held for her (desktop_player.gd _walking), with its
## tap toggle kept from firing on the release. Desktop only; not while she sits or lies, flies, swims, carries a pony,
## touches one, is seated or held in an act (the rig's controls locked, a kiss or lay hold), or while the player types.
## The game's own crouch flag goes with it (_tell_game), so other mods count a pony's crouch too.

const ACTION := &"ppi_crouch"
const WALK := &"move_walk"
## Down and up in this long (s).
const EASE_SECONDS := 0.25

var rig: Node3D
var form: Node
var pose: Node
var actions: Node
var carry: Node
## The mod's settings: "Crouch depth".
var settings: Object
## For tests and debugging: whether the key reads as held and the crouch allowed this frame.
var crouching := false
var _walk_held := false


func _ready() -> void:
	# Early in the idle frame: the pose reads this frame's `crouch` in the skeleton's update.
	process_priority = -10


func allowed() -> bool:
	if not is_instance_valid(rig) or not is_instance_valid(form): return false
	if rig.get("headset_view") == true or rig.get("flying") == true or rig.get("controls_locked") == true: return false
	if rig.get("_typing") == true or rig.has_meta("kiss_hold") or rig.has_meta("lay_hold"): return false
	var seat: Variant = rig.get("seat")
	if seat is Node and is_instance_valid(seat): return false
	var wings: Variant = rig.get("wing_flight")
	if wings is Object and (wings as Object).get("active") == true: return false
	var swim: Variant = rig.get("swimming")
	if swim is Object and (swim as Object).get("active") == true: return false
	if form.get("_seated") == true: return false
	if form.has_method("ground_posture") and not str(form.call("ground_posture")).is_empty(): return false
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true: return false
	var avatar: Variant = form.get("avatar")
	var posture: Variant = (avatar as Object).get("posture") if avatar is Object and is_instance_valid(avatar) else null
	if posture is Object and (posture as Object).has_method("active") and (posture as Object).call("active") == true: return false
	if is_instance_valid(carry) and carry.call("busy") == true: return false
	# The tongue's licks need no hoof pose, so they leave a crouch as it is.
	if is_instance_valid(actions) and not str(actions.get("action")) in ["", "lick", "lick_nose"]: return false
	return true


func _process(delta: float) -> void:
	if not is_instance_valid(pose):
		return
	crouching = InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION) and allowed()
	if settings != null: pose.set("crouch_depth", clampf(str(settings.call("get_value", "crouch_depth")).to_float(), 0.3, 2.0))
	var now := float(pose.get("crouch"))
	pose.set("crouch", move_toward(now, 1.0 if crouching else 0.0, delta / EASE_SECONDS))
	_hold_walk(crouching)
	_tell_game(crouching)


## The game's own crouch flag (desktop_player.gd `crouching`), which it keeps for a human only (Ctrl): set while she
## crouches, so a mod that reads the flag sees a pony's crouch too. For a pony nothing of the game's own acts on it.
func _tell_game(on: bool) -> void:
	if is_instance_valid(rig) and "crouching" in rig and rig.get("crouching") != on:
		rig.set("crouching", on)


func _hold_walk(on: bool) -> void:
	if on == _walk_held or not InputMap.has_action(WALK):
		return
	# The rig toggles its walk on a release within its tap time: its press is dated long ago, so it never does.
	if is_instance_valid(rig) and "_walk_key_since" in rig: rig.set("_walk_key_since", -1000.0)
	if on: Input.action_press(WALK)
	else: Input.action_release(WALK)
	_walk_held = on


func _exit_tree() -> void:
	_hold_walk(false)
	_tell_game(false)
	if is_instance_valid(pose): pose.set("crouch", 0.0)
