extends Node
## Carrying ponies in magic, for a pony player of every race. The game lifts a pony in magic two ways, both through the
## shared magic hold (player/magic_hands/telekinesis_hold.gd: her own chest hold, pony_hold_api.gd, so every carry event
## of hers fires): a unicorn's G telekinesis (player/unicorn_telekinesis.gd, unicorns only) and the seated-VR wisps
## (every race). This opens the G lift of ponies to every race on the desktop and in seated VR, with the human's
## keys: G on a pony lifts her into the magic (held, the bridal carry), G again sets her down (or lays her in the bed in
## view), the carry-turn key (B) tapped turns her round and held switches to and from the bridal carry. No size limit.
## The glow is the game's own: a unicorn's horn magic, else the bare aura in the pony's magic colour
## (briefcase_magic.gd's colour for held things, UnicornMagic.color_for).
## Her side is the game's: "carried" after 5 s and "carried_away" after 1.5 m (carry_reaction.gd); drowsy and asleep
## in the bridal carry past her bedtime, laid in a bed (cradle_rest.gd); set down over a bed, a pony comfortable with
## the player lies in it (cradle_rest.gd AWAKE_SET_DOWN). A pony who does not want to be carried struggles free
## (carry_struggle.gd): the game ties that to Anon's hands only (its _carrier), so once she is held this sets her
## struggle's own wants_down from its own unwilling() rule, and the game does the rest (squirm, break free, record,
## a buck when picked up again soon). Objects stay where they were: a unicorn's G still lifts them.

