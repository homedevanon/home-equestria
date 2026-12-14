extends Node
## =====================================================================
##  Pony Dances - rev 10 "Caramelldansen & MP3-Song-Ordner"
##
##    1  Waltz            3/4   84 BPM   steht am Boden, wiegt sich leicht
##    2  Caramelldansen   4/4  140 BPM   auf Hinterbeinen, Hufe hinter den Ohren, Hueftschwung
##    3  Bounce           4/4  126 BPM   huepft im Takt
##    4  Shake            4/4  126 BPM   Ruecken zu Anon, Schwanz hoch
##
##  MUSIK: pro Tanz wird zufaellig ein MP3 aus mods/Dance/Songs/<Tanz>
##  abgespielt (Waltz, Caramelldansen, Happy bounce, Twerk). Der Tanz
##  dauert genau so lange wie der Song. Keine generierte Musik mehr.
##
##  BEDIENUNG DESKTOP (funktioniert auch parallel in VR)
##    Y kurz tippen        = letzten Tanz starten / stoppen
##    Y halten             = Menue
##    Y halten + 1/2/3/4   = Tanz waehlen   (7/8/9/0 als Ersatz)
##
##  BEDIENUNG VR (konfliktfrei ohne Grip!)
##    Beide Trigger (L+R) kurz tippen = letzten Tanz starten / stoppen
##    Beide Trigger (L+R) halten      = Menue, Stick links/rechts waehlt
##    Menue offen + A/X (oder Trigger nach Wahl loslassen) = Tanz starten
##    Waehrend des Tanzes             = Stick links/rechts wechselt live
## =====================================================================

const DESKTOP_PLAYER := preload("res://player/desktop_player.gd")
const XR_PLAYER := preload("res://player/xr_grounded_body.gd")

# ------------------------------------------------------------------ Taenze
const ORDER: Array[String] = ["waltz", "caramel", "bounce", "shake"]

const STYLES := {
	"waltz": {
		"name": "Waltz", "min_rank": 3, "face_player": true, "use_grip": false,
		"bpm": 84.0, "beats": 3.0,
		"dist": 0.80, "lean": 0.10, "lean_at": 0.03, "lift": 0.20, "servo": 1.0,
		"head_gap": 0.32, "head_drop": -0.03,
		"sh_side": 0.18, "sh_fwd": 0.03, "sh_drop": -0.40,
		"sway_per_bar": 1.0, "rise_per_bar": 1.0, "rise_abs": 0.0,
		"roll_deg": 3.5, "pitch_deg": 1.2, "nod_deg": 0.0, "yaw_deg": 3.5,
		"lat": 0.040, "fwd": 0.015, "rise": 0.010, "drift_share": 0.22,
		"tail_lift": 0.0,
	},
	"caramel": {
		"name": "Caramelldansen", "min_rank": 3, "face_player": true, "use_grip": true,
		"bpm": 140.0, "beats": 4.0,
		"dist": 0.55, "lean": -1.15, "lean_at": 0.0, "lift": 0.18, "servo": 1.0,
		"head_gap": 0.28, "head_drop": -0.05,
		"sh_side": 0.0, "sh_fwd": 0.0, "sh_drop": 0.0,
		"grip_head": 1.0,
		"sway_per_bar": 2.0, "rise_per_bar": 4.0, "rise_abs": 1.0,
		"roll_deg": 9.0, "pitch_deg": 0.8, "nod_deg": 2.5, "yaw_deg": 3.0,
		"lat": 0.030, "fwd": 0.010, "rise": 0.045, "drift_share": 0.10,
		"tail_lift": 0.0,
	},
	"bounce": {
		"name": "Bounce", "min_rank": 1, "face_player": true, "use_grip": false,
		"bpm": 126.0, "beats": 4.0,
		"dist": 0.86, "lean": 0.06, "lean_at": 0.0, "lift": 0.28, "servo": 1.0,
		"head_gap": 0.34, "head_drop": -0.05,
		"sh_side": 0.17, "sh_fwd": 0.03, "sh_drop": -0.36,
		"sway_per_bar": 1.0, "rise_per_bar": 4.0, "rise_abs": 1.0,
		"roll_deg": 2.5, "pitch_deg": 1.0, "nod_deg": 2.2, "yaw_deg": 2.0,
		"lat": 0.030, "fwd": 0.010, "rise": 0.050, "drift_share": 0.15,
		"tail_lift": 0.0,
	},
	"shake": {
		"name": "Shake", "min_rank": 1, "face_player": false, "use_grip": false,
		"bpm": 126.0, "beats": 4.0,
		"dist": 0.86, "lean": 0.06, "lean_at": 0.0, "lift": 0.11, "servo": 1.0,
		"head_gap": 0.34, "head_drop": -0.18,
		"sh_side": 0.17, "sh_fwd": 0.03, "sh_drop": -0.36,
		"sway_per_bar": 1.0, "rise_per_bar": 4.0, "rise_abs": 1.0,
		"roll_deg": 2.5, "pitch_deg": 1.0, "nod_deg": 2.2, "yaw_deg": 2.0,
		"lat": 0.030, "fwd": 0.010, "rise": 0.050, "drift_share": 0.15,
		"tail_lift": 1.0,
	},
}

const NUM_KEYS: Array[String] = ["bpm", "beats", "dist", "lean", "lean_at", "lift", "servo",
	"head_gap", "head_drop", "sh_side", "sh_fwd", "sh_drop", "grip_head",
	"sway_per_bar", "rise_per_bar", "rise_abs", "roll_deg", "pitch_deg",
	"nod_deg", "yaw_deg", "lat", "fwd", "rise", "drift_share", "tail_lift"]

const STAGE_RANK := {"acquaintance": 0, "friend": 1, "good_friend": 2, "close_friend": 2,
	"best_friend": 3, "dating": 3, "marefriend": 3, "engaged": 4, "married": 5}
const MIN_ROMANCE_SCORE := 85

const NUMBER_KEYS := {
	KEY_1: "waltz", KEY_2: "caramel", KEY_3: "bounce", KEY_4: "shake",
	KEY_7: "waltz", KEY_8: "caramel", KEY_9: "bounce", KEY_0: "shake",
}

# ------------------------------------------------------------- Schwanz hoch
const TAIL_BONES: Array[String] = ["pony_tail_01", "pony_tail_02", "pony_tail_03",
	"pony_tail_04", "pony_tail_05", "pony_tail_1", "tail_01", "tail"]
const TAIL_LIFT_DEG := 160.0

# ------------------------------------------------------------ Hueftknochen
const HIP_BONES: Array[String] = ["Hips", "pony_spine1", "pony_spine2", "pony_torso"]

# ------------------------------------------------------------------ Grund
const RANGE := 3.0
const FALLBACK_DANCE_SECS := 150.0

# ------------------------------------------------------------- Song-Ordner
const SONG_ROOTS: Array[String] = [
	"res://mods/dance_mod/Songs",
	"res://mods/waltz_three/Songs",
	"res://mods/Dance/Songs",
	"mods/Dance/Songs",
	"mods/waltz_three/Songs",
]
const SONG_FOLDERS := {
	"waltz": "Waltz",
	"caramel": "Caramelldansen",
	"bounce": "Happy bounce",
	"shake": "Twerk",
}

