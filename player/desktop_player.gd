extends DesktopPlayerNative
## Development player. Not a shipping feature -- it exists so the world can be
## walked, framed and debugged without putting a headset on, and so the capture
## harness has something to spawn.
##
## Eye height matches the VR default so anything judged here reads the same in
## the headset.
##
## Also the seated VR rig (player/seated_player.tscn, dev 2026-10-01: "just VR but you use the
## keyboard"): the same keyboard and mouse controls, but the eye is ViewAnchor/XROrigin/XRCamera
## and the headset gives pitch. And the AnonPony rig: with a form driver (player/pony_form.gd)
## the pony body walks itself, this rig follows it, and the driver places the view
## (docs/ANONPONY_DESIGN_2026_10_01.md, 6.2 and 12.3).
##
## CPU port (2026-12-07, unit desktop_player): the tick runs in the native base DesktopPlayerNative
## (native/pony_solver/src/desktop_player_native.cpp). Its hot state lives there as properties under
## the names it had here (lines marked "native property" below), so get/set by name, `"x" in player`,
## subclasses and mods keep working. native_physics_process() mirrors the motor in
## _script_physics_process(), with C++ copies of the tick helpers (_apply_look, typing, _walking, _sprint_held,
## _auto_run, _drive, _fly, _pony_step, _desktop_velocity, _update_crouch, _update_bob, _set_eye_y).
## Jump buffering, headroom, step response, seating and external helpers are called by name. A subclass
## (a mod) that overrides one of those helpers gets the script tick, so its override still runs.
## The scene roots (desktop_player.tscn, seated_player.tscn) must be type DesktopPlayerNative.
## Rollback: NATIVE_TICK = false (or `--native-player=off` for one run).
const BED_USE := preload("res://world/life/bed_use.gd")
const NATIVE_TICK := true
static var _native_on: bool = NATIVE_TICK and not ("--native-player=off" in OS.get_cmdline_user_args())
## The helpers native_physics_process() has its own copies of.
const NATIVE_TICK_HELPERS := ["_apply_look", "typing", "_walking", "_sprint_held", "_auto_run", "_drive",
		"_fly", "_pony_step", "_desktop_velocity", "_update_crouch", "_update_bob", "_set_eye_y", "_script_physics_process"]
## -1 not decided yet (first tick), 0 script tick, 1 native tick.
var _native_tick := -1

## The native tick is used only when no script in this node's chain overrides a helper it copies
## (get_script_method_list() lists an overridden method once per script that defines it).
func _native_tick_allowed() -> bool:
	if not _native_on: return false
	var own := get_script() as Script
	if own == null: return false
	var counts := {}
	for method: Dictionary in own.get_script_method_list():
		var method_name: String = method.get("name", "")
		if method_name in NATIVE_TICK_HELPERS: counts[method_name] = int(counts.get(method_name, 0)) + 1
	for method_name: String in counts:
		if int(counts[method_name]) > 1: return false
	return true

const EYE_HEIGHT := 1.7
var companion_pace := preload("res://player/companion_pace.gd").new()
const PACE_NOTICE := preload("res://player/pace_notice.gd")
## Fraction of standing height when crouched.
const CROUCH_RATIO := 0.55
const CROUCH_LERP := 12.0

# @export var walk_speed := 5.5  -- native property (DesktopPlayerNative)
# @export var sprint_speed := 8.0  -- native property (DesktopPlayerNative)
# @export var crouch_speed := 1.3  -- native property (DesktopPlayerNative)
## Walk (Settings binding "move_walk", Alt by default; a human's Ctrl already crouches): tap it to
## toggle walking, or hold it to walk only while held. Sprint (Shift) still overrides a toggled walk. AnonPony walks on Ctrl as well.
# @export var stroll_speed := 1.8  -- native property (DesktopPlayerNative)
const WALK_TAP := 0.3
# var walk_toggled := false  -- native property (DesktopPlayerNative)
# var _walk_key_down := false  -- native property (DesktopPlayerNative)
# var _walk_key_since := 0.0  -- native property (DesktopPlayerNative)
## Sprint key mode (Settings controls/sprint_toggle, M-INP-07): false holds it to sprint (the
## default, as always); true taps it on and off, and a walk tap ends a toggled sprint.
# var sprint_toggle := false  -- native property (DesktopPlayerNative)
# var sprint_toggled := false  -- native property (DesktopPlayerNative)
# var _sprint_key_down := false  -- native property (DesktopPlayerNative)
## This tick's sprint, read once per tick by _sprint_held().
# var _sprinting := false  -- native property (DesktopPlayerNative)
## Auto-run (Settings binding "auto_run", NumLock by default): a tap runs him forward until it is
## tapped again, he takes forward or back himself, he sits, or something takes the controls.
# var auto_running := false  -- native property (DesktopPlayerNative)
# var _auto_key_down := false  -- native property (DesktopPlayerNative)
# @export var fly_speed := 30.0  -- native property (DesktopPlayerNative)
@export var mouse_sensitivity := 0.0022
# @export var jump_velocity := 5.0  -- native property (DesktopPlayerNative)

## Head bob. Deliberately gentle: this is a VR project, and while the desktop
## rig is only a dev tool, tuning bob to feel good here and then carrying those
## numbers into the headset is how people get motion sick. Vertical only, no
## roll, and it settles to zero the moment you stop.
# @export var bob_enabled := true  -- native property (DesktopPlayerNative)
# @export var bob_frequency := 1.9  -- native property (DesktopPlayerNative)
# @export var bob_amplitude := 0.055  -- native property (DesktopPlayerNative)
# @export var bob_sprint_scale := 1.5  -- native property (DesktopPlayerNative)

## Desktop: $Camera3D (labs use it by that path). Seated VR: the headset camera.
@onready var camera: Camera3D = (get_node_or_null("Camera3D") if has_node("Camera3D") else find_child("XRCamera", true, false)) as Camera3D
## Seated VR only (null on desktop): the tracked origin, and its plain parent that carries the
## physics-interpolation offset (XRServer reads the origin's non-interpolated transform).
@onready var view_origin: XROrigin3D = find_child("XROrigin", true, false) as XROrigin3D
@onready var view_anchor: Node3D = find_child("ViewAnchor", true, false) as Node3D
## The eye is in a headset (seated_player.tscn).
# var headset_view := false  -- native property (DesktopPlayerNative)
## Someone else owns the eye (the wake's lying and sitting views): no eye writes, no view placing.
# var view_hold := false  -- native property (DesktopPlayerNative)
## AnonPony: player/pony_form.gd. drive() once per physics tick; place_view() for the eye.
# var form_driver: Node = null  -- native property (DesktopPlayerNative)

# var flying := false  -- native property (DesktopPlayerNative)
## Fly speed: the mouse wheel (while flying) multiplies it, Shift multiplies by FLY_SHIFT_BOOST.
const FLY_WHEEL_STEP := 1.15
const FLY_SHIFT_BOOST := 12.0
# var fly_multiplier := 1.0  -- native property (DesktopPlayerNative)
var _fly_label: Label
var _fly_label_left := 0.0


