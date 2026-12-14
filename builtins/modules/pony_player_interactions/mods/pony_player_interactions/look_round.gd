extends Node
## Looking all the way round while you sit or lie. The game holds a resting pony's view to 70 degrees either side
## lying and 110 sitting, and lying to 29 degrees down and 52 up (pony_form.gd clamp_view): at every mouse move, and every
## frame just before it places the view. Those two limits are undone here, and nothing else: the view stays the rig's own, so
## whatever else takes the mouse or turns the view (another camera, a ride) still does, and an act keeps its own limits. Laid
## another way (along a bed or a couch), the game's limit brings her view along, and stands until she has settled. Her head
## turns only as far as the game lets it.
## Looking back, her own neck and back would fill the view: past the angle at which the game stops drawing a standing pony's
## body for her own eyes (BACK_HIDE_DEGREES) it is done the same way here, by layer, so every other camera still draws her.

const PONY_FORM := preload("res://player/pony_form.gd")
## Up and down as far as standing (desktop_player.gd; rad).
const PITCH_MOST := 1.5
## Her body laid another way: its heading changed by more than this in one frame (rad). The least time the limit then stands (s).
const LAID_TURN := 0.1
const LAID_S := 0.5

var game: Node
var rig: Node3D
var form: Node
## Her view (yaw, pitch; rad) before a mouse move, and before the game's limit each frame (INF: hers is the game's).
var _moved_from := Vector2.INF
var _view := Vector2.INF
## Her body's heading at the last frame of this rest (NAN: not resting), and how long ago it was laid another way (INF: settled since).
var _heading := NAN
var _laid := INF
var _hidden: Array = []


class Before extends Node:
	## Just before the pony form limits and places the view (-10).
	func _init() -> void:
		process_priority = -11


	func _process(delta: float) -> void:
		get_parent().call("keep", delta)


func _ready() -> void:
	# Just after the pony form has limited and placed the view (-10).
	process_priority = -9
	add_child(Before.new())


func keep(delta: float) -> void:
	_view = Vector2.INF
	var was := _heading
	_heading = NAN
	if not _resting(): return
	var ahead := -(form.get("avatar") as Node3D).global_basis.z
	_heading = atan2(-ahead.x, -ahead.z)
	if is_nan(was):
		_laid = INF
		return
	_laid = 0.0 if absf(angle_difference(was, _heading)) > LAID_TURN else _laid + delta
	if is_finite(_laid):
		if _laid < LAID_S or ((form.get("avatar") as Node).call("posture_status") as Dictionary).get("settled") != true: return
		_laid = INF
	_view = _now()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion: _moved_from = _now() if _view.is_finite() and is_instance_valid(rig) else Vector2.INF


## A mouse move no other camera has taken. The game's rig has had it already (mods come after it) and stopped at its limit:
## the whole move is made again, from where she looked, on the rig's own conditions.
func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion == null or not _moved_from.is_finite() or not is_instance_valid(rig): return
	if rig.get("controls_locked") == true or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var by := motion.relative * float(rig.get("mouse_sensitivity"))
	rig.rotation.y = wrapf(_moved_from.x - by.x, -PI, PI)
	rig.set("_pitch", clampf(_moved_from.y - by.y * (-1.0 if rig.get("invert_y") == true else 1.0), -PITCH_MOST, PITCH_MOST))


func _process(_delta: float) -> void:
	if not _view.is_finite() or not is_instance_valid(rig) or not is_instance_valid(form):
		_show()
		return
	if _now() != _view:
		rig.rotation.y = _view.x
		rig.set("_pitch", _view.y)
		var eye: Variant = form.get("_last_eye")
		if eye is Vector3 and (eye as Vector3).is_finite() and rig.has_method("place_view"): rig.call("place_view", eye)
	var body: Variant = form.get("avatar")
	if not is_instance_valid(body): return
	var ahead := -(body as Node3D).global_basis.z * Vector3(1.0, 0.0, 1.0)
	var off := rad_to_deg(ahead.angle_to(-Basis(Vector3.UP, _view.x).z)) if ahead.length_squared() > 1e-6 else 0.0
	if off > PONY_FORM.BACK_HIDE_DEGREES: _hide(body as Node3D)
	elif off < PONY_FORM.BACK_SHOW_DEGREES: _show()


func _now() -> Vector2:
	return Vector2(rig.rotation.y, float(rig.get("_pitch")))


## Sitting or lying, on the ground or on a seat, with the view her own: not in a headset, an act, a flight or a held view.
func _resting() -> bool:
	if not is_instance_valid(rig) or not is_instance_valid(form) or rig.get("headset_view") == true: return false
	var body: Variant = form.get("avatar")
	if not is_instance_valid(body) or not (body as Node).has_method("posture_status"): return false
	if rig.has_method("view_is_held") and rig.call("view_is_held") == true: return false
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true: return false
	if form.has_method("_piloting") and form.call("_piloting") == true: return false
	if rig.has_meta("kiss_hold") and not _kissing(): return false
	return str(((body as Node).call("posture_status") as Dictionary).get("kind", "")) in ["sit", "lie_down"]


## The game's mark for a held player is a kiss's while its kisser runs. An act that holds her by the same mark has stopped the
## kisser, which would take the mark off.
func _kissing() -> bool:
	var kisser: Variant = game.get("kisser") if is_instance_valid(game) else null
	return is_instance_valid(kisser) and kisser is Node and (kisser as Node).is_physics_processing()


func _hide(body: Node3D) -> void:
	if not _hidden.is_empty(): return
	for node: Node in body.find_children("*", "GeometryInstance3D", true, false):
		var mesh := node as GeometryInstance3D
		if mesh.layers & PONY_FORM.FIRST_PERSON_HIDDEN_LAYER or String(mesh.name).ends_with("_ShadowTwin"): continue
		_hidden.append([mesh, mesh.layers])
		mesh.layers = PONY_FORM.FIRST_PERSON_HIDDEN_LAYER


func _show() -> void:
	for pair: Array in _hidden:
		if is_instance_valid(pair[0]): (pair[0] as GeometryInstance3D).layers = int(pair[1])
	_hidden.clear()


func _exit_tree() -> void:
	_show()
