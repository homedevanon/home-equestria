extends AnimatableBody3D
## Pinkie Pie's pedal copter (Griffon the Brush Off, S1E5): a candy-cane mast with a balloon on top,
## a candy-cane ski, a seat over a pedal frame with gears, and a lollipop tail rotor. It is what the
## briefcase item grows into when it is set down (copter_item.gd).
##
## Getting on is the game's own sitting (world/life/seat.gd): E looking at the copter near its seat
## (the game's seat pick: within 1 m of where he looks) sits the player down (desktop_player.gd
## sit_on), and the desktop rig then holds itself on the seat every physics tick. This body moves
## first (priority -80), so the rider goes along. That E is read here (_input), before the
## briefcase, which would put the copter away (briefcase_inventory.gd stash_take): input reaches
## later nodes first, and this body is inside the item, which is inside the briefcase. E anywhere
## else on it is the briefcase's own: it goes back in the briefcase. A click picks it up.
## While he sits here the copter is the desktop activity (player/desktop_action_owner.gd), as the
## board games mod does: his controls are locked (WASD would stand him up), so the copter reads the
## keys and the mouse itself. E gets him off at once: on the ground beside the seat; in the air he
## drops from beside it and falls, and the empty copter settles by itself. Q, the game's own get-up
## from any seat (desktop_player.gd), does the same.
##
## A seated AnonPony is carried as a moving support (pony_locomotion.gd set_moving_support), the way
## the balloon carries passengers. Room-scale VR rigs never follow a moving seat
## (xr_grounded_body.gd), so the copter carries that rig itself, frame by frame (_process), and reads
## his controllers (_vr_controls): the move stick flies, the other stick turns and climbs or sinks, its
## click goes faster, and A, the game's jump, gets him off as E does. His legs pedal there too, while his
## head is over the seat (_vr_legs).

## Landed somewhere, the ride ended, or every few seconds of flight: copter_item.gd saves its spot.
signal moved

