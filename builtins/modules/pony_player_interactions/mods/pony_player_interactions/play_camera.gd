extends Node
## The third-person play camera, toggled on the "ppi_third_person" InputMap action (Y by default, rebound in
## the mod's Settings tab). Desktop only.
## - The mouse still turns the pony through the game's own look (desktop_player.gd _unhandled_input: the rig's yaw and
##   its _pitch); this camera rides behind and above her eye, turned with that look, so her walking follows it as the
##   game's own steering does (pony_form.gd _steer moves along the rig's yaw). The wheel zooms; it keeps in front of
##   walls; it draws her whole body as other cameras do (her head and mane, which the game's view leaves out, and the
##   body itself, not its first-person copy).
## - Aim: every frame a ray from this camera through the screen centre (her own bodies and the pony in her magic left
##   out) finds what the crosshair is on, or a far point, and the game's own head camera (rig.camera, never drawn while
##   this one is current) is turned, only its aim, to look at that point from where it stands. Every pick the game and
##   this mod make from the head camera (hints, the interactor, hoof touches, the orchard, doors, G, the cuddle,
##   telekinesis, the kisser, the voice's addressee) then aims at the crosshair while its reach is still measured from
##   her eye. The game places the head camera again at its next frame (pony_form.gd _process calls place_view), so
##   nothing of this outlives the camera.
## - Alt held: look round her without turning her (the mouse is kept from the game's look meanwhile); let go and it
##   swings back behind her.
## - It yields to anything that takes the view: a seat or a rest (the grass nap, sleep), the game holding the eye
##   (a knockdown, the wake), her body parked (carried, flying in a balloon), or another camera made current (an act's
##   camera, another mod's camera). The game's camera is only made current again, never changed; it comes back by
##   itself when the view is free again while the toggle is on.
## - It lends the view to her own eye for the keys that take a seat or a bed (_lend), and for the game's search for the
##   seat or bed to offer them on (interaction_hint).

const PONY_FORM := preload("res://player/pony_form.gd")
const TYPING := preload("res://world/ui/typing_guard.gd")
const ACTION := &"ppi_third_person"
## The first-person copy and its neck cap are drawn only this near the camera while this camera is current (in effect
## never), through their visibility range, which the game never sets on them.
const HIDDEN_RANGE := 0.01
## Behind her eye (m, times her size), and the wheel's range.
const DISTANCE := 2.4
const DISTANCE_MIN := 0.9
const DISTANCE_MAX := 6.0
const ZOOM_STEP := 0.9
## The point the camera turns round: this far above her eye (m, times her size), so the crosshair clears her head.
const ABOVE := 0.38
const WALL_MARGIN := 0.15
## The crosshair's ray: the world, ponies' bodies, their touch hulls and noses (hybrid_boop.gd FACE_LAYER and
## pony_touch_body.gd LAYER, 4: what a boop or a stroke picks) and the layer the game's clear-view tests add (8), this far.
const AIM_MASK := 1 | 2 | 4 | 8
const AIM_FAR := 80.0
const PITCH_MIN := -1.35
const PITCH_MAX := 1.2
## Alt let go: the free look swings back at this rate (1/s).
const FREE_RETURN := 8.0
## The game's rebindable actions (autoload/settings.gd BINDABLE): a key bound to one of these stays the game's.
const GAME_ACTIONS := ["move_forward", "move_back", "move_left", "move_right", "move_sprint", "move_jump", "voice_talk",
	"move_walk", "carry_turn", "stand_up", "auto_run", "chat_open"]

var game: Node
var rig: Node3D
var form: Node
## The magic carry (magic_carry.gd): the crosshair's ray passes through the pony in it (_carried_bodies).
var carry: Node
## The player's toggle, and the camera itself (live() says whether it is the one drawn now).
var wanted := false
var camera: Camera3D
## For tests and debugging: the crosshair's point this frame (INF while off) and whether the head camera was turned to it.
var aim_point := Vector3.INF
var aimed := false
var _distance := DISTANCE
## The free look's yaw and pitch on top of hers (rad).
var _free := Vector2.ZERO
var _stashed: Array = []   # [[mesh, its visibility range end before]]
var _exclude: Array[RID] = []
var _exclude_for: Object
var _carried: Array[RID] = []
var _carried_for: Object
## Her own eye's camera is current for the rest of the game's hint pass (interaction_hint) until GiveBack.
var _lent := false