const HOLD := preload("res://player/magic_hands/telekinesis_hold.gd")
const UNICORN_MAGIC := preload("res://world/characters/magic/unicorn_magic.gd")
const STRUGGLE := preload("res://world/characters/locomotion/carry_struggle.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const OWNER := preload("res://player/desktop_action_owner.gd")
## unicorn_telekinesis.gd: the reach of the lift and the nearest she floats (m).
const RANGE := 8.0
const MIN_DISTANCE := 1.3
## interactor.gd: a key held this long is a hold; her turn takes this long.
const KEY_HOLD_SECONDS := 0.35
const FACING_TURN_SECONDS := 0.45
## interactor.gd CRADLE_YAW: in the bridal carry her heading is a quarter turn to the left of the view.
const CRADLE_YAW := PI * 0.5
## The bridal carry in magic: the middle of her barrel this far ahead of the eyes and below them (m, times the
## player's size), turned with the heading only, so looking up or down does not swing her.
const CRADLE_AHEAD := 1.0
const CRADLE_DOWN := 0.12
## The glow on her (the setting "Carry glow", settings.gd). The game's aura is a disc the size of the pony drawn over
## everything, unshaded (world/characters/magic/magic_aura.gd): a pony held a metre from the eyes fills much of the view.
## "full": the game's aura throughout, at the seated-VR wisps' strength for a thing held at arm's length
## (magic_hand.gd HELD_AURA). "subtle" (the default): it flashes at GLOW_FLASH as she is lifted, holds GLOW_HOLD, then
## eases over GLOW_FADE to a faint rim (GLOW_FAINT, its sparkles at GLOW_SPARKLES of their rate), and flashes again for
## GLOW_PUT_DOWN as she leaves the magic. "off": none. Only this carry: the unicorn's telekinesis on objects and the
## VR wisps keep the game's look.
const HELD_AURA := 0.6
const GLOW_FLASH := 1.0
const GLOW_HOLD := 0.2
const GLOW_FADE := 0.6
const GLOW_FAINT := 0.08
const GLOW_SPARKLES := 0.06
const GLOW_PUT_DOWN := 0.3
const GLOW_PUT_DOWN_STRENGTH := 0.7
## The bridal kiss (interactor.gd _update_kiss_lift, pony_carry.gd kiss_reach_goal): K held with her cradled and welcoming
## a kiss, her neck reaches up to his muzzle as in the human's arms; the hold is only the interface, so she also floats
## in until her lips meet his muzzle (the game's kisser, pony_kisser.gd, starts the kiss at 5.5 cm), at KISS_PULL_RATE
## of what is left per second, at most KISS_PULL_MAX (m, times the player's size). She floats back out after.
const KISS_PULL_RATE := 3.0
const KISS_PULL_MAX := 2.0
const KISS_EYE_SIDE := 0.032
## A hoof boop of her (hoof_actions.gd held_boop_spot): she floats in until her nose is at the spot, at BOOP_PULL_RATE of
## what is left per second, and back out after at the same rate.
const BOOP_PULL_RATE := 4.0
## The throw (setting "carry_throw"), as interactor.gd's: G held while carrying winds up, its meter by the crosshair
## (interactor.gd ThrowMeter); a release before CHARGE_TAP sets her down, after it throws her at 3 to 12 m/s (full at
## CHARGE_FULL; Shift+G at once) through the hold's own throw_pony. (s)
const CHARGE_TAP := 0.25
const CHARGE_FULL := 1.4
const INTERACTOR := preload("res://player/interactor.gd")
## Laying her in bed (interactor.gd): over this long, her barrel ending this far over her spot.
const LAY_SECONDS := 1.5
const LAY_ABOVE := 0.3

var game: Node
var form: Node
var rig: Node3D
var inventory: Node
var settings: Object
## hoof_actions.gd: a boop of the pony in the carry (its prompt joins the carry's).
var actions: Node
## The aura on her (the hold made it), and how long since the lift.
var _aura: Node3D
var _glow_t := 0.0
var _leaving := false
## The pony in the magic, or null.
var target: Node3D
var distance := 2.0
var cradled := false
var facing_player := false
var _facing := 0.0
var _hold := HOLD.new()
var _g_from := -1.0
var _charge_from := -1.0
var _meter: Control
var last_throw := {}
var _b_from := -1.0
var _drop_upright := false
var _struggle_seen := false
var _laying := -1.0
var _lay: Dictionary = {}
var _lay_start := Vector3.ZERO
var _goal := Vector3.ZERO
## The bridal kiss: how far she has floated in (in the heading's frame), and K's latch as the interactor keeps it.
var _kiss_pull := Vector3.ZERO
var _boop_pull := Vector3.ZERO
var _reach_dropped := false
var _reach_kissed := false
## For tests and debugging.
var last_lift := {}


func _ready() -> void:
	add_to_group("interaction_hint_sources")


func busy() -> bool:
	return is_instance_valid(target)


func camera() -> Camera3D:
	var value: Variant = rig.get("camera") if is_instance_valid(rig) else null
	return value as Camera3D if value is Camera3D and is_instance_valid(value) else null


func avatar() -> Node3D:
	var value: Variant = form.get("avatar") if is_instance_valid(form) else null
	return value as Node3D if value is Node3D and is_instance_valid(value) else null


func _size() -> float:
	var body := avatar()
	var value: Variant = body.get("body_scale") if body != null else null
	return float(value) if value is float else 1.0


## She stays in the magic while the pony is shown (not parked for a wake pose, the title or debug flight). Typing in
## the chat box or a menu locking the controls does not drop her; only the keys wait for them.
func _holding_ok() -> bool:
	if not is_instance_valid(rig) or avatar() == null or camera() == null: return false
	return rig.get("flying") != true and not bool(form.call("avatar_hidden"))


## Keys reach this only from the world: no menu, no lock, the pony shown.
func _usable() -> bool:
	return _holding_ok() and not get_tree().paused and rig.get("controls_locked") != true


func _keys_free() -> bool:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return false
	var focus := get_viewport().gui_get_focus_owner()
	return not (focus is LineEdit or focus is TextEdit)


## G is caught before the game's handlers (the unicorn's telekinesis takes every G in _unhandled_input), and only when
## it is ours: a pony to lift in view, or the one in the magic to set down.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.physical_keycode == KEY_G and not key.pressed:
		_g_from = -1.0
		if _charge_from >= 0.0:
			var held_for := Time.get_ticks_msec() / 1000.0 - _charge_from
			_charge_from = -1.0
			if busy():
				if held_for < CHARGE_TAP: put_down()
				else: throw(charge(held_for))
				get_viewport().set_input_as_handled()
		return
	if not key.pressed or not _usable() or not _keys_free():
		return
	if key.physical_keycode == KEY_G:
		if busy():
			if _throw_on() and _laying < 0.0:
				if key.shift_pressed: throw(1.0)
				else: _charge_from = Time.get_ticks_msec() / 1000.0
			else:
				put_down()
			get_viewport().set_input_as_handled()
		elif lift_in_view():
			_g_from = Time.get_ticks_msec() / 1000.0
			get_viewport().set_input_as_handled()
		return
	if busy() and InputMap.has_action("carry_turn") and event.is_action_pressed("carry_turn"):
		_b_from = Time.get_ticks_msec() / 1000.0
		get_viewport().set_input_as_handled()


## The pony the view points at within RANGE, lifted into the magic. False when there is none, when the hands are not
## free (_hands_free), or when the unicorn's own telekinesis is holding something, which its own G then lets go.
func lift_in_view() -> bool:
	if not _hands_free(): return false
	var telekinesis: Node = form.get_node_or_null("UnicornTelekinesis") if is_instance_valid(form) else null
	if telekinesis != null and is_instance_valid(telekinesis.get("target")): return false
	var cam := camera()
	if cam == null: return false
	var from := cam.global_position
	# The range goes with the player's size, as every reach of this mod does.
	var query := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * RANGE * maxf(_size(), 1.0))
	var exclude: Array[RID] = []
	for body: Variant in [rig, avatar()]:
		if body is CollisionObject3D and is_instance_valid(body): exclude.append((body as CollisionObject3D).get_rid())
	query.exclude = exclude
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return false
	var thing: Node3D = HOLD.liftable(hit.collider, avatar())
	if thing == null or not thing.has_method("begin_grab") or thing.call("is_held") == true: return false
	return lift(thing, from.distance_to(hit.position))