## Loaded when a copter grows, not with the scripts, so main.gd can first name the texture it uses
## (main.gd _name_imports).
const MODEL_PATH := "res://mods/pinkie_copter/models/pinkie_copter.glb"
const SEAT := preload("res://world/life/seat.gd")
const OWNER := preload("res://player/desktop_action_owner.gd")
const SFX := preload("res://world/audio/interaction_sounds.gd")
const LEGS := preload("res://mods/pinkie_copter/rider_legs.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
## The putter: a seamless loop cut from the episode's centre channel (the copter flies in at
## 10:19.0-10:21.6; seven putt-putts in 2.2 s). Its import loops the whole file.
const PUTTER := preload("res://mods/pinkie_copter/sounds/copter_putter_loop.wav")
## At full effort, at the pedals: -14 dB was lost under other sound and -8 dB tiring on its own; between,
## with coasting quieter still (PUTTER_COAST).
const PUTTER_DB := -11.0
const PUTTER_RANGE := 45.0    # metres it carries
## How near it is still at full loudness (AudioStreamPlayer3D unit_size): the rider's ears are about a
## metre off, and bystanders hear it a few metres away.
const PUTTER_NEAR := 2.0
## Its loudness coasting, against pushing on with Shift (1): loud taking off, climbing and pushing on,
## back in the mix flying steady.
const PUTTER_COAST := 0.45
## While a pony's voice plays it is this much quieter, so it never talks over her: the game's own mix
## ducks only the ambience under voices (world/audio/audio_mix.gd), and the putter is on the effects bus.
const PUTTER_DUCK_DB := -6.0
## The rider's ears from the putter that PUTTER_DB was set by: the human's on the desktop (1.06 m; a pony
## sits nearer it, 0.61 m). While he rides, the putter is put up or down by how much nearer or farther his
## ears are (_ears), so every rider hears it as loud whatever his form or size: within PUTTER_NEAR the
## engine's inverse-distance attenuation made it about 5 dB louder for an adult pony.
const RIDER_EARS := 1.06
## The pedals' pace, and the putter's pitch with it: coasting, and pushing on with Shift.
const PACE_COAST := 0.85
const PACE_PUSH := 1.25
## The model is made for SFM ponies, and it is sized to its rider. A pony player gets it at its own
## size (PONY_SIZE): sitting on the seat she reaches all four pedals. A human gets HUMAN_SIZE: the
## seat is 0.54 m up, about a bench, and his eye (0.78 m over the seat) is a quarter metre under the
## hook of the candy-cane mast.
const HUMAN_SIZE := 1.3
const PONY_SIZE := 1.0
## Model metres (Godot axes, nose towards -Z), measured from the GLB.
const SEAT_AT := Vector3(0.0, 0.418, 0.186)
## Solid boxes [centre, size] in model metres: ski, nose curl, pedal frame, seat back and mast, tail.
## Nothing solid stands where the rider's legs go: a pony's hooves find their footing with rays
## against the world (pony_locomotion.gd floor_mask), so a box there would lift them off the pedals.
const BOXES := [
	[Vector3(0.0, 0.04, -0.205), Vector3(0.1, 0.08, 1.95)],
	[Vector3(0.0, 0.2, -1.04), Vector3(0.1, 0.4, 0.38)],
	[Vector3(0.0, 0.24, -0.15), Vector3(0.3, 0.32, 1.42)],
	[Vector3(0.0, 1.0, 0.37), Vector3(0.15, 1.2, 0.25)],
	[Vector3(0.0, 0.45, 1.16), Vector3(0.06, 0.58, 1.03)],
]
## The rotor disc with its hub and balloon (centre, radius, height).
const ROTOR := [Vector3(0.0, 1.87, 0.315), 0.69, 0.36]
## The cushion a seated pony rests on (its own body: she ignores the rest of the copter).
const PAD := [Vector3(0.0, 0.39, 0.186), Vector3(0.16, 0.06, 0.27)]
## Flight, in m/s and m/s^2. Shift multiplies speeds and acceleration by BOOST.
const SPEED := 6.0
const STRAFE := 4.0
const CLIMB := 2.5
const BOOST := 1.8
const ACCEL := 4.0
const CLIMB_ACCEL := 5.0
const TURN_RATE := 1.6        # rad/s with the arrow keys
const LAND_SPEED := 2.5       # sinking to land with nobody aboard
const SETTLE_SPEED := 1.5     # slower than this, touching ground lands it
const MAX_HEIGHT := 120.0     # above the ground under it
const TILT := 0.12            # radians the model leans into its motion (looks only; the seat stays level)
const ROTOR_HZ := 3.0
const PEDAL_HZ := 1.1
const SAVE_EVERY := 3.0
const MASK := 1 | (1 << 18)   # the world and solid clouds
## Metres to the side of the seat where the rider is put when no exit has floor under it (in the
## air he drops from there), and where ponies sent to the copter stand.
const SIDE_STEP := 0.85
## Room-scale sticks: the move stick does nothing below VR_DEAD; the turn stick climbs or sinks only
## past VR_CLIMB_DEAD up or down (its turning keeps the game's own deadzone and snap rules).
const VR_DEAD := 0.2
const VR_CLIMB_DEAD := 0.35
## Room-scale: he is carried (_process) at this priority, after his rig's own _process (-1000:
## xr_grounded_body.gd) and before his body's (0: anon_body.gd, which places its head and hand targets
## from the headset and controllers). Carried after the body, his body was drawn a frame behind him.
const VR_PRIORITY := -500
## Room-scale: his legs are on the pedals while his head is about where sitting put it (xr_grounded_body.gd
## sit_on: SEATED_EYE over the seat, 6 cm behind its point): within VR_LEGS_OFF across and up or down.
## Once off, they come back within VR_LEGS_ON. Further off, he has stood up or walked off in his room.
const VR_SEATED_EYE := 0.78
const VR_LEGS_OFF := Vector2(0.45, 0.35)
const VR_LEGS_ON := Vector2(0.3, 0.25)

var game: Node
## The briefcase item it grew from (copter_item.gd), or null. The prompt's "[Click] Pick up"
## answers the briefcase's own pick on it.
var item: RigidBody3D
## The model's scale (HUMAN_SIZE or PONY_SIZE): set from the player's form (_apply_size).
var size := HUMAN_SIZE
var seat: Node3D
## The rig while it sits here: the desktop (or seated VR) rig, or the room-scale body (_vr).
var rider: CharacterBody3D
var velocity := Vector3.ZERO
var landed := true
## The putter's ducking under pony voices now (dB), and how long it holds after one (_ducking).
var duck_db := 0.0
var voice_hold := 0.0
## The putter's correction for the rider's ears, in dB (_ears).
var ears_db := 0.0
## Sinking to land: nobody aboard.
var landing := false
## Drives the controls instead of the keyboard when not empty (tests):
## {"move": Vector2 (x right, y back), "vertical": -1..1, "turn": rad/s sign, "sprint": bool}.
var test_input: Dictionary = {}
## Tests: E is read without a captured mouse (a headless run has no mouse to capture).
var test_keys := false
var _model: Node3D
var _pad: StaticBody3D
var _parts: Dictionary = {}
var _rotor := 0.0
var _rotor_angle := 0.0
var _crank_angle := 0.0
## How hard she pedals, 0 coasting to 1 pushing on with Shift (eased): the pace and the putter.
var _effort := 0.0
var _putter: AudioStreamPlayer3D
var _turn_mouse := 0.0
var _tilt := Vector2.ZERO
var _lock_before := false
var _avatar: PhysicsBody3D
## The human rider's anon_body.gd, while he rides (it takes the seat as its couch_rest_frame).
var _body: Node3D
## rider_legs.gd on the rider's skeleton: his feet on the pedals.
var _legs: Node
## Desktop and seated VR: the human rider's presentation (his drawn body) while it is out of the physics
## interpolation, and the mode it had (_hold_presentation).
var _presentation: Node3D
var _presentation_mode := Node.PHYSICS_INTERPOLATION_MODE_INHERIT
## This ride's rider has no body to put on the pedals (_pedal_legs found none): not looked for again.
var _no_body := false
var _ground := NAN
var _save_clock := 0.0
var _shapes: Array[Node] = []
var _anchor: Node3D
var _size_check := 0.0
## The rider is the room-scale body (xr_grounded_body.gd), which this carries (_process).
var _vr := false
## The copter as drawn on the last frame, which a room-scale rider is carried from (_carry_vr).
var _vr_from := Transform3D.IDENTITY
var _vr_fresh := false
## Whether a snap turn waits for the stick to come back to centre, and whether the jump button and the
## right stick's click were down last tick (each acts once per press).
var _vr_snap_latched := false
var _vr_jump_held := false
var _vr_click_held := false
## Faster, toggled by the right stick's click (Shift on the desktop).
var _vr_boost := false


func _ready() -> void:
	process_physics_priority = -80
	process_priority = 100   # after the desktop rig's _process, for a seated VR rider's view (room-scale: VR_PRIORITY)
	sync_to_physics = false
	collision_layer = 1
	collision_mask = MASK
	_model = (load(MODEL_PATH) as PackedScene).instantiate()
	_model.name = "Model"
	add_child(_model)
	for name: String in ["Props", "Rotar", "Front_Sprocket", "Middle_Sprocket", "Back_Sprocket",
			"Front_Pedal_L", "Front_Pedal_R", "Middle_Pedal_L", "Middle_Pedal_R"]:
		var part := _model.find_child(name, true, false) as Node3D
		if part != null: _parts[name] = part
	_pad = StaticBody3D.new()
	_pad.name = "SeatPad"
	_pad.collision_layer = 1
	_pad.collision_mask = 0
	add_child(_pad)
	add_collision_exception_with(_pad)
	seat = SEAT.new()
	seat.name = "Seat"
	seat.set("for_ponies", false)
	# The get-up search (exit_space.gd find_exit) tries depth / 2 + 0.55 m ahead of the seat first,
	# then 0.75 m to either side of that. At -1.1 that first spot is the seat itself, which the seat
	# back blocks for any rider, so he steps off beside the seat. Ahead of it, on the frame, a short
	# pony would have been stood on top of the pedal frame. (Only exits read this: for_ponies is off.)
	seat.set("depth", -1.1)
	add_child(seat)
	add_to_group("interaction_hint_sources")
	# Ponies nearby see it (pony_awareness.gd) and may name it. Sent to it (place_directory.gd), they
	# walk to the ground beside its seat, not into its frame.
	set_meta("ai_id", "pinkie_copter")
	set_meta("ai_label", "Pinkie Pie's pedal copter")
	add_to_group("ai_observable")
	_anchor = Node3D.new()
	_anchor.name = "NavigationAnchor"
	add_child(_anchor)
	_putter = AudioStreamPlayer3D.new()
	_putter.name = "Putter"
	_putter.stream = PUTTER
	_putter.unit_size = PUTTER_NEAR
	_putter.max_distance = PUTTER_RANGE
	_putter.volume_db = -80.0
	add_child(_putter)
	size = _form_size()
	_apply_size()
	reset_physics_interpolation()


## PONY_SIZE for a pony player, else HUMAN_SIZE (player_form.gd; human until her form is on).
static func form_size(tree: SceneTree) -> float:
	return PONY_SIZE if PLAYER_FORM.is_pony(PLAYER_FORM.active(tree)) else HUMAN_SIZE


func _form_size() -> float:
	return form_size(get_tree())


## Everything that scales: the model, its solid shapes and cushion, the seat, the anchor, the putter.
func _apply_size() -> void:
	_model.scale = Vector3.ONE * size
	for shape in _shapes:
		if is_instance_valid(shape): shape.queue_free()
	_shapes.clear()
	for box: Array in BOXES: _shapes.append(_box_shape(self, box[0], box[1]))
	var disc := CylinderShape3D.new()
	disc.radius = float(ROTOR[1]) * size
	disc.height = float(ROTOR[2]) * size
	var rotor_shape := CollisionShape3D.new()
	rotor_shape.shape = disc
	rotor_shape.position = (ROTOR[0] as Vector3) * size
	add_child(rotor_shape)
	_shapes.append(rotor_shape)
	_shapes.append(_box_shape(_pad, PAD[0], PAD[1]))
	seat.position = SEAT_AT * size
	_anchor.position = Vector3(-SIDE_STEP - 0.4, 0.0, SEAT_AT.z * size)
	_putter.position = Vector3(0.0, 0.3, -0.2) * size


func _box_shape(body: Node3D, centre: Vector3, extent: Vector3) -> CollisionShape3D:
	var box := BoxShape3D.new()
	box.size = extent * size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = centre * size
	body.add_child(shape)
	return shape


func _exit_tree() -> void:
	if rider != null: _end_ride()
	SFX.release_source(self)


# ------------------------------------------------------------------ riding

func _physics_process(delta: float) -> void:
	var rig := _rig()
	if rig == null: rig = _vr_rig()
	var aboard: bool = rig != null and rig.get("seat") == seat
	if aboard and rider == null: _begin_ride(rig)
	elif not aboard and rider != null:
		_end_ride()
		SFX.play_event(self, "prop_rest")   # off: the cushion's rustle, as when he sat down (sit_on)
	if rider == null:
		# The player's form can arrive after the copter (a load) or change: resize while nobody rides.
		_size_check += delta
		if _size_check >= 2.0:
			_size_check = 0.0
			var wanted := _form_size()
			if wanted != size:
				size = wanted
				_apply_size()
	if rider == null and landed and _rotor <= 0.0:
		return   # parked: nothing to do
	var controls := _controls() if rider != null else {}
	_fly(delta, controls)
	_animate(delta, controls)
	if rider != null: _hold_rider()
	if not landed:
		_save_clock += delta
		if _save_clock >= SAVE_EVERY:
			_save_clock = 0.0
			moved.emit()


## The desktop (or seated VR) rig; null in room-scale VR (_vr_rig).
func _rig() -> CharacterBody3D:
	if not is_instance_valid(game) or game.get("xr_active") == true: return null
	var player: Variant = game.get("player")
	return player as CharacterBody3D if is_instance_valid(player) else null


## The room-scale body (xr_grounded_body.gd), which the game reaches as the player's "Body"; null
## otherwise. He sits down with the game's own seat pick: aim at the seat, pull the trigger.
func _vr_rig() -> CharacterBody3D:
	if not is_instance_valid(game) or game.get("xr_active") != true: return null
	var player: Variant = game.get("player")
	return (player as Node).get_node_or_null("Body") as CharacterBody3D if is_instance_valid(player) else null


func _begin_ride(rig: CharacterBody3D) -> void:
	# Sized to who sits here, before his rig and her body are put on the seat (they follow this tick).
	var wanted := PONY_SIZE if is_instance_valid(rig.get("form_driver")) else HUMAN_SIZE
	if wanted != size:
		size = wanted
		_apply_size()
	rider = rig
	landing = false
	_vr = rig == _vr_rig()
	_vr_fresh = true
	_vr_snap_latched = false
	_vr_jump_held = true    # a button already down when he sat counts only once let go
	_vr_click_held = true
	_vr_boost = false
	_lock_before = bool(rig.get("controls_locked"))
	rig.set("controls_locked", true)
	_claim()
	# AnonPony: her body sits on the seat pad and goes where the copter goes.
	var driver: Variant = rig.get("form_driver")
	if is_instance_valid(driver):
		var avatar: Variant = (driver as Object).get("avatar")
		if avatar is PhysicsBody3D and is_instance_valid(avatar):
			_avatar = avatar as PhysicsBody3D
			_avatar.add_collision_exception_with(self)
			if _avatar.has_method("set_moving_support"): _avatar.call("set_moving_support", self)
	process_priority = VR_PRIORITY if _vr else 100
	_no_body = not _pedal_legs()
	print("[pinkie copter] aboard", " (room-scale)" if _vr else "")


## His legs on the pedals (rider_legs.gd): a pony's four hooves on the four pedals, the human's feet
## on the two under the seat. False when he has no body to put there.
func _pedal_legs() -> bool:
	_legs = LEGS.new()
	_legs.name = "PinkieCopterLegs"
	_legs.set("copter", self)
	_legs.set("pedals", _parts)
	if is_instance_valid(_avatar):
		var pony_skeleton := _avatar.get("skeleton") as Skeleton3D
		if pony_skeleton != null:
			_legs.set("pony", _avatar)
			pony_skeleton.add_child(_legs)
			return true
		_legs.free()
		_legs = null
		return false
	var anon: Variant = null
	var presentation: Node3D = null
	if _vr:
		# Room-scale: his rig's own body (xr_grounded_body.gd _set_avatar_seated finds it so).
		var rig_root := rider.get_parent()
		anon = rig_root.find_child("AnonBody", true, false) if rig_root != null else null
	else:
		var shown: Variant = game.get("desktop_presentation") if is_instance_valid(game) else null
		presentation = shown as Node3D if is_instance_valid(shown) else null
		anon = presentation.get("avatar") if presentation != null else null
	if anon is Node3D and is_instance_valid(anon) and "couch_rest_frame" in (anon as Object):
		_body = anon as Node3D
		_body.set("couch_rest_frame", seat)
		var skeleton := _body.find_child("Skeleton3D", true, false) as Skeleton3D
		if skeleton != null:
			_legs.set("body", _body)
			skeleton.add_child(_legs)
			# Before BodyIK, which reads the targets this writes.
			var ik := skeleton.get_node_or_null("BodyIK")
			if ik != null: skeleton.move_child(_legs, ik.get_index())
			if presentation != null: _hold_presentation(presentation)
			return true
	_legs.free()
	_legs = null
	return false


## Desktop and seated VR: his presentation (desktop_anon.gd, top level: the body he sees) is moved to his
## physics position every frame, from _process. Drawn interpolated, the engine put it up to a tick's
## travel off on the first frame after each physics tick (in real time; a frame that falls on the tick
## itself is right): an afterimage of his body snapping forward every tick. While he rides it is out of
## the interpolation, drawn where it is, and rider_legs.gd puts his hips, feet, head and hands where the
## seat, pedals and camera are drawn. Its position is the rig's physics position, which changes once a
## tick, so it moves on the first frame after a tick, the frame the game sets his head and hands again
## (anon_body.gd): it never drags them in between.
func _hold_presentation(presentation: Node3D) -> void:
	_presentation = presentation
	_presentation_mode = presentation.physics_interpolation_mode
	presentation.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## His legs back to the game's: the pedal legs gone, the seat no longer his body's couch frame, and his
## presentation interpolated again.
func _drop_legs() -> void:
	if is_instance_valid(_legs):
		# Freed at the end of the frame: off now, or this frame's skeleton update pins his hips and feet to
		# the seat once more while he already stands beside it.
		_legs.set("active", false)
		_legs.queue_free()
	_legs = null
	if is_instance_valid(_presentation):
		_presentation.physics_interpolation_mode = _presentation_mode
		_presentation.reset_physics_interpolation()
	_presentation = null
	if is_instance_valid(_body) and _body.get("couch_rest_frame") == seat: _body.set("couch_rest_frame", null)
	_body = null


func _end_ride() -> void:
	var rig := rider
	rider = null
	landing = false
	_turn_mouse = 0.0
	_vr = false
	_vr_boost = false
	process_priority = 100
	if is_instance_valid(rig):
		rig.set("controls_locked", _lock_before)
		# Off in the air, he goes on at the copter's speed and falls under the game's gravity (with no
		# key held, desktop_player.gd lets his speed along the ground die away within half a second).
		# AnonPony's own locomotion owns her speed: she falls from where she left it.
		if not landed and rig.get("seat") != seat and not is_instance_valid(rig.get("form_driver")):
			rig.velocity = velocity
	var ui := _ui()
	if ui != null: OWNER.release(ui, self)
	_drop_legs()
	if is_instance_valid(_avatar):
		_avatar.remove_collision_exception_with(self)
		if _avatar.get("moving_support") == self and _avatar.has_method("set_moving_support"): _avatar.call("set_moving_support", null)
	_avatar = null
	moved.emit()
	print("[pinkie copter] off")


## Gets the rider off now (picked up, or the mod switched off): the game's own forced get-up.
func dismount_now() -> void:
	if rider == null: return
	if _vr and is_instance_valid(rider) and rider.is_inside_tree() and rider.get("seat") == seat:
		rider.call("stand_up")
		if rider.get("seat") == seat: _vr_force_off()
	elif is_instance_valid(rider) and rider.is_inside_tree() and rider.get("seat") == seat and rider.has_method("force_stand_up"):
		rider.call("force_stand_up")
	if rider != null: _end_ride()


## What E does while riding: off at once, with the game's own forced get-up. On the ground he steps
## off beside the seat (its exit search); in the air no exit has floor under it, so he is put at his
## _seat_return beside the seat (_hold_rider) and falls, and the empty copter settles by itself.
## Room-scale, A does it (_vr_controls): the game's stand-up on the ground; in the air, where it finds
## no floor, _vr_force_off lets go of him beside the seat, as the desktop's forced get-up does.
func get_off() -> void:
	if rider == null: return
	if _vr:
		rider.call("stand_up")
		if rider.get("seat") == seat: _vr_force_off()
	elif rider.has_method("force_stand_up"): rider.call("force_stand_up")
	if rider != null and rider.get("seat") != seat:
		_end_ride()
		SFX.play_event(self, "prop_rest")


## Every tick before the rig's own: his view turns with the copter, his controls stay locked (a
## closed map unlocks them), and his get-up fallback (_seat_return: used when no exit beside the seat
## has floor under it, as in the air, whether he gets off with E or Q) is beside the seat at the
## ski's height, on the side the copter is not sliding towards, so he drops clear of it.
func _hold_rider() -> void:
	if not _vr: rider.rotation.y = seat.global_rotation.y   # a room-scale rider turns with it in _carry_vr
	if rider.get("controls_locked") != true: rider.set("controls_locked", true)
	var away := 1.0 if (global_basis.inverse() * velocity).x < -0.5 else -1.0
	rider.set("_seat_return", global_transform * Vector3(away * SIDE_STEP, 0.05, SEAT_AT.z * size))
	_claim()


func _claim() -> void:
	var ui := _ui()
	if ui != null and OWNER.available(ui, self): OWNER.claim(ui, self)


func _ui() -> Node:
	if not is_instance_valid(game) or game.get("xr_active") == true: return null
	return game.get("inventory") as Node


## Ordinary play only, read as the balloon's helm reads it (world/vehicles/balloon/controls.gd
## available): the game running, the mouse captured, nothing open over the world.
func _input_allowed() -> bool:
	return not get_tree().paused and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or test_keys) and not _menu_open()