func _show_fly_speed() -> void:
	if _fly_label == null:
		var layer := CanvasLayer.new(); layer.layer = 50; add_child(layer)
		_fly_label = Label.new(); _fly_label.position = Vector2(24, 24)
		_fly_label.add_theme_font_size_override("font_size", 22)
		_fly_label.add_theme_color_override("font_outline_color", Color.BLACK)
		_fly_label.add_theme_constant_override("outline_size", 6)
		layer.add_child(_fly_label)
	var v := fly_speed * fly_multiplier
	_fly_label.text = "Fly speed %s m/s  (Shift x%d = %s m/s)" % [_fmt_speed(v), int(FLY_SHIFT_BOOST), _fmt_speed(v * FLY_SHIFT_BOOST)]
	_fly_label.visible = true
	_fly_label_left = 2.0


static func _fmt_speed(v: float) -> String:
	if v >= 1000.0: return "%.1f k" % (v / 1000.0)
	if v >= 10.0: return "%d" % int(v)
	if v >= 0.1: return "%.2f" % v
	return "%.4f" % v
## Debug fly that ignores collision (Shift+\).
# var noclip := false  -- native property (DesktopPlayerNative)
## Shared across footwear and pony form; grounded full stamina has no recovery work.
var wing_flight := preload("res://player/wing_flight.gd").new()
# var wing_sandals_equipped := false  -- native property (DesktopPlayerNative)
# var _wing_air_time := 0.0  -- native property (DesktopPlayerNative)
# var controls_locked := false  -- native property (DesktopPlayerNative)
## Optional cider effects (world/life/player_needs.gd): a tipsy sideways drift.
# var drunk_drift := Vector3.ZERO  -- native property (DesktopPlayerNative)
## A rising Space press at rest opens the wake picker, which handles confirmation.
# var _space_hold := 0.0  -- native property (DesktopPlayerNative)
# var _slept_hold := false  -- native property (DesktopPlayerNative)
# var crouching := false  -- native property (DesktopPlayerNative)
# var _pitch := 0.0  -- native property (DesktopPlayerNative)
# var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)  -- native property (DesktopPlayerNative)

# var _stand_eye := EYE_HEIGHT  -- native property (DesktopPlayerNative)
# var _eye_height := EYE_HEIGHT  -- native property (DesktopPlayerNative)
# var _stand_capsule_height := 1.8  -- native property (DesktopPlayerNative)
# var _bob_phase := 0.0  -- native property (DesktopPlayerNative)
# var _bob_offset := 0.0  -- native property (DesktopPlayerNative)
const GROUND_STEP := preload("res://player/ground_step.gd")
var _ground_step: RefCounted = GROUND_STEP.new()
var _headroom := KinematicCollision3D.new()
var _jump_left := 0.0
var _was_debug_flying := false
var _was_gliding := false
var _stair_tick := -1
var _clip_stride := false
var _stride_sample := -10
var _stride_phase := 0.0
var _stride_depth := 0.0
var _stride_strike := false
var _stride_moving := false
var swimming := preload("res://player/player_swimming.gd").new()
var knockdown := preload("res://player/player_knockdown.gd").new()

func receive_buck(impulse: Vector3) -> void:
	knockdown.start(self,impulse)
	preload("res://player/buck_daze.gd").play(camera)


func _ready() -> void:
	headset_view = view_origin != null
	collision_mask |= 1 << 18 # Solid cloud platforms support Anon too.
	if headset_view:
		# Seated VR: the mouse turns the body at once; the view never bobs.
		bob_enabled = false
		if view_anchor != null: view_anchor.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_sanitize_head()
		XRServer.tracker_added.connect(_on_tracker_added)
		_watch_head()
		var openxr := XRServer.find_interface("OpenXR")
		if openxr != null and openxr.has_signal("pose_recentered"): openxr.connect("pose_recentered", recenter_view)
		get_tree().create_timer(0.5).timeout.connect(recenter_view)
	else:
		# Optional terrain review opens beside dev's other game; capture only on Esc or a click.
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_process(headset_view)
	var settings := get_node_or_null("/root/Settings")
	if settings != null:
		_apply_settings()
		settings.changed.connect(_on_setting_changed)


func _exit_tree() -> void:
	if not headset_view: return
	# The OpenXR interface outlives the world scene.
	var openxr := XRServer.find_interface("OpenXR")
	if openxr != null and openxr.has_signal("pose_recentered") and openxr.is_connected("pose_recentered", recenter_view):
		openxr.disconnect("pose_recentered", recenter_view)


func _on_setting_changed(key: String) -> void:
	if key.begins_with("controls/") or key == "access/reduced_motion": _apply_settings()
	elif key == "player/height_cm": apply_height(false)


## Mouse sensitivity, invert Y, field of view and reduced motion from the Settings autoload.
var invert_y := false
func _apply_settings() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings == null: return
	mouse_sensitivity = settings.mouse_sensitivity()
	invert_y = bool(settings.get_value("controls/invert_y"))
	sprint_toggle = bool(settings.get_value("controls/sprint_toggle"))
	if not sprint_toggle: sprint_toggled = false
	if not headset_view: camera.fov = float(settings.get_value("controls/fov"))
	bob_enabled = not bool(settings.get_value("access/reduced_motion")) and not headset_view and form_driver == null