## The game's own test before its G picks a pony up (desktop_interactions.gd can_accept_world_action, without its
## human-only gate): nothing held on the desktop (in her magic), not holding the case, and no other activity holding the
## desktop; this mod's own touches may hold it, as the game's own touches may for its G.
func _hands_free() -> bool:
	if not is_instance_valid(inventory): return false
	var held: Variant = inventory.get("held")
	if held is Dictionary and (held as Dictionary).has("desktop"): return false
	if str(inventory.get("holding_case")) == "desktop": return false
	return OWNER.available(inventory, actions if is_instance_valid(actions) else null)


## `pony` into the magic, floating `at_distance` along the view.
func lift(pony: Node3D, at_distance: float) -> bool:
	if not is_instance_valid(pony) or busy(): return false
	var cam := camera()
	var body := avatar()
	if cam == null or body == null: return false
	distance = clampf(at_distance, MIN_DISTANCE * _size(), RANGE * maxf(_size(), 1.0))
	var identity: Variant = body.get("identity")
	var color: Color = UNICORN_MAGIC.color_for(identity) if identity is Resource else Color.MEDIUM_PURPLE
	var from := cam.global_position
	var mode := glow_mode()
	if not _hold.begin(pony, from - cam.global_basis.z * distance, from, form.call("magic"), color, GLOW_FLASH if mode == "subtle" else HELD_AURA):
		return false
	_aura = _held_aura()
	_glow_t = 0.0
	_glow(0.0)
	target = pony
	cradled = false
	_drop_upright = false
	_struggle_seen = false
	_laying = -1.0
	# She keeps the way she faced the player: facing him when lifted, she floats facing him (B turns her).
	var ahead := -pony.global_basis.z
	var to_me := from - pony.global_position
	ahead.y = 0.0
	to_me.y = 0.0
	facing_player = ahead.dot(to_me) > 0.0
	_facing = 1.0 if facing_player else 0.0
	last_lift = {"pony": str(pony.name), "distance": distance}
	print("[pony_player_interactions] lifted %s in magic" % pony.name)
	return true


func _throw_on() -> bool:
	return settings != null and str(settings.call("get_value", "carry_throw")) == "on"


