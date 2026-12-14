extends Node
## Pony Player Interactions: when the player plays as a pony (AnonPony, player/pony_form.gd; desktop and seated VR,
## room-scale VR is always human), the touches the human does with his hands come back through the pony's hooves and
## magic: boop, stroke and holding a hoof (hoof_actions.gd, with the hoof pose hoof_pose.gd and the view following the
## head in a rear, view_lift.gd), striking an apple tree's trunk (hoof_actions.gd, in place of the human's punch,
## switched off here for the pony), carrying ponies in magic (magic_carry.gd), the game's C cuddle (cuddle.gd), a held-key crouch (crouch.gd, on the
## "ppi_crouch" InputMap action this registers with the player's key), and the ponies' prompts worded for it
## (prompt_words.gd), a third-person play camera whose crosshair aims the game's picks (play_camera.gd, on the
## "ppi_third_person" action), lying down on open grass as the game's own nap surface (ground_nap.gd), shifting along while she sits or lies
## (shuffle.gd), X held for lying on her side (lie_side.gd) and looking all the way round at rest (look_round.gd). Hooks only: no game file replaced, no script extended.
## Watches for the pony form four times a second (a new world asks for the form after it has loaded), builds the parts
## for it, and takes them all down again when the world closes, the form goes, or the mod is switched off.

const PLAYER_FORM := preload("res://world/life/player_form.gd")
const PONY_FORM := preload("res://player/pony_form.gd")
const HOOF_POSE := preload("res://mods/pony_player_interactions/hoof_pose.gd")
const VIEW_LIFT := preload("res://mods/pony_player_interactions/view_lift.gd")
const ACTIONS := preload("res://mods/pony_player_interactions/hoof_actions.gd")
const CARRY := preload("res://mods/pony_player_interactions/magic_carry.gd")
const CROUCH := preload("res://mods/pony_player_interactions/crouch.gd")
const CUDDLE := preload("res://mods/pony_player_interactions/cuddle.gd")
const PLAY_CAMERA := preload("res://mods/pony_player_interactions/play_camera.gd")
const GROUND_NAP := preload("res://mods/pony_player_interactions/ground_nap.gd")
const SHUFFLE := preload("res://mods/pony_player_interactions/shuffle.gd")
const LIE_SIDE := preload("res://mods/pony_player_interactions/lie_side.gd")
const LOOK_ROUND := preload("res://mods/pony_player_interactions/look_round.gd")
const BODY_SIZE := preload("res://mods/pony_player_interactions/body_size.gd")
const TONGUE := preload("res://mods/pony_player_interactions/tongue.gd")
const WORDS := preload("res://mods/pony_player_interactions/prompt_words.gd")
const SETTINGS := preload("res://mods/pony_player_interactions/settings.gd")
const OPTIONS := preload("res://mods/pony_player_interactions/options.gd")
const ID := "pony_player_interactions"
const POLL_SECONDS := 0.25
const HINT_GROUP := "interaction_hint_sources"

