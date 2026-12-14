extends Node
## The view follows the head while the player's pony rears (hoof_pose.gd). Standing, the game holds the first-person
## view at the standing eye height (player/pony_form.gd _process, priority -10, "the view rides the body, not the
## animated head"); a rear would lift the head out of the view, so the view would sit inside the neck. After the game has
## placed the view each frame, this places it again (desktop_player.gd place_view), moved with the head as the rear
## moved it: the head bone's change this update, applied to the game's eye. Only while the pose rears, reaches or
## crouches (the crouch drops the view with the head).
## Seated VR (the view anchor): the rise is held to HEADSET_RATE, as the game holds its own headset eye.
## The game also learns its standing eye height from the head while she stands still and looks level
## (pony_form.gd _measure_eye_height, 5 % a tick): in a rear it would learn the reared head and lift the view twice,
## then sink back over a second. While the pose rears or crouches, its standing eye height and lead are held at their values from
## just before (after the game's physics step, which measures them).

const HEADSET_RATE := 0.3
var rig: Node3D
var form: Node
var pose: Node
var lift := Vector3.ZERO
## For tests and debugging: the view's rise over the game's eye this frame (m).
var last_rise := 0.0
var _rest_eye := NAN
var _rest_lead := NAN


func _ready() -> void:
	# After PonyForm (-10), before the HUD reads the camera; physics after PonyForm's (900), which measures the eye.
	process_priority = -9
	process_physics_priority = 901


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(form) or not is_instance_valid(pose):
		return
	var rearing: bool = bool(pose.get("posing")) and (float(pose.get("rear")) > 0.0 or float(pose.get("crouch")) > 0.0)
	var lead: Variant = form.get("_eye_forward")
	if not rearing:
		_rest_eye = float(form.call("eye_height")) if form.has_method("eye_height") else NAN
		_rest_lead = float(lead) if lead is float else NAN
		return
	if not is_nan(_rest_eye): form.set("_eye_height", _rest_eye)
	if not is_nan(_rest_lead) and lead is float: form.set("_eye_forward", _rest_lead)


func _process(delta: float) -> void:
	last_rise = 0.0
	if not is_instance_valid(rig) or not is_instance_valid(form) or not is_instance_valid(pose):
		return
	if rig.has_method("view_is_held") and rig.call("view_is_held") == true:
		lift = Vector3.ZERO
		return
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true:
		lift = Vector3.ZERO
		return
	var headset: bool = rig.get("headset_view") == true
	var eye := Vector3.INF
	if headset:
		var anchor: Variant = rig.get("view_anchor")
		if anchor is Node3D and is_instance_valid(anchor): eye = (anchor as Node3D).global_position
	else:
		var camera: Variant = rig.get("camera")
		if camera is Camera3D and is_instance_valid(camera): eye = (camera as Camera3D).global_position
	if not eye.is_finite():
		return
	var want := Vector3.ZERO
	if bool(pose.get("posing")):
		var shift: Transform3D = pose.get("head_shift")
		want = shift * eye - eye
	if headset:
		var step := HEADSET_RATE * delta
		lift.y = lift.y + clampf(want.y - lift.y, -step, step)
		lift.x = want.x
		lift.z = want.z
	else:
		lift = want
	if lift.length_squared() < 1e-8:
		lift = Vector3.ZERO
		return
	last_rise = lift.y
	rig.call("place_view", eye + lift)
	# Her mouth (pony_form.gd mouth_world, read off the view's eye) goes with the view, so a crouch or a rear
	# brings it down or up with her head (other mods measure from that point).
	if not headset and "_last_eye" in form: form.set("_last_eye", eye + lift)