## Throw strength 0 to 1 after holding G for `held_for` seconds (interactor.gd charge).
static func charge(held_for: float) -> float:
	return clampf((held_for - CHARGE_TAP) / (CHARGE_FULL - CHARGE_TAP), 0.0, 1.0)


## Out of the magic along the view, as interactor.gd _throw: 3 to 12 m/s ahead and 1 to 3 m/s up by `power`, through
## the hold's end (her throw_pony: her flight, landing and "threw you" event are the game's).
func throw(power: float) -> bool:
	var cam := camera()
	if not busy() or cam == null or _laying >= 0.0: return false
	_charge_from = -1.0
	var momentum := -cam.global_basis.z.normalized() * lerpf(3.0, 12.0, power) + Vector3.UP * lerpf(1.0, 3.0, power)
	last_throw = {"pony": str(target.name), "power": power, "momentum": momentum}
	print("[pony_player_interactions] threw %s (power %.2f)" % [target.name, power])
	_end(true, momentum)
	return true


## G with her in the magic: out of the bridal carry first (she lands on her hooves), laid in the bed in view when she is
## cradled over one, else set down where she floats (the game places her safely, and over a bed she lies in it when she
## is comfortable with the player).
func put_down() -> void:
	if not busy() or _laying >= 0.0: return
	if cradled and cradle_amount() > 0.9 and _begin_laying(): return
	if cradled or cradle_amount() > 0.1:
		cradled = false
		facing_player = true
		_drop_upright = true
		return
	_end(true)


func _end(set_down: bool, momentum := Vector3.ZERO) -> void:
	var was := target
	# Subtle: the hold lets go of the aura, so its end leaves it; it flashes on her a moment, then disperses
	# (_put_down_flash).
	var flash: Node3D = _aura if glow_mode() == "subtle" and is_instance_valid(_aura) and is_instance_valid(target) and is_inside_tree() and not _leaving else null
	if flash != null:
		_hold.set("_meshes", [])
	if set_down and is_instance_valid(target) and target.get("_held") == true:
		_hold.end(null, momentum)
	else:
		# Already out of the magic (she struggled free, a story took her): only the glow goes.
		_hold.target = null
		_hold.end()
	if flash != null:
		_put_down_flash(flash, get_tree())
	_aura = null
	target = null
	cradled = false
	_drop_upright = false
	_laying = -1.0
	_lay = {}
	_b_from = -1.0
	_g_from = -1.0
	_charge_from = -1.0
	_update_meter()
	_kiss_pull = Vector3.ZERO
	_boop_pull = Vector3.ZERO
	_reach_dropped = false
	_reach_kissed = false
	if is_instance_valid(was) and was.get("carry") is Object and "kiss_reach_goal" in (was.get("carry") as Object):
		(was.get("carry") as Object).set("kiss_reach_goal", Vector3.INF)
	if is_instance_valid(was): print("[pony_player_interactions] %s out of the magic" % was.name)


## The held pony's carry state when she can be cradled (interactor.gd _cradle_carry).
func _cradle_carry() -> Object:
	if not is_instance_valid(target): return null
	var carry: Variant = target.get("carry")
	return carry as Object if carry is RefCounted and "cradle_goal" in carry else null


func cradle_amount() -> float:
	var carry := _cradle_carry()
	return float(carry.get("cradle")) if carry != null else 0.0