var game: Node
## The player's settings (every world) and the Settings tab for them.
var settings: SETTINGS
var options: Node
## The pony form the parts belong to, and the parts.
var form: Node
var pose: SkeletonModifier3D
var view: Node
var actions: Node
var carry: Node
var words: Node
var crouch: Node
var cuddle: Node
var play_camera: Node
var ground_nap: Node
var shuffle: Node
var lie_side: Node
var look_round: Node
var body_size: Node
var tongue: Node3D
## The game's human punch at the orchard, switched off while the player is a pony.
var _punch: Node
var _wait := 0.0
## The player's mouth point (pony_form.gd mouth_world, which the kisser, Kissing, hugs, food and things held in the mouth
## use): the game reads it off the head's InnerMouth mesh where its file has it, not where the skin draws it, about 63 cm
## behind the view, so her mouth would come through the camera and a kiss would never meet. The game's fallback (a point
## ahead of the eyes that turns with the body but not with the head) sits in the forehead at a bigger size, looking down
## at her. While attached, the form has the head's own upper lip (the bone the game takes every mare's lips from); put
## back on detach: [_has_mouth, _mouth_head].
## 0.1.16: mouth_world measures the lip from the view's eye (the eye plus the head's eye-to-lip offset), and the view's
## eye stays at a steady point over his body while the drawn head tips round its neck as he looks up or down. So the point
## left his lips (12 cm looking up 35 degrees, in the lab), into his head or under his chin, and a kiss brought her muzzle
## there. Now the lip is read where the head is drawn (in its skeleton's skeleton_updated), and each frame _mouth_step
## sets the offset so mouth_world comes out on it.
const LIP_BONES := ["mFaceLipUpperCenter", "mFaceNoseBase"]
var _mouth_was: Array = []
## His upper lip in the head bone's frame (_lips_in_head), INF without one; the drawn lip in the world and when it was
## read (ms); the head skeleton whose skeleton_updated reads it.
var _mouth_lip := Vector3.INF
var _drawn_lip := Vector3.INF
var _drawn_at := -1
var _lip_face: Skeleton3D = null
## The game lays a dating or married partner who joins the player in bed by the human body it has for him
## (world/relationships/shared_bed_support.gd: the "CouchAnonBody" under the rig, else its "AnonBody"). For a pony player
## that body stands parked where he came into the world, and she would be laid at its height, which can be many metres
## over the bed. An empty stand-in by the first name, while the player is a pony, leaves her the game's own place beside
## him.
var _no_human: Node3D


func _ready() -> void:
	# After the game's own nodes each frame, so _mouth_step reads the view's eye pony_form.gd placed this frame.
	process_priority = 100
	settings = SETTINGS.new()
	settings.load_from(str(Mods.data_folder(ID)))
	options = OPTIONS.new()
	options.name = "Options"
	options.set("settings", settings)
	add_child(options)
	_bind_keys()
	settings.changed.connect(_on_setting)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	# Switched on mid-game: the world is already there.
	if is_instance_valid(Mods.game):
		game = Mods.game


func _on_world_ready(world: Node) -> void:
	game = world
	_wait = 0.0


func _on_world_closed(_world: Node) -> void:
	_detach()
	game = null


func _process(delta: float) -> void:
	_mouth_step()
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = POLL_SECONDS
	var found: Node = PONY_FORM.find(get_tree()) if is_instance_valid(game) else null
	if found != null and not PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree())):
		found = null
	if found != null and not is_instance_valid(found.get("avatar")):
		found = null
	if found != form or (found != null and not _parts_alive()):
		_detach()
		if found != null:
			_attach(found)
	elif found != null:
		_keep_last()
		_seat_mouth(true)
		_mute_punch(true)


func _parts_alive() -> bool:
	return is_instance_valid(pose) and is_instance_valid(actions) and is_instance_valid(carry) and is_instance_valid(view) and is_instance_valid(words) and is_instance_valid(crouch) and is_instance_valid(cuddle) \
		and is_instance_valid(play_camera) and is_instance_valid(ground_nap) and is_instance_valid(shuffle) and is_instance_valid(lie_side) and is_instance_valid(look_round) and is_instance_valid(body_size) and is_instance_valid(tongue)