class GiveBack extends Node:
	## Just after the game's hints (interaction_hints.gd, physics priority 20).
	func _init() -> void:
		process_physics_priority = 21


	func _physics_process(_delta: float) -> void:
		get_parent().call("_take_back")


func _ready() -> void:
	# After PonyForm (-10, which places the head camera) and the view lift (-9, which places it again in a rear).
	process_priority = -8
	add_to_group("interaction_hint_sources")
	add_child(GiveBack.new())


func _input(event: InputEvent) -> void:
	_lend(event)
	var key := event as InputEventKey
	if key != null:
		# Not while a menu has the mouse: the mod's settings tab waits for a key there, and comes after this.
		if key.pressed and not key.echo and InputMap.has_action(ACTION) and key.is_action_pressed(ACTION) \
				and not TYPING.active() and not game_owns(key) and not _headset() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			wanted = not wanted
			get_viewport().set_input_as_handled()
		return
	if not live(): return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_key_pressed(KEY_ALT):
		var motion := event as InputEventMouseMotion
		var sensitivity := float(rig.get("mouse_sensitivity")) if rig.get("mouse_sensitivity") != null else 0.0022
		var invert := -1.0 if rig.get("invert_y") == true else 1.0
		_free.x -= motion.relative.x * sensitivity
		_free.y -= motion.relative.y * sensitivity * invert
		# Alt is also the game's walk key: a look round is not a tap, so its release does not toggle her walk.
		if "_walk_key_since" in rig: rig.set("_walk_key_since", -1000.0)
		get_viewport().set_input_as_handled()


## E and the left button take a seat or a bed, if it is within 3 m and in sight of the camera drawn now
## (world/life/seating.gd player_seat_accessible), which from behind her it seldom is. So her own eye's camera is the
## current one while the game answers these; this one takes the view back before the frame is drawn (_process).
func _lend(event: InputEvent) -> void:
	if not live() or not event.is_pressed() or event.is_echo(): return
	var key := event as InputEventKey
	var button := event as InputEventMouseButton
	if (key == null or key.physical_keycode != KEY_E) and (button == null or button.button_index != MOUSE_BUTTON_LEFT): return
	var own := _game_camera()
	if own != null: own.current = true


## The game's hints ask their sources first (interaction_hints.gd selection), then look for a seat or a bed under the
## view, which they offer only within 3 m and in sight of the camera drawn now, as E takes it (_lend). While this camera
## is drawn, her own eye's is made current for the rest of that pass, and this one again right after it (GiveBack).
## Nothing is offered from here.
func interaction_hint() -> Dictionary:
	if live() and Engine.is_in_physics_frame():
		var own := _game_camera()
		if own != null:
			own.current = true
			_lent = true
	return {}


func _take_back() -> void:
	if not _lent: return
	_lent = false
	if camera != null and is_instance_valid(camera) and get_viewport().get_camera_3d() == _game_camera(): camera.current = true


## The wheel after the game's own uses of it (a book, the mirror, the briefcase, the cuddle drag take it first).
func _unhandled_input(event: InputEvent) -> void:
	if not live() or not (event is InputEventMouseButton) or not (event as InputEventMouseButton).pressed: return
	var button := (event as InputEventMouseButton).button_index
	if button != MOUSE_BUTTON_WHEEL_UP and button != MOUSE_BUTTON_WHEEL_DOWN: return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or rig.get("flying") == true: return
	_distance = clampf(_distance * (ZOOM_STEP if button == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP), DISTANCE_MIN, DISTANCE_MAX)
	get_viewport().set_input_as_handled()


