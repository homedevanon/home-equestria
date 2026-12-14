extends Node
## Kissing: hold K to kiss the pony in front of you, without carrying her first.
##
## The game already has a standing kiss (player/pony_kisser.gd), but it only starts once his mouth
## is within 5.5 cm of her face, which standing up in practice only happens while carrying her.
## This mod has the pony he faces walk up to him, he bends down to her if she is shorter, and starts
## the game's own kiss (PonyAffection.begin): her kiss pose reaches her lips to his. Whether she
## kisses back (relationship_runtime affection_allowed), the deep kiss once it is held DEEP_AFTER
## (0.6 s) with lips together, the forehead kiss for fillies and colts, turning away and bucking
## when unwelcome: all the game's.
##
## The kisser ends any kiss once her body (its root) is 1.8 m from his eyes, which isn't scaled with
## the pony size settings: at JRHNBR size and up her nose alone is further out than that. So for
## the kisses it starts this mod does the kisser's per-tick work itself (her target, his eye and
## facing, the near plane, the deep kiss holding him), with distances scaled to her size; the
## kisser still owns the K/X button (letting go, pressing again to end a deep kiss).
##
## Desktop: hold K. VR: lean in until your mouth is within LEAN_REACH of her lips for LEAN_SECONDS.
## Ponies within WITNESS_RANGE remember seeing the kiss (her own memory of it is the game's).

const REACH := 1.5 # Metres, flat, from his eyes to her nose (times her size above Canon).
const FACING := 0.82 # cos(35 deg): how squarely he must face her.
const APPROACH_SECONDS := 4.0 # Walking up, then her lips reaching his: each gets this long.
const CONTACT := 0.06 # Lips this close count as met (the game's own reach is 0.055).
const PULL_BACK := 0.2 # A light kiss ends once he draws back this far (as the kisser).
const KEEP := 1.8 # Her root to his eyes, metres at Canon size, past which a kiss ends.
const COME_NOSE := 0.38 # She walks up until her nose is this far (flat) from his eyes, at Canon size.
const COME_SPEED := 0.6
const LEAN_REACH := 0.08
const LEAN_SECONDS := 0.4
const LEAN_BREAK := 0.15
const WITNESS_RANGE := 10.0
const RECORD_GAP := 180.0
var LAB_DEBUG := false # Set by the lab (tools/_kiss_lab).

var _kisser: Node
var _after: Node
## A pony walking up to him before the kiss.
var _coming: Node3D
var _coming_time := 0.0
var _coming_still := 0.0
var _coming_last := Vector3.ZERO
var _nav_owner := ""
var _nav_wander := true
## The affection node of a kiss this mod started and drives.
var _mine: Node
var _met := false
var _mine_time := 0.0
var _vr_kiss := false
var _far := 0.0
## VR: the pony whose lips his are near, and for how long.
var _lean_pony: Node3D
var _lean_time := 0.0
## VR: a lean-in kiss takes the kisser's one-try-per-hold lock (_used_hold), which only a button
## press clears; _vr_lean clears it once he has pulled back out of reach (LEAN_REARM), so her
## still-close face doesn't start another.
var _coming_rest: Node3D # A resting pony he is bending down to (desktop, K held).
const LEAN_REARM := 0.2
## Unused since 1.2.14, kept because Kiss Intensity (devanon's, extends this script) still sets it:
## removing it stopped Kiss Intensity compiling, so the game skipped it.
var _lean_rearm := false
## pony -> {"deep": bool} for a kiss under way, written to memory once it ends.
var _pending: Dictionary = {}
var _recorded: Dictionary = {}
var _hooked: Dictionary = {}


func _ready() -> void:
	# Before the kisser (-20): her kiss is hidden from it for its tick (so its unscaled checks
	# don't end it), then handed back by _after (-19), which does the kisser's work for it.
	process_physics_priority = -25
	_after = _helper("AfterKisser", "after_kisser", -19)
	# After her Affection (-5) steers her and before her body moves (0): a tall pony holds her ground.
	_helper("AfterAffection", "after_affection", -4)
	_helper("AfterPlayer", "after_player", 10)
	Mods.on_node("res://player/pony_kisser.gd", func(node: Node) -> void: _kisser = node)
	_load_options()


## Shift+K turns rearing kisses on or off (for testing); kept in user://mods/data/kissing/.
var rear_enabled := true

func _options_path() -> String: return Mods.data_folder("kissing").path_join("options.cfg")

func _load_options() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_options_path()) == OK: rear_enabled = bool(cfg.get_value("kissing", "rear", true))

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.shift_pressed or key.physical_keycode != KEY_K: return
	# 1.2.12: a capital K typed in the chat (or any text box) is a letter, not the toggle.
	if preload("res://world/ui/typing_guard.gd").active(): return
	rear_enabled = not rear_enabled
	var cfg := ConfigFile.new()
	cfg.set_value("kissing", "rear", rear_enabled)
	DirAccess.make_dir_recursive_absolute(_options_path().get_base_dir())
	cfg.save(_options_path())
	_note("Rearing kisses: " + ("on" if rear_enabled else "off"))

## A short message at the top of the screen that fades out.
func _note(text: String) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position.y = 60.0
	layer.add_child(label)
	add_child(layer)
	var tween := label.create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(label, "modulate:a", 0.0, 0.8)
	tween.tween_callback(layer.queue_free)


## A child node whose physics tick, at `priority`, calls this node's `method`.
func _helper(node_name: String, method: String, priority: int) -> Node:
	var node := Node.new()
	node.name = node_name
	var script := GDScript.new()
	script.source_code = "extends Node\nvar host\nfunc _physics_process(d):\n\tif is_instance_valid(host): host.%s(d)\n" % method
	script.reload()
	node.set_script(script)
	node.process_physics_priority = priority
	node.set("host", self)
	add_child(node)
	return node


## A tall pony (reach.gd) bows to him instead of walking in once their lips meet: the kiss pose's
## steps toward him (pony_affection.gd _steer) would walk her chest into him, her head over his.
## She still turns.
func after_affection(delta: float) -> void:
	if _stepping_back == null and _mine == null and _coming == null: return
	_step_back(delta)
	_rear_steer(delta)
	_personal_space()
	# Before their lips meet she may still step in to reach him; after, she holds her ground.
	if not _met or not is_instance_valid(_reach) or not is_instance_valid(_mine) or _mine.get("_stepping") != true: return
	var mare: Node3D = _mine.get("mare")
	var camera: Camera3D = _kisser.get("camera") if is_instance_valid(_kisser) else null
	if not is_instance_valid(mare) or not is_instance_valid(camera) or _still(mare): return
	var to := camera.global_position - mare.global_position
	to.y = 0.0
	if to.length() > 0.05 and mare.has_method("face_direction"): mare.face_direction(to.normalized())
	elif mare.has_method("stop"): mare.stop()


## Idle cost (devanon, merged in 1.2.13): feelings nodes run only while a pony is excited. idle.gd.
var _idle := preload("res://mods/kissing/idle.gd").new(self)