func _attach(found: Node) -> void:
	var avatar: Node3D = found.get("avatar")
	var skeleton: Variant = avatar.get("skeleton")
	var rig: Variant = found.get("rig")
	var inventory: Variant = game.get("inventory")
	if not (skeleton is Skeleton3D) or not (rig is Node3D) or not (inventory is Node) or not is_instance_valid(inventory):
		return
	form = found
	body_size = BODY_SIZE.new()
	body_size.name = "BodySize"
	body_size.set("game", game)
	body_size.set("form", found)
	body_size.set("settings", settings)
	add_child(body_size)
	pose = HOOF_POSE.new()
	pose.name = "PonyPlayerHoofPose"
	pose.set("body", avatar)
	pose.set("limits", avatar.get("joint_limits"))
	(skeleton as Skeleton3D).add_child(pose)
	_keep_last()
	view = VIEW_LIFT.new()
	view.name = "ViewLift"
	view.set("rig", rig)
	view.set("form", found)
	view.set("pose", pose)
	add_child(view)
	carry = CARRY.new()
	carry.name = "MagicCarry"
	carry.set("game", game)
	carry.set("form", found)
	carry.set("rig", rig)
	carry.set("inventory", inventory)
	carry.set("settings", settings)
	add_child(carry)
	actions = ACTIONS.new()
	actions.name = "HoofActions"
	actions.set("game", game)
	actions.set("form", found)
	actions.set("rig", rig)
	actions.set("inventory", inventory)
	actions.set("pose", pose)
	actions.set("carry", carry)
	carry.set("actions", actions)
	add_child(actions)
	tongue = TONGUE.new()
	tongue.name = "Tongue"
	tongue.set("game", game)
	tongue.set("body", avatar)
	add_child(tongue)
	actions.set("tongue", tongue)
	words = WORDS.new()
	words.name = "PromptWords"
	words.set("carry", carry)
	words.set("settings", settings)
	words.set("game", game)
	words.set("form", found)
	words.set("body_size", body_size)
	add_child(words)
	actions.set("words", words)
	crouch = CROUCH.new()
	crouch.name = "Crouch"
	crouch.set("rig", rig)
	crouch.set("form", found)
	crouch.set("pose", pose)
	crouch.set("actions", actions)
	crouch.set("carry", carry)
	crouch.set("settings", settings)
	add_child(crouch)
	cuddle = CUDDLE.new()
	cuddle.name = "Cuddle"
	cuddle.set("rig", rig)
	cuddle.set("form", found)
	add_child(cuddle)
	ground_nap = GROUND_NAP.new()
	ground_nap.name = "GroundNap"
	ground_nap.set("rig", rig)
	ground_nap.set("form", found)
	ground_nap.set("inventory", inventory)
	add_child(ground_nap)
	shuffle = SHUFFLE.new()
	shuffle.name = "Shuffle"
	shuffle.set("rig", rig)
	shuffle.set("form", found)
	shuffle.set("nap", ground_nap)
	shuffle.set("settings", settings)
	add_child(shuffle)
	play_camera = PLAY_CAMERA.new()
	play_camera.name = "PlayCamera"
	play_camera.set("game", game)
	play_camera.set("rig", rig)
	play_camera.set("form", found)
	play_camera.set("carry", carry)
	add_child(play_camera)
	lie_side = LIE_SIDE.new()
	lie_side.name = "LieSide"
	lie_side.set("rig", rig)
	lie_side.set("form", found)
	add_child(lie_side)
	look_round = LOOK_ROUND.new()
	look_round.name = "LookRound"
	look_round.set("game", game)
	look_round.set("rig", rig)
	look_round.set("form", found)
	add_child(look_round)
	_mute_punch(true)
	_seat_mouth(true)
	_no_human = Node3D.new()
	_no_human.name = "CouchAnonBody"
	(rig as Node3D).add_child(_no_human)
	print("[pony_player_interactions] attached to the pony form (%s)" % str(found.get("form")))


## The game's own modifiers come first (and any added later); this pose is moved back to the end when one arrives.
func _keep_last() -> void:
	if not is_instance_valid(pose): return
	var skeleton := pose.get_parent()
	if skeleton == null: return
	var last := skeleton.get_child_count() - 1
	if pose.get_index() == last: return
	# Another mod's later pose (a mount, an act) stays after this one: only the game's own are passed.
	for i in range(pose.get_index() + 1, skeleton.get_child_count()):
		var child := skeleton.get_child(i)
		var script := child.get_script() as Script
		if child is SkeletonModifier3D and script != null and script.resource_path.begins_with("res://mods/"):
			return
	skeleton.move_child(pose, last)