# ------------------------------------------------------------------ Takt
const DRIFT_SECONDS := 23.0
const TURN_SECONDS := 0.0
const SWAY_YAW_DEG_VR := 0.0
const REDUCED_MOTION_SHARE := 0.3

# --------------------------------------------------------------- Haltung
const HIP_FALLBACK := 0.60
const LEAN_BLEND_SECONDS := 1.7

# -------------------------------------------------------- Hoehen-Servo
const TRIM_SECONDS := 0.9
const TRIM_STEP := 0.005
const TRIM_X := 0.14
const TRIM_Y_LO := -0.10
const TRIM_Z := 0.12

# ----------------------------------------------------------- Vorderbeine
const GRIP_AFTER := 1.2
const GRIP_REBEGIN_SECONDS := 1.5
const GRIP_HEAD_UP := 0.12
const GRIP_HEAD_BACK := 0.05
const GRIP_HEAD_SIDE := 0.10

# ------------------------------------------------------------- Rahmen
const MIN_CLOSE_DIST := 0.45
const WALL_HALF := 0.34
const ROOM_CHECK_SECONDS := 0.25
const LOST_DISTANCE := 3.0

# ------------------------------------------------------------- Eingabe
const HOLD_SECONDS := 0.30
const STYLE_BLEND_SECONDS := 0.9
const STICK_DEAD := 0.30
const STICK_STEP := 0.65
const HAPTIC := true
const TRIGGER_ON := 0.65
const GRIP_BLOCK := 0.25

# =====================================================================
#  Zustand
# =====================================================================
var _pony: CharacterBody3D
var _exec: Node
var _player: CharacterBody3D
var _anon: Node3D
var _cam: Camera3D

var _dancing := false
var _t := 0.0
var _phase := 0.0

var _style_id := "waltz"
var _style_now: Dictionary = {}
var _armed_index := 0

var _saved_piv := Transform3D.IDENTITY
var _trim := Vector3.ZERO
var _gripping := false
var _grip_serial := 0.0
var _lean_now := 0.0
var _hip_now := HIP_FALLBACK
var _hip_src := "-"

var _motion := 1.0
var _face := Vector3.FORWARD
var _side := Vector3.RIGHT
var _base_yaw := 0.0

var _room_dist := 1.0
var _room_at := -100.0

var _locked_by_us := false
var _lock_was := false
var _saved_mask := 1
var _saved_layer := 0
var _saved_floor_layers := 0

var _hold := 0.0
var _armed := false
var _consumed := false
var _menu_cycled := false
var _ax_down := false
var _stick_latched := false

var _music: AudioStreamPlayer
var _stream_cache: Dictionary = {}
var _dance_secs := FALLBACK_DANCE_SECS
var _controllers: Array[Node3D] = []
var _scan_at := -100.0
var _last_player_text := ""
var _warned_rel := false
var _tail_warned := false

var _hint_layer: CanvasLayer
var _hint_label: Label
var _hint3d: Label3D
var _toast_left := 0.0
var _toast_text := ""

var _tail_amt := 0.0
var _tail_sk: Skeleton3D = null
var _tail_bone := -1
var _tail_rivals: Array = []
var _tail_rival_influence: Dictionary = {}

# =====================================================================
#  Schweif: direkte Ketten-Steuerung (kein SkeletonModifier noetig)
# =====================================================================

# =====================================================================
#  Aufbau
# =====================================================================
func _ready() -> void:
	name = "WaltzDance"
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 91
	process_priority = 100
	_music = AudioStreamPlayer.new()
	_music.bus = &"Music" if AudioServer.get_bus_index("Music") >= 0 else &"Master"
	add_child(_music)
	_music.finished.connect(_on_music_finished)
	_motion = REDUCED_MOTION_SHARE if _reduced_motion() else 1.0
	_style_now = _style_values(_style_id)
	_armed_index = maxi(0, ORDER.find(_style_id))


func _exit_tree() -> void:
	_stop(false)
	if is_instance_valid(_player):
		_release_lock()


func _reduced_motion() -> bool:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_method("get_value"):
		return bool(s.call("get_value", "access/reduced_motion"))
	return false


func _xr() -> bool:
	var vp := get_viewport()
	return vp != null and vp.use_xr


func _main_skeleton() -> Skeleton3D:
	if not is_instance_valid(_pony):
		return null
	var v: Variant = _pony.get("skeleton")
	if v is Skeleton3D and is_instance_valid(v):
		return v as Skeleton3D
	for n: Node in _pony.find_children("*", "Skeleton3D", true, false):
		if n is Skeleton3D and is_instance_valid(n):
			return n as Skeleton3D
	return null


func _body_scale() -> float:
	if is_instance_valid(_pony):
		var v: Variant = _pony.get("body_scale")
		if v is float or v is int:
			var f := float(v)
			if f > 0.05 and f < 4.0:
				return f
	return 1.0


func _hip_measure() -> float:
	var sk := _main_skeleton()
	if sk != null:
		for nm in HIP_BONES:
			var i := sk.find_bone(str(nm))
			if i >= 0:
				_hip_src = str(nm)
				return maxf(0.10, sk.get_bone_global_rest(i).origin.y)
	_hip_src = "fallback"
	return HIP_FALLBACK * _body_scale()


func _style_values(id: String) -> Dictionary:
	var row: Dictionary = STYLES.get(id, {})
	var out := {}
	for k in NUM_KEYS:
		var v: Variant = row.get(k, 0.0)
		out[k] = float(v) if (v is float or v is int) else 0.0
	return out


func _style_name(id: String) -> String:
	var row: Dictionary = STYLES.get(id, {})
	return str(row.get("name", id))


func _face_me(id: String) -> bool:
	var row: Dictionary = STYLES.get(id, {})
	return bool(row.get("face_player", true))


func _use_grip(id: String) -> bool:
	var row: Dictionary = STYLES.get(id, {})
	return bool(row.get("use_grip", false))


func _set_style(id: String) -> void:
	if not STYLES.has(id):
		return
	var changed := (_style_id != id)
	_style_id = id
	var i := ORDER.find(id)
	if i >= 0:
		_armed_index = i
	if _dancing and changed:
		_play_style_music(id)


func _blend_style(delta: float) -> void:
	var target := _style_values(_style_id)
	var a := clampf(delta / STYLE_BLEND_SECONDS, 0.0, 1.0)
	for k in NUM_KEYS:
		var cur: float = float(_style_now.get(k, 0.0))
		_style_now[k] = lerpf(cur, float(target[k]), a)


# =====================================================================
#  Blickrichtung des Paares einfrieren
# =====================================================================
func _capture_frame() -> void:
	_face = Vector3.FORWARD
	_side = Vector3.RIGHT
	_base_yaw = 0.0
	if not is_instance_valid(_player):
		return
	var pf := _flat_forward(_player.global_basis)
	var pr := pf.cross(Vector3.UP)
	if pr.length_squared() > 0.5:
		pr = pr.normalized()
	else:
		pr = Vector3.RIGHT
	_face = pf
	_side = pr
	_base_yaw = atan2(-pf.x, -pf.z)