func _physics_process(delta: float) -> void:
	_idle.tick(delta) # First: it runs every tick, also when the early returns below skip the rest (as in devanon's patch).
	if not is_instance_valid(_kisser) or not _kisser.is_inside_tree(): return
	var camera: Camera3D = _kisser.get("camera")
	if not is_instance_valid(camera) or not camera.is_inside_tree(): return
	_hook_ponies()
	if not _pending.is_empty(): _flush_pending()
	if _mine != null:
		if is_instance_valid(_mine) and str(_mine.get("kind")) == "kiss" and _kisser.get("_active") == _mine:
			_kisser.set("_active", null) # Hidden for the kisser's tick; after_kisser hands it back.
			# 1.2.16: with _active hidden the kisser would start a hug in its tick when his arms
			# are round her (VR embrace) and the hug took over the kiss; one hug per embrace is
			# its rule (_hug_used), so marking it used holds the hug off through the kiss.
			_kisser.set("_hug_used", true)
		else:
			_drop_mine()
	# A released desktop button cannot initiate anything. Keep the normal
	# path through every approach, bend, recovery, VR lean and held action.
	if _mine == null and _coming == null and _coming_rest == null and _stand_eye < 0.0 \
			and _kisser.get("controller") == null and _kisser.get("_down") != true:
		return
	if _mine == null:
		if _in_seat(): _bed_start(camera, delta)
		elif _kisser.get("controller") != null: _vr_lean(camera, delta)
		elif _can_start(): _desktop_start(camera)
		else: _stop_coming()
	_desktop_bend()


## Sitting or lying down (pony_posture.gd): she keeps her pose through a kiss. No walk-up, step
## back, backing away or rear (each would stand her up); he bends down to her and her head and
## neck reach for his lips.
func _resting(pony: Variant) -> bool:
	if not pony is Node or not is_instance_valid(pony): return false
	var posture: Variant = (pony as Node).get("posture")
	return posture is Object and is_instance_valid(posture) and bool(posture.call("active"))


## 1.2.17: a pony who must not be moved by a kiss: sitting or lying (_resting), cuddling with
## him, or any kiss while he is in a bed or seat (the cuddle ends if she stands).
func _still(pony: Variant) -> bool:
	return _resting(pony) or _in_seat() or (pony is Node and is_instance_valid(pony) and (pony as Node).get_meta("cuddle_active", false))


## 1.2.17: in a bed or seat the game's own kiss needs his lips on her muzzle first, which lying
## side by side they rarely are, so he couldn't start one (hers skip that check). Here holding K
## (desktop) or leaning in for LEAN_SECONDS (VR) starts the kiss when her lips are within
## BED_REACH of his and he faces her. Nopony is moved (_still): her neck reaches for him, and he
## can shuffle closer while holding on (the game's lying shift), since a bed kiss isn't ended for
## being out of reach while held.
const BED_REACH := 0.3
## 1.2.18, desktop: sitting side by side on a couch her lips are about half a metre from his and
## he can't lean in as a VR player does, so K starts the kiss from this far and he leans in by
## himself (_seat_lean).
const DESK_SEAT_REACH := 0.8
var _bed_kiss := false
var _bed_lean := 0.0