## A menu, the briefcase, the wardrobe, the map, the inspector or a text field is open (controls.gd).
func _menu_open() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return true
	var ui := _ui()
	if ui != null:
		var case: Variant = ui.get("case")
		var customizer: Variant = ui.get("customizer")
		var inspector: Variant = ui.get("inspector")
		if is_instance_valid(case) and (case as Object).get("visible") == true: return true
		if is_instance_valid(customizer) and (customizer as Object).get("opened") == true: return true
		if is_instance_valid(inspector) and (inspector as Object).get("active") == true: return true
		if ui.has_method("_map_open") and ui.call("_map_open") == true: return true
	for key: String in ["pause_menu", "settings_menu", "save_menu"]:
		var menu: Variant = game.get(key) if is_instance_valid(game) else null
		if is_instance_valid(menu) and (menu as Object).get("opened") == true: return true
	return false


func _controls() -> Dictionary:
	if not test_input.is_empty(): return test_input
	if _vr: return _vr_controls()
	if not _input_allowed(): return {}
	var vertical := 0.0
	if Input.is_action_pressed("move_jump"): vertical += 1.0
	if Input.is_key_pressed(KEY_CTRL): vertical -= 1.0
	var turn := 0.0
	if Input.is_key_pressed(KEY_LEFT): turn += 1.0
	if Input.is_key_pressed(KEY_RIGHT): turn -= 1.0
	return {"move": Input.get_vector("move_left", "move_right", "move_forward", "move_back"),
		"vertical": vertical, "turn": turn, "sprint": Input.is_action_pressed("move_sprint")}