# =====================================================================
#  Hauptschleife
# =====================================================================
func _physics_process(delta: float) -> void:
	_refs()
	_tick_toast(delta)
	_check_input(delta)

	if not _dancing:
		_release_lock()
		return
	if not is_instance_valid(_pony) or not is_instance_valid(_player):
		_stop(false)
		return

	_t += delta
	if _t >= _dance_secs + 2.0:
		_stop(true)
		return
	if _player.global_position.distance_to(_pony.global_position) > LOST_DISTANCE:
		_stop(true)
		return

	_check_stop_commands()
	if not _dancing:
		return

	_hip_now = _hip_measure()
	_blend_style(delta)
	_advance_phase(delta)
	_sway_player()
	_pose(delta)
	_grip_tick()
	_aim_head()
	_prompt()
	_tail_apply_direct()


func _process(_delta: float) -> void:
	if _dancing:
		_tail_apply_direct()


func _advance_phase(delta: float) -> void:
	var bpm: float = maxf(20.0, float(_style_now.get("bpm", 84.0)))
	var beats: float = maxf(1.0, float(_style_now.get("beats", 3.0)))
	var bar_len := beats * 60.0 / bpm
	_phase = fmod(_phase + delta / bar_len, 1.0)


func _aim_head() -> void:
	if not is_instance_valid(_pony):
		return
	if _face_me(_style_id):
		return
	if _pony.has_method("set_conversation_target"):
		_pony.call("set_conversation_target", null, false)
	if _pony.has_method("set_action_gaze"):
		_pony.call("set_action_gaze", null)


# =====================================================================
#  Referenzen
# =====================================================================
func _refs() -> void:
	if not is_instance_valid(_anon):
		_anon = get_tree().root.find_child("AnonBody", true, false) as Node3D

	if not is_instance_valid(_player):
		if is_instance_valid(_anon) and is_instance_valid(_anon.get_parent()):
			var pb: Variant = _anon.get_parent().get("player_body")
			if pb is CharacterBody3D:
				_player = pb as CharacterBody3D
		if not is_instance_valid(_player) and is_instance_valid(_anon):
			var sc := get_tree().current_scene
			var inv: Variant = sc.get("inventory") if is_instance_valid(sc) else null
			if inv is Node:
				var body: Variant = (inv as Node).get("player_body")
				if body is CharacterBody3D:
					_player = body as CharacterBody3D
			if not is_instance_valid(_player):
				var n: Node = _anon.get_parent()
				while n != null and not (n is CharacterBody3D):
					n = n.get_parent()
				if n is CharacterBody3D:
					_player = n as CharacterBody3D
		if not is_instance_valid(_player):
			for node in get_tree().root.find_children("*", "CharacterBody3D", true, false):
				var scr: Variant = node.get_script()
				if scr == DESKTOP_PLAYER or scr == XR_PLAYER:
					_player = node as CharacterBody3D
					break

	if not is_instance_valid(_cam):
		_cam = _find_camera()
		if _cam != null and _xr():
			_ensure_hint3d()

	if _controllers.is_empty():
		var now := Time.get_ticks_msec() / 1000.0
		if now - _scan_at > 2.0:
			_scan_at = now
			for n: Node in get_tree().root.find_children("*", "XRController3D", true, false):
				if n is Node3D:
					_controllers.append(n as Node3D)

	if is_instance_valid(_pony) and not is_instance_valid(_exec):
		var sc2 := get_tree().current_scene
		var dir: Node = sc2.get("director") if is_instance_valid(sc2) else null
		if dir == null:
			dir = get_tree().get_first_node_in_group("conversation_director")
		if dir != null:
			var acts: Variant = dir.get("actions")
			if acts is Node and (acts as Node).get("executors") != null:
				_exec = ((acts as Node).get("executors") as Dictionary).get(_pid())


func _find_camera() -> Camera3D:
	if is_instance_valid(_anon):
		var c: Variant = _anon.get("_camera")
		if c is Camera3D and is_instance_valid(c):
			return c as Camera3D
	if is_instance_valid(_player):
		for n: Node in _player.find_children("*", "Camera3D", true, false):
			if n is Camera3D and (n as Camera3D).is_current():
				return n as Camera3D
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		return vp.get_camera_3d()
	return null


func _eye_point() -> Vector3:
	if is_instance_valid(_cam):
		return _cam.global_position
	if is_instance_valid(_player):
		return _player.global_position + Vector3.UP * 1.6
	return Vector3.INF


func _flat_forward(basis: Basis) -> Vector3:
	var f := -basis.z
	f.y = 0.0
	if f.length_squared() < 0.0001:
		return Vector3.FORWARD
	return f.normalized()


func _pid() -> String:
	return _id_of(_pony)


func _id_of(p: Node) -> String:
	if is_instance_valid(p) and p.get("identity") != null and p.identity.get("id") != null:
		return str(p.identity.id)
	return ""


# =====================================================================
#  Eingabe (Desktop: Y | VR: Beide Trigger L+R ohne Grip)
# =====================================================================
func _check_input(delta: float) -> void:
	var xr := _xr()
	var key_y := Input.is_key_pressed(KEY_Y)
	var vr_chord := _vr_dance_chord() if xr else false
	var held := key_y or vr_chord
	var ax := _vr_ax() if xr else false
	var sx := _vr_stick_x() if xr else 0.0

	if held:
		_hold += delta
		if not _armed and not _consumed and _hold >= HOLD_SECONDS:
			_armed = true
			_menu_cycled = false
			_haptic(0.04)
			_refresh_hint()
		if _armed:
			_cycle_by_stick(sx)
		if xr and ax and not _ax_down and not _consumed:
			_ax_down = true
			_pick(ORDER[clampi(_armed_index, 0, ORDER.size() - 1)])
		if xr and not ax:
			_ax_down = false
	else:
		if _hold > 0.0 and not _consumed:
			if not _armed:
				_toggle()
			elif _menu_cycled:
				_pick(ORDER[clampi(_armed_index, 0, ORDER.size() - 1)])
		_hold = 0.0
		_ax_down = false
		_consumed = false
		_menu_cycled = false
		if _armed:
			_armed = false
			_refresh_hint()

	if _dancing and xr and not _armed:
		_cycle_by_stick(sx, true)


func _input(event: InputEvent) -> void:
	if not _armed:
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var code := k.physical_keycode if k.physical_keycode != 0 else k.keycode
	if not NUMBER_KEYS.has(code):
		return
	_pick(str(NUMBER_KEYS[code]))
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _pick(id: String) -> void:
	_consumed = true
	_armed = false
	_menu_cycled = false
	_refresh_hint()
	if not _rank_ok(id):
		_toast("%s - not close enough yet." % _style_name(id), 3.0)
		return
	if _dancing:
		_set_style(id)
		_toast(_style_name(id), 2.5)
		return
	_set_style(id)
	_toggle()


func _cycle_by_stick(sx: float, live := false) -> void:
	if absf(sx) > STICK_STEP:
		if _stick_latched:
			return
		_stick_latched = true
		var dir := 1 if sx > 0.0 else -1
		var before := _armed_index
		_armed_index = wrapi(_armed_index + dir, 0, ORDER.size())
		var id: String = ORDER[_armed_index]
		if live and _dancing:
			if _rank_ok(id):
				_set_style(id)
				_toast(_style_name(id), 2.0)
				_haptic()
			else:
				_armed_index = before
		else:
			_menu_cycled = true
			_haptic()
			_refresh_hint()
	elif absf(sx) < STICK_DEAD:
		_stick_latched = false


