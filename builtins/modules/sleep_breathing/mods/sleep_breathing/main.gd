extends Node
## Sleep Breathing: sleeping ponies breathe.
##
## The game freezes a sleeping pony's skeleton to save time, so a sleeper is one still pose. This
## gives each pony a small skeleton modifier (breath.gd) and switches it on only for a pony who is
## asleep, within RADIUS of the camera and being drawn. Everyone else is left frozen and costs
## nothing. No game file is changed or replaced.

const PONY := "res://world/characters/hybrid_mare/hybrid_mare.gd"
const BREATH := preload("res://mods/sleep_breathing/breath.gd")
## Metres from the camera within which a sleeper breathes.
const RADIUS := 14.0
## Seconds between checks of who is asleep, near and in view.
const CHECK_SECONDS := 0.25
## Seconds the breath takes to fade in or out, so it never pops.
const FADE_SECONDS := 0.8

## pony -> her modifier.
var _ponies: Dictionary = {}
## Ponies breathing now, or fading out.
var _breathing: Array[Node] = []
var _check := 0.0


func _ready() -> void:
	Mods.on_node(PONY, _on_pony)


func _on_pony(pony: Node) -> void:
	if _ponies.has(pony):
		return
	# A pony whose own script already breathes in her sleep (Feed Your Queen's Anonlings) is left to it.
	if pony.has_method("_apply_sleep_breath"):
		return
	_bind(pony)


func _bind(pony: Node) -> void:
	var skeleton: Variant = pony.get("skeleton")
	if not skeleton is Skeleton3D:
		return
	var modifier: SkeletonModifier3D = BREATH.new()
	modifier.name = "SleepBreathing"
	modifier.set("pony", pony)
	modifier.active = false
	(skeleton as Skeleton3D).add_child(modifier)
	if not modifier.call("bind", skeleton):
		modifier.free()
		return
	_ponies[pony] = modifier


func _physics_process(delta: float) -> void:
	_check -= delta
	if _check <= 0.0:
		_check = CHECK_SECONDS
		_refresh()
	for i in range(_breathing.size() - 1, -1, -1):
		var pony := _breathing[i]
		var modifier: Variant = _ponies.get(pony) if is_instance_valid(pony) else null
		if not is_instance_valid(modifier):
			_breathing.remove_at(i)
			continue
		var wanted: bool = modifier.get_meta("wanted", false)
		var amount: float = move_toward(float(modifier.get("amount")), 1.0 if wanted else 0.0, delta / FADE_SECONDS)
		modifier.set("amount", amount)
		if amount <= 0.0 and not wanted:
			(modifier as SkeletonModifier3D).active = false
			_breathing.remove_at(i)
			_nudge(pony)  # one last pass, so she is left in the game's own pose
			continue
		_nudge(pony)


## A frozen sleeper's skeletons run no modifier pass by themselves; rewriting one joint with the value
## it already has makes them run one (the game wakes its own rigs the same way).
func _nudge(pony: Node) -> void:
	var rigs: Variant = pony.call("_rest_skeletons") if pony.has_method("_rest_skeletons") else [pony.get("skeleton")]
	if not rigs is Array:
		return
	for rig: Variant in rigs:
		if rig is Skeleton3D and is_instance_valid(rig) and (rig as Skeleton3D).get_bone_count() > 0 \
				and (rig as Skeleton3D).modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL:
			(rig as Skeleton3D).set_bone_pose_rotation(0, (rig as Skeleton3D).get_bone_pose_rotation(0))


func _refresh() -> void:
	var camera := get_viewport().get_camera_3d() if get_viewport() != null else null
	for pony: Variant in _ponies.keys():
		if not is_instance_valid(pony):
			_ponies.erase(pony)
			continue
		var modifier: Variant = _ponies[pony]
		# Her model was rebuilt (new clothes, a reloaded rig): bind to the new skeleton.
		if not is_instance_valid(modifier) or (modifier as Node).get_parent() != pony.get("skeleton"):
			if is_instance_valid(modifier):
				(modifier as Node).queue_free()
			_ponies.erase(pony)
			_bind(pony)
			modifier = _ponies.get(pony)
			if modifier == null:
				continue
		var wanted := camera != null and _asleep(pony) and _in_view(pony, camera)
		modifier.set_meta("wanted", wanted)
		if wanted and not (modifier as SkeletonModifier3D).active:
			(modifier as SkeletonModifier3D).active = true
			if not _breathing.has(pony):
				_breathing.append(pony)


func _asleep(pony: Node) -> bool:
	if pony.get("sleeping") != true:
		return false
	var posture: Variant = pony.get("posture")
	if posture == null or str(posture.get("kind")) != "lie_down":
		return false
	return float(posture.get("_sleep_blend")) > 0.0


## Near the camera and being drawn: the game hides ponies outside the view and parks their skeletons.
func _in_view(pony: Node, camera: Camera3D) -> bool:
	if not pony is Node3D or not (pony as Node3D).is_visible_in_tree():
		return false
	if pony.get("_crowd_hidden") == true or pony.get("_hidden_parked") == true:
		return false
	return (pony as Node3D).global_position.distance_squared_to(camera.global_position) <= RADIUS * RADIUS


## Switched off in Settings → Mods: every pony is left as the game poses her.
func _exit_tree() -> void:
	for pony: Variant in _ponies:
		var modifier: Variant = _ponies[pony]
		if is_instance_valid(modifier):
			(modifier as SkeletonModifier3D).active = false
			if is_instance_valid(pony):
				_nudge(pony)
			(modifier as Node).queue_free()
	_ponies.clear()
	_breathing.clear()