func _physics_process(delta: float) -> void:
	if not busy():
		if target != null or _hold.stale(): _end(false)
		return
	if target.get("_held") != true:
		_end(false)
		return
	if not _holding_ok():
		_end(true)
		return
	var now := Time.get_ticks_msec() / 1000.0
	# G let go where its release never came here (in a menu, the game paused): no throw, and the meter goes.
	if _charge_from >= 0.0 and not Input.is_physical_key_pressed(KEY_G): _charge_from = -1.0
	_update_meter()
	# Held G after the lift: the bridal carry (interactor.gd _update_keys).
	if _g_from >= 0.0:
		if not Input.is_physical_key_pressed(KEY_G): _g_from = -1.0
		elif now - _g_from >= KEY_HOLD_SECONDS:
			_g_from = -1.0
			if _cradle_carry() != null: cradled = true
	if _b_from >= 0.0:
		if _drop_upright: _b_from = -1.0
		elif not (InputMap.has_action("carry_turn") and Input.is_action_pressed("carry_turn")):
			if not cradled: facing_player = not facing_player
			_b_from = -1.0
		elif now - _b_from >= KEY_HOLD_SECONDS:
			_b_from = -1.0
			if cradled:
				cradled = false
				facing_player = true
			elif _cradle_carry() != null:
				cradled = true
	_facing = move_toward(_facing, 1.0 if facing_player else 0.0, delta / FACING_TURN_SECONDS)
	var carry := _cradle_carry()
	if carry != null: carry.set("cradle_goal", cradled)
	var cam := camera()
	var eye := cam.global_position
	var heading := cam.global_basis.get_euler().y
	var cradle := smoothstep(0.0, 1.0, cradle_amount())
	var s := _size()
	_goal = eye - cam.global_basis.z * distance
	if cradle > 0.0:
		var arms := eye + Basis(Vector3.UP, heading) * Vector3(0.0, -CRADLE_DOWN * s, -CRADLE_AHEAD * s)
		_goal = _goal.lerp(arms, cradle)
	_kiss_reach(delta, cam, heading)
	_goal += Basis(Vector3.UP, heading) * _kiss_pull
	_boop_reach(delta)
	_goal += _boop_pull
	var yaw := heading + lerpf(PI * smoothstep(0.0, 1.0, _facing), CRADLE_YAW, cradle)
	if _laying >= 0.0:
		_laying += delta
		var t := smoothstep(0.0, 1.0, minf(_laying / LAY_SECONDS, 1.0))
		var spot: Transform3D = _lay.spot
		_goal = _lay_start.lerp(spot.origin + Vector3.UP * LAY_ABOVE, t)
		yaw = lerp_angle(yaw, spot.basis.get_euler().y, t)
	if not _hold.follow(_goal, eye, RANGE * 1.5):
		_end(true)
		return
	_glow(delta)
	if target.has_method("set_hold_yaw"): target.call("set_hold_yaw", yaw)
	_check_struggle()
	if _laying >= LAY_SECONDS:
		_finish_laying()
		return
	if _drop_upright and cradle_amount() <= 0.1:
		_end(true)


## A hoof boop of her: her nose floats to the hoof's spot, and back after.
func _boop_reach(delta: float) -> void:
	var spot: Vector3 = actions.call("held_boop_spot", target) if is_instance_valid(actions) else Vector3.INF
	var boop: Variant = target.get("boop_node")
	if spot.is_finite() and boop is Node and is_instance_valid(boop):
		_boop_pull += (spot - Vector3((boop as Node).call("nose_world"))) * minf(1.0, BOOP_PULL_RATE * delta)
	else:
		_boop_pull *= maxf(0.0, 1.0 - BOOP_PULL_RATE * delta)


## The bridal kiss, as interactor.gd _update_kiss_lift does it for the human's arms: K held with her cradled and willing,
## her neck reaches for his muzzle (pony_carry.gd kiss_reach_goal), and she floats in until her lips are there (the
## hold is only the interface). A kiss that ends while K is still down lets her go until K is pressed again.
func _kiss_reach(delta: float, cam: Camera3D, heading: float) -> void:
	var carry := _cradle_carry()
	var affection: Node = target.get_node_or_null("Affection")
	var reaching := false
	if carry != null and affection != null and cradled and cradle_amount() > 0.9 and _laying < 0.0:
		var k_down := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_physical_key_pressed(KEY_K) and _keys_free()
		var kissing: bool = affection.get("kind") == "kiss"
		if not k_down: _reach_dropped = false
		if _reach_kissed and not kissing and k_down: _reach_dropped = true
		_reach_kissed = kissing
		reaching = not _reach_dropped and (kissing or (k_down and _kiss_welcome()))
	var turn := Basis(Vector3.UP, heading)
	if carry != null:
		var mouth: Vector3 = form.call("mouth_world")
		carry.set("kiss_reach_goal", mouth if reaching else Vector3.INF)
		carry.set("kiss_reach_eye", cam.global_position)
		carry.set("kiss_reach_side", cam.global_basis.x.normalized() * KISS_EYE_SIDE * _size())
		carry.set("kiss_reach_away", turn * Vector3.FORWARD)
		if reaching:
			var lips: Vector3 = affection.call("mouth_point")
			if lips.is_finite() and mouth.is_finite():
				_kiss_pull = (_kiss_pull + turn.inverse() * (mouth - lips) * minf(1.0, delta * KISS_PULL_RATE)).limit_length(KISS_PULL_MAX * _size())
			return
	_kiss_pull = _kiss_pull.move_toward(Vector3.ZERO, delta * 1.5)