func _vr_dance_chord() -> bool:
	var left_c := _hand_controller("left")
	var right_c := _hand_controller("right")
	if left_c == null or right_c == null:
		return false
	if left_c.get_float("grip") > GRIP_BLOCK or right_c.get_float("grip") > GRIP_BLOCK:
		return false
	var lt := left_c.get_float("trigger") > TRIGGER_ON or left_c.is_button_pressed("trigger_click")
	var rt := right_c.get_float("trigger") > TRIGGER_ON or right_c.is_button_pressed("trigger_click")
	return lt and rt


func _hand_controller(side: String) -> XRController3D:
	if is_instance_valid(_anon):
		var field := "_left_hand" if side == "left" else "_right_hand"
		var h: Variant = _anon.get(field)
		if h is XRController3D and is_instance_valid(h):
			return h as XRController3D
	for c in _controllers:
		if not (is_instance_valid(c) and c is XRController3D):
			continue
		var ctrl := c as XRController3D
		var nm := ctrl.name.to_lower()
		var tr := str(ctrl.tracker).to_lower()
		if side in nm or side in tr:
			return ctrl
	return null


func _vr_ax() -> bool:
	if is_instance_valid(_anon):
		for s in ["_left_hand", "_right_hand"]:
			var h: Variant = _anon.get(s)
			if h is XRController3D and is_instance_valid(h):
				if (h as XRController3D).is_button_pressed("ax_button"):
					return true
	for c in _controllers:
		if is_instance_valid(c) and c is XRController3D:
			if (c as XRController3D).is_button_pressed("ax_button"):
				return true
	return false


func _vr_stick_x() -> float:
	var best := 0.0
	best = maxf(best, _stick_of(_anon, "_left_hand"))
	best = maxf(best, _stick_of(_anon, "_right_hand"))
	for c in _controllers:
		if is_instance_valid(c) and c is XRController3D:
			var v: Vector2 = (c as XRController3D).get_vector2("primary")
			if absf(v.x) > absf(best):
				best = v.x
	return best


func _stick_of(owner: Node, field: String) -> float:
	if not is_instance_valid(owner):
		return 0.0
	var h: Variant = owner.get(field)
	if h is XRController3D and is_instance_valid(h):
		var v: Vector2 = (h as XRController3D).get_vector2("primary")
		return v.x
	return 0.0


func _haptic(seconds := 0.06) -> void:
	if not HAPTIC:
		return
	for c in _controllers:
		if is_instance_valid(c) and c is XRController3D:
			(c as XRController3D).trigger_haptic_pulse("haptic", 0.0, 0.4, seconds, 0.0)


# =====================================================================
#  Hinweis-Einblendung
# =====================================================================
func _build_hint() -> void:
	if _hint_layer != null:
		return
	_hint_layer = CanvasLayer.new()
	_hint_layer.layer = 100
	add_child(_hint_layer)
	_hint_label = Label.new()
	_hint_label.anchor_left = 0.0
	_hint_label.anchor_right = 1.0
	_hint_label.anchor_top = 1.0
	_hint_label.anchor_bottom = 1.0
	_hint_label.offset_top = -200.0
	_hint_label.offset_bottom = -60.0
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 22)
	_hint_label.add_theme_color_override("font_color", Color(1.0, 0.95, 1.0))
	_hint_label.add_theme_color_override("font_outline_color", Color(0.08, 0.04, 0.12, 0.95))
	_hint_label.add_theme_constant_override("outline_size", 6)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.visible = false
	_hint_layer.add_child(_hint_label)


func _ensure_hint3d() -> void:
	if _hint3d != null or not is_instance_valid(_cam):
		return
	if not _cam.is_inside_tree():
		return
	_hint3d = Label3D.new()
	_hint3d.font_size = 48
	_hint3d.pixel_size = 0.0013
	_hint3d.outline_size = 12
	_hint3d.modulate = Color(1.0, 0.96, 1.0)
	_hint3d.outline_modulate = Color(0.08, 0.04, 0.12, 0.95)
	_hint3d.no_depth_test = true
	_hint3d.render_priority = 100
	_hint3d.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_hint3d.position = Vector3(0.0, -0.22, -1.05)
	_hint3d.visible = false
	_cam.add_child(_hint3d)


func _hint_text() -> String:
	var head := "Choose a dance"
	if _xr():
		head = "Choose a dance - hold both triggers, stick left/right (A/X or release)"
	var rows := PackedStringArray()
	rows.append(head)
	for i in ORDER.size():
		var id: String = ORDER[i]
		var mark := ">" if i == _armed_index else " "
		var lock := ""
		if is_instance_valid(_pony) and not _rank_ok(id):
			lock = "   (locked)"
		rows.append("%s  %d  %s%s" % [mark, i + 1, _style_name(id), lock])
	if not _xr():
		rows.append("1/2/3/4   or   7/8/9/0")
	return "\n".join(rows)


func _refresh_hint() -> void:
	var show := _armed or _toast_left > 0.0
	var text := _hint_text() if _armed else _toast_text
	if _hint_label == null:
		_build_hint()
	if _hint_label != null:
		_hint_label.text = text
		_hint_label.visible = show
	if _hint3d != null:
		_hint3d.text = text
		_hint3d.visible = show


func _toast(text: String, seconds: float) -> void:
	_toast_text = text
	_toast_left = maxf(_toast_left, seconds)
	_refresh_hint()


func _tick_toast(delta: float) -> void:
	if _toast_left <= 0.0:
		return
	_toast_left -= delta
	if _toast_left <= 0.0:
		_toast_left = 0.0
		if not _armed:
			_refresh_hint()


# =====================================================================
#  Beziehung
# =====================================================================
func _rank_of(pid: String) -> int:
	var rank := -1
	var bonds := _find_bonds()
	if bonds != null and bonds.has_method("record_for"):
		var rec: Variant = bonds.call("record_for", pid)
		if rec is Dictionary:
			var stage := str(rec.get("stage", "")).to_lower().replace(" ", "_")
			if STAGE_RANK.has(stage):
				rank = maxi(rank, int(STAGE_RANK[stage]))
	var imp := _find_impressions()
	if imp != null:
		var score := 0
		if imp.has_method("get_score"):
			score = int(imp.call("get_score", pid, "romance"))
		elif imp.has_method("xp_for"):
			var xp: Variant = imp.call("xp_for", pid)
			if xp is Dictionary:
				score = int((xp as Dictionary).get("romance", 0))
		if score >= MIN_ROMANCE_SCORE:
			rank = maxi(rank, 5)
		elif score >= 40:
			rank = maxi(rank, 3)
		elif rank < 0:
			rank = 0
	if rank < 0:
		if not _warned_rel:
			_warned_rel = true
			push_warning("[WaltzDance] Beziehungssystem unbekannt - alle Taenze erlaubt.")
		return 99
	return rank