## Resizes the rig. Horseville was authored around pony-height cameras, so an
## adult-human player reads as a giant in it; game.gd drives this from a single
## constant shared with the VR rig. Speeds scale too -- a smaller body covering
## ground at full adult pace feels like skating. Anon's own height (Settings
## player/height_cm) sizes eye and capsule on top of this: apply_height().
func apply_scale(s: float) -> void:
	_rig_scale = s
	walk_speed *= s
	sprint_speed *= s
	crouch_speed *= s
	stroll_speed *= s
	jump_velocity *= sqrt(s)
	# Bob is a body-scale motion, so it shrinks with the body.
	bob_amplitude *= s

	var col := $Collision as CollisionShape3D
	# Duplicated so the .tscn's shared sub-resource is not mutated in place.
	var capsule := (col.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	capsule.radius *= s
	col.shape = capsule
	apply_height(true)


## The 6 ft Anon's standing eye and capsule height before the rig scale (the former 182 cm
## default: eye 12 cm below the crown), so 6 ft 0 in keeps exactly the rig every check was tuned on.
const REFERENCE_EYE := 1.70
const REFERENCE_CAPSULE := 1.82
var _rig_scale := 1.0

## Anon's chosen real height over 6 ft (Settings.anon_height_scale), 1.0 without Settings.
func height_scale() -> float:
	var settings := get_node_or_null("/root/Settings")
	return float(settings.call("anon_height_scale")) if settings != null and settings.has_method("anon_height_scale") else 1.0

## Standing eye and capsule from Anon's height (dev 2026-11-03). At spawn they are placed at once;
## a live change sets the targets the crouch ease moves the eye and capsule to. Radius and walking
## speeds keep the rig scale alone, so doors and paths fit as before. AnonPony's form owns both.
func apply_height(snap: bool) -> void:
	if is_instance_valid(form_driver): return
	var k := height_scale()
	_stand_eye = REFERENCE_EYE * _rig_scale * k
	var col := $Collision as CollisionShape3D
	var capsule := col.shape as CapsuleShape3D
	_stand_capsule_height = maxf(capsule.radius * 2.0, REFERENCE_CAPSULE * _rig_scale * k)
	if is_instance_valid(seat) and _seated_eye > 0.0: _seated_eye = SEATED_EYE * k
	if not snap: return
	_eye_height = _stand_eye
	_set_eye_y(_stand_eye)
	capsule.height = _stand_capsule_height
	col.position.y = capsule.height * 0.5


## The rig's own eye height above its feet. Desktop: the camera. Seated: the tracked origin
## (the head sits on it after recenter_view), held while the wake owns the eye. AnonPony's eye
## is placed only by the form driver.
func _set_eye_y(h: float) -> void:
	if is_instance_valid(form_driver) or view_hold: return
	if not headset_view:
		# Leaning down to a pony in his arms (interactor.gd lean_down).
		camera.position.y = h - float(get_meta("lean_down", 0.0))
	elif not view_hold and view_origin != null:
		view_origin.position = Vector3(0.0, h, 0.0)


func uses_mouse_flight_controls() -> bool:
	return true

func _input(event: InputEvent) -> void:
	if wing_flight.reserves_mouse(event,self): get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# Re-centring the headset works even while menus hold the controls.
	if headset_view and event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_HOME:
		recenter_view()
		get_viewport().set_input_as_handled()
		return
	# A carrier owns translation. The seated player still owns the view.
	if controls_locked and not (event is InputEventMouseMotion and _on_passenger_mount() and not typing() and not get_tree().paused):return
	if flying and event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		# Each notch scales fly speed by a fixed ratio with no practical ceiling or floor:
		# fine steps up close, and enough notches cross the whole map in one tap.
		var up := (event as InputEventMouseButton).button_index == MOUSE_BUTTON_WHEEL_UP
		fly_multiplier = clampf(fly_multiplier * (FLY_WHEEL_STEP if up else 1.0 / FLY_WHEEL_STEP), 1e-6, 1e12)
		_show_fly_speed()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		if headset_view:
			# The headset gives pitch; the mouse only turns the body.
			_turn_seated(-mm.relative.x * mouse_sensitivity)
		elif LOOK_ON_TICK and form_driver == null:
			# Desktop human: gathered here, turned at the next physics tick (_apply_look).
			_look_pending += Vector2(-mm.relative.x, -mm.relative.y * (-1.0 if invert_y else 1.0)) * mouse_sensitivity
		else:
			rotate_y(-mm.relative.x * mouse_sensitivity)
			_pitch = clampf(_pitch - mm.relative.y * mouse_sensitivity * (-1.0 if invert_y else 1.0), -1.5, 1.5)
			# AnonPony sitting or lying: the head cannot turn past what her body allows.
			if is_instance_valid(form_driver) and form_driver.has_method("clamp_view"): form_driver.clamp_view()
			# AnonPony: place_view applies the pitch to the top-level camera.
			if form_driver == null: camera.rotation.x = _pitch
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and get_tree().get_first_node_in_group("pause_menu") != null:
		# With the pause menu owning Escape, a click on the world takes the mouse back.
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed:
		# AnonPony on her hooves jumps on Space (player/pony_form.gd); the human jumps in _physics_process.
		if event.is_action_pressed("move_jump") and not event.is_echo() and not controls_locked and not flying \
				and is_instance_valid(form_driver) and form_driver.has_method("jump"):
			form_driver.jump()
		# Get up (Settings: "Get up / stay awake", Q by default) gets AnonPony up from sitting or
		# lying on the ground (seats: _physics_process).
		if InputMap.has_action("stand_up") and event.is_action_pressed("stand_up") and not event.is_echo():
			if seat == null and is_instance_valid(form_driver) and form_driver.has_method("stand_from_ground"):
				form_driver.stand_from_ground()
		# Sprinting always works: it ends the companion pace a stray Caps Lock may have started.
		if event.is_action_pressed("move_sprint") and not event.is_echo(): companion_pace.stop()
		match (event as InputEventKey).physical_keycode:
			KEY_CAPSLOCK:
				if not event.echo:
					companion_pace.toggle()
					PACE_NOTICE.show_for(self, companion_pace.enabled)
					get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				# The game's pause menu (world/ui/pause_menu.gd) owns Escape; labs keep the toggle.
				if get_tree().get_first_node_in_group("pause_menu") != null: return
				Input.mouse_mode = (Input.MOUSE_MODE_VISIBLE
					if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
					else Input.MOUSE_MODE_CAPTURED)
			KEY_F:
				# A pegasus AnonPony takes off and lands with F (player/pony_form.gd); dev
				# 2026-10-01: "change debug fly to \\".
				if not event.is_echo() and not controls_locked and is_instance_valid(form_driver) and form_driver.has_method("toggle_flight"):
					form_driver.toggle_flight()
				elif not event.is_echo() and not controls_locked:
					toggle_wing_flight()
			KEY_BACKSLASH:
				if not preload("res://world/dev_tools.gd").enabled(): return  # debug fly: developer builds only
				if is_instance_valid(seat): stand_up()
				if is_instance_valid(form_driver) and form_driver._piloting(): form_driver.avatar.flight.cancel()
				elif wing_flight.active: wing_flight.finish()
				# Shift+\ flies through walls and ground (noclip, dev 2026-10-27: stuck under the floor).
				var through := (event as InputEventKey).shift_pressed
				if flying and noclip != through: noclip = through
				else:
					flying = not flying
					noclip = flying and through
			KEY_Z, KEY_X:
				# AnonPony: Z sits down on the ground, X lies down; again (or Space, or walking) stands.
				if (event as InputEventKey).physical_keycode == KEY_X and not flying:
					if preload("res://world/relationships/shared_nap_grass.gd").toggle(self, camera): return
				if not flying and is_instance_valid(form_driver) and form_driver.has_method("toggle_ground_posture"):
					form_driver.toggle_ground_posture("sit" if (event as InputEventKey).physical_keycode == KEY_Z else "lie_down")
				print("[player] fly: ", flying)
			KEY_P:
				# Camera position, not the body origin -- this is fed straight to
				# the capture harness's --at, which places a camera.
				print("[player] --at %.1f,%.1f,%.1f --dir %.4f,%.4f,%.4f" % [
					camera.global_position.x, camera.global_position.y,
					camera.global_position.z,
					-camera.global_transform.basis.z.x,
					-camera.global_transform.basis.z.y,
					-camera.global_transform.basis.z.z])


## Seated mouse turning follows the VR comfort settings: smooth, or snap in vr/snap_angle steps
## once the mouse has travelled that far.
var _snap_travel := 0.0
func _turn_seated(angle: float) -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings == null or str(settings.get_value("vr/turn_mode")) != "snap":
		rotate_y(angle)
		return
	var step := deg_to_rad(float(settings.get_value("vr/snap_angle")))
	if step <= 0.001:
		rotate_y(angle)
		return
	_snap_travel += angle
	if absf(_snap_travel) >= step:
		var steps := int(_snap_travel / step)
		rotate_y(steps * step)
		_snap_travel -= steps * step


## Sitting (dev 2026-09-26): E on a seat (world/life/seat.gd, a furniture seat or a town bench).
## Hips on the seat, eyes 78 cm above it, facing the way the seat faces. Walking, jumping or E
## again stands you up in front of it.
const SEATED_EYE := 0.78
# var seat: Node3D  -- native property (DesktopPlayerNative)
# var _seated_eye := 0.0  -- native property (DesktopPlayerNative)
var _seat_return := Vector3.ZERO
# var _couch_rest: Node  -- native property (DesktopPlayerNative)
# var _rest_held := false  -- native property (DesktopPlayerNative)
# var _q_held := false  -- native property (DesktopPlayerNative)
const SEAT_EXIT = preload("res://world/life/couch/exit_space.gd")

func sit_on(target: Node3D) -> bool:
	if target == null or flying or wing_flight.active or controls_locked: return false
	var occupant: Variant = (target.get_meta("occupant") if target.has_meta("occupant") else null)
	if is_instance_valid(occupant) and occupant != self: return false
	if global_position.distance_to(target.global_position) > 3.0: return false
	var seating: Node = get_tree().get_first_node_in_group("pony_seating")
	if seating == null or not seating.player_seat_accessible(target, self): return false
	if is_instance_valid(seat):
		stand_up()
		if is_instance_valid(seat): return false
	_seat_return = global_position
	seat = target
	seat.set_meta("occupant", self)
	var forward := -target.global_basis.z
	forward.y = 0.0
	rotation.y = atan2(-forward.x, -forward.z)
	global_position = target.global_position
	velocity = Vector3.ZERO
	($Collision as CollisionShape3D).disabled = true
	_seated_eye = SEATED_EYE * height_scale()
	_rest_held = Input.is_key_pressed(KEY_CTRL)
	_slept_hold = Input.is_action_pressed("move_jump")
	preload("res://world/audio/interaction_sounds.gd").play_at(self, "prop_rest")
	return true

func _finish_couch_rest() -> void:
	if is_instance_valid(_couch_rest): _couch_rest.finish()
	_couch_rest = null

func toggle_couch_sleep() -> bool:
	if controls_locked or not is_instance_valid(seat): return false
	# AnonPony lies down on the seat itself (lie down <-> sit).
	if is_instance_valid(form_driver): return bool(form_driver.toggle_rest())
	if is_instance_valid(_couch_rest):
		_couch_rest.wake()
		return true
	var couch: Variant = (seat.get_meta("couch") if seat.has_meta("couch") else null)
	if not is_instance_valid(couch): return false
	# Settle first to the ordinary seated eye height, so the rest has a stable start.
	_set_eye_y(SEATED_EYE * height_scale())
	_eye_height = SEATED_EYE * height_scale()
	_couch_rest = couch.begin_player(self, seat, camera)
	return _couch_rest != null

## Q (dev 2026-10-22: "q should FORCE dismount no matter what"): stand up even when no exit
## passes the usual checks (a pony, a cuddle, a lock): the normal exit if there is one, else where
## you were before sitting, else a step in front of the seat. Collision always comes back on.
func force_stand_up() -> void:
	if seat == null: return
	var old: Variant = seat
	if not is_instance_valid(old): old = null
	for meta in ["shared_nap_surface", "couch_sleeping", "shared_rest_sleeping", "kiss_hold"]:
		if has_meta(meta): remove_meta(meta)
	SEAT_EXIT.part(old,true)
	_leaving_seat=true
	stand_up()
	_leaving_seat=false
	if seat == null: return
	var col := $Collision as CollisionShape3D
	var target := _seat_return if _seat_return.is_finite() and _seat_return != Vector3.ZERO else Vector3.INF
	if not target.is_finite() and old != null:
		target = (old as Node3D).global_position - (old as Node3D).global_basis.z.normalized() * 1.0
	if not target.is_finite(): target = global_position
	_finish_couch_rest()
	seat = null
	if old != null and (old.get_meta("occupant") if old.has_meta("occupant") else null) == self: old.remove_meta("occupant")
	global_position = target + Vector3.UP * 0.1
	col.disabled = false
	velocity = Vector3.ZERO

var _leaving_seat:=false

func stand_up() -> void:
	var old: Variant = seat
	if not is_instance_valid(old): old = null
	var col := $Collision as CollisionShape3D
	var capsule := col.shape as CapsuleShape3D
	if not _leaving_seat and SEAT_EXIT.part(old,false):return
	var exit := SEAT_EXIT.find_exit(self, old, _seat_return, _stand_capsule_height, capsule.radius)
	if not exit.is_finite(): return
	_finish_couch_rest()
	seat = null
	if is_instance_valid(old) and (old.get_meta("occupant") if old.has_meta("occupant") else null) == self: old.remove_meta("occupant")
	global_position = exit
	col.disabled = false
	velocity = Vector3.ZERO

## Desktop human mouse look turns the rig and pitches the camera on the physics tick, not in
## _unhandled_input: a turn outside the tick moved the interpolated Camera3D from outside
## physics ("Interpolated Camera3D triggered from outside physics process", tens of thousands of
## times a session) and showed each turn by the interpolation fraction, so the per-frame turn was
## uneven above 60 FPS. On the tick the turn is interpolated evenly like his walking. false
## restores the old immediate turn. AnonPony (top-level, non-interpolated camera placed by
## place_view) and seated VR still turn at once.
const LOOK_ON_TICK := false  # lead 2026-11-08: +1 tick mouse latency is Anon's call (frame-ahead rule); warning stays until then
# var _look_pending := Vector2.ZERO  -- native property (DesktopPlayerNative)
## A text field (the chat box, the debug console, a mod's talk line) has the keyboard: polled
## keys are letters being typed, not hotkeys (player board #44/#45, GitHub PR #17: "q" or, on
## AZERTY, "a" stood Anon up from a bed; Space reached the knockdown). Set once per tick.
# var _typing := false  -- native property (DesktopPlayerNative)

func _apply_look() -> void:
	if _look_pending == Vector2.ZERO: return
	var turn := _look_pending
	_look_pending = Vector2.ZERO
	rotate_y(turn.x)
	_pitch = clampf(_pitch + turn.y, -1.5, 1.5)
	if form_driver == null and not headset_view: camera.rotation.x = _pitch

## True while a LineEdit or TextEdit has GUI focus.
func typing() -> bool:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	return focus is LineEdit or focus is TextEdit

const MOTION_PROFILE := preload("res://world/performance/cpu_profile.gd")

func _on_passenger_mount()->bool:
	if not has_meta("passenger_mount"):return false
	var link:Variant=get_meta("passenger_mount")
	if not link is WeakRef:return false
	var carrier:Node=link.get_ref()
	return is_instance_valid(carrier) and carrier.is_inside_tree() and carrier.has_meta("player_rider") and carrier.get_meta("player_rider")==self


func _physics_process(delta: float) -> void:
	var started := Time.get_ticks_usec() if MOTION_PROFILE.enabled else 0
	# Shared state survives an in-place native/script handoff (meal effects or a mod).
	# No buffered input crosses an ownership change.
	if _jump_left > 0.0 and (controls_locked or view_hold or flying or wing_flight.active or wing_flight.resume_pending \
			or knockdown.active or swimming.climbing or swimming.active or seat != null or form_driver != null or headset_view):
		_jump_left = 0.0
	if controls_locked and _on_passenger_mount():
		_apply_look()
		_typing=typing()
		auto_running=false
		velocity=Vector3.ZERO
		_was_debug_flying = false
		_was_gliding = false
		return
	if not headset_view and form_driver == null:
		# Never feed a multiplier-scaled survey velocity to gravity or ground braking.
		# A glider keeps its vertical momentum, including a fall after losing sandals.
		var gliding := wing_flight.active or wing_flight.resume_pending
		if (flying and not _was_debug_flying) or (gliding and not _was_gliding):
			_ground_step.reset()
		if not flying and not gliding and (_was_debug_flying or _was_gliding) and not knockdown.active and seat == null:
			var carry := Vector2(velocity.x, velocity.z).limit_length(maxf(walk_speed, sprint_speed))
			velocity = Vector3(carry.x, 0.0 if _was_debug_flying else velocity.y, carry.y)
		if flying and _bob_offset != 0.0:
			_relax_air_view(delta, 0.0)
			_set_eye_y(_eye_height + _bob_offset)
		_was_debug_flying = flying
		_was_gliding = gliding
	else:
		_was_debug_flying = false
		_was_gliding = false
	if _native_tick < 0: _native_tick = 1 if _native_tick_allowed() else 0
	# Keep the input policy in one place. Native locomotion resumes on standing.
	if _native_tick == 1 and meal_pace == 1.0 and not (is_instance_valid(seat) and seat.has_meta("couch")):
		native_physics_process(delta)
	else:
		_script_physics_process(delta)
	if started: MOTION_PROFILE.record("desktop_motion", started)


## The old tick (NATIVE_TICK = false, `--native-player=off`, or a subclass that overrides a helper).
func _script_physics_process(delta: float) -> void:
	_apply_look()
	_typing = typing()
	if not wing_flight.active and not wing_flight.resume_pending and wing_flight.charge < wing_flight.CAPACITY: wing_flight.recover(delta)
	var pony := is_instance_valid(form_driver)
	if knockdown.step(self,delta,not _typing and Input.is_action_just_pressed("move_jump")):
		auto_running = false
		if pony: _drive(delta, Vector2.ZERO, false, false)
		return
	if seat != null:
		auto_running = false
		if not is_instance_valid(seat):
			stand_up()
		else:
			if not is_instance_valid(_couch_rest): global_position = seat.global_position
			velocity = Vector3.ZERO
			var rest_pressed := not _typing and Input.is_key_pressed(KEY_CTRL)
			if rest_pressed and not _rest_held and not controls_locked: toggle_couch_sleep()
			_rest_held = rest_pressed
			var stick := Vector2.ZERO if _typing else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
			var lying: bool = bool(form_driver.is_lying()) if pony else (is_instance_valid(_couch_rest) and float(_couch_rest.amount) >= 0.99)
			# Lying down: WASD shifts you along the bed (W toward the foot) (dev 2026-09-29). Q gets you up
			# from any seat, bed or nap, always; Space never does, Ctrl lies down / sits up (dev 2026-10-22).
			if lying and not controls_locked and not pony: _couch_rest.shift(Vector2(stick.x, -stick.y), delta)
			var wants_up := not controls_locked and not lying and not BED_USE.mattress(seat) and not has_meta("couch_sleeping") and stick.length() > 0.5
			if has_meta("shared_nap_surface") and not controls_locked and stick.length() > .5: wants_up = true
			var sleep_pressed := Input.is_action_pressed("move_jump")
			if sleep_pressed and not _slept_hold and not controls_locked and not _typing:
				BED_USE.choose_time(self)
			_slept_hold = sleep_pressed
			# The picker consumes cancel. Never treat the same press as an exit.
			var q_pressed := not _typing and InputMap.has_action("stand_up") and Input.is_action_pressed("stand_up")
			# Q in the wake picker means "stay awake" (world/life/wake_picker.gd), not "get up".
			var force_up := q_pressed and not _q_held and not has_meta("sleep_picking") and not has_meta("shared_rest_sleeping")
			_q_held = q_pressed
			if force_up:
				force_stand_up()
				if pony: _drive(delta, Vector2.ZERO, false, false)
				return
			if not pony and not is_instance_valid(_couch_rest):
				_eye_height = lerpf(_eye_height, _seated_eye, minf(1.0, CROUCH_LERP * delta))
				_set_eye_y(_eye_height)
			if wants_up: stand_up()
			if pony: _drive(delta, Vector2.ZERO, false, false)
			return
	# A deep kiss holds him where he stands (pony_kisser.gd kiss_hold); looking still works.
	var input := Vector2.ZERO if controls_locked or _typing or has_meta("kiss_hold") or has_meta("lay_hold") else Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	input = _auto_run(input)
	_sprinting = _sprint_held()
	if pony:
		_pony_step(delta, input)
		return
	if wing_flight.resume_pending:
		if wing_sandals_equipped: velocity = wing_flight.resume(); _wing_air_time = 0.0
		else: wing_flight.resume_pending = false
	var dir := (transform.basis * Vector3(input.x, 0, input.y)).normalized()
	var sprinting := _sprinting
	swimming.sample(get_world_3d().direct_space_state, global_position, _eye_height, delta, not flying)
	if not flying and not controls_locked and swimming.bank_exit(self,global_position,_eye_height,dir,not _typing and Input.is_action_pressed("move_jump"),delta):
		return
	if flying or controls_locked: swimming.climbing = false

	if flying:
		_fly(input, sprinting)
		return
	if wing_flight.active:
		wing_flight.bank_input = wing_flight.bank_buttons(self)
		_wing_air_time += delta
		velocity = wing_flight.step(velocity, camera.global_basis, input,
			not controls_locked and not _typing and Input.is_action_pressed("move_jump"), sprinting,
			not controls_locked and not _typing and Input.is_key_pressed(KEY_CTRL), delta)
		var descent := velocity.y
		move_and_slide()
		if ((_wing_air_time > 0.6 or (not headset_view and wing_flight.landing)) and is_on_floor() and velocity.y <= 0.0) or swimming.active:
			wing_flight.finish()
		if not headset_view: crouching = false # Ctrl retracts wings. Headroom still gates standing.
		_update_crouch(delta)
		if not headset_view:
			_relax_air_view(delta, descent if not wing_flight.active and not swimming.active else 0.0)
		else:
			_bob_offset = 0.0
		_set_eye_y(_eye_height + _bob_offset)
		return

	# Ctrl crouches on foot and descends while flying, so one key covers the
	# "go down" intent in both modes.
	var wants_crouch := not swimming.active and not controls_locked and not _typing and Input.is_key_pressed(KEY_CTRL)
	crouching = wants_crouch or (not headset_view and crouching and _stand_blocked())

	var was_floor := is_on_floor()
	if swimming.active:
		velocity.y = swimming.vertical(velocity.y, global_position.y, _eye_height, not controls_locked and not _typing and Input.is_action_pressed("move_jump"), delta)
	elif not headset_view and _desktop_jump(delta, Input.is_action_just_pressed("move_jump"), was_floor):
		velocity.y = jump_velocity
	elif not was_floor:
		velocity.y -= _gravity * delta
	elif headset_view and not controls_locked and not _typing and Input.is_action_just_pressed("move_jump") and not crouching:
		velocity.y = jump_velocity

	var strolling := _walking() and not sprinting
	var speed := crouch_speed if crouching else (sprint_speed if sprinting else (stroll_speed if strolling else walk_speed))
	if companion_pace.enabled and not crouching and not strolling: speed = companion_pace.speed(self, delta)
	if not crouching and not companion_pace.enabled: speed *= meal_pace
	if swimming.active: speed = swimming.SPEED
	var desktop := not headset_view and not swimming.active and not controls_locked
	if desktop:
		velocity = _desktop_velocity(velocity, dir, speed, delta)
	elif dir != Vector3.ZERO:
		velocity.x = dir.x * speed + drunk_drift.x
		velocity.z = dir.z * speed + drunk_drift.z
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed * 4.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, speed * 4.0 * delta)
	var attempted := velocity
	var previous_y := global_position.y
	var stepped := false
	if swimming.active or controls_locked or dir == Vector3.ZERO: _ground_step.reset()
	elif desktop and is_on_wall() and was_floor and attempted.y <= 0.01: stepped = _desktop_wall_step(delta)
	else: stepped = _ground_step.move(self, delta)
	if not stepped: move_and_slide()
	if desktop and (stepped or was_floor != is_on_floor()):
		_desktop_floor_change(was_floor, attempted.y, previous_y, stepped)
	preload("res://player/pony_body_contact.gd").transfer(self, attempted, delta)

	_update_crouch(delta)
	if not headset_view and _clip_stride: _update_stride_bob(delta)
	else: _update_bob(delta, speed)
	_set_eye_y(_eye_height + _bob_offset)