## interactor.gd _kiss_welcome: a grown pony, awake, who welcomes a kiss from him (never for a young player).
func _kiss_welcome() -> bool:
	var identity: Variant = target.get("identity")
	if identity == null or bool((identity as Object).get("filly")) or target.get("sleeping") == true: return false
	if PLAYER_FORM.is_young(PLAYER_FORM.active(get_tree())): return false
	var runtime: Node = target.get_meta("relationship_runtime") if target.has_meta("relationship_runtime") else null
	var bonds: Variant = runtime.get("bonds") if runtime != null else null
	return bonds is Object and bool((bonds as Object).call("welcomes", str(target.get_meta("relationship_id", "")), "kiss"))


## Wing flight with her held (pony_form.gd _piloting: the pegasus's own flight, not the debug flight that ends the
## carry), and `id` the pony in the magic (the director's id for her, or her relationship id or name).
func flying_with(id: String) -> bool:
	if not busy() or not is_instance_valid(form) or not bool(form.call("_piloting")): return false
	if str(target.get_meta("relationship_id", "")) == id or str(target.name) == id: return true
	var director: Variant = game.get("director") if is_instance_valid(game) and "director" in game else null
	var characters: Variant = (director as Object).get("characters") if director is Object and is_instance_valid(director) else null
	var entry: Variant = (characters as Dictionary).get(id) if characters is Dictionary else null
	return entry is Dictionary and (entry as Dictionary).get("node") == target


## The game's struggle (carry_struggle.gd) asks whether she is in Anon's hands when the hold begins; in his magic it
## finds none and leaves her calm. Once it has begun her hold, its own rule decides here instead, the same way.
func _check_struggle() -> void:
	if _struggle_seen: return
	var reaction: Variant = target.get("_carry_reaction")
	var struggle: Variant = (reaction as Object).get("struggle") if reaction is Object else null
	if not (struggle is Object) or str((struggle as Object).get("phase")) != "held": return
	_struggle_seen = true
	if bool((struggle as Object).get("wants_down")) or not STRUGGLE.unwilling(target): return
	(struggle as Object).set("wants_down", true)
	var freed: float = float((struggle as Object).get("freed_at"))
	(struggle as Object).set("again", Time.get_ticks_msec() / 1000.0 - freed < STRUGGLE.AGAIN_WINDOW)
	last_lift.struggles = true
	print("[pony_player_interactions] %s does not want to be carried" % target.name)


func _begin_laying() -> bool:
	var rest: Node = target.get_node_or_null("CradleRest")
	var cam := camera()
	if rest == null or cam == null: return false
	var spot: Dictionary = rest.call("bed_spot", cam.global_position, -cam.global_basis.z)
	if spot.is_empty(): return false
	_lay = spot
	_laying = 0.0
	_lay_start = _goal
	return true


func _finish_laying() -> void:
	var pony := target
	var rest: Node = pony.get_node_or_null("CradleRest")
	var spot := _lay
	pony.call("end_interaction")
	_end(false)
	if rest != null: rest.call("lay_down", spot)
	print("[pony_player_interactions] laid %s in bed from the magic" % pony.name)


func _exit_tree() -> void:
	_leaving = true
	if busy() or _hold.stale(): _end(true)


## The setting, "subtle" when unknown.
func glow_mode() -> String:
	var value: String = str(settings.call("get_value", "carry_glow")) if settings != null else "subtle"
	return value if value in ["subtle", "full", "off"] else "subtle"


