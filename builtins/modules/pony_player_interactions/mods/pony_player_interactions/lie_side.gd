extends Node
## X tapped lies you down on your belly, X held on takes you further down, onto your side; on a bed or a couch the same
## with Ctrl, the game's key for lying down there. The lying down itself starts at the press (the game's own, or the
## nap's: ground_nap.gd). The side is the game's own lying style, a mark it looks for on the body while it lies
## ("lie_style", pony_posture.gd advance_sleep, blended in over 1.3 s); it goes with the getting up. A style somebody
## else has put there (another mod's lying style) is left alone.

const TYPING := preload("res://world/ui/typing_guard.gd")
const STYLE := &"lie_style"
## How long the key is held on for the side (s).
const HOLD_S := 0.4

var rig: Node3D
var form: Node
## The key whose press may have her lying down, and for how long it has been held (s).
var _key := KEY_NONE
var _held := 0.0
## Whether she was lying, or going down, at the last tick: a press then is not one that lies her down.
var _down := false
## The body marked by us.
var _marked: Node


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed: return
	if key.echo:
		# The game's own X handler (desktop_player.gd) also acts on key repeats, lying down and getting up again on each
		# one, so a held X would bob her up and down. Here a held X is one press.
		if key.physical_keycode == KEY_X and not TYPING.active(): get_viewport().set_input_as_handled()
		return
	match key.physical_keycode:
		KEY_X: _key = KEY_NONE if key.ctrl_pressed or key.alt_pressed or key.meta_pressed else KEY_X
		KEY_CTRL: _key = KEY_CTRL if is_instance_valid(rig) and is_instance_valid(rig.get("seat")) else KEY_NONE
		_: return
	if _down or TYPING.active(): _key = KEY_NONE
	_held = 0.0


func _physics_process(delta: float) -> void:
	var body := _body()
	_down = body != null and str((body.call("posture_status") as Dictionary).get("requested", "")) == "lie_down"
	if not _down: _unmark()
	if _key == KEY_NONE: return
	if not Input.is_physical_key_pressed(_key):
		_key = KEY_NONE
		return
	_held += delta
	# Held long enough, and lying down by now (she may have had to stop walking first): on to her side.
	if _held < HOLD_S or not _down: return
	_key = KEY_NONE
	if body.has_meta(STYLE): return
	body.set_meta(STYLE, "side")
	_marked = body


func _body() -> Node:
	var value: Variant = form.get("avatar") if is_instance_valid(form) else null
	return value as Node if is_instance_valid(value) and (value as Node).has_method("posture_status") else null


func _unmark() -> void:
	if is_instance_valid(_marked) and _marked.has_meta(STYLE): _marked.remove_meta(STYLE)
	_marked = null


func _exit_tree() -> void:
	_unmark()