var meal_pace := 1.0
var meal_wings := false
var sandals_worn := false

func set_meal_effects(pace:float, wings:bool) -> void:
	meal_pace=pace
	var ended:=meal_wings and not wings
	meal_wings=wings
	wing_sandals_equipped=sandals_worn or wings
	if ended and not sandals_worn and wing_flight.active:
		if is_instance_valid(form_driver) and form_driver.is_pegasus(): return
		wing_flight.landing=true

func set_wing_sandals_equipped(value: bool) -> void:
	sandals_worn=value
	wing_sandals_equipped = value or meal_wings
	if not wing_sandals_equipped and not is_instance_valid(form_driver): wing_flight.finish()

func toggle_wing_flight() -> bool:
	if controls_locked or flying or is_instance_valid(seat) or is_instance_valid(form_driver): return false
	if wing_flight.active: wing_flight.landing = true; return true
	if not wing_sandals_equipped or swimming.active or wing_flight.charge < 1.0: return false
	velocity = wing_flight.begin(velocity, -camera.global_basis.z)
	_wing_air_time = 0.0
	return wing_flight.active

func _fly(input: Vector2, sprinting: bool) -> void:
	var speed := fly_speed * fly_multiplier * (FLY_SHIFT_BOOST if sprinting else 1.0)
	var vertical := 0.0
	if not controls_locked and not _typing and Input.is_action_pressed("move_jump"):
		vertical += 1.0
	if not controls_locked and not _typing and Input.is_key_pressed(KEY_CTRL):
		vertical -= 1.0
	# Fly follows gaze so surveying a 1 km map does not need a separate
	# altitude control for every hill.
	var fwd := -camera.global_transform.basis.z * -input.y
	var right := camera.global_transform.basis.x * input.x
	velocity = (fwd + right).normalized() * speed + Vector3.UP * vertical * speed
	if noclip: global_position += velocity * get_physics_process_delta_time()
	else: move_and_slide()