## The aura the hold put on her (the game's MagicAura, also for a unicorn's horn magic), or null.
func _held_aura() -> Node3D:
	var meshes: Variant = _hold.get("_meshes")
	if meshes is Array:
		for item: Variant in meshes:
			if item is Node3D and is_instance_valid(item) and (item as Node3D).has_method("is_magic_aura"):
				return item as Node3D
	return null


## The aura's strength and sparkle rate for the setting, `delta` seconds on (a change of the setting shows at once).
func _glow(delta: float) -> void:
	if not is_instance_valid(_aura):
		return
	_glow_t += delta
	match glow_mode():
		"full":
			_set_glow(_aura, HELD_AURA, 1.0)
		"off":
			_set_glow(_aura, 0.0, 0.0)
		_:
			var k := smoothstep(GLOW_HOLD, GLOW_HOLD + GLOW_FADE, _glow_t)
			_set_glow(_aura, lerpf(GLOW_FLASH, GLOW_FAINT, k), lerpf(1.0, GLOW_SPARKLES, k))


static func _set_glow(aura: Node3D, strength: float, sparkle_rate: float) -> void:
	aura.set("strength", strength)
	var sparkles := aura.get_node_or_null("Sparkles") as GPUParticles3D
	if sparkles != null and not is_equal_approx(sparkles.amount_ratio, sparkle_rate):
		sparkles.amount_ratio = sparkle_rate


## Subtle: as she leaves the magic, the aura brightens for GLOW_PUT_DOWN, then disperses as the game's own does. Static,
## so the timer's callback holds nothing of this node (the mod may be switched off meanwhile).
static func _put_down_flash(aura: Node3D, tree: SceneTree) -> void:
	_set_glow(aura, GLOW_PUT_DOWN_STRENGTH, 1.0)
	var ref: WeakRef = weakref(aura)
	tree.create_timer(GLOW_PUT_DOWN).timeout.connect(func() -> void:
		var left: Variant = ref.get_ref()
		if left is Node3D and is_instance_valid(left): UNICORN_MAGIC.unglow_object([left]))


## The throw meter by the crosshair while G winds up (interactor.gd _update_meter, its ThrowMeter).
func _update_meter() -> void:
	var held_for := Time.get_ticks_msec() / 1000.0 - _charge_from
	if _charge_from < 0.0 or not busy() or held_for < CHARGE_TAP:
		if is_instance_valid(_meter): _meter.visible = false
		return
	if not is_instance_valid(_meter):
		var layer := CanvasLayer.new()
		layer.name = "ThrowMeter"
		layer.layer = 20
		add_child(layer)
		_meter = INTERACTOR.ThrowMeter.new()
		layer.add_child(_meter)
	_meter.visible = true
	_meter.set("value", charge(held_for))
	_meter.queue_redraw()


## While she is in the magic, what the keys do (desktop_interactions.gd's carry hint, for the magic carry).
func interaction_hint() -> Dictionary:
	if not busy() or not _holding_ok(): return {}
	var key := "B"
	var settings: Node = get_node_or_null("/root/Settings")
	if settings != null and settings.has_method("key_label"): key = str(settings.call("key_label", "carry_turn", "B"))
	var text := ""
	if cradled:
		var rest: Node = target.get_node_or_null("CradleRest")
		var cam := camera()
		var bed: bool = rest != null and cam != null and not (rest.call("bed_spot", cam.global_position, -cam.global_basis.z) as Dictionary).is_empty()
		text = "Tap G · %s   Hold %s key · Carry normally   Hold K · Kiss" % ["Lay in bed" if bed else "Put down", key]
	else:
		text = "Tap G · Put down   Tap %s · Turn around" % key
		if _cradle_carry() != null: text += "   Hold %s key · Bridal carry" % key
	if _throw_on(): text += "   Hold G, release · Throw"
	var boop: String = str(actions.call("held_boop_text")) if is_instance_valid(actions) else ""
	if not boop.is_empty(): text = boop + "   " + text
	return {"target": target, "point": target.global_position, "text": text, "outline": null, "visible_pick": true}