func _bed_start(camera: Camera3D, delta: float) -> void:
	var vr: bool = _kisser.get("controller") != null
	if vr and _kisser.get("_used_hold") == true and _kisser.get("_down") != true \
			and not is_instance_valid(_kisser.get("_active")) and not _lean_close(camera, BED_REACH):
		_kisser.set("_used_hold", false) # As _vr_lean's (1.2.14): pulled back, he may lean again.
	if vr and _hug_to_kiss(camera, delta): return # 1.2.18: seated side by side, his arms round her start a hug.
	if is_instance_valid(_kisser.get("_active")) or _kisser.get("_used_hold") == true:
		_bed_lean = 0.0
		if vr: _lean_log(camera)
		return
	if not vr and (_kisser.get("_down") != true or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED): return
	if vr and _kisser.get("_down") == true: return # The button is the game's own kiss.
	var mouth: Vector3 = _kisser.mouth_world()
	var forward := -camera.global_basis.z.normalized()
	var best: Node3D = null
	var best_gap := DESK_SEAT_REACH if not vr and not _lying_down() else BED_REACH
	for pony: Variant in _kisser.get("ponies"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree() or not (pony as Node3D).is_visible_in_tree(): continue
		if pony.has_method("is_held") and pony.is_held(): continue
		if forward.dot((pony as Node3D).listen_point() - camera.global_position) <= 0.0: continue
		var gap := _lip_gap(pony, mouth, forward)
		if gap <= best_gap:
			best = pony
			best_gap = gap
	if best == null:
		_bed_lean = 0.0
		return
	if vr:
		_bed_lean += delta
		if _bed_lean < LEAN_SECONDS: return
	_bed_lean = 0.0
	if LAB_DEBUG: print("[kissing] bed kiss: lips %.2f m" % best_gap)
	_start(best, camera, vr)
	if vr and _mine == null: _kisser.set("_used_hold", false)


## In a bed or seat (seating.gd: his body's seat, or the "seated"/"seating" meta): the mod stays
## out and the game's own kiss runs, as it did before the mod. Treated like a standing kiss, she
## was walked, stepped back or reared, stood up, and that ended the cuddle and got them both up.
func _in_seat() -> bool:
	var body: Variant = _kisser.get("body") if is_instance_valid(_kisser) else null
	if not is_instance_valid(body): return false
	var seat: Variant = (body as Node).get("seat")
	return (seat is Node and is_instance_valid(seat)) or (body as Node).get_meta("seated", false) or (body as Node).get_meta("seating", false)


func _scale_of(pony: Node) -> float:
	return maxf(1.0, float(pony.get("body_scale"))) if is_instance_valid(pony) and pony.get("body_scale") != null else 1.0


# ---------------------------------------------------------------- starting

func _can_start() -> bool:
	if is_instance_valid(_kisser.get("_active")) or _kisser.get("_used_hold") == true: return false
	if _in_seat(): return false
	var body: Variant = _kisser.get("body")
	if is_instance_valid(body) and (body.get("controls_locked") == true or body.get_meta("knocked_down", false)): return false
	return true


func _desktop_start(camera: Camera3D) -> void:
	if _kisser.get("_down") != true or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_stop_coming()
		_coming_rest = null
		return
	if is_instance_valid(_coming_rest):
		if not _resting(_coming_rest) or _faced_pony(camera) != _coming_rest: _coming_rest = null
		elif _nose_gap(_coming_rest, camera) <= COME_NOSE * _scale_of(_coming_rest):
			var pony_rest := _coming_rest
			_coming_rest = null
			_start(pony_rest, camera)
		return
	if is_instance_valid(_coming):
		_come(camera)
		return
	var pony := _faced_pony(camera)
	if pony == null: return
	var mouth: Vector3 = _kisser.mouth_world()
	# Lips already touching: the game's own kiss takes it this very tick.
	if pony.kiss_contact_distance(mouth, -camera.global_basis.z.normalized()) <= CONTACT: return
	var welcomed := _welcomed(pony)
	if LAB_DEBUG: print("[kissing] faced %s welcomed=%s nose=%.2f size=%.2f" % [pony.name, welcomed, _nose_gap(pony, camera), _scale_of(pony)])
	# Only a pony who would kiss him back comes to him; any other answers where she stands
	# (turns her face away, a forehead kiss for a filly, nothing while asleep).
	if not welcomed or _nose_gap(pony, camera) <= COME_NOSE * _scale_of(pony):
		_start(pony, camera)
		return
	# Resting: she doesn't get up and come to him. He bends down to her (_desktop_bend, from
	# _coming_rest) while he holds K, and the kiss starts once he's within her reach.
	if _resting(pony):
		_coming_rest = pony
		return
	_coming = pony
	_coming_time = 0.0
	_coming_still = 0.0
	_coming_last = pony.global_position
	_claim(pony)
	_come(camera)


## The pony he faces most squarely within reach, not carried and not already in a hug or kiss.
func _faced_pony(camera: Camera3D) -> Node3D:
	var forward := -camera.global_basis.z
	forward.y = 0.0
	if forward.length() < 0.01: return null
	forward = forward.normalized()
	var best: Node3D = null
	var best_dot := FACING
	for pony: Variant in _kisser.get("ponies"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree() or not (pony as Node3D).is_visible_in_tree(): continue
		if not pony.has_method("listen_point") or not pony.has_method("kiss_contact_distance"): continue
		if pony.has_method("is_held") and pony.is_held(): continue
		if (pony as Node).get_meta("cuddle_active", false): continue
		var affection: Node = pony.get_node_or_null("Affection")
		if affection == null or not str(affection.get("kind")).is_empty(): continue
		var to: Vector3 = pony.listen_point() - camera.global_position
		to.y = 0.0
		if to.length() > REACH * _scale_of(pony) or to.length() < 0.05: continue
		var dot := forward.dot(to.normalized())
		if dot > best_dot:
			best = pony
			best_dot = dot
	return best


## She would kiss him back (player_bonds welcomes, the same test the game's kiss makes, with no
## side effects), and is a grown pony awake.
func _welcomed(pony: Node3D) -> bool:
	if pony.get("sleeping") == true or _forehead(pony): return false
	var runtime: Variant = pony.get_meta("relationship_runtime") if pony.has_meta("relationship_runtime") else null
	if runtime == null: return false
	var bonds: Variant = runtime.get("bonds")
	if bonds == null or not bonds.has_method("welcomes"): return false
	return bool(bonds.welcomes(str(pony.get_meta("relationship_id", "")), "kiss"))


## Flat distance from her nose to his eyes.
func _nose_gap(pony: Node3D, camera: Camera3D) -> float:
	var to: Vector3 = pony.listen_point() - camera.global_position
	to.y = 0.0
	return to.length()


## Walking up to him: she faces him and steps in, then the kiss starts. Blocked (by his body, say)
## she starts it from there, her neck reaching the rest of the way, unless that's too far.
func _come(camera: Camera3D) -> void:
	var pony := _coming
	var delta := get_physics_process_delta_time()
	var size := _scale_of(pony)
	_coming_time += delta
	var gap := _nose_gap(pony, camera)
	var moved := pony.global_position.distance_to(_coming_last)
	_coming_last = pony.global_position
	_coming_still = _coming_still + delta if moved < COME_SPEED * size * delta * 0.2 else 0.0
	var blocked := _coming_time > 0.6 and _coming_still > 0.5
	if gap <= COME_NOSE * size or (blocked and gap <= 2.0 * COME_NOSE * size):
		_stop_coming()
		_start(pony, camera)
		return
	if blocked or _coming_time > APPROACH_SECONDS or pony.get("sleeping") == true or (pony.has_method("is_held") and pony.is_held()):
		if LAB_DEBUG: print("[kissing] she couldn't come close enough: nose %.2f m" % gap)
		_stop_coming()
		_kisser.set("_used_hold", true)
		return
	var to := camera.global_position - pony.global_position
	to.y = 0.0
	if to.length() < 0.05: return
	pony.set("steer_through_touch", true)
	if pony.has_method("face_direction"): pony.face_direction(to.normalized())
	var forward := -pony.global_basis.z
	forward.y = 0.0
	# Walk once she's turned most of the way toward him.
	if forward.normalized().dot(to.normalized()) > 0.85 and pony.has_method("set_desired_velocity"):
		pony.set_desired_velocity(to.normalized() * COME_SPEED * size)


func _stop_coming() -> void:
	if not is_instance_valid(_coming):
		_coming = null
		return
	if _coming.has_method("stop"): _coming.stop()
	_release(_coming)
	_coming = null


## Her navigator holds still (no wandering or schedule) while she walks up, as PonyAffection does.
func _claim(pony: Node3D) -> void:
	var nav: Node = pony.get_node_or_null("Navigator")
	if nav == null or nav.get("command_owner") == null: return
	_nav_owner = str(nav.get("command_owner"))
	_nav_wander = nav.get("wander_enabled") == true
	if nav.has_method("stay"): nav.stay()
	nav.set("command_owner", "kissing")
	nav.set("wander_enabled", false)


func _release(pony: Node3D) -> void:
	var nav: Node = pony.get_node_or_null("Navigator")
	if nav == null or str(nav.get("command_owner")) != "kissing": return
	if nav.has_method("stay"): nav.stay()
	nav.set("command_owner", _nav_owner)
	nav.set("wander_enabled", _nav_wander)


## The game's kiss, as try_kiss starts it once lips touch; this mod then drives it.
func _start(pony: Node3D, camera: Camera3D, vr := false) -> void:
	var affection: Node = pony.get_node_or_null("Affection")
	if affection == null: return
	var ok: bool = affection.begin("kiss", _kisser.mouth_world())
	# One attempt per hold, kissed back or not (a refusal is one event, as in the game).
	_kisser.set("_used_hold", true)
	if not ok: return
	_kisser.set("kisses", int(_kisser.get("kisses")) + 1)
	if str(affection.get("kind")) != "kiss": return # Turned away, asleep, or a filly's forehead kiss.
	affection.set("eye", camera.global_position)
	affection.set("face", camera.global_basis.orthonormalized())
	# Started before the kisser's tick: hidden from it until after_kisser hands it over.
	_kisser.set("_active", null)
	_mine = affection
	_met = false
	_mine_time = 0.0
	_vr_kiss = vr
	_bed_kiss = _in_seat()
	_far = 0.0
	_best_gap = INF
	_stall = 0.0
	_reach = _reach_for(pony, affection) if _scale_of(pony) >= TALL else null
	if _reach != null: _reach.set("want", true)
	if LAB_DEBUG: print("[kissing] start ", pony.name)


## Hoers size and up (reach.gd): her neck finishes the reach down to his lips after the game's
## kiss pose. One per pony, kept on her skeleton right after the kiss pose, idle between kisses.
const TALL := 2.0
const REACH_SCRIPT := preload("res://mods/kissing/reach.gd")
var _reach: Node


func _reach_for(pony: Node3D, affection: Node) -> Node:
	var pose: Variant = affection.get("pose")
	if not pose is Node or not is_instance_valid(pose) or (pose as Node).get_parent() == null: return null
	var sk: Node = (pose as Node).get_parent()
	var made: Node = sk.get_node_or_null("KissingReach")
	if made == null:
		made = REACH_SCRIPT.new()
		made.name = "KissingReach"
		made.set("mare", pony)
		made.set("affection", affection)
		sk.add_child(made)
	sk.move_child(made, (pose as Node).get_index() + 1)
	return made


func _reach_off() -> void:
	if is_instance_valid(_reach): _reach.set("want", false)
	_reach = null


# ---------------------------------------------------------------- driving the kiss

## After the kisser's tick (-19): her kiss handed back to it (so its button handling, and the
## game's "is he kissing" checks, see it) and the kisser's per-tick work done with scaled limits.
func after_kisser(delta: float) -> void:
	if _mine == null or not is_instance_valid(_kisser): return
	if not is_instance_valid(_mine) or str(_mine.get("kind")) != "kiss":
		_drop_mine()
		return
	_kisser.set("_active", _mine)
	var camera: Camera3D = _kisser.get("camera")
	var mare: Node3D = _mine.get("mare")
	if not is_instance_valid(camera) or not is_instance_valid(mare):
		_end_mine("lost")
		return
	_mine_time += delta
	var mouth: Vector3 = _kisser.mouth_world()
	var forward := -camera.global_basis.z.normalized()
	var deep: bool = _mine.get("deep") == true
	var lips: float = _mine.mouth_point().distance_to(mouth) if _mine.has_method("mouth_point") else INF
	var gap: float = minf(mare.kiss_contact_distance(mouth, forward), lips)
	var held := _held(gap, delta)
	var body: Variant = _kisser.get("body")
	if is_instance_valid(body) and (body.get("controls_locked") == true or body.get_meta("knocked_down", false)):
		_end_mine("controls locked")
		return
	if _kisser.get("controller") == null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_end_mine("mouse freed")
		return
	if mare.global_position.distance_to(camera.global_position) > KEEP * _scale_of(mare):
		_end_mine("too far")
		return
	if not _met:
		if gap <= CONTACT:
			_met = true
			_mine_time = 0.0
			if LAB_DEBUG: print("[kissing] lips met")
		elif not held or (not _bed_kiss and (_mine_time > APPROACH_SECONDS or _stalled(gap, delta))):
			_end_mine("let go" if not held else "out of reach")
			return
		else:
			# Light until their lips meet; the 0.6 s before it may turn deep counts from then.
			_mine.set("elapsed", 0.0)
			_mine.set("deep", false)
			deep = false
	elif not deep and (not held or gap > PULL_BACK):
		_end_mine("let go" if not held else "pulled back")
		return
	_mine.set("target", mouth)
	_mine.set("eye", camera.global_position)
	_mine.set("face", camera.global_basis.orthonormalized())
	if _kisser.has_method("_kiss_near"): _kisser.call("_kiss_near", true)
	# While she holds him in a deep kiss, he can't walk off (turning still works), as the kisser does.
	if is_instance_valid(body):
		if deep: body.set_meta("kiss_hold", true)
		elif body.has_meta("kiss_hold"): body.remove_meta("kiss_hold")
	_rear_tick(mare, camera)
	_guard_tick(mare, camera)


## Her lips have stopped getting closer to his (her neck at its limit): over each STALL_SECONDS
## window they must close by STALL_GAIN metres, or she gives up (after a first STALL_SECONDS).
const STALL_SECONDS := 1.0
const STALL_GAIN := 0.02
var _best_gap := INF # The gap at the start of the current window.
var _stall := 0.0 # Seconds into the current window.


func _stalled(gap: float, delta: float) -> bool:
	_stall += delta
	if _stall < STALL_SECONDS: return false
	var stuck := _mine_time > 1.5 and gap > _best_gap - STALL_GAIN
	_best_gap = gap
	_stall = 0.0
	return stuck


## Desktop: K still held (the kisser's latch). VR: still leaning in.
func _held(gap: float, delta: float) -> bool:
	if not _vr_kiss: return _kisser.get("_down") == true
	_far = _far + delta if gap > (BED_REACH + 0.1 if _bed_kiss and not _met else LEAN_BREAK) else 0.0
	return _far < 0.3 or _kisser.get("_down") == true


func _end_mine(why: String) -> void:
	if LAB_DEBUG: print("[kissing] ended: ", why)
	if is_instance_valid(_kisser):
		_kisser.set("_active", _mine)
		_kisser.call("_end_contact")
	_kiss_over()


## Her kiss ended by itself (the deep kiss runs out, or the kisser's button ended it).
func _drop_mine() -> void:
	if is_instance_valid(_kisser):
		if _kisser.get("_active") == _mine or not is_instance_valid(_kisser.get("_active")): _kisser.call("_end_contact")
	_kiss_over()


## After a kiss she steps back out of his face (STEP_BACK_SECONDS at most): she ends it with her
## head where his eyes are, and her neck and chest right behind it.
const STEP_BACK_SECONDS := 2.5
const STEP_BACK_SPEED := 0.35
var _stepping_back: Node3D
var _step_back_left := 0.0


func _kiss_over() -> void:
	var mare: Variant = _mine.get("mare") if is_instance_valid(_mine) else null
	_mine = null
	_reach_off()
	_rear_off()
	if is_instance_valid(_guard): _guard.set("active", false)
	if mare is Node3D and is_instance_valid(mare):
		if not _still(mare): _stepping_back = mare
		_step_back_left = STEP_BACK_SECONDS


## Her step back, from after_affection (after her Affection, before her body moves).
func _step_back(delta: float) -> void:
	if not is_instance_valid(_stepping_back): return
	_step_back_left -= delta
	var busy: bool = is_instance_valid(_mine) or bool(_stepping_back.get("sleeping")) or (_stepping_back.has_method("is_held") and _stepping_back.is_held())
	if busy or _step_back_left <= 0.0 or not _face_close(_stepping_back) or not _stepping_back.has_method("back_up"):
		if _stepping_back.has_method("stop") and not busy: _stepping_back.stop()
		_stepping_back = null
		return
	_stepping_back.back_up(STEP_BACK_SPEED * _scale_of(_stepping_back))


# ---------------------------------------------------------------- desktop: bending down

## A standing Anon's lips are well above a Canon pony's (Celestia's by about 35 cm), more than
## her neck can reach, so he bends down to her as Ctrl's crouch does: while she comes to him and
## through the kiss, the desktop player's standing eye height (desktop_player.gd _stand_eye, which
## its crouch ease follows) is lowered to just above her lips, then put back. A pony taller than
## him lowers her own head; he doesn't stretch up.
const BEND_ABOVE := 0.12 # His eyes this far above her lips.
const BEND_MIN := 0.55 # Never lower than a crouch (desktop_player CROUCH_RATIO).
var _bend_pony: Node3D
var _stand_eye := -1.0
var _bend_lips := 0.0


func _desktop_bend() -> void:
	if not is_instance_valid(_kisser) or _kisser.get("controller") != null: return
	var body: Variant = _kisser.get("body")
	if not is_instance_valid(body) or body.get("_stand_eye") == null: return
	if _in_seat():
		_unbend(body)
		return
	var pony: Node3D = _coming
	if pony == null and is_instance_valid(_coming_rest): pony = _coming_rest
	if pony == null and is_instance_valid(_mine): pony = _mine.get("mare")
	if not is_instance_valid(pony):
		# After a kiss her face is still right at his: standing straight up would take his eyes
		# through her head (her horn, her forelock). He stays bent until there's room, which is
		# as soon as either of them steps back.
		if _bend_since < 0: _bend_since = Time.get_ticks_msec()
		var waited := (Time.get_ticks_msec() - _bend_since) / 1000.0
		if is_instance_valid(_bend_pony) and _face_close(_bend_pony) and waited < UNBEND_WAIT: return
		_unbend(body)
		return
	_bend_since = -1
	if _stand_eye < 0.0: _stand_eye = float(body.get("_stand_eye"))
	# Her lips' height as she stands, taken once as he starts to bend: the bend must not chase
	# her lips as they reach up to his.
	if pony != _bend_pony:
		_bend_pony = pony
		var affection: Node = pony.get_node_or_null("Affection")
		var at: Vector3 = affection.mouth_point() if affection != null and affection.has_method("mouth_point") else pony.listen_point()
		_bend_lips = at.y - pony.global_position.y
	var want := pony.global_position.y + _bend_lips - (body as Node3D).global_position.y + BEND_ABOVE
	# A deep kiss with a partner: he straightens up and she rises with him, her hooves on his
	# shoulders (the game's own supported rear at Canon size, rear.gd above it).
	if _rearing(pony):
		want = _stand_eye
		# A mare too small to reach a standing Anon's shoulders: he stays bent to where she can.
		# At Canon he bends less and her hooves go on his chest (bending all the way put his eyes in her).
		if is_instance_valid(_rear) and float(_rear.get("eye_for_shoulders")) < INF:
			var lift := CHEST_LIFT if _rear.get("chest_mode") else 0.0
			want = minf(want, float(_rear.get("eye_for_shoulders")) + lift - (body as Node3D).global_position.y)
	_bend_to = clampf(want, _stand_eye * BEND_MIN, _stand_eye)


## Deep kisses with a partner (dating or closer), below Hoers size, rise into a rear: she stands
## on her hind legs, hooves on his shoulders. Hoers size keeps the bow (reach.gd).
## Below this size (Canon) the rear puts her hooves on his chest and he stays upright.
const CHEST_BELOW := 1.2
const CHEST_LIFT := 0.15 # He bends only to this far (m) above where her hooves would reach his shoulders.
const REAR_STAGES := ["dating", "engaged", "married"]
func _rearing(pony: Node3D) -> bool:
	if not rear_enabled or _still(pony) or not is_instance_valid(_mine) or _mine.get("mare") != pony or _mine.get("deep") != true: return false
	if _scale_of(pony) >= TALL: return false
	var runtime: Variant = pony.get_meta("relationship_runtime") if pony.has_meta("relationship_runtime") else null
	var bonds: Variant = runtime.get("bonds") if runtime is Object else null
	if bonds == null or not bonds.has_method("record_for"): return false
	var record: Variant = bonds.record_for(str(pony.get_meta("relationship_id", "")))
	return record is Dictionary and str((record as Dictionary).get("stage", "")) in REAR_STAGES


## Her face within UNBEND_ROOM (flat, times her size) of his eyes.
const UNBEND_ROOM := 0.45
## He straightens up after at most this long (s) even if she stays close (she had stood just
## inside UNBEND_ROOM and left him bent for good).
const UNBEND_WAIT := 2.5
var _bend_since := -1
func _face_close(pony: Node3D) -> bool:
	var camera: Variant = _kisser.get("camera")
	if not camera is Camera3D or not pony.has_method("listen_point"): return false
	var to: Vector3 = pony.listen_point() - (camera as Camera3D).global_position
	to.y = 0.0
	return to.length() < UNBEND_ROOM * _scale_of(pony)


func _unbend(body: Variant) -> void:
	_bend_pony = null
	_bend_to = -1.0
	_stand_eye = -1.0


## His eye height while bent, set after the player's own tick (desktop_player.gd eases
## _eye_height toward _stand_eye): lowering _stand_eye itself had left his body standing (the
## avatar crouches by how far _eye_height is under _stand_eye), so his eyes sank into his chest.
var _bend_to := -1.0
var _bend_eye := -1.0
const BEND_EASE := 6.0

## A resting pony's kiss: the game's kiss turns her body, steps her in or backs her off
## (pony_affection.gd _steer), and any of those stands her up; its body_turn and step_after
## settings are zeroed while one lasts, then put back.
var _game_steer := {}

func _hold_still(on: bool) -> void:
	var settings: Dictionary = AFFECTION_POSE.kiss_settings()
	if on and _game_steer.is_empty():
		_game_steer = {"body_turn": settings.get("body_turn", 0.0), "step_after": settings.get("step_after", 0.0)}
		settings["body_turn"] = 0.0
		settings["step_after"] = 0.0
	elif not on and not _game_steer.is_empty():
		for key: String in _game_steer: settings[key] = _game_steer[key]
		_game_steer = {}
const LEAN_SPEED := 0.25
var _desk_lean := 0.0
func after_player(delta: float) -> void:
	if _mine == null and _game_steer.is_empty() and _seat_lean_m == 0.0 and _bend_to < 0.0:
		_bend_eye = -1.0
		return
	if not is_instance_valid(_kisser): return
	_hold_still(is_instance_valid(_mine) and _still(_mine.get("mare")))
	_seat_lean(delta)
	var body: Variant = _kisser.get("body")
	if _bend_to < 0.0 or not is_instance_valid(body) or body.get("_eye_height") == null:
		_bend_eye = -1.0
		return
	if _bend_eye < 0.0: _bend_eye = float(body.get("_eye_height"))
	_bend_eye = lerpf(_bend_eye, _bend_to, minf(1.0, BEND_EASE * delta))
	body.set("_eye_height", _bend_eye)
	if body.has_method("_set_eye_y"): body.call("_set_eye_y", _bend_eye)


# ---------------------------------------------------------------- VR: leaning in

func _vr_lean(camera: Camera3D, delta: float) -> void:
	# 1.2.14: the lock is cleared whatever set it, once no kiss runs, the button is up and he has
	# pulled back. A kiss she started herself (pony_kisser.gd begin_from_pony) sets it too and
	# nothing cleared it, so after her first kiss leaning in never worked again until a reload.
	if _kisser.get("_used_hold") == true and _kisser.get("_down") != true and _mine == null \
			and not is_instance_valid(_kisser.get("_active")) and not _lean_close(camera, LEAN_REARM):
		_kisser.set("_used_hold", false)
	if _hug_to_kiss(camera, delta): return
	if not _can_start() or _kisser.get("_down") == true:
		_lean_time = 0.0
		_lean_log(camera)
		return
	var mouth: Vector3 = _kisser.mouth_world()
	var forward := -camera.global_basis.z.normalized()
	var near: Node3D = null
	for pony: Variant in _kisser.get("ponies"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree() or not (pony as Node3D).is_visible_in_tree(): continue
		if pony.has_method("is_held") and pony.is_held(): continue
		if (pony as Node).get_meta("cuddle_active", false): continue
		if (pony as Node3D).global_position.distance_to(camera.global_position) > KEEP * _scale_of(pony): continue
		if _lip_gap(pony, mouth, forward) <= LEAN_REACH:
			near = pony
			break
	if near == null or near != _lean_pony:
		_lean_pony = near
		_lean_time = 0.0
		return
	_lean_time += delta
	if _lean_time < LEAN_SECONDS: return
	_lean_time = 0.0
	_lean_pony = null
	_start(near, camera, true)
	if _mine == null: _kisser.set("_used_hold", false) # Turned away: another lean may try again.


## 1.2.16, VR: in a hug (the game starts one when his arms are round her, easily done seated with
## his controllers at her sides) no kiss could start, so leaning in did nothing (VR player's log:
## "a hug is running"). Leaning his lips to hers for LEAN_SECONDS ends the hug and starts the kiss.
var _hug_lean := 0.0

func _hug_to_kiss(camera: Camera3D, delta: float) -> bool:
	var hug: Variant = _kisser.get("_active")
	if not hug is Node or not is_instance_valid(hug) or str((hug as Node).get("kind")) != "hug" \
			or _kisser.get("_down") == true:
		_hug_lean = 0.0
		return false
	var pony: Variant = (hug as Node).get("mare")
	if not pony is Node3D or not is_instance_valid(pony) or _lip_gap(pony, _kisser.mouth_world(), -camera.global_basis.z.normalized()) > LEAN_REACH:
		_hug_lean = 0.0
		return false
	_hug_lean += delta
	if _hug_lean < LEAN_SECONDS: return true
	_hug_lean = 0.0
	_kisser.call("_end_contact")
	_kisser.set("_hug_used", true) # No new hug straight away from the same embrace.
	_kisser.set("_used_hold", false)
	_start(pony, camera, true)
	if _mine == null: _kisser.set("_used_hold", false)
	return true


## He is lying down (a bed, or reclined on a couch: desktop_player.gd _couch_rest, the shared
## nap's meta), not sitting up: bed kisses keep 1.2.17's reach and no lean.
func _lying_down() -> bool:
	var body: Variant = _kisser.get("body") if is_instance_valid(_kisser) else null
	if not is_instance_valid(body): return false
	var rest: Variant = (body as Node).get("_couch_rest")
	return (rest is Node and is_instance_valid(rest)) or (body as Node).has_meta("shared_nap_surface") or (body as Node).get_meta("couch_sleeping", false)


## 1.2.18, desktop, a kiss in a seat (sitting up): his view leans toward her lips (level, up to
## SEAT_LEAN_MAX) until they meet, holds through the kiss, and eases back after: what a VR player
## does with his head. Her face stays off his eyes (guard.gd); the player script never moves his
## camera sideways, so the offset is added to where it was and taken off again.
const SEAT_LEAN_MAX := 0.35
const SEAT_LEAN_SPEED := 0.3
var _seat_lean_m := 0.0
var _seat_lean_dir := Vector3.ZERO # Body-local, level.

func _seat_lean(delta: float) -> void:
	var camera: Variant = _kisser.get("camera")
	var body: Variant = _kisser.get("body")
	if _kisser.get("controller") != null or not camera is Camera3D or not is_instance_valid(body) or (camera as Node).get_parent() != body:
		return
	var want := 0.0
	var mare: Variant = _mine.get("mare") if is_instance_valid(_mine) else null
	if _bed_kiss and not _lying_down() and mare is Node3D and is_instance_valid(mare):
		if _seat_lean_m <= 0.0 or _seat_lean_dir == Vector3.ZERO:
			var lips: Vector3 = _mine.call("mouth_point") if _mine.has_method("mouth_point") else (mare as Node3D).global_position
			var to := (body as Node3D).global_transform.affine_inverse().basis * (lips - (camera as Camera3D).global_position)
			to.y = 0.0
			_seat_lean_dir = to.normalized() if to.length() > 0.01 else Vector3.ZERO
		want = _seat_lean_m if _met else SEAT_LEAN_MAX
	var before := _seat_lean_m
	_seat_lean_m = move_toward(_seat_lean_m, want, SEAT_LEAN_SPEED * delta)
	if is_equal_approx(before, _seat_lean_m) and _seat_lean_m <= 0.0: return
	var shift := _seat_lean_dir * (_seat_lean_m - before)
	(camera as Camera3D).position.x += shift.x
	(camera as Camera3D).position.z += shift.z
	if _seat_lean_m <= 0.0: _seat_lean_dir = Vector3.ZERO


## Any pony's lips within `reach` of his.
func _lean_close(camera: Camera3D, reach: float) -> bool:
	var mouth: Vector3 = _kisser.mouth_world()
	var forward := -camera.global_basis.z.normalized()
	for pony: Variant in _kisser.get("ponies"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree(): continue
		if _lip_gap(pony, mouth, forward) <= reach: return true
	return false


## 1.2.15: his mouth to her muzzle (the game's kiss contact) or to her lips, whichever is closer.
## The contact check gives up when his mouth is behind her face's plane; with his hands near her
## face she lifts her head for petting, his mouth ends up under her chin, and leaning in never
## fired however close he came (VR player report and video, mods/bugs/kissing/).
func _lip_gap(pony: Node, mouth: Vector3, forward: Vector3) -> float:
	var gap: float = pony.kiss_contact_distance(mouth, forward)
	var affection: Node = pony.get_node_or_null("Affection")
	if affection != null and affection.has_method("mouth_point"):
		gap = minf(gap, (affection.mouth_point() as Vector3).distance_to(mouth))
	return gap


## VR: when his lips are near a pony's but leaning in can't start, why (every few seconds in the
## game log), for players' bug reports.
const LEAN_LOG_SECONDS := 3.0
var _lean_logged := -100.0

func _lean_log(camera: Camera3D) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _lean_logged < LEAN_LOG_SECONDS or not _lean_close(camera, LEAN_REACH * 2.0): return
	_lean_logged = now
	var why := []
	if _kisser.get("_down") == true: why.append("kiss button held")
	if _kisser.get("_used_hold") == true: why.append("one-kiss lock on")
	if is_instance_valid(_kisser.get("_active")): why.append("a %s is running" % str(_kisser.get("_active").get("kind")))
	if _in_seat(): why.append("in a seat or bed")
	var body: Variant = _kisser.get("body")
	if is_instance_valid(body) and body.get("controls_locked") == true: why.append("controls locked")
	print("[kissing] VR lean-in not starting: %s" % (", ".join(why) if not why.is_empty() else "unknown"))


# ---------------------------------------------------------------- remembering

## Every kiss, the game's own included: her reactions (hybrid_mare physical_reaction) say what
## happened. Her own memory of it is the game's (director_contacts); this tells the ponies nearby.
func _hook_ponies() -> void:
	for pony: Variant in _kisser.get("ponies"):
		if not is_instance_valid(pony) or _hooked.has(pony) or not pony.has_signal("physical_reaction"): continue
		var node: Node3D = pony
		node.physical_reaction.connect(func(kind: String) -> void: _reaction(node, kind))
		_hooked[pony] = true
		# Her excitement as a build-up (feelings.gd), shown by her horn, wings or hooves.
		if node.get_node_or_null("KissingFeelings") == null:
			var feelings: Node = FEELINGS.new()
			feelings.name = "KissingFeelings"
			feelings.set("mare", node)
			node.add_child(feelings)


const FEELINGS := preload("res://mods/kissing/feelings.gd")


func _reaction(pony: Node3D, kind: String) -> void:
	match kind:
		"kiss": _pending[pony] = {"deep": false, "deep_at": -1}
		"deep_kiss":
			if not _pending.has(pony): _pending[pony] = {"deep": true, "deep_at": Time.get_ticks_msec()}
			elif not _pending[pony].deep:
				_pending[pony].deep = true
				_pending[pony].deep_at = Time.get_ticks_msec()
		"kiss_refused": _record(pony, "refused")


func _flush_pending() -> void:
	for pony: Variant in _pending.keys():
		if not is_instance_valid(pony):
			_pending.erase(pony)
			continue
		var affection: Node = (pony as Node).get_node_or_null("Affection")
		if affection != null and str(affection.get("kind")) == "kiss": continue
		var row: Dictionary = _pending[pony]
		_pending.erase(pony)
		var long := bool(row.deep) and int(row.get("deep_at", -1)) >= 0 and Time.get_ticks_msec() - int(row.deep_at) >= int(LONG_DEEP * 1000.0)
		_record(pony, "deep" if row.deep else ("forehead" if _forehead(pony) else "kiss"), long)


func _forehead(pony: Node3D) -> bool:
	var identity: Variant = pony.get("identity")
	if identity != null and identity.get("filly") == true: return true
	var form := load("res://world/life/player_form.gd")
	return form != null and form.is_young(form.active(get_tree()))


## What the ponies who saw it remember (world_context.record "kissing", witnesses only).
const LINES := {
	"kiss": "You saw Anon kiss %s.",
	"deep": "You saw Anon and %s share a long, deep kiss. You may bring it up in your own way.",
	"forehead": "You saw %s get a kiss on the forehead from Anon.",
	"refused": "You saw Anon try to kiss %s, but she turned her face away.",
}
## 1.2.17: what she remembers herself, seen or not ("affection", as the game's own "You kissed Anon.").
const HER_LINES := {
	"kiss": "Anon gave you a short kiss.",
	"deep": "You and Anon shared a long, deep kiss.",
	"forehead": "Anon kissed you on the forehead.",
}
## 1.2.17: the note on her profile's newest kiss row (pony_impressions.gd changes), or the row a
## forehead kiss gets (the game logs none for one).
const PROFILE_NOTES := {"kiss": "short kiss", "deep": "deep kiss"}
const FOREHEAD_ROW := "a kiss on the forehead"
const FACTS_CLOCK := preload("res://world/mechanics/facts.gd")
## 1.2.17: a deep kiss this long (s) is a long deep kiss: one pony who saw it says something there
## and then, in her own words and personality (conversation_director queue_generated_intent).
const LONG_DEEP := 4.0
const BLURT_GAP := 120.0 # At most one such remark this often, whoever says it.
var _blurted_at := -1000000000


func _record(pony: Node3D, what: String, long := false) -> void:
	var game: Variant = Mods.game
	if not is_instance_valid(game): return
	var memory: Variant = game.get("world_context")
	var director: Variant = game.get("director")
	if memory == null or director == null or not memory.has_method("record"): return
	var cast: Variant = director.get("characters")
	if not cast is Dictionary: return
	var id := ""
	for key: Variant in cast:
		if (cast[key] as Dictionary).get("node") == pony: id = str(key)
	if id.is_empty(): return
	var now := Time.get_ticks_msec()
	if now - int(_recorded.get(pony, -1000000000)) < int(RECORD_GAP * 1000.0): return
	_recorded[pony] = now
	var identity: Variant = pony.get("identity")
	var name := str(identity.get("display_name")) if identity != null else id
	var stallion: bool = identity != null and identity.get("stallion") == true
	# Hers.
	if HER_LINES.has(what): memory.call("record", "affection", HER_LINES[what], [id, "player"], [id, "player"])
	_note_profile(memory, id, what)
	# The witnesses'.
	var witnesses := []
	var nearest := ""
	var nearest_m := INF
	for key: Variant in cast:
		var other: Variant = (cast[key] as Dictionary).get("node")
		if other == pony or not other is Node3D or not is_instance_valid(other): continue
		var metres := (other as Node3D).global_position.distance_to(pony.global_position)
		if metres > WITNESS_RANGE: continue
		witnesses.append(str(key))
		if metres < nearest_m and other.get("sleeping") != true: nearest = str(key); nearest_m = metres
	if witnesses.is_empty(): return
	var text: String = LINES[what] % name
	if stallion: text = text.replace(" she ", " he ").replace(" her ", " his ")
	memory.call("record", "kissing", text, witnesses, [id, "player"])
	if LAB_DEBUG: print("[kissing] recorded ", witnesses, " ", text)
	if long and what == "deep" and not nearest.is_empty(): _blurt(director, cast, nearest, id, name)


## Her newest kiss row on her profile gets what kind it was; a forehead kiss gets a row of its own.
func _note_profile(memory: Variant, id: String, what: String) -> void:
	var impressions: Variant = memory.get("impressions")
	if not impressions is Object or not is_instance_valid(impressions): return
	var changes: Variant = impressions.get("changes")
	if not changes is Dictionary: return
	if what == "forehead":
		if impressions.has_method("_log_change"): impressions.call("_log_change", id, 0, 0, FOREHEAD_ROW, "")
	elif PROFILE_NOTES.has(what):
		var rows: Variant = (changes as Dictionary).get(id)
		if not rows is Array or (rows as Array).is_empty() or not (rows as Array)[-1] is Dictionary: return
		var last: Dictionary = (rows as Array)[-1]
		var today := int(FACTS_CLOCK.clock().day)
		if str(last.get("why", "")) not in ["kiss", "her_kiss"] or int(last.get("day", -2)) != today: return
		var note := str(last.get("note", ""))
		last["note"] = (PROFILE_NOTES[what] if note.is_empty() else (PROFILE_NOTES[what] + "; " + note)).left(60)
	else: return
	if impressions.has_method("_save"): impressions.call("_save")


## One pony who saw a long deep kiss reacts out loud, in character. A line the director generates
## and speaks when it can; dropped if she has wandered off or is busy talking by then.
func _blurt(director: Variant, cast: Dictionary, witness: String, kissed: String, name: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _blurted_at < int(BLURT_GAP * 1000.0) or not director.has_method("queue_generated_intent"): return
	if director.has_method("participant_busy") and bool(director.call("participant_busy", witness)): return
	var node: Variant = (cast.get(witness, {}) as Dictionary).get("node")
	if not node is Node3D: return
	var intent := "You just watched Anon and %s share a long, deep kiss right in front of you. React out loud in a line or two, true to your personality and how you feel about them both: you might tease, gush, blush, cheer, grumble, approve or disapprove. Talk to Anon, to %s, or to yourself." % [name, name]
	var valid := func() -> bool:
		var camera: Variant = _kisser.get("camera") if is_instance_valid(_kisser) else null
		return is_instance_valid(node) and node.get("sleeping") != true and camera is Node3D \
			and (node as Node3D).global_position.distance_to((camera as Node3D).global_position) <= WITNESS_RANGE * 1.5
	if bool(director.call("queue_generated_intent", witness, intent, "kissing-blurt:%s:%s:%d" % [witness, kissed, now], valid, Callable(), true)):
		_blurted_at = now
		if LAB_DEBUG: print("[kissing] %s will comment on the kiss" % witness)


func _exit_tree() -> void:
	_idle.detach()
	_hold_still(false)
	var cam: Variant = _kisser.get("camera") if is_instance_valid(_kisser) else null
	if cam is Camera3D and _seat_lean_m > 0.0: # Take a lean still on back off his view.
		(cam as Camera3D).position.x -= _seat_lean_dir.x * _seat_lean_m
		(cam as Camera3D).position.z -= _seat_lean_dir.z * _seat_lean_m
	if is_instance_valid(_guard): _guard.set("active", false)
	_stop_coming()
	_reach_off()
	_rear_off()
	# Switched off: the reach modifiers come off the ponies too.
	for pony: Variant in _hooked:
		if not is_instance_valid(pony): continue
		var sk: Variant = (pony as Node).get("skeleton")
		if sk is Node and is_instance_valid(sk) and (sk as Node).get_node_or_null("KissingReach") != null:
			(sk as Node).get_node("KissingReach").queue_free()
		var feelings: Node = (pony as Node).get_node_or_null("KissingFeelings")
		if feelings != null: feelings.queue_free()
		if sk is Node and is_instance_valid(sk) and (sk as Node).get_node_or_null("KissingGuard") != null:
			(sk as Node).get_node("KissingGuard").queue_free()
		if sk is Node and is_instance_valid(sk) and (sk as Node).get_node_or_null("KissingRear") != null:
			(sk as Node).get_node("KissingRear").queue_free()
	if is_instance_valid(_kisser):
		if _mine != null: _end_mine("mod off")
		_unbend(_kisser.get("body"))


# ---------------------------------------------------------------- rising into his arms

## A deep kiss with a partner, below Hoers size (_rearing): she first steps to where her hooves
## will land on his shoulders, then rises on her hind legs (rear.gd), while the game's own
## supported rear (affection_pose.gd kiss_settings "rear") is switched off so the two don't
## both turn her body.
const REAR_SCRIPT := preload("res://mods/kissing/rear.gd")
const AFFECTION_POSE := preload("res://world/relationships/affection_pose.gd")
const REAR_PLACE_SECONDS := 2.5 # Most she spends stepping into place before rising anyway.
const REAR_PLACED := 0.05
var _rear: Node
var _rear_placing := 0.0
var _game_rear := -1.0


func _rear_tick(mare: Node3D, camera: Camera3D) -> void:
	if not _rearing(mare):
		if is_instance_valid(_rear): _rear.set("want", false)
		_game_rear_back()
		return
	if not is_instance_valid(_rear) or _rear.get("mare") != mare:
		_rear = _rear_for(mare)
		if LAB_DEBUG: print("[kissing] rear node: ", _rear)
		_rear_placing = 0.0
		if _rear == null: return
	_rear.set("eye", camera.global_position)
	_rear.set("chest_mode", _scale_of(mare) < CHEST_BELOW)
	_rear.set("face", camera.global_basis.orthonormalized())
	# The game's rear off while hers runs.
	var settings: Dictionary = AFFECTION_POSE.kiss_settings()
	if _game_rear < 0.0: _game_rear = float(settings.get("rear", 1.0))
	settings["rear"] = 0.0
	if _rear.get("want") != true and (absf(float(_rear.get("step_need"))) <= REAR_PLACED * _scale_of(mare) or _rear_placing > REAR_PLACE_SECONDS):
		_rear.set("want", true)
		if LAB_DEBUG: print("[kissing] rising (placed in %.1fs, chest=%s)" % [_rear_placing, _rear.get("on_chest")])


func _rear_for(mare: Node3D) -> Node:
	var affection: Node = mare.get_node_or_null("Affection")
	var pose: Variant = affection.get("pose") if affection != null else null
	if not pose is Node or (pose as Node).get_parent() == null: return null
	var sk: Node = (pose as Node).get_parent()
	var made: Node = sk.get_node_or_null("KissingRear")
	if made == null:
		made = REAR_SCRIPT.new()
		made.name = "KissingRear"
		made.set("mare", mare)
		made.set("affection", affection)
		sk.add_child(made)
	sk.move_child(made, (pose as Node).get_index() + 1)
	return made if made.call("ready_to_use") else null


## After her Affection steers (-4): before she rises she walks to her spot; once up, she holds it.
func _rear_steer(delta: float) -> void:
	if not is_instance_valid(_rear) or not is_instance_valid(_mine) or _mine.get("mare") != _rear.get("mare"): return
	var mare: Node3D = _rear.get("mare")
	var camera: Variant = _kisser.get("camera") if is_instance_valid(_kisser) else null
	if not _rearing(mare) or not camera is Camera3D: return
	var to: Vector3 = (camera as Camera3D).global_position - mare.global_position
	to.y = 0.0
	if to.length() < 0.05: return
	if _rear.get("want") == true or float(_rear.get("weight")) > 0.0:
		if mare.has_method("face_direction"): mare.face_direction(to.normalized())
		return
	_rear_placing += delta
	var need := float(_rear.get("step_need"))
	if need > 0.0 and mare.has_method("set_desired_velocity"): mare.set_desired_velocity(to.normalized() * clampf(need * 2.0, 0.08, 0.35) * _scale_of(mare))
	elif need < 0.0 and mare.has_method("back_up"): mare.back_up(clampf(-need * 2.0, 0.08, 0.35) * _scale_of(mare))


func _rear_off() -> void:
	if is_instance_valid(_rear): _rear.set("want", false)
	_game_rear_back()


func _game_rear_back() -> void:
	if _game_rear < 0.0: return
	AFFECTION_POSE.kiss_settings()["rear"] = _game_rear
	_game_rear = -1.0


# ---------------------------------------------------------------- keeping clear of his eyes

## Her face off his eyes (guard.gd), after every kiss pose writer; one per pony, idle between kisses.
const GUARD_SCRIPT := preload("res://mods/kissing/guard.gd")
var _guard: Node


func _guard_tick(mare: Node3D, camera: Camera3D) -> void:
	var affection: Node = mare.get_node_or_null("Affection")
	var pose: Variant = affection.get("pose") if affection != null else null
	if not pose is Node or (pose as Node).get_parent() == null: return
	var sk: Node = (pose as Node).get_parent()
	if not is_instance_valid(_guard) or _guard.get("mare") != mare:
		if is_instance_valid(_guard): _guard.set("active", false)
		_guard = sk.get_node_or_null("KissingGuard")
		if _guard == null:
			_guard = GUARD_SCRIPT.new()
			_guard.name = "KissingGuard"
			_guard.set("mare", mare)
			_guard.set("affection", affection)
			sk.add_child(_guard)
	# After the kiss pose and anything that fits her to him (reach.gd, rear.gd).
	var after: int = (pose as Node).get_index()
	for name: String in ["KissingReach", "KissingRear"]:
		var other: Node = sk.get_node_or_null(name)
		if other != null: after = maxi(after, other.get_index())
	if _guard.get_index() != after + 1 and _guard.get_index() <= after: sk.move_child(_guard, after + 1 if after + 1 < sk.get_child_count() else -1)
	_guard.set("eye", camera.global_position)
	_guard.set("active", true)



## Personal space (after her Affection steers, before she moves): her neck's root and her chest
## stay this far (times her size) from his eyes. Closer, she backs up instead of stepping in; at
## Hoers size she had walked on until he was under her chest, and rearing at Same height put
## her chest round his eyes.
const ROOM_NECK := 0.24
const ROOM_CHEST := 0.32
const ROOM_SPEED := 0.3


func _personal_space() -> void:
	var mare: Node3D = null
	if is_instance_valid(_mine): mare = _mine.get("mare")
	elif is_instance_valid(_coming): mare = _coming
	if not is_instance_valid(mare) or not is_instance_valid(_kisser) or _still(mare): return
	var camera: Variant = _kisser.get("camera")
	var sk: Variant = mare.get("skeleton")
	if not camera is Camera3D or not sk is Skeleton3D: return
	var eye: Vector3 = (camera as Camera3D).global_position
	var size := _scale_of(mare)
	var short := 0.0
	for pair: Array in [["pony_neck1", ROOM_NECK], ["pony_spine3", ROOM_CHEST]]:
		var bone: int = (sk as Skeleton3D).find_bone(pair[0])
		if bone < 0: continue
		var at: Vector3 = (sk as Skeleton3D).global_transform * (sk as Skeleton3D).get_bone_global_pose(bone).origin
		short = maxf(short, float(pair[1]) * size - at.distance_to(eye))
	if short <= 0.0: return
	if mare.has_method("back_up"): mare.back_up(clampf(short * 3.0, 0.1, 1.0) * ROOM_SPEED * size)
	if LAB_DEBUG and Engine.get_physics_frames() % 15 == 0: print("[kissing] too close by %.2f m: backing up" % short)