func _rank_ok(id: String) -> bool:
	if not STYLES.has(id):
		return false
	if not is_instance_valid(_pony):
		return true
	var pid := _pid()
	if pid == "":
		return true
	var row: Dictionary = STYLES[id]
	var need := int(row.get("min_rank", 3))
	return _rank_of(pid) >= need


func _find_bonds() -> Node:
	var dir := get_tree().get_first_node_in_group("conversation_director")
	if is_instance_valid(dir):
		var wc: Variant = dir.get("world_context")
		if wc is Node and (wc as Node).get("player_bonds") is Node:
			return (wc as Node).get("player_bonds") as Node
	var sc := get_tree().current_scene
	if is_instance_valid(sc):
		var rel: Variant = sc.get("relationships")
		if rel is Node and rel.get("bonds") is Node:
			return rel.get("bonds") as Node
		var b: Variant = sc.get("bonds")
		if b is Node:
			return b as Node
	for n: Node in get_tree().root.find_children("*", "Node", true, false):
		if n.has_method("record_for") and n.get("STAGES") != null:
			return n
		var inner: Variant = n.get("bonds")
		if inner is Node and (inner as Node).has_method("record_for"):
			return inner as Node
	return null


func _find_impressions() -> Node:
	var dir := get_tree().get_first_node_in_group("conversation_director")
	if is_instance_valid(dir):
		var wc: Variant = dir.get("world_context")
		if wc is Node and (wc as Node).get("impressions") is Node:
			var imp_node := (wc as Node).get("impressions") as Node
			if imp_node.get("core") is Node:
				return imp_node.get("core") as Node
			return imp_node
		var imp: Variant = dir.get("impressions")
		if imp is Node:
			return imp as Node
	for n: Node in get_tree().root.find_children("*", "Node", true, false):
		if n.has_method("get_tier_label") and n.has_method("get_score"):
			return n
	return null


func _nearest() -> CharacterBody3D:
	var best: CharacterBody3D = null
	var bd := RANGE
	for p in get_tree().get_nodes_in_group("sim_ponies"):
		if is_instance_valid(p) and p is CharacterBody3D:
			var d := _player.global_position.distance_to(p.global_position)
			if d <= bd and _rank_ok_for(p):
				best = p
				bd = d
	return best


func _rank_ok_for(p: Node) -> bool:
	var pid := _id_of(p)
	if pid == "":
		return false
	var row: Dictionary = STYLES.get(_style_id, {})
	var need := int(row.get("min_rank", 3))
	return _rank_of(pid) >= need


# =====================================================================
#  Musik: zufaelliger Song aus dem Ordner des Tanzes (MP3/OGG/WAV)
# =====================================================================
func _song_dirs() -> PackedStringArray:
	var out: PackedStringArray = []
	var exe := OS.get_executable_path().get_base_dir()
	for root in SONG_ROOTS:
		if root.begins_with("res://"):
			out.append(root)
			var g := ProjectSettings.globalize_path(root)
			if g != "":
				out.append(g)
		else:
			out.append(exe.path_join(root))
	return out


func _song_files(style: String) -> PackedStringArray:
	var folder := str(SONG_FOLDERS.get(style, style))
	var out := PackedStringArray()
	var seen := {}
	for base in _song_dirs():
		var dir_path := base.path_join(folder)
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		d.list_dir_begin()
		var f := d.get_next()
		while f != "":
			if not d.current_is_dir() and f.get_extension().to_lower() in ["mp3", "ogg", "wav"]:
				var key := folder.to_lower() + "/" + f.to_lower()
				if not seen.has(key):
					seen[key] = true
					out.append(dir_path.path_join(f))
			f = d.get_next()
		d.list_dir_end()
	return out


func _pick_song_stream(id: String) -> AudioStream:
	var files := _song_files(id)
	if files.is_empty():
		push_warning("[WaltzDance] Keine Songs fuer '%s' im Ordner '%s' - es wird ohne Musik getanzt." % [
			_style_name(id), str(SONG_FOLDERS.get(id, id))])
		return null
	var path: String = files[randi() % files.size()]
	if _stream_cache.has(path) and _stream_cache[path] is AudioStream:
		return _stream_cache[path] as AudioStream
	var stream := _load_song(path)
	if stream == null:
		push_warning("[WaltzDance] Song konnte nicht geladen werden: %s" % path)
		return null
	_stream_cache[path] = stream
	return stream


func _load_song(path: String) -> AudioStream:
	var ext := path.get_extension().to_lower()
	var stream: AudioStream = null
	if path.begins_with("res://"):
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.is_empty():
			return null
		match ext:
			"ogg":
				stream = AudioStreamOggVorbis.load_from_buffer(bytes)
			"wav":
				stream = AudioStreamWAV.load_from_buffer(bytes)
			_:
				stream = AudioStreamMP3.load_from_buffer(bytes)
	else:
		match ext:
			"ogg":
				stream = AudioStreamOggVorbis.load_from_file(path)
			"wav":
				stream = AudioStreamWAV.load_from_file(path)
			_:
				stream = AudioStreamMP3.load_from_file(path)
	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	return stream


func _play_style_music(id: String) -> void:
	_music.stop()
	var stream := _pick_song_stream(id)
	var secs := FALLBACK_DANCE_SECS
	if stream != null and stream.get_length() > 1.0:
		secs = stream.get_length()
	_dance_secs = _t + secs
	if stream == null:
		return
	_music.stream = stream
	_music.play()


func _on_music_finished() -> void:
	if _dancing:
		_stop(true)


# =====================================================================
#  Start / Stop
# =====================================================================
func _toggle() -> void:
	if _dancing:
		_stop(true)
		return
	_refs()
	if not is_instance_valid(_player):
		push_warning("[WaltzDance] Start abgebrochen: Spieler nicht gefunden.")
		return
	if _player.collision_layer == 0:
		push_warning("[WaltzDance] Start abgebrochen: Du sitzt noch auf einem Pegasus. Erst landen und absteigen.")
		return

	var p := _nearest()
	if p == null:
		push_warning("[WaltzDance] Start abgebrochen: Keine geeignete Partnerin fuer '%s' im Umkreis von %.0f m." % [
			_style_name(_style_id), RANGE])
		return

	_pony = p
	_exec = null
	_refs()
	_capture_frame()

	var fl: Variant = _pony.get("flight")
	if fl != null and fl.has_method("active") and bool(fl.call("active")):
		push_warning("[WaltzDance] Start abgebrochen: die Partnerin fliegt gerade.")
		_pony = null
		return

	var nav: Node = _pony.get_node_or_null("Navigator")
	if is_instance_valid(nav):
		if nav.has_method("stay"):
			nav.call("stay")
		nav.set("wander_enabled", false)

	if _pony.has_method("request_posture"):
		_pony.call("request_posture", "stand")

	var piv: Node3D = _pony.get("pivot") as Node3D
	if is_instance_valid(piv):
		_saved_piv = piv.transform

	_style_now = _style_values(_style_id)
	_trim = Vector3.ZERO
	_gripping = false
	_grip_serial = 0.0
	_lean_now = 0.0
	_phase = 0.0
	_room_dist = float(_style_now.get("dist", 0.80))
	_room_at = -100.0
	_t = 0.0
	_stick_latched = false
	_hip_now = _hip_measure()

	_lock_player(true)

	_pony.set_meta("dancing_with_player", _player)

	if _pony.has_method("set_conversation_target"):
		if _face_me(_style_id):
			_pony.call("set_conversation_target", _player, false)
		else:
			_pony.call("set_conversation_target", null, false)

	var dir := get_tree().get_first_node_in_group("conversation_director")
	if dir != null and dir.has_method("_set_dialogue_face"):
		dir.call("_set_dialogue_face", _pid(), "happy")

	_play_style_music(_style_id)

	_dancing = true

	_speak(_purpose_text(_style_id), "start")