## Room-scale controls, read from his controllers as the game reads them (xr_grounded_body.gd):
## - the move stick flies; the other stick turns (smooth or snap, with his VR comfort settings) and
##   climbs or sinks;
## - a click of the right stick toggles faster (Shift on the desktop). On foot that click is the
##   game's companion pace, which it ignores while his controls are locked;
## - A, the game's jump, gets him off at once, as E does on the desktop: in the air he jumps off and
##   falls. Controllers with no A (Vive and WMR wands) use the right menu
##   button, which the game leaves free: its Settings button is the left one (settings_menu.gd).
## B stays the game's push-to-talk.
func _vr_controls() -> Dictionary:
	if get_tree().paused or _menu_open(): return {}
	var swapped: bool = rider.get("turn_with_left") == true   # Settings: VR comfort, Movement stick
	var mover := rider.get_node_or_null("XROrigin/XRControllerRight" if swapped else "XROrigin/XRControllerLeft") as XRController3D
	var turner := rider.get_node_or_null("XROrigin/XRControllerLeft" if swapped else "XROrigin/XRControllerRight") as XRController3D
	var right := rider.get_node_or_null("XROrigin/XRControllerRight") as XRController3D
	var jump_action: Variant = rider.get("jump_action")
	var jump := right != null and (right.is_button_pressed(jump_action if jump_action is StringName else &"ax_button") or right.is_button_pressed(&"menu_button"))
	var jumped := jump and not _vr_jump_held
	_vr_jump_held = jump
	if jumped:
		get_off()
		return {}
	var click := right != null and right.is_button_pressed(&"primary_click")
	if click and not _vr_click_held:
		_vr_boost = not _vr_boost
		right.trigger_haptic_pulse("haptic", 0.0, 0.25, 0.08, 0.0)
	_vr_click_held = click
	var move := mover.get_vector2("primary") if mover != null else Vector2.ZERO
	var aim := turner.get_vector2("primary") if turner != null else Vector2.ZERO
	if move.length() < VR_DEAD: move = Vector2.ZERO
	var vertical := 0.0
	if absf(aim.y) > VR_CLIMB_DEAD: vertical = signf(aim.y) * (absf(aim.y) - VR_CLIMB_DEAD) / (1.0 - VR_CLIMB_DEAD)
	_vr_turn(aim.x)
	return {"move": Vector2(move.x, -move.y), "vertical": vertical, "turn": 0.0, "sprint": _vr_boost}