## Whether the player has bound this key to one of the game's own actions (then it stays the game's).
static func game_owns(event: InputEvent) -> bool:
	for action: String in GAME_ACTIONS:
		if InputMap.has_action(action) and event.is_action(action, true):
			return true
	return false


## This camera is the one drawn now.
func live() -> bool:
	return camera != null and is_instance_valid(camera) and camera.current and is_inside_tree()


func _headset() -> bool:
	return is_instance_valid(rig) and rig.get("headset_view") == true


func _game_camera() -> Camera3D:
	var value: Variant = rig.get("camera") if is_instance_valid(rig) else null
	return value as Camera3D if value is Camera3D and is_instance_valid(value) else null


func _avatar() -> Node3D:
	var value: Variant = form.get("avatar") if is_instance_valid(form) else null
	return value as Node3D if value is Node3D and is_instance_valid(value) else null


## Something else has the view: a seat or rest, the game holding the eye, her body parked, the debug fly.
func _held_elsewhere() -> bool:
	if _headset() or rig.get("flying") == true: return true
	var seat: Variant = rig.get("seat")
	if seat is Node and is_instance_valid(seat): return true
	if rig.has_method("view_is_held") and rig.call("view_is_held") == true: return true
	if form.has_method("avatar_hidden") and form.call("avatar_hidden") == true: return true
	return false


func _process(delta: float) -> void:
	aim_point = Vector3.INF
	aimed = false
	var own := _game_camera()
	if own == null or _avatar() == null or not is_instance_valid(game):
		_end()
		return
	var current := get_viewport().get_camera_3d()
	if camera != null and is_instance_valid(camera) and current == camera:
		if not wanted or _held_elsewhere():
			_give_back(own)
			return
		_place(delta, own)
		_converge(own)
		return
	if current == own or current == null:
		_restore_ranges()
		if wanted and not _held_elsewhere():
			_take(own)
			_place(delta, own)
			_converge(own)
		elif not wanted and camera != null:
			_drop_camera()
	# Another camera has the view (an act, another mod's camera): left to it.


func _take(own: Camera3D) -> void:
	if camera == null or not is_instance_valid(camera):
		camera = Camera3D.new()
		camera.name = "PonyPlayerPlayCamera"
		camera.top_level = true
		camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		game.add_child(camera)
	camera.fov = own.fov
	camera.near = 0.05
	camera.far = own.far
	camera.environment = own.environment
	camera.attributes = own.attributes
	camera.cull_mask = own.cull_mask | PONY_FORM.FIRST_PERSON_HIDDEN_LAYER
	_free = Vector2.ZERO
	_stash_ranges()
	camera.current = true


## The game's camera current again, as it was: its aim back to the look (place_view's own basis) at once.
func _give_back(own: Camera3D) -> void:
	if is_instance_valid(own):
		own.current = true
		own.global_transform = Transform3D(Basis.from_euler(Vector3(float(rig.get("_pitch")), rig.rotation.y, 0.0)), own.global_position)
	_restore_ranges()
	_free = Vector2.ZERO
	if not wanted: _drop_camera()


func _end() -> void:
	if camera != null and is_instance_valid(camera) and camera.current:
		_give_back(_game_camera())
	_restore_ranges()
	_drop_camera()


func _drop_camera() -> void:
	if camera != null and is_instance_valid(camera):
		camera.queue_free()
	camera = null


func _stash_ranges() -> void:
	if not _stashed.is_empty(): return
	var avatar := _avatar()
	if avatar == null: return
	for name: String in ["FirstPersonBody", "NeckCapMesh"]:
		var mesh := avatar.find_child(name, true, false) as GeometryInstance3D
		if mesh != null:
			_stashed.append([mesh, mesh.visibility_range_end])
			mesh.visibility_range_end = HIDDEN_RANGE