func _detach() -> void:
	_mute_punch(false)
	_seat_mouth(false)
	# Forgotten even when the form has gone first (nothing to put back then), so the next form keeps its own.
	_mouth_was = []
	if is_instance_valid(_no_human): _no_human.free()
	_no_human = null
	for part: Variant in [look_round, lie_side, play_camera, shuffle, ground_nap, cuddle, crouch, actions, tongue, carry, view, words, body_size]:
		if is_instance_valid(part):
			(part as Node).queue_free()
			# Leaving now undoes what each part changed on her side (claims, gazes, holds, prompt rules).
			if (part as Node).get_parent() == self: remove_child(part as Node)
	if is_instance_valid(pose):
		var skeleton := pose.get_parent()
		if skeleton != null: skeleton.remove_child(pose)
		pose.queue_free()
	actions = null
	carry = null
	view = null
	words = null
	crouch = null
	cuddle = null
	play_camera = null
	ground_nap = null
	shuffle = null
	lie_side = null
	look_round = null
	body_size = null
	tongue = null
	pose = null
	form = null


func _seat_mouth(on: bool) -> void:
	if not on:
		_watch_lip(null)
		_mouth_lip = Vector3.INF
		_drawn_lip = Vector3.INF
	if not is_instance_valid(form) or not ("_has_mouth" in form) or not ("_mouth_head" in form): return
	if not on:
		if not _mouth_was.is_empty():
			form.set("_has_mouth", _mouth_was[0])
			form.set("_mouth_head", _mouth_was[1])
			_mouth_was = []
		return
	if _mouth_was.is_empty(): _mouth_was = [form.get("_has_mouth"), form.get("_mouth_head")]
	_mouth_lip = _lips_in_head()
	var face: Variant = form.get("_head_skeleton")
	_watch_lip(face as Skeleton3D if face is Skeleton3D and is_instance_valid(face) and _mouth_lip.is_finite() else null)
	# A head without the lip bone: the game's own fallback.
	if form.get("_has_mouth") != _mouth_lip.is_finite(): form.set("_has_mouth", _mouth_lip.is_finite())
	_mouth_step()


## The head skeleton whose skeleton_updated reads his drawn lip (null: none).
func _watch_lip(face: Skeleton3D) -> void:
	if face == _lip_face: return
	if is_instance_valid(_lip_face) and _lip_face.skeleton_updated.is_connected(_on_head_drawn):
		_lip_face.skeleton_updated.disconnect(_on_head_drawn)
	_lip_face = face
	if is_instance_valid(face):
		face.skeleton_updated.connect(_on_head_drawn)


## His upper lip where the head is drawn: read in skeleton_updated, once the head's pose for the frame is done.
func _on_head_drawn() -> void:
	if not is_instance_valid(form) or not is_instance_valid(_lip_face) or not _mouth_lip.is_finite(): return
	var head: Variant = form.get("_head_bone")
	if not (head is int) or int(head) < 0: return
	_drawn_lip = _lip_face.global_transform * (_lip_face.get_bone_global_pose(int(head)) * _mouth_lip)
	_drawn_at = Time.get_ticks_msec()