func _purpose_text(id: String) -> String:
	match id:
		"caramel":
			return ("Anon has started the Caramelldansen with you: hips swinging side to side, "
				+ "bouncing happily to the beat. Say something playful and giddy as you begin.")
		"bounce":
			return ("Anon has taken your hooves and started bouncing and hopping with you to fast, "
				+ "playful pop music. Say something playful and happy as you begin.")
		"shake":
			return ("Anon has turned you around and started a fast, silly, teasing dance with you to "
				+ "loud club pop music: you are lifted off the ground, back to him, tail up, wiggling "
				+ "to the beat. It is a joke between the two of you and you are in on it. Say something "
				+ "cheeky and amused as you begin.")
		_:
			return ("Anon has just taken your hoof for a slow, romantic waltz. You are standing with "
				+ "him, swaying gently with the music. Say something tender and loving as you begin.")


func _stop(finished: bool) -> void:
	if not _dancing:
		return
	_dancing = false
	_music.stop()
	_tail_drop()

	if is_instance_valid(_pony):
		if _gripping:
			if _pony.has_method("release_hand_grab"):
				_pony.call("release_hand_grab", "left_chest")
				_pony.call("release_hand_grab", "right_chest")
			if _pony.has_method("end_interaction"):
				_pony.call("end_interaction")
		_gripping = false

		_pony.remove_meta("dancing_with_player")
		if _pony.has_method("set_conversation_target"):
			_pony.call("set_conversation_target", null, false)
		if _pony.has_method("set_action_gaze"):
			_pony.call("set_action_gaze", null)

		var piv: Node3D = _pony.get("pivot") as Node3D
		if is_instance_valid(piv):
			piv.transform = _saved_piv

		var nav: Node = _pony.get_node_or_null("Navigator")
		if is_instance_valid(nav):
			nav.set("wander_enabled", true)

		var dir := get_tree().get_first_node_in_group("conversation_director")
		if dir != null and dir.has_method("_clear_dialogue_face"):
			dir.call("_clear_dialogue_face", _pid())

		if is_instance_valid(_exec):
			for i in range(_exec.recent.size() - 1, -1, -1):
				if _exec.recent[i].get("id") == "DANCE_STATUS":
					_exec.recent.remove_at(i)

	_release_lock()
	if is_instance_valid(_player):
		_player.velocity = Vector3.ZERO
		var rot := _player.global_rotation
		rot.y = _base_yaw
		_player.global_rotation = rot

	if finished:
		_speak("The dance with Anon just ended and the music faded out. You are still standing close to him. "
			+ "React warmly and lovingly to the dance you just shared.", "end")


# =====================================================================
#  Schwanz: Skelett suchen, anlegen, vorne halten
# =====================================================================
func _tail_find() -> void:
	if not is_instance_valid(_pony):
		return
	var list: Array[Skeleton3D] = []
	var v: Variant = _pony.get("skeleton")
	if v is Skeleton3D and is_instance_valid(v):
		list.append(v as Skeleton3D)
	for n: Node in _pony.find_children("*", "Skeleton3D", true, false):
		if n is Skeleton3D and is_instance_valid(n) and not list.has(n):
			list.append(n as Skeleton3D)

	for sk: Skeleton3D in list:
		for nm in TAIL_BONES:
			var i := sk.find_bone(str(nm))
			if i >= 0:
				_tail_sk = sk
				_tail_bone = i
				_tail_rivals_scan()
				return

	if not _tail_warned:
		_tail_warned = true
		var names := PackedStringArray()
		for sk2: Skeleton3D in list:
			names.append("%s(%d Knochen)" % [sk2.name, sk2.get_bone_count()])
		push_warning("[WaltzDance] Kein Schwanzknochen gefunden. Skelette: %s" % ", ".join(names))


func _tail_set(amount: float) -> void:
	if _tail_sk == null or not is_instance_valid(_tail_sk):
		if amount > 0.001:
			_tail_find()
	var amt := clampf(amount, 0.0, 1.0)
	_tail_amt = amt
	_tail_rivals_mute(amt > 0.001)


func _tail_drop() -> void:
	_tail_set(0.0)


func _tail_rivals_scan() -> void:
	_tail_rivals.clear()
	_tail_rival_influence.clear()
	if _tail_sk == null or not is_instance_valid(_tail_sk):
		return
	for n: Node in _tail_sk.find_children("*", "SkeletonModifier3D", false, false):
		if n is SkeletonModifier3D and is_instance_valid(n):
			_tail_rivals.append(n)
			_tail_rival_influence[n] = float(n.get("influence"))


func _tail_rivals_mute(mute: bool) -> void:
	if _tail_rivals.is_empty():
		return
	for n: Node in _tail_rivals:
		if n is SkeletonModifier3D and is_instance_valid(n):
			if mute:
				(n as SkeletonModifier3D).set("influence", 0.0)
			else:
				(n as SkeletonModifier3D).set("influence", float(_tail_rival_influence.get(n, 1.0)))


func _tail_apply_direct() -> void:
	if _tail_amt <= 0.001 or _tail_sk == null or not is_instance_valid(_tail_sk) or _tail_bone < 0:
		return
	var chain := _tail_chain(_tail_bone, 8)
	if chain.is_empty():
		return
	var weights := _tail_weights(chain.size())
	for i in chain.size():
		_tail_lift_bone(chain[i], weights[i] * TAIL_LIFT_DEG * _tail_amt)


func _tail_chain(start: int, max_len: int) -> Array[int]:
	var out: Array[int] = []
	var b := start
	for i in max_len:
		if b < 0:
			break
		out.append(b)
		var kids := _tail_sk.get_bone_children(b)
		if kids.is_empty():
			break
		b = kids[0]
	return out


func _tail_weights(count: int) -> Array[float]:
	var base := [0.42, 0.26, 0.16, 0.09, 0.07]
	var out: Array[float] = []
	var total := 0.0
	for i in count:
		var w := float(base[i]) if i < base.size() else 0.05
		out.append(w)
		total += w
	if total <= 0.0:
		return out
	for i in out.size():
		out[i] = out[i] / total
	return out