## The turn stick turns the copter, and him with it, as the game turns him on foot (xr_grounded_body.gd
## _process_turn): smooth at his turn speed, with its deadzone and squared response, or one snap per
## flick, with the stick back near centre between snaps.
func _vr_turn(x: float) -> void:
	if rider.get("smooth_turn") != false:
		if absf(x) >= _rig_float("turn_deadzone", 0.15):
			_turn_mouse -= x * absf(x) * deg_to_rad(_rig_float("turn_speed_degrees", 140.0)) * get_physics_process_delta_time()
		return
	if absf(x) < 0.1: _vr_snap_latched = false
	elif absf(x) >= 0.9 and not _vr_snap_latched:
		_vr_snap_latched = true
		_turn_mouse -= signf(x) * deg_to_rad(_rig_float("snap_angle_degrees", 30.0))


func _rig_float(property: String, fallback: float) -> float:
	var value: Variant = rider.get(property)
	return float(value) if value is float or value is int else fallback


## A room-scale rider is carried before his body places itself (VR_PRIORITY), and his legs go with
## whether he still sits (_vr_legs); a seated VR rider's view turns with his body as drawn, after his
## rig's own _process.
func _process(_delta: float) -> void:
	if rider == null or not is_instance_valid(rider): return
	if _vr:
		_carry_vr()
		_vr_legs()
	elif rider.get("headset_view") == true and not is_instance_valid(rider.get("form_driver")): _turn_seated_view()