func _restore_ranges() -> void:
	for pair: Array in _stashed:
		if is_instance_valid(pair[0]):
			(pair[0] as GeometryInstance3D).visibility_range_end = float(pair[1])
	_stashed.clear()


## Her own bodies, left out of the camera's rays.
func _excluded() -> Array[RID]:
	var avatar := _avatar()
	if _exclude_for == avatar and not _exclude.is_empty(): return _exclude
	_exclude_for = avatar
	_exclude.clear()
	for owner_node: Node in [rig, avatar]:
		if owner_node == null: continue
		if owner_node is CollisionObject3D: _exclude.append((owner_node as CollisionObject3D).get_rid())
		for part: Node in owner_node.find_children("*", "CollisionObject3D", true, false):
			_exclude.append((part as CollisionObject3D).get_rid())
	return _exclude


## The bodies of the pony in the magic carry. The carry floats her along the head camera's aim, which this camera turns
## to the crosshair's point: with that point on her own body she would steer herself, so the crosshair looks past her.
func _carried_bodies() -> Array[RID]:
	var her: Variant = carry.get("target") if is_instance_valid(carry) else null
	if not (her is Node) or not is_instance_valid(her):
		_carried_for = null
		_carried.clear()
		return _carried
	if _carried_for != her:
		_carried_for = her
		_carried.clear()
		if her is CollisionObject3D: _carried.append((her as CollisionObject3D).get_rid())
		for part: Node in (her as Node).find_children("*", "CollisionObject3D", true, false):
			_carried.append((part as CollisionObject3D).get_rid())
	return _carried


func _place(delta: float, own: Camera3D) -> void:
	if not Input.is_key_pressed(KEY_ALT):
		_free = _free.lerp(Vector2.ZERO, 1.0 - exp(-FREE_RETURN * delta))
		if _free.length_squared() < 1e-6: _free = Vector2.ZERO
	var avatar := _avatar()
	var size := float(avatar.get("body_scale")) if avatar.get("body_scale") is float else 1.0
	var eye := own.global_position
	var space := avatar.get_world_3d().direct_space_state
	var pivot := _clear(space, eye, eye + Vector3.UP * ABOVE * size)
	var pitch := clampf(float(rig.get("_pitch")) + _free.y, PITCH_MIN, PITCH_MAX)
	var basis := Basis.from_euler(Vector3(pitch, rig.rotation.y + _free.x, 0.0))
	var at := _clear(space, pivot, pivot + basis.z * _distance * size)
	camera.global_transform = Transform3D(basis, at)


## `want` drawn back in front of the first wall (the world, layer 1) on the way from `from`.
func _clear(space: PhysicsDirectSpaceState3D, from: Vector3, want: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(from, want, 1)
	query.exclude = _excluded()
	var hit := space.intersect_ray(query)
	if hit.is_empty(): return want
	var gap := from.distance_to(hit.position)
	return from + (hit.position - from) * maxf(0.0, 1.0 - WALL_MARGIN / maxf(gap, 0.01))


## The head camera turned to look where the crosshair is.
func _converge(own: Camera3D) -> void:
	var from := camera.global_position
	var forward := -camera.global_basis.z
	var query := PhysicsRayQueryParameters3D.create(from, from + forward * AIM_FAR, AIM_MASK)
	var skip: Array[RID] = []
	skip.append_array(_excluded())
	skip.append_array(_carried_bodies())
	query.exclude = skip
	# Her own hulls and nose are off (pony_form.gd _strip_contacts), so the first hit is someone else's or the world's.
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	var head := own.global_position
	var target: Vector3 = hit.position if not hit.is_empty() else from + forward * AIM_FAR
	aim_point = target
	var to := target - head
	# The crosshair on something between this camera and her eye, or straight above or below her: her own aim stays.
	if to.length() < 0.05 or to.normalized().dot(forward) < 0.05 or absf(to.normalized().y) > 0.995: return
	own.global_transform = Transform3D(Basis.looking_at(to.normalized(), Vector3.UP), head)
	aimed = true


func _exit_tree() -> void:
	_end()