func _tail_lift_bone(bone: int, deg: float) -> void:
	if deg <= 0.01:
		return
	var kids := _tail_sk.get_bone_children(bone)
	var dir := -_tail_sk.get_bone_global_pose(bone).basis.y
	if kids.size() > 0:
		dir = _tail_sk.get_bone_global_pose(kids[0]).origin - _tail_sk.get_bone_global_pose(bone).origin
	if dir.length_squared() <= 1.0e-9:
		return
	dir = dir.normalized()
	var axis := dir.cross(Vector3.UP)
	if axis.length_squared() <= 1.0e-6:
		axis = Vector3(1.0, 0.0, 0.0)
	axis = axis.normalized()
	if axis.cross(dir).y < 0.0:
		axis = -axis
	var parent := _tail_sk.get_bone_parent(bone)
	var p_basis := Basis.IDENTITY
	if parent >= 0:
		p_basis = _tail_sk.get_bone_global_pose(parent).basis
	var q := Basis(Quaternion(axis, deg_to_rad(deg)))
	var local := _tail_sk.get_bone_pose(bone)
	var basis_new := p_basis.inverse() * q * p_basis * local.basis
	_tail_sk.set_bone_pose_rotation(bone, basis_new.get_rotation_quaternion())


# =====================================================================
#  Vorderbeine am Spieler (Griff-IK) - nur wenn use_grip
# =====================================================================
func _grip_tick() -> void:
	if not is_instance_valid(_pony) or _t < GRIP_AFTER:
		return
	if not _use_grip(_style_id):
		return
	if not _face_me(_style_id):
		return
	var eye := _eye_point()
	if not eye.is_finite():
		return

	var l: Vector3
	var r: Vector3
	if float(_style_now.get("grip_head", 0.0)) > 0.5:
		# Vorderhufe hinter die Ohren: Ziele haengen am eigenen Kopf und
		# neigen live mit (Kopf + Hufe schwingen gegen die Huefte).
		var head := _head_point()
		if not head.is_finite():
			return
		var fwd := -_pony.global_basis.z
		var anchor := head + Vector3.UP * GRIP_HEAD_UP - fwd * GRIP_HEAD_BACK
		l = anchor + _side * GRIP_HEAD_SIDE
		r = anchor - _side * GRIP_HEAD_SIDE
	else:
		var shoulder := eye + Vector3.UP * float(_style_now.get("sh_drop", -0.40)) \
			+ _face * float(_style_now.get("sh_fwd", 0.03))
		var side := float(_style_now.get("sh_side", 0.18))
		l = shoulder + _side * side
		r = shoulder - _side * side

	if not _gripping:
		if _pony.has_method("begin_two_hand_grab"):
			_pony.call("begin_two_hand_grab", l, r, eye)
			_gripping = true
			_grip_serial = _t
		return

	if str(_pony.get("_interaction")) == "" and _t - _grip_serial > GRIP_REBEGIN_SECONDS:
		_gripping = false
		return

	if _pony.has_method("update_hand_grab"):
		_pony.call("update_hand_grab", "left_chest", l, eye)
		_pony.call("update_hand_grab", "right_chest", r, eye)
	elif _pony.has_method("update_grab"):
		_pony.call("update_grab", (l + r) * 0.5, eye)
	else:
		_gripping = false


# =====================================================================
#  Spieler: Steuerung sperren, Kollision isolieren
# =====================================================================
func _lock_player(on: bool) -> void:
	if not is_instance_valid(_player):
		return
	if on:
		if _locked_by_us:
			return
		_lock_was = bool(_player.get("controls_locked"))
		_player.set("controls_locked", true)
		_saved_mask = _player.collision_mask
		_saved_layer = _player.collision_layer
		_saved_floor_layers = int(_player.get("platform_floor_layers"))
		_player.collision_mask = 1
		_locked_by_us = true
	else:
		_release_lock()


func _release_lock() -> void:
	if not _locked_by_us:
		return
	_locked_by_us = false
	if is_instance_valid(_player):
		_player.set("controls_locked", _lock_was)
		_player.collision_mask = _saved_mask
		_player.collision_layer = _saved_layer
		_player.set("platform_floor_layers", _saved_floor_layers)


# =====================================================================
#  Platz am Boden
# =====================================================================
func _room_ahead(pf: Vector3) -> float:
	var wanted: float = float(_style_now.get("dist", 0.80))
	var now := Time.get_ticks_msec() / 1000.0
	if _room_at > 0.0 and now - _room_at < ROOM_CHECK_SECONDS:
		return _room_dist
	_room_at = now
	var best := wanted
	if not is_instance_valid(_player) or not is_instance_valid(_pony):
		return best
	var space := _player.get_world_3d().direct_space_state
	var excl: Array[RID] = [_player.get_rid(), _pony.get_rid()]
	var from := _player.global_position + Vector3.UP * 1.0
	for i in 5:
		var ang := (float(i) - 2.0) * deg_to_rad(22.0)
		var dir := pf.rotated(Vector3.UP, ang)
		var to := from + dir * (wanted + 1.4)
		var q := PhysicsRayQueryParameters3D.create(from, to, 1, excl)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var d := from.distance_to(hit.position)
			if absf(ang) < deg_to_rad(50.0):
				best = minf(best, maxf(MIN_CLOSE_DIST, d - WALL_HALF))
	_room_dist = best
	return best


func _floor_y(at: Vector3, fallback_y: float) -> float:
	if not is_instance_valid(_pony):
		return fallback_y
	var space := _pony.get_world_3d().direct_space_state
	var mask := 1
	var fm: Variant = _pony.get("floor_mask")
	if fm is int:
		mask = fm
	var excl: Array[RID] = []
	if is_instance_valid(_player):
		excl = [_pony.get_rid(), _player.get_rid()]
	else:
		excl = [_pony.get_rid()]
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at - Vector3.UP * 2.5, mask, excl)
	var hit := space.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else fallback_y


# =====================================================================
#  Kopf-Vermessung
# =====================================================================
func _head_point() -> Vector3:
	if not is_instance_valid(_pony):
		return Vector3.INF
	var boop: Variant = _pony.get("boop_node")
	if boop is Node and (boop as Node).has_method("muzzle_world"):
		var p: Variant = (boop as Node).call("muzzle_world")
		if p is Vector3 and (p as Vector3).is_finite():
			return p
	for m in ["listen_point", "speech_indicator_point"]:
		if _pony.has_method(m):
			var p2: Variant = _pony.call(m)
			if p2 is Vector3 and (p2 as Vector3).is_finite():
				return p2
	var head: Variant = _pony.get("head")
	if head is Node3D and is_instance_valid(head):
		return (head as Node3D).global_position + Vector3.UP * 0.10
	var sk := _main_skeleton()
	if sk != null:
		var i := sk.find_bone("pony_head")
		if i >= 0:
			return sk.global_transform * sk.get_bone_global_pose(i).origin
	return Vector3.INF


func _head_target() -> Vector3:
	var eye := _eye_point()
	if not eye.is_finite():
		return Vector3.INF
	return eye + _face * float(_style_now.get("head_gap", 0.30)) \
		+ Vector3.UP * float(_style_now.get("head_drop", -0.14))


func _trim_error() -> Vector3:
	var head := _head_point()
	if not head.is_finite():
		return Vector3.ZERO
	if not is_instance_valid(_pony) or head.distance_to(_pony.global_position) > 4.0:
		return Vector3.ZERO
	var want := _head_target()
	if not want.is_finite():
		return Vector3.ZERO
	return _pony.global_basis.inverse() * (want - head)


func _face_gap() -> float:
	var head := _head_point()
	if not head.is_finite():
		return -1.0
	var eye := _eye_point()
	if not eye.is_finite():
		return -1.0
	return head.distance_to(eye)