## Room-scale: his whole rig goes where the copter goes, frame by frame from the copter as drawn (the
## rig is not physics-interpolated: xr_grounded_body.gd moves it every frame), and turns with it about
## his head, as the game's own turning does (_process_turn), so his head keeps its place over the seat.
func _carry_vr() -> void:
	var drawn := get_global_transform_interpolated()
	if _vr_fresh:
		_vr_fresh = false
		_vr_from = drawn
		return
	var step := drawn * _vr_from.affine_inverse()
	_vr_from = drawn
	var origin := rider.get_node_or_null("XROrigin") as Node3D
	var camera := rider.get_node_or_null("XROrigin/XRCamera") as Node3D
	if origin == null or camera == null: return
	var head := camera.global_position
	var yaw := step.basis.get_euler().y
	if absf(yaw) > 0.000001:
		var about_head := Transform3D(Basis.IDENTITY, camera.transform.origin)
		origin.transform = origin.transform * about_head * Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO) * about_head.affine_inverse()
	rider.global_position += step * head - head


## Room-scale: his legs are on the pedals while his head is about where sitting put it. The game has no
## rule for a seated player who stands up or walks off in his room: his body hangs from his head, its
## legs folded away (anon_body.gd), and the seat stays where it is. Pinned to the seat, his body would
## stretch out to his head, so off the seat his legs are the game's again; back over it, they pedal.
func _vr_legs() -> void:
	var camera := rider.get_node_or_null("XROrigin/XRCamera") as Node3D
	if _no_body or camera == null or not is_instance_valid(seat): return
	var frame := seat.get_global_transform_interpolated()
	var off := camera.global_position - (frame.origin + frame.basis.z.normalized() * 0.06 + Vector3.UP * VR_SEATED_EYE)
	var limit := VR_LEGS_OFF if is_instance_valid(_legs) else VR_LEGS_ON
	var over_seat := Vector2(off.x, off.z).length() < limit.x and absf(off.y) < limit.y
	if over_seat and not is_instance_valid(_legs): _no_body = not _pedal_legs()
	elif not over_seat and is_instance_valid(_legs): _drop_legs()


## Seated VR: his view anchor follows his body's interpolated position but not its turn
## (desktop_player.gd _process), and the copter turns him on physics ticks (_hold_rider), so a 90 or
## 120 Hz headset showed the turn in 60 Hz steps against his smoothly drawn body. Turn the anchor by
## the turn drawn so far.
func _turn_seated_view() -> void:
	var anchor := rider.get("view_anchor") as Node3D
	if anchor == null: return
	var drawn := rider.get_global_transform_interpolated().basis.get_euler().y
	anchor.basis = Basis(Vector3.UP, wrapf(drawn - rider.global_rotation.y, -PI, PI))


## Off in the air (A, or picked up or switched off), where the game's stand-up finds no floor: let go
## of him as stand_up does (xr_grounded_body.gd), his head over his fallback beside the seat
## (_hold_rider), to fall. _end_ride gives him the copter's speed.
func _vr_force_off() -> void:
	var at: Variant = rider.get("_seat_return")
	rider.set("seat", null)
	if seat.has_meta("occupant") and seat.get_meta("occupant") == rider: seat.remove_meta("occupant")
	var collider := rider.get_node_or_null("BodyCollider") as CollisionShape3D
	if collider != null: collider.disabled = false
	if rider.has_method("_set_avatar_seated"): rider.call("_set_avatar_seated", false)
	var camera := rider.get_node_or_null("XROrigin/XRCamera") as Node3D
	if at is Vector3:
		# The rig's origin can be a metre from his head (he stands where he is in his room).
		var off := camera.global_position - rider.global_position if camera != null else Vector3.ZERO
		rider.global_position = Vector3(at.x - off.x, at.y, at.z - off.z)
	for path: String in ["%PhysicsHandLeft", "%PhysicsHandRight"]:
		var hand := rider.get_node_or_null(path)
		if hand != null and hand.get("held_object") == null and hand.has_method("reset_hand"): hand.call("reset_hand")


## E: off, riding it; on, looking at it near its seat and able to sit. Read before the briefcase,
## which would put the copter away (stash_take). E anywhere else on it is left to the briefcase,
## which puts it away as it does any dropped item.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.physical_keycode != KEY_E: return
	if not _input_allowed(): return
	if rider != null:
		get_off()
		get_viewport().set_input_as_handled()
		return
	if not _ride_offered(): return
	_rig().call("sit_on", seat)
	get_viewport().set_input_as_handled()


## The mouse turns the copter (and him with it) and tilts his view, as walking does.
func _unhandled_input(event: InputEvent) -> void:
	if rider == null: return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		var sensitivity := float(rider.get("mouse_sensitivity")) if rider.get("mouse_sensitivity") != null else 0.0022
		_turn_mouse -= motion.relative.x * sensitivity
		if rider.get("headset_view") != true and rider.get("_pitch") != null:
			var invert := -1.0 if rider.get("invert_y") == true else 1.0
			var pitch := clampf(float(rider.get("_pitch")) - motion.relative.y * sensitivity * invert, -1.5, 1.5)
			rider.set("_pitch", pitch)
			var camera: Variant = rider.get("camera")
			if not is_instance_valid(rider.get("form_driver")) and camera is Camera3D: (camera as Camera3D).rotation.x = pitch
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and get_tree().get_first_node_in_group("pause_menu") != null and not _menu_open():
		# His rig takes the mouse back on a click, but not while locked: do it for him.
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ flight