## AnonPony on foot: the pony walks itself (player/pony_form.gd drive) and this rig follows it,
## so no ground movement, swimming, jump, crouch or bob here. Debug fly still flies the rig
## (the pony waits hidden). Exactly one drive() per tick, with no input while flying.
func _pony_step(delta: float, input: Vector2) -> void:
	var sprinting := _sprinting
	if flying:
		_fly(input, sprinting)
		_drive(delta, Vector2.ZERO, false, false)
		return
	var walking := _walking() and not sprinting
	var unheld := not controls_locked and not has_meta("kiss_hold")
	_drive(delta, input, unheld and sprinting, unheld and ((not _typing and Input.is_key_pressed(KEY_CTRL)) or walking))

## Alt+Tab is no tap on the walk key (Alt): the window takes the key away while it is down, which read
## as a short tap and left him walking (player issue #28).
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT: _walk_key_down = false

## Everything that can leave him slow, cleared at once (waking up, Get unstuck).
func clear_slow() -> void:
	companion_pace.stop()
	walk_toggled = false; _walk_key_down = false; sprint_toggled = false
	if not headset_view and not _stand_blocked(): crouching = false

## The walk key: a short tap flips walk_toggled; while held it walks either way.
func _walking() -> bool:
	var down := not controls_locked and not _typing and InputMap.has_action("move_walk") and Input.is_action_pressed("move_walk")
	var now := Time.get_ticks_msec() * .001
	if down and not _walk_key_down: _walk_key_since = now
	elif not down and _walk_key_down and now - _walk_key_since < WALK_TAP:
		walk_toggled = not walk_toggled
		# Walking ends a toggled sprint (as sprinting ends a toggled walk, below).
		if walk_toggled: sprint_toggled = false
	_walk_key_down = down
	# Sprinting ends a toggled walk.
	if not controls_locked and not _typing and Input.is_action_pressed("move_sprint"): walk_toggled = false
	return walk_toggled or down