# =====================================================================
#  Choreografie
# =====================================================================
func _pose(delta: float) -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_pony):
		return
	var base := _player.global_position
	var pf := _face
	var pr := _side
	var st := _style_now

	var motion := _motion
	var sway := sin(_phase * TAU * float(st.get("sway_per_bar", 1.0))) * motion
	var signed_rise := sin(_phase * PI * float(st.get("rise_per_bar", 1.0))) * motion
	var rise := signed_rise
	if float(st.get("rise_abs", 0.0)) > 0.5:
		rise = absf(signed_rise)
	var drift := sin(_t * TAU / DRIFT_SECONDS) * motion
	var share := clampf(float(st.get("drift_share", 0.22)), 0.0, 1.0)
	sway = sway * (1.0 - 0.5 * share) + drift * 0.5 * share

	var turn := 0.0
	if TURN_SECONDS > 0.0:
		turn = _t * TAU / TURN_SECONDS
	var fw := pf.rotated(Vector3.UP, turn)
	var sd := pr.rotated(Vector3.UP, turn)

	# --- Standort am Boden ---
	var dist := maxf(MIN_CLOSE_DIST, _room_ahead(pf))
	var anchor := base + fw * (dist + float(st.get("fwd", 0.0)) * sway) \
		+ sd * (float(st.get("lat", 0.0)) * sway)
	anchor.y = _floor_y(anchor, base.y) + float(st.get("rise", 0.0)) * rise

	_pony.velocity = Vector3.ZERO
	_pony.global_position = anchor

	var face := Vector3(base.x, anchor.y, base.z)
	if anchor.distance_squared_to(face) > 0.0001:
		_pony.look_at(face, Vector3.UP, true)

	# --- Modell ---
	var piv: Node3D = _pony.get("pivot") as Node3D
	if not is_instance_valid(piv):
		return

	var lean := smoothstep(0.0, LEAN_BLEND_SECONDS, _t)
	var hinge_y := maxf(0.10, _hip_now)

	var pitch := -float(st.get("lean", 0.10)) * lean \
		+ deg_to_rad(float(st.get("pitch_deg", 0.0))) * sway \
		+ deg_to_rad(float(st.get("nod_deg", 0.0))) * signed_rise
	var roll := deg_to_rad(float(st.get("roll_deg", 0.0))) * sway
	_lean_now = -pitch

	var spin := Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	if _face_me(_style_id):
		spin = Basis(Vector3.UP, PI) * spin
	var hinge := Vector3(0.0, hinge_y, 0.0)

	piv.transform = Transform3D(Basis.IDENTITY, hinge) \
		* Transform3D(spin, Vector3.ZERO) \
		* Transform3D(Basis.IDENTITY, -hinge) \
		* _saved_piv

	var toward := base - anchor
	toward.y = 0.0
	if toward.length_squared() > 0.0001:
		piv.position += (_pony.global_basis.inverse() * toward.normalized()) \
			* float(st.get("lean_at", 0.0)) * lean

	# --- Hoehe: Servo ODER feste Hoehe ---
	var servo: float = float(st.get("servo", 1.0))
	var rate := clampf(delta / TRIM_SECONDS, 0.0, 0.4)
	if servo > 0.5:
		if lean > 0.05:
			var err := _trim_error() * rate
			err = err.limit_length(TRIM_STEP)
			var ceiling: float = maxf(0.0, float(st.get("lift", 0.16)))
			_trim = Vector3(
				clampf(_trim.x + err.x, -TRIM_X, TRIM_X),
				clampf(_trim.y + err.y, TRIM_Y_LO, ceiling),
				clampf(_trim.z + err.z, -TRIM_Z, TRIM_Z))
			piv.position += _trim
	else:
		var want_y: float = maxf(0.0, float(st.get("lift", 0.0)))
		_trim.y = lerpf(_trim.y, want_y, rate)
		_trim.x = lerpf(_trim.x, 0.0, rate)
		_trim.z = lerpf(_trim.z, 0.0, rate)
		piv.position += _trim

	# --- Schwanz heben ---
	var lift: float = clampf(float(st.get("tail_lift", 0.0)), 0.0, 1.0)
	if lift > 0.01:
		_tail_set(lift * lean)
	elif _tail_amt > 0.0:
		_tail_set(0.0)


# =====================================================================
#  Wiegen des Spielers
# =====================================================================
func _sway_player() -> void:
	if not is_instance_valid(_player):
		return

	var v := _player.velocity
	_player.velocity = Vector3(v.x * 0.0, v.y, v.z * 0.0)

	var amp := deg_to_rad(SWAY_YAW_DEG_VR) if _xr() else deg_to_rad(float(_style_now.get("yaw_deg", 0.0)))
	if amp == 0.0:
		return

	var sway := sin(_phase * TAU * float(_style_now.get("sway_per_bar", 1.0))) * _motion
	var turn := 0.0
	if TURN_SECONDS > 0.0:
		turn = _t * TAU / TURN_SECONDS

	var want := _base_yaw + turn + amp * sway
	var rot := _player.global_rotation
	rot.y = want
	_player.global_rotation = rot


# =====================================================================
#  KI-Bewusstsein & Stop-Erkennung
# =====================================================================
func _check_stop_commands() -> void:
	if is_instance_valid(_exec) and not _exec.movement.is_empty():
		var kind := str(_exec.movement.get("type", ""))
		if kind in ["cancel", "step", "request_space", "buck_player"]:
			_exec._end_move("completed", "Stopped dancing")
			_stop(true)
			return
		else:
			_exec._end_move("completed", "Dancing with Anon")

	var dir := get_tree().get_first_node_in_group("conversation_director")
	if dir != null:
		var ptxt := str(dir.get("_player_text")).strip_edges().to_lower()
		if ptxt != "" and ptxt != _last_player_text:
			_last_player_text = ptxt
			if ptxt.contains("stop dancing") or ptxt.contains("end dance") \
					or ptxt.contains("aufhoeren zu tanzen") or ptxt.contains("aufhören zu tanzen"):
				_stop(true)


func _prompt() -> void:
	if not is_instance_valid(_exec):
		return
	var left := int(maxf(0.0, _dance_secs - _t))
	var msg := ("You are dancing with Anon right now (%s, %d seconds remaining). Stay in the moment "
		+ "and talk to him softly. If he asks to stop dancing, reply warmly and include [cancel].") % [
		_style_name(_style_id), left]
	for i in range(_exec.recent.size() - 1, -1, -1):
		if _exec.recent[i].get("id") == "DANCE_STATUS":
			_exec.recent.remove_at(i)
	_exec.recent.append({"id": "DANCE_STATUS", "type": "dancing_with_player", "status": "ACTIVE", "reason": msg})


func _speak(purpose: String, tag: String) -> void:
	var dir := get_tree().get_first_node_in_group("conversation_director")
	var pid := _pid()
	if dir != null and dir.has_method("queue_generated_intent") and pid != "":
		dir.queue_generated_intent(pid, purpose, "waltz:" + tag + ":" + str(Time.get_ticks_msec()),
			func() -> bool: return is_instance_valid(_pony), Callable(), true)