func _fly(delta: float, controls: Dictionary) -> void:
	var move: Vector2 = controls.get("move", Vector2.ZERO)
	var vertical := float(controls.get("vertical", 0.0))
	var boost := BOOST if bool(controls.get("sprint", false)) else 1.0
	var turn := _turn_mouse + float(controls.get("turn", 0.0)) * TURN_RATE * delta
	_turn_mouse = 0.0
	if turn != 0.0: rotate_y(turn)
	_ground = _ground_height()
	landing = rider == null and not landed
	if landed:
		velocity = Vector3.ZERO
		if vertical <= 0.0 or rider == null: return
		landed = false
		velocity.y = 0.5
	var wanted := Vector3.ZERO
	if landing:
		# Nobody aboard and no ground known yet (still loading): wait in the air.
		if rider == null and not is_finite(_ground): wanted = Vector3.ZERO
		else: wanted.y = -clampf((global_position.y - _ground) * 1.2, 0.8, LAND_SPEED) if is_finite(_ground) else -LAND_SPEED
	else:
		wanted = Basis(Vector3.UP, rotation.y) * Vector3(move.x * STRAFE, 0.0, move.y * SPEED) * boost
		wanted.y = vertical * CLIMB * boost
		if is_finite(_ground) and global_position.y - _ground > MAX_HEIGHT: wanted.y = minf(wanted.y, 0.0)
	# Horizontal and vertical ease separately, so levelling off does not wait on the forward speed.
	var flat := Vector2(velocity.x, velocity.z).move_toward(Vector2(wanted.x, wanted.z), ACCEL * boost * delta)
	velocity = Vector3(flat.x, move_toward(velocity.y, wanted.y, CLIMB_ACCEL * delta), flat.y)
	var touched := _move(velocity * delta)
	# The heightmap holds it up where terrain collision has not streamed in (as balloon.gd does).
	var terrain := _terrain_height()
	if is_finite(terrain) and global_position.y < terrain:
		global_position.y = terrain
		touched = true
		velocity.y = maxf(velocity.y, 0.0)
	# Sinking (Ctrl) or slow, touching the ground is the landing.
	var settling := landing or (vertical <= 0.0 and Vector2(velocity.x, velocity.z).length() < SETTLE_SPEED)
	if touched and settling and velocity.y <= 0.05: _land()


## Slides along what it hits; true when it touched something it could stand on.
func _move(motion: Vector3) -> bool:
	var grounded := false
	for i in 3:
		if motion.length_squared() < 1e-10: break
		var hit := move_and_collide(motion)
		if hit == null: break
		var normal := hit.get_normal()
		if normal.y > 0.6: grounded = true
		motion = hit.get_remainder().slide(normal)
		velocity = velocity.slide(normal)
	return grounded


func _land() -> void:
	var speed := absf(velocity.y)
	landed = true
	velocity = Vector3.ZERO
	landing = false
	SFX.play_event(self, "prop_balloon_land", {"intensity": clampf(speed / 2.0, 0.25, 0.8)})
	print("[pinkie copter] landed at ", global_position.snapped(Vector3.ONE * 0.01))
	moved.emit()