## The form's lip offset set each frame so its mouth_world comes out on the drawn lip (see _mouth_was). mouth_world is
## the view's eye plus the head's eye-to-lip offset, the head as read when it is called: with the drawn lip L, the eye E
## and that head's basis B, the offset m = eye centre + B^-1 (L - E) puts it on L. Before the view
## is sampled it is the head's own lip (head * m = L); while his body is put away (_hidden: carried, flying) and with no
## fresh drawn lip, the plain lip, as before.
func _mouth_step() -> void:
	if not _mouth_lip.is_finite() or not is_instance_valid(form) or not is_instance_valid(form.get("avatar")): return
	var face: Variant = form.get("_head_skeleton")
	var head: Variant = form.get("_head_bone")
	if not (face is Skeleton3D) or not is_instance_valid(face) or not (head is int) or int(head) < 0: return
	var seat := _mouth_lip
	var hidden: bool = form.has_method("_hidden") and bool(form.call("_hidden"))
	if not hidden and _drawn_lip.is_finite() and Time.get_ticks_msec() - _drawn_at < 500:
		var read := (face as Skeleton3D).global_transform * (face as Skeleton3D).get_bone_global_pose(int(head))
		var center: Variant = form.get("_eye_center")
		var eye: Variant = form.get("_last_eye")
		if form.get("_sampled") == true and center is Vector3 and eye is Vector3:
			seat = (center as Vector3) + read.basis.inverse() * (_drawn_lip - (eye as Vector3))
		else:
			seat = read.affine_inverse() * _drawn_lip
	if seat.is_finite() and form.get("_mouth_head") != seat: form.set("_mouth_head", seat)


## His upper lip in the head bone's frame (pony_form.gd _head_bone, on the head's own skeleton), at rest; INF without one.
func _lips_in_head() -> Vector3:
	var face: Variant = form.get("_head_skeleton")
	var head: Variant = form.get("_head_bone")
	if not (face is Skeleton3D) or not is_instance_valid(face) or not (head is int) or int(head) < 0: return Vector3.INF
	for name: String in LIP_BONES:
		var lip := (face as Skeleton3D).find_bone(name)
		if lip >= 0:
			return (face as Skeleton3D).get_bone_global_rest(int(head)).affine_inverse() * (face as Skeleton3D).get_bone_global_rest(lip).origin
	return Vector3.INF


## The orchard's human punch (apple_bucking_hands.gd) waits on the hidden human's arm and never lands for a pony, while
## its hint still offers it: its click and its hint are off while the player is a pony, and back as they were after.
## Applied again at every poll while attached: a loaded pony save has the form before the world has finished loading,
## so the orchard's hands do not exist yet at the attach.
func _mute_punch(mute: bool) -> void:
	if mute:
		var activity: Variant = game.get("apple_bucking") if is_instance_valid(game) and "apple_bucking" in game else null
		var hands: Variant = (activity as Node).get("hands") if activity is Node and is_instance_valid(activity) else null
		if not (hands is Node) or not is_instance_valid(hands): return
		if hands == _punch:
			return
		if is_instance_valid(_punch): _mute_punch(false)
		_punch = hands
		_punch.set_process_unhandled_input(false)
		if _punch.is_in_group(HINT_GROUP): _punch.remove_from_group(HINT_GROUP)
		else: _punch.set_meta("pony_player_interactions_no_hint", true)
		return
	if not is_instance_valid(_punch):
		_punch = null
		return
	_punch.set_process_unhandled_input(true)
	if _punch.has_meta("pony_player_interactions_no_hint"): _punch.remove_meta("pony_player_interactions_no_hint")
	elif not _punch.is_in_group(HINT_GROUP): _punch.add_to_group(HINT_GROUP)
	_punch = null


## The mod's keys: each InputMap action and the setting that holds its key.
const KEYS := {CROUCH.ACTION: "crouch_key", PLAY_CAMERA.ACTION: "third_person_key"}


func _on_setting(key: String) -> void:
	if key in KEYS.values(): _bind_keys()


## Each action on the player's key (settings "crouch_key", "third_person_key"), as the game binds its own
## (autoload/settings.gd _set_action_key: one physical key).
func _bind_keys() -> void:
	for action: StringName in KEYS:
		if not InputMap.has_action(action): InputMap.add_action(action)
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey: InputMap.action_erase_event(action, event)
		var code := int(settings.get_value(KEYS[action]))
		if code <= 0: continue
		var key := InputEventKey.new()
		key.physical_keycode = code as Key
		InputMap.action_add_event(action, key)


func _exit_tree() -> void:
	_detach()
	for action: StringName in KEYS:
		if InputMap.has_action(action): InputMap.erase_action(action)
