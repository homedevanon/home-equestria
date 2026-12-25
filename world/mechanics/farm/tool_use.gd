extends RefCounted
## Presentation lasts only while this assisted tool is in motion. Never
## substitute a controller sample or claim a hand that has another job.
const MAGIC := preload("res://world/characters/magic/unicorn_magic.gd")
var _glow := []
var _hand: WeakRef
var _tween: Tween
var _tag := ""


func show(yard: Node3D, tool: Node3D, grip: Vector3, who: String, duration: float) -> void:
	clear()
	if who != "player":
		var actor: Node3D = yard.service.actor(who)
		if actor != null and is_instance_valid(actor.get("magic")) and actor.has_method("cast_magic") and actor.cast_magic(duration):
			_glow = actor.magic.glow_object(tool,.55)
		return
	var ui: Node = yard.hub.game.get("inventory")
	if not is_instance_valid(ui) or ui.get("_desktop") != true: return
	var visual: Node = ui.get("desktop_presentation")
	if not is_instance_valid(visual) or not visual.has_method("set_hold_target"):return
	_hand = weakref(visual)
	_tag = "farm_"+str(tool.get_instance_id())
	_tween = tool.create_tween()
	_tween.tween_method(_reach.bind(ui,tool,grip),0.,1.,duration)
	_tween.tween_callback(_release)


func _reach(_step: float,ui: Node,tool: Node3D,grip: Vector3) -> void:
	var visual: Node = _hand.get_ref()
	if not is_instance_valid(ui) or visual == null or not is_instance_valid(ui.get("camera")):return
	var target: Vector3 = tool.to_global(grip)
	var eye: Node3D = ui.camera
	var held: Dictionary = visual._holds.get("right",{})
	if not held.is_empty() and held.get("kind") != _tag: return
	if ui.hand_busy("desktop") or visual.is_busy() or eye.global_position.distance_to(target) > .95 or -eye.global_basis.z.dot(target-eye.global_position)<.05:
		_release()
		return
	visual.set_hold_target("right",Transform3D(eye.global_basis.orthonormalized(),target),_tag)


func _release() -> void:
	var visual: Node = _hand.get_ref() if _hand!=null else null
	if visual!=null and visual._holds.get("right",{}).get("kind")==_tag:visual.clear_hold_target("right")


func clear() -> void:
	MAGIC.unglow_object(_glow)
	_glow.clear()
	if _tween != null:_tween.kill()
	_tween = null
	_release()
	_hand = null