## The ground (or roof, or cloud) under it: physics first, the terrain heightmap where collision
## has not streamed in. NAN when neither knows.
func _ground_height() -> float:
	var from := global_position + Vector3.UP * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 300.0, MASK, [get_rid(), _pad.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var height := float((hit.position as Vector3).y) if not hit.is_empty() else NAN
	var terrain := _terrain_height()
	if is_finite(terrain): height = maxf(height, terrain) if is_finite(height) else terrain
	return height


## The highest terrain under its middle, nose and tail (balloon.gd _keep_above_ground samples its
## basket the same way), NAN where there is no terrain.
func _terrain_height() -> float:
	if not is_instance_valid(WorldTerrain.instance): return NAN
	var height := NAN
	for along: float in [0.0, -1.4, 1.4]:
		var h: float = WorldTerrain.instance.height_at(global_position + global_basis.z * along)
		if is_finite(h): height = maxf(height, h) if is_finite(height) else h
	return height


# ------------------------------------------------------------------ looks and sound

func _animate(delta: float, controls: Dictionary) -> void:
	var move: Vector2 = controls.get("move", Vector2.ZERO)
	var vertical := float(controls.get("vertical", 0.0))
	var powered := not landed or vertical > 0.0
	_rotor = move_toward(_rotor, 1.0 if powered else 0.0, delta / (0.8 if powered else 2.5))
	# Going somewhere or climbing is work, Shift more so; hovering and sinking are coasting.
	var push := clampf(move.length() + maxf(vertical, 0.0), 0.0, 1.0) * (1.0 if bool(controls.get("sprint", false)) else 0.5)
	_effort = move_toward(_effort, push if powered else 0.0, delta * 1.5)
	var pace := lerpf(PACE_COAST, PACE_PUSH, _effort)
	_rotor_angle = wrapf(_rotor_angle + _rotor * ROTOR_HZ * pace * TAU * delta, 0.0, TAU)
	_crank_angle = wrapf(_crank_angle + _rotor * PEDAL_HZ * pace * TAU * delta, 0.0, TAU)
	if _parts.has("Props"): (_parts.Props as Node3D).rotation.y = _rotor_angle
	if _parts.has("Rotar"): (_parts.Rotar as Node3D).rotation.x = -_rotor_angle * 1.5
	# The cranks turn forward; their pedals turn back against them and stay level.
	for name: String in ["Front_Sprocket", "Middle_Sprocket", "Back_Sprocket"]:
		if _parts.has(name): (_parts[name] as Node3D).rotation.x = -_crank_angle
	for name: String in ["Front_Pedal_L", "Front_Pedal_R", "Middle_Pedal_L", "Middle_Pedal_R"]:
		if _parts.has(name): (_parts[name] as Node3D).rotation.x = _crank_angle
	# Nose down going forward, a wing down going sideways, about the seat so the rider stays on it.
	var local := global_basis.inverse() * velocity
	var lean := Vector2(clampf(local.z / SPEED, -1.0, 1.0), clampf(-local.x / STRAFE, -1.0, 1.0)) * TILT
	_tilt = _tilt.lerp(lean, 1.0 - exp(-4.0 * delta))
	var turn := Basis.from_euler(Vector3(_tilt.x, 0.0, _tilt.y))
	var pivot := SEAT_AT * size
	_model.transform = Transform3D(turn * Basis.from_scale(Vector3.ONE * size), pivot - turn * pivot)
	_play_putter(pace, delta)


## The putter while the rotor turns: its pitch the pedals' pace (0.85 coasting to 1.25 pushing on
## with Shift, sagging as the rotor spins down), louder with effort, fading out as it lands.
func _play_putter(pace: float, delta: float) -> void:
	var level := _rotor * lerpf(PUTTER_COAST, 1.0, _effort)
	if level < 0.01:
		if _putter.playing: _putter.stop()
		return
	_putter.pitch_scale = pace * lerpf(0.7, 1.0, _rotor)
	_putter.volume_db = PUTTER_DB + linear_to_db(level) + _ducking(delta) + _ears(delta)
	if not _putter.playing:
		# The world's effects bus (indoors and underwater muffle it) once the game has made it.
		_putter.bus = &"WorldSFX" if AudioServer.get_bus_index(&"WorldSFX") >= 0 else &"SFX"
		_putter.play()


## While he rides: how much nearer or farther his ears (the camera, which the game hears through) are
## than RIDER_EARS, in dB, eased; nothing for anyone else.
func _ears(delta: float) -> float:
	var goal := 0.0
	var camera := get_viewport().get_camera_3d() if rider != null else null
	if camera != null:
		goal = linear_to_db(clampf(camera.global_position.distance_to(_putter.global_position), 0.3, 3.0) / RIDER_EARS)
	ears_db = lerpf(ears_db, goal, 1.0 - exp(-delta * 4.0))
	return ears_db


## PUTTER_DUCK_DB while a pony's voice plays on the game's Voice bus, and a moment after (the hold that
## audio_mix.gd gives the ambience): down quickly, back up slowly. A test may set `voice_hold`.
func _ducking(delta: float) -> float:
	voice_hold = maxf(voice_hold - delta, 0.0)
	var voice := AudioServer.get_bus_index(&"Voice")
	if voice >= 0 and not AudioServer.is_bus_mute(voice):
		var peak := maxf(AudioServer.get_bus_peak_volume_left_db(voice, 0), AudioServer.get_bus_peak_volume_right_db(voice, 0))
		if peak > -48.0: voice_hold = maxf(voice_hold, 0.35)
	var goal := PUTTER_DUCK_DB if voice_hold > 0.0 else 0.0
	duck_db = lerpf(duck_db, goal, 1.0 - exp(-delta * (12.0 if goal < duck_db else 2.5)))
	return duck_db


# ------------------------------------------------------------------ hints (world/ui/interaction_hints.gd)

## While he rides, the copter owns his locked controls (the chat box still opens for it).
func owns_control_lock() -> bool:
	return rider != null


## Menus close the activity before they take the mouse. The balloon's helm lets go of its ropes and
## zeroes its controls; the copter cannot drop its rider, so it drops any pending turn and hangs where
## it is until the menu is gone (_input_allowed), then takes the activity back (_hold_rider).
func cancel_desktop_activity() -> void:
	_turn_mouse = 0.0


func interaction_hint() -> Dictionary:
	if rider != null: return _ride_hint()
	return _mount_hint()


func _ride_hint() -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	if camera == null: return {}
	var text := "[Space] Take off   [E] Get off"
	if not landed: text = "[WASD] Fly   [Space] Up   [Ctrl] Down, land   [Shift] Faster   [E] Jump off"
	var ahead := -camera.global_basis.z
	ahead.y = 0.0
	ahead = ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD
	return {"target": self, "text": text, "point": camera.global_position + ahead * 1.2 - Vector3.UP * 0.15,
		"outline": null, "visible_pick": true}


## Looking at it near its seat, able to sit: "[E] Ride", with "[Click] Pick up" when a click would
## take it. Anywhere else on it this offers nothing, and the game's own prompt for a dropped item
## shows instead (click to pick up, E to store: interaction_hints.gd _item_hint).
func _mount_hint() -> Dictionary:
	var point := _seat_point()
	if point == Vector3.INF or not _can_mount(): return {}
	var text := "[E] Ride the pedal copter"
	if _pickable(): text += "   [Click] Pick up"
	return {"target": self, "text": text, "point": point, "visible_pick": true}


## E would put him on the seat: the prompt and _input agree.
func _ride_offered() -> bool:
	return _seat_point() != Vector3.INF and _can_mount()


## Where his crosshair meets the copter near its seat, or INF: the game's own seat pick, the
## interaction ray (interactor.gd, 3 m) on the copter and its seat within 1 m of the hit
## (seating.gd player_seat_near), as E on any seat in the game.
func _seat_point() -> Vector3:
	var rig := _rig()
	if rig == null or is_instance_valid(rig.get("seat")): return Vector3.INF
	var actions: Variant = game.get("desktop_interactions")
	var interactor: Variant = (actions as Object).get("interactor") if is_instance_valid(actions) else null
	var ray: Variant = (interactor as Object).get("_ray") if is_instance_valid(interactor) else null
	if not ray is RayCast3D or not (ray as RayCast3D).is_colliding(): return Vector3.INF
	var collider := (ray as RayCast3D).get_collider()
	if collider != self and collider != _pad: return Vector3.INF
	var point := (ray as RayCast3D).get_collision_point()
	var seating := get_tree().get_first_node_in_group("pony_seating")
	if seating == null or seating.call("player_seat_near", point, 1.0, rig, collider) != seat: return Vector3.INF
	return point


## The briefcase's own pick (desktop_look_target: what E would put away and a click take) is the
## item it grew from.
func _looked_at_item() -> bool:
	var ui := _ui()
	if not is_instance_valid(item) or ui == null or not ui.has_method("desktop_look_target"): return false
	return (ui.call("desktop_look_target") as Dictionary).get("target") == item


## A click would pick it up: the briefcase's pick is on it and his hand is free
## (briefcase_inventory.gd _unhandled_input).
func _pickable() -> bool:
	var ui := _ui()
	if ui == null or (ui.has_method("hand_busy") and ui.call("hand_busy", "desktop") == true): return false
	return _looked_at_item()


## He could sit on it now: on his feet (not seated, flying or busy), his controls his own, the seat
## in reach and in sight (sit_on's own checks).
func _can_mount() -> bool:
	var rig := _rig()
	if rig == null or rider != null or is_instance_valid(rig.get("seat")) or rig.get("controls_locked") == true or rig.get("flying") == true: return false
	var ui := _ui()
	if ui != null and OWNER.current(ui) != null: return false
	var actions: Variant = game.get("desktop_interactions")
	if is_instance_valid(actions) and (actions as Object).has_method("busy") and (actions as Object).call("busy") == true: return false
	if rig.global_position.distance_to(seat.global_position) > 3.0: return false
	var seating := get_tree().get_first_node_in_group("pony_seating")
	return seating != null and seating.call("player_seat_accessible", seat, rig) == true