## The sprint key, once per tick: held (default), or tapped on and off (controls/sprint_toggle).
func _sprint_held() -> bool:
	var down := not controls_locked and not _typing and Input.is_action_pressed("move_sprint")
	var tapped := down and not _sprint_key_down
	_sprint_key_down = down
	if not sprint_toggle: return down
	if tapped: sprint_toggled = not sprint_toggled
	return sprint_toggled and not controls_locked

## Auto-run: the auto_run key taps it on and off; while on he moves forward (strafing still steers),
## also while a text field has the keys. Forward or back by hand, a seat or knockdown
## (_physics_process), a kiss or anything taking the controls ends it.
func _auto_run(input: Vector2) -> Vector2:
	var down := not controls_locked and not _typing and InputMap.has_action("auto_run") and Input.is_action_pressed("auto_run")
	if down and not _auto_key_down: auto_running = not auto_running
	_auto_key_down = down
	if not auto_running: return input
	if controls_locked or has_meta("kiss_hold") or has_meta("lay_hold") \
			or (not _typing and (Input.is_action_pressed("move_forward") or Input.is_action_pressed("move_back"))):
		auto_running = false
		return input
	return Vector2(input.x, -1.0).limit_length(1.0)


func _drive(delta: float, move: Vector2, sprint: bool, slow: bool) -> void:
	if is_instance_valid(form_driver): form_driver.drive(delta, move, sprint, slow)


## The jump is a single edge, including the last 100 ms before touchdown. A held
## flap, a wake key and a press while typing never become a second jump.
func _desktop_jump(delta: float, pressed: bool, grounded: bool) -> bool:
	if controls_locked or _typing or crouching or view_hold or has_meta("kiss_hold") or has_meta("lay_hold"):
		_jump_left = 0.0
		return false
	_jump_left = 0.10 if pressed else maxf(0.0, _jump_left - delta)
	if _jump_left <= 0.000001 or not grounded: return false
	_jump_left = 0.0
	return not _stand_blocked()


## Consume only the difference to the target, in the horizontal plane. Equal
## braking distance on a diagonal, exact rest, no separate carried velocity on
## platforms. The small walk/run gap takes about as long as a fresh walk start.
func _desktop_velocity(current: Vector3, dir: Vector3, speed: float, delta: float) -> Vector3:
	var flat := Vector2(current.x, current.z)
	var target := Vector2.ZERO
	if dir != Vector3.ZERO:
		target = Vector2(dir.x * speed + drunk_drift.x, dir.z * speed + drunk_drift.z)
	var full := maxf(0.01, maxf(walk_speed, sprint_speed))
	# move_and_slide integrates the post-brake speed. Add one bounded tick
	# so a sprint release covers about 32 cm at high and low physics rates.
	var rate := full / (0.080 + minf(delta, 1.0 / 30.0))
	if target != Vector2.ZERO:
		var pace := flat.length()
		var wanted := target.length()
		if wanted < walk_speed - 0.001 and pace > wanted:
			# A tapped walk ends sprint on release. Give the new pace the
			# same three-tick response as pressing Shift at 60 Hz.
			rate = maxf(rate, (full - wanted) / 0.048)
		elif minf(pace, wanted) >= walk_speed - 0.001 and flat.dot(target) > 0.98 * pace * wanted:
			rate = maxf(full * 0.20, sprint_speed - walk_speed) / 0.048
		elif wanted >= pace or flat.dot(target) < 0.0:
			rate = maxf(full * 0.70, walk_speed) / 0.048
	var next := flat.move_toward(target, rate * delta)
	return Vector3(next.x, current.y, next.y)


## A translated short capsule sweeps exactly the volume added above its crown.
## Probe before a release and again at the moved position while growing. A
## settled standing body performs neither test. Feet stay at the same origin.
func _stand_blocked() -> bool:
	var col := $Collision as CollisionShape3D
	var capsule := col.shape as CapsuleShape3D
	var rise := _stand_capsule_height - capsule.height
	return not col.disabled and rise > 0.0005 and test_move(global_transform, Vector3.UP * rise)


## A ceiling can leave enough clearance for the actual curb but less than the
## helper's maximum 20 cm probe. Only retry after wall contact, using the same
## full-body sweeps, floor angle, margin and blocked-distance budget.
func _desktop_wall_step(delta: float) -> bool:
	if _ground_step.get_script() == GROUND_STEP and test_move(global_transform, Vector3.UP * GROUND_STEP.HEIGHT, _headroom):
		var available := _headroom.get_travel().y - 0.001
		if available <= 0.01:
			_ground_step.reset()
			return false
		return _ground_step.move(self, delta, minf(available, GROUND_STEP.HEIGHT))
	return _ground_step.move(self, delta)


func _landing_dip(vertical: float) -> float:
	return clampf((-vertical - 2.0) * 0.004, 0.0, 0.022)


## Downstairs, ask the engine to snap only on losing support. A missing or
## steep landing still falls, a deliberate jump always clears the step.
func _desktop_floor_change(was_floor: bool, vertical: float, previous_y: float, stepped: bool) -> void:
	if stepped: _stair_tick = Engine.get_physics_frames()
	if vertical > 0.01 or velocity.y > 0.01 or has_meta("_eq_platform_rider") or get_platform_velocity() != Vector3.ZERO: return
	if was_floor and not stepped and not is_on_floor() and floor_snap_length > 0.0 and floor_snap_length < GROUND_STEP.HEIGHT:
		var saved := floor_snap_length
		floor_snap_length = GROUND_STEP.HEIGHT
		apply_floor_snap()
		floor_snap_length = saved
	if not bob_enabled or view_hold or not is_on_floor(): return
	if was_floor:
		var rise := global_position.y - previous_y
		var clearance := maxf(0.0, _stand_capsule_height - _stand_eye - camera.near)
		_bob_offset = clampf(_bob_offset - 0.70 * rise, -0.11, 0.0 if crouching else minf(0.024, clearance))
	else:
		_bob_offset -= _landing_dip(vertical)


func _relax_air_view(delta: float, descent: float) -> void:
	_stride_depth = 0.0
	_stride_moving = false
	if not bob_enabled or view_hold:
		_bob_offset = 0.0
		return
	_bob_offset = _bob_offset * exp(-12.0 * delta) - _landing_dip(descent)
	if absf(_bob_offset) < 0.00001: _bob_offset = 0.0


## Eye height eases rather than snapping, and the collision capsule shrinks with
## it so crouching actually fits under things.
func _update_crouch(delta: float) -> void:
	var col := $Collision as CollisionShape3D
	var capsule := col.shape as CapsuleShape3D
	if not headset_view and not crouching and _stand_capsule_height - capsule.height > 0.0005 and _stand_blocked():
		crouching = true
	var ease := minf(1.0, CROUCH_LERP * delta) if headset_view else 1.0 - exp(-CROUCH_LERP * delta)
	var target := _stand_eye * (CROUCH_RATIO if crouching else 1.0)
	_eye_height = lerpf(_eye_height, target, ease)
	var target_h := _stand_capsule_height * (CROUCH_RATIO if crouching else 1.0)
	if not headset_view: target_h = maxf(capsule.radius * 2.0, target_h)
	var height := lerpf(capsule.height, target_h, ease)
	# Performance overhaul 2026-11-21: a settled capsule is not rewritten. Every height write
	# rebuilds the physics shape and every position write re-sends the shape's transform, 60 times
	# a second while standing still. Under 0.01 mm from the eased value nothing is written.
	# Rollback: CAPSULE_SETTLED_SKIP = false.
	if CAPSULE_SETTLED_SKIP and absf(height - capsule.height) < 0.00001 and absf(col.position.y - capsule.height * 0.5) < 0.00001: return
	capsule.height = height
	col.position.y = capsule.height * 0.5

const CAPSULE_SETTLED_SKIP := true


## AnonBody publishes the completed IK targets after evaluating the actual
## blended clip. The next physics tick owns the eye. No render-frame camera
## writes, listener travel clock or dependence on the sound output device.
func _accept_anon_stride(phase: float, moving: bool, strike: bool) -> void:
	_clip_stride = true
	_stride_sample = Engine.get_physics_frames()
	_stride_moving = moving
	_stride_strike = strike
	_stride_phase = phase


func _update_stride_bob(delta: float) -> void:
	if not bob_enabled or view_hold:
		_bob_offset = 0.0
		_stride_depth = 0.0
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	var settle := _bob_offset - _stride_depth
	if _stride_moving and Engine.get_physics_frames() - _stride_sample <= 2 and is_on_floor() \
			and not swimming.active and speed > 0.1 and not controls_locked:
		_bob_phase = TAU * _stride_phase + PI * 0.5
		var run := clampf((speed - walk_speed) / maxf(0.01, sprint_speed - walk_speed), 0.0, 1.0)
		var amp := bob_amplitude * 0.28 * lerpf(1.0, bob_sprint_scale, run)
		amp *= minf(1.0, speed / maxf(0.01, stroll_speed)) * (0.5 if crouching else 1.0)
		var wave := sin(_bob_phase)
		_stride_depth = -amp * (1.0 if _stride_strike else minf(0.975, wave * wave))
		_stride_strike = false
	else:
		settle = _bob_offset
		_stride_depth = 0.0
	_bob_offset = settle * exp(-12.0 * delta) + _stride_depth
	if absf(_bob_offset) < 0.00001: _bob_offset = 0.0


## Step and landing offsets settle through this same vertical channel. Actual
## pace drives the amplitude, so tapping Shift against a wall has no camera kick.
func _update_bob(delta: float, _speed: float) -> void:
	if not bob_enabled or view_hold:
		_bob_offset = 0.0
		return

	var ground_speed := Vector2(velocity.x, velocity.z).length()
	var target := 0.0
	if is_on_floor() and not swimming.active and ground_speed > 0.1:
		_bob_phase += delta * bob_frequency * ground_speed
		var run := clampf((ground_speed - walk_speed) / maxf(0.01, sprint_speed - walk_speed), 0.0, 1.0)
		var amp := bob_amplitude * 0.38 * lerpf(1.0, bob_sprint_scale, run)
		amp *= minf(1.0, ground_speed / maxf(0.01, stroll_speed))
		target = -absf(sin(_bob_phase)) * amp * (0.5 if crouching else 1.0)
	_bob_offset = lerpf(_bob_offset, target, 1.0 - exp(-12.0 * delta))
	if target == 0.0 and absf(_bob_offset) < 0.00001: _bob_offset = 0.0


# ------------------------------------------------------------------ form driver (AnonPony)
## Pony mode on: the desktop camera leaves the rig (top level, not interpolated) and is placed
## only through place_view; no bob. Seated keeps its anchor, now placed by the driver too.
func set_form_driver(driver: Node) -> void:
	_apply_look() # a human turn still waiting for its tick lands before the camera changes hands
	form_driver = driver
	_bob_offset = 0.0
	_stride_depth = 0.0
	_stride_moving = false
	crouching = false
	_apply_settings()
	if driver == null:
		if not headset_view:
			camera.top_level = false
			camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT
			camera.transform = Transform3D(Basis.from_euler(Vector3(_pitch, 0.0, 0.0)), Vector3(0.0, _eye_height, 0.0))
			camera.reset_physics_interpolation()
		return
	if not headset_view:
		camera.top_level = true
		camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	place_view(global_position + Vector3.UP * eye_height())


## Resizes the rig capsule (AnonPony: pony-sized), keeping doors' and seat exits' checks honest.
func set_body_capsule(radius: float, height: float) -> void:
	var col := $Collision as CollisionShape3D
	# Duplicated so the .tscn's shared sub-resource is not mutated in place.
	var capsule := (col.shape as CapsuleShape3D).duplicate() as CapsuleShape3D
	capsule.radius = maxf(0.05, radius)
	capsule.height = maxf(capsule.radius * 2.0, height)
	col.shape = capsule
	col.position.y = capsule.height * 0.5
	_stand_capsule_height = capsule.height


## Standing eye above the feet: the pony's when there is one, else the rig's.
func eye_height() -> float:
	if is_instance_valid(form_driver) and form_driver.has_method("eye_height"): return float(form_driver.eye_height())
	return _stand_eye


## The form driver's eye placement. Desktop: the whole camera transform, yaw from the rig and
## pitch from the mouse. Seated: the anchor at the eye with the rig's yaw; the headset adds the
## head pose on top of the origin.
func place_view(eye_world: Vector3) -> void:
	if view_hold or not eye_world.is_finite(): return
	if not headset_view:
		camera.global_transform = Transform3D(Basis.from_euler(Vector3(_pitch, rotation.y, 0.0)), eye_world)
	elif view_anchor != null and view_origin != null:
		view_anchor.global_transform = Transform3D(Basis(Vector3.UP, rotation.y), eye_world)
		view_origin.position = Vector3.ZERO


func view_is_held() -> bool:
	return view_hold or knockdown.active


## The body that really moves on foot: the pony, else this rig (pocket walls, story placement).
func motion_body() -> CharacterBody3D:
	if is_instance_valid(form_driver):
		var avatar: Variant = form_driver.get("avatar")
		if is_instance_valid(avatar) and avatar is CharacterBody3D: return avatar as CharacterBody3D
	return self


## Seated: the tracked head becomes the origin (facing kept level), so the origin's height is
## the eye height. 0.5 s after start, on Home, and when the runtime recentres.
func recenter_view() -> void:
	if not headset_view or not is_inside_tree(): return
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, false)


# ------------------------------------------------------------------ seated VR view
## Human seated: the anchor carries only the interpolation offset, so the origin sits on the
## interpolated body and a rig moved by other code carries the view at once. AnonPony: the form
## driver places the anchor (place_view) before this runs.
func _process(_delta: float) -> void:
	if _fly_label != null and _fly_label.visible:
		_fly_label_left -= _delta
		if _fly_label_left <= 0.0: _fly_label.visible = false
	_sanitize_head()
	if not is_instance_valid(form_driver) and view_anchor != null:
		view_anchor.transform = Transform3D(Basis.IDENTITY, global_transform.affine_inverse() * get_global_transform_interpolated().origin)


## The runtime can hand Godot a non-finite head pose for a moment (player/xr_grounded_body.gd):
## hold the last finite one, before anything reads the camera.
var _last_head := Transform3D.IDENTITY
var _has_head := false
var _rejected_heads := 0

func _sanitize_head() -> void:
	if camera == null: return
	if camera.transform.is_finite():
		_last_head = camera.transform
		_has_head = true
	elif _has_head:
		camera.transform = _last_head
		_rejected_heads += 1
		if _rejected_heads <= 5 or _rejected_heads % 500 == 0:
			print("[seated] non-finite head pose held at last good value (%d rejected)" % _rejected_heads)


## Connected after XRCamera3D's own handler, so a bad pose is undone on the same emission.
func _watch_head() -> void:
	var tracker := XRServer.get_tracker("head")
	if tracker == null or not tracker.has_signal("pose_changed"): return
	if not tracker.is_connected("pose_changed", _on_head_pose): tracker.connect("pose_changed", _on_head_pose)


func _on_tracker_added(_tracker_name: StringName, _type: int) -> void:
	_watch_head()


func _on_head_pose(_pose: XRPose) -> void:
	_sanitize_head()
