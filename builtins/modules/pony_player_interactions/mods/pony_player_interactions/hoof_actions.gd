extends Node
## Boop, stroke and holding a hoof for the player's pony (AnonPony), with a forehoof, on the desktop and in seated VR;
## a smack on her flank, and an apple tree's trunk struck with a forehoof. The game switches the human's versions off for a pony
## (player/desktop_interactions.gd _human(); apple_bucking_hands.gd waits on the hidden human's punch). This node is
## their pony counterpart, on the human's keys (left click; held, a stroke; E on her leg) and through the same calls
## on her (touch_body.desktop_offer / desktop_pet / desktop_pet_end, boop(), boop_node.press, set_action_gaze, her
## hoof_hold, physical_reaction "hoofhold"), so her faces, AI turns and bond effects are the human's. A trunk strike is
## decided by the orchard's own tests and strike(), its contact judged as the minigame judges the human's punch: the
## hoof within PUNCH_REACH of the trunk point, then a ray from the hoof to just past that point finds the same tree.
## The pose is hoof_pose.gd: the foreleg on her side reaches, and the pony rears only when the point is too high to
## reach standing. A click with something in her magic goes to the item first (the inventory takes it before this).

const OWNER := preload("res://player/desktop_action_owner.gd")
const FLIGHT_INPUT := preload("res://player/wing_flight.gd")
## The camera's pick reaches this far (m, times the player's size); a hoof reaches much less (the hint then says so).
const PICK_REACH := 1.5
## A hoof reaches about as far as the human's hand (desktop_anon.gd MAX_REACH, from the eyes; m, times the player's
## size): the foreleg stretches for it (hoof_pose.gd).
const HUMAN_REACH := 1.05
## desktop_interactions.gd: a pick this near her nose is a boop.
const BOOP_NEAR := 0.065
## A tongue's pick on her head this near her nose (m, times her size) is her nose: the mouth comes in close and low, so
## the view's pick lands on her muzzle above the boop point, and would be told as a lick of her head.
const LICK_NOSE_NEAR := 0.12
## The pony in the magic carry (as the game's held boop in desktop_interactions.gd, from 0.3.3.3): she floats with the
## view, so her nose cannot sit on the view's line; it is offered when it lies within HELD_BOOP_CONE of the view
## (radians) and nearer the eyes than her barrel. On the click the carry floats her nose to HELD_BOOP_AHEAD out from the
## player's shoulders along the view's heading, HELD_BOOP_UP above them (m, times the player's size), where a forehoof
## reaches it; no farther than HELD_BOOP_PULL from where she floats (m, times the player's size).
const HELD_BOOP_CONE := 0.75
const HELD_BOOP_AHEAD := 0.4
const HELD_BOOP_UP := 0.1
const HELD_BOOP_PULL := 2.0
## desktop_interactions.gd: E this near her leg holds a hoof.
const HOOF_NEAR := 0.12
## A boop is unhurried, as the human's finger (desktop_anon.gd): in, then a rest on her nose; back down in
## RETURN_SECONDS.
const BOOP_REACH := 0.55
const BOOP_REST := 0.35
## The hoof tip this near its goal is touching (m).
const CONTACT := 0.025
## A boop that never got closer than this at the end of its reach does not land.
const BOOP_MISS := 0.08
## The hoof's front against her nose: its goal this far out from the nose along the approach (m, times the player's
## size).
const BOOP_STANDOFF := 0.025
## A held click strokes a little along her coat, as the human's hand (desktop_interactions.gd presentation).
const STROKE_REACH := 0.4
const STROKE_SECONDS := 0.7
const STROKE_SWAY := 0.025
## Mane and tail hit areas stand off the hair (pony_touch_body.gd: hands sink into it): a hoof goes this far into them
## (m, times the player's size).
const SOFT_SINK := 0.04
## Every touch goes back down this fast (s).
const RETURN_SECONDS := 0.45
## Holding hooves: they meet HOOF_MEET_AHEAD out from the player's chest toward her (m, times his size; when she is
## nearer, no closer to her shoulder than HOOF_HER_ROOM), HOOF_MEET_HEIGHT up (times the smaller one's size), his hoof
## HOOF_TOUCH before hers; their shoulders no farther apart than HOOF_SPAN (times their mean size), or her hoof would not
## reach.
const HOOF_MEET_AHEAD := 0.33
const HOOF_MEET_HEIGHT := 0.28
const HOOF_TOUCH := 0.03
const HOOF_SPAN := 1.6
const HOOF_HER_ROOM := 0.18
## Her hoof comes out no farther than this from her own upper-arm joint (times her size); his foreleg stretches the rest
## of the way.
const HOOF_HER_REACH := 0.36
## Walking ends a touch (m/s).
const MOVE_CANCEL := 0.25
## The trunk strike: back, in, a moment against the bark, down (s). The human's punch is judged with the palm within
## 0.18 m of the point its ray found, and a ray from the palm to 0.10 m past the point (apple_bucking_hands.gd).
const PUNCH_WIND := 0.18
const PUNCH_STRIKE := 0.12
const PUNCH_HOLD := 0.08
const PUNCH_REACH := 0.18
const PUNCH_PAST := 0.10
## The hoof's middle, behind its tip along the strike (m, times the player's size).
const HOOF_MIDDLE := 0.05
## Where on the trunk the player's pony strikes: no higher than this above the ground (m, times the player's size), so
## she does not rear for a tree.
const STRIKE_HEIGHT := 0.3
## The harvest basket's hint (apple_bucking_hands.gd), which this node shows for a pony in its place.
const BASKET_LOOK := 2.5
const BASKET_TEXT := "Apple basket · Fallen apples from its tree go in here"
const TRUNK_TEXT := "[LMB] Strike trunk with a hoof · Shake ripe apples"
## The flank smack (desktop_interactions.gd: right click, its flank offer within 0.16 m of the touch pick, the hand within
## 0.16 m of the flank point at contact, 450 ms between smacks): back, in, a moment on her coat (s).
const SMACK_NEAR := 0.16
const SMACK_GAP_MS := 450
const SMACK_WIND := 0.15
const SMACK_STRIKE := 0.1
const SMACK_HOLD := 0.08
const SMACK_BACK := 0.14
## The tongue tool (tongue.gd draws it): the wheel switches between Hoof and Tongue while the crosshair is on a pony in
## touch range. A lick reaches as far as a hoof, from the eyes, on any coat region (_lick_fit). A nose lick's lap and a
## held lick's laps (s); how far a lap runs up her coat and how far the tongue lifts off at its end (m, times the
## player's size).
const NOSE_LICK_SECONDS := 0.55
const LAP_SECONDS := 0.75
const LAP_LENGTH := 0.05
const LAP_LIFT := 0.025
## A held lick's lap, as Stallion Parts' lick act laps: this share of it up her coat, the rest back down lifted clear.
const LAP_UP := 0.7
const LICK_SLIP := 0.35

var game: Node
var form: Node
## The tongue's look, sound and words (tongue.gd).
var tongue: Node3D
## The touch tool: "hoof" or "tongue" (the wheel on a pony in touch range switches it).
var tool := "hoof"
var rig: Node3D
var inventory: Node
var pose: Node
var carry: Node
## Her situation line for a lick or stroke going on (prompt_words.gd touching).
var words: Node

## "", "boop", "pet", "hoof", "slap", "punch", "lick_nose" or "lick"; phase "reach", "rest", "wind", "strike", "hold" or
## "return".
var action := ""
var phase := ""
var target: Node3D
var side := 1
var point := Vector3.ZERO
var normal := Vector3.UP
var region := ""
var used := false
var _pressed := false
var _t := 0.0
var _weight := 0.0
var _weight_from := 0.0
var _goal := Vector3.INF
var _gaze: Node3D
var _her_goal := Vector3.INF
var _punch_id := ""
var _punch_end := Vector3.ZERO
var _punch_from := Vector3.ZERO
var _punch_dir := Vector3.FORWARD
## For tests and debugging: what the last strike, boop, smack and lick did.
var last_strike := {}
var last_boop := {}
var last_smack := {}
var last_lick := {}
var _lap := -1
var _slip := 0.0
var _lick_up := Vector3.UP
var _slap_until := 0
var _smack_from := Vector3.ZERO


func _ready() -> void:
	add_to_group("interaction_hint_sources")


func camera() -> Camera3D:
	var value: Variant = rig.get("camera") if is_instance_valid(rig) else null
	return value as Camera3D if value is Camera3D and is_instance_valid(value) else null


func avatar() -> Node3D:
	var value: Variant = form.get("avatar") if is_instance_valid(form) else null
	return value as Node3D if value is Node3D and is_instance_valid(value) else null


func busy() -> bool:
	return not action.is_empty()


## The human's own tests (desktop_interactions.gd _available) without its form gate, and the pony's: on her hooves,
## not sitting, lying, seated, flying, jumping or hidden.
func _available() -> bool:
	var cam := camera()
	var body := avatar()
	if cam == null or body == null or not is_instance_valid(inventory) or not is_instance_valid(pose): return false
	if get_tree().paused or rig.get("controls_locked") == true or rig.get_meta("knocked_down", false): return false
	if rig.get("flying") == true or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return false
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return false
	if bool(form.call("avatar_hidden")) or is_instance_valid(rig.get("seat")): return false
	if not str(form.call("ground_posture")).is_empty(): return false
	var posture: Variant = body.get("posture")
	if posture is Object and (posture as Object).call("active") == true: return false
	var flight: Variant = body.get("flight")
	if flight is Object and str((flight as Object).get("state")) == "piloted": return false
	return (body as CharacterBody3D).is_on_floor() if body is CharacterBody3D else true


## Nothing in her magic, no other activity, kiss, cuddle or magic carry (desktop_interactions.gd _social_free); with
## `held_boop`, the carry is allowed (a boop of the pony in it).
func _social_free(held_boop := false) -> bool:
	var held: Variant = inventory.get("held")
	if held is Dictionary and (held as Dictionary).has("desktop"): return false
	if str(inventory.get("holding_case")) == "desktop": return false
	var owner := OWNER.current(inventory)
	if owner != null and owner != self: return false
	var host: Node = inventory.get_parent()
	var kisser: Variant = host.get("kisser") if host != null and "kisser" in host else null
	if kisser is Object and is_instance_valid(kisser) and is_instance_valid((kisser as Object).get("_active")): return false
	var cuddle: Node = get_tree().get_first_node_in_group("cuddle_input")
	if cuddle != null and is_instance_valid(cuddle.get("current")): return false
	if not held_boop and is_instance_valid(carry) and bool(carry.call("busy")): return false
	return true


## The pony in the magic carry, when the view points at her nose (desktop_interactions.gd _held_boop_offer, in the game
## from 0.3.3.3): a boop offer as _select gives, or {}.
func _held_boop_offer() -> Dictionary:
	var cam := camera()
	var her: Variant = carry.get("target") if is_instance_valid(carry) and bool(carry.call("busy")) else null
	if cam == null or not (her is Node3D) or not is_instance_valid(her): return {}
	var boop: Variant = (her as Node).get("boop_node")
	if not (boop is Node) or not is_instance_valid(boop): return {}
	var nose: Vector3 = (boop as Node).call("nose_world")
	var origin := cam.global_position
	if (-cam.global_basis.z).angle_to(nose - origin) > HELD_BOOP_CONE: return {}
	if origin.distance_to(nose) >= origin.distance_to((her as Node3D).global_position): return {}
	var spot := _held_spot()
	if not spot.is_finite() or spot.distance_to(nose) > HELD_BOOP_PULL * float(pose.call("size")): return {}
	return {"target": her, "point": nose, "plan_at": spot, "normal": (origin - nose).normalized(), "region": "", "kind": "boop", "held": true}


## Where the carry brings her nose for a boop (HELD_BOOP_AHEAD, HELD_BOOP_UP); INF before the pose has its shoulders.
func _held_spot() -> Vector3:
	var cam := camera()
	var shoulders: PackedVector3Array = pose.get("pre_shoulder")
	if cam == null or not shoulders[0].is_finite(): return Vector3.INF
	var ahead := -cam.global_basis.z
	ahead.y = 0.0
	if ahead.length_squared() < 1e-6: return Vector3.INF
	var size := float(pose.call("size"))
	return (shoulders[0] + shoulders[1]) * 0.5 + ahead.normalized() * HELD_BOOP_AHEAD * size + Vector3.UP * HELD_BOOP_UP * size


## For magic_carry.gd: while a boop of `her` comes in or rests, the spot her nose floats to; INF otherwise.
func held_boop_spot(her: Node3D) -> Vector3:
	if action != "boop" or phase == "return" or target != her: return Vector3.INF
	return _held_spot()


## The carry's prompt for a boop of the pony in it ("" when the view is not on her nose).
func held_boop_text() -> String:
	if not action.is_empty() or not _available() or not _social_free(true): return ""
	var offer := _held_boop_offer()
	if offer.is_empty(): return ""
	var plan := _plan(offer.plan_at)
	return "Click · Boop" if plan.has("side") else _reach_words(str(plan.get("why", "far")))


func _ponies() -> Array:
	var host: Node = inventory.get_parent() if is_instance_valid(inventory) else null
	var actors: Variant = host.get("mares") if host != null and "mares" in host else null
	return actors if actors is Array else []


## The pony surface the view points at (desktop_interactions.gd _select): {target, point, normal, region, kind}.
func _select() -> Dictionary:
	var cam := camera()
	if cam == null: return {}
	var origin := cam.global_position
	var reach := PICK_REACH * float(pose.call("size"))
	var end := origin - cam.global_basis.z * reach
	var closest := reach + 0.001
	var best: Dictionary = {}
	for actor: Variant in _ponies():
		if not is_instance_valid(actor) or not (actor as Node).is_inside_tree() or not (actor as Node3D).is_visible_in_tree(): continue
		if (actor as Node3D).global_position.distance_squared_to(origin) > 9.0 or (actor as Node).call("is_held") == true: continue
		var touch: Variant = (actor as Node).get("touch_body")
		if not (touch is Node) or not is_instance_valid(touch): continue
		var hit: Dictionary = (touch as Node).call("desktop_offer", origin, end)
		if hit.is_empty(): continue
		var distance: float = origin.distance_to(hit.point)
		if distance >= closest: continue
		closest = distance
		best = hit
	if best.is_empty(): return {}
	var boop: Variant = (best.target as Node).get("boop_node")
	if boop is Node and is_instance_valid(boop):
		var nose: Vector3 = (boop as Node).call("nose_world")
		if Vector3(best.point).distance_to(nose) < BOOP_NEAR:
			best.kind = "boop"
			best.point = nose
			return best
	best.kind = "pet"
	return best


## Her flank under the view (desktop_interactions.gd _select(true)): her FlankTouch's own offer, no filly, a clear line
## to it and within SMACK_NEAR of the touch pick; {} otherwise. The offer carries "flank" for desktop_impact.
func _flank_offer() -> Dictionary:
	var best := _select()
	if best.is_empty() or best.kind == "boop": return {}
	var her: Node = best.target
	var identity: Variant = her.get("identity")
	if identity is Object and bool((identity as Object).get("filly")): return {}
	var flank: Node = her.get_node_or_null("FlankTouch")
	if flank == null:
		for child: Node in her.get_children():
			if child.has_method("desktop_impact"):
				flank = child
				break
	if flank == null: return {}
	var cam := camera()
	var origin := cam.global_position
	var hit: Dictionary = flank.call("desktop_offer", origin, origin - cam.global_basis.z * PICK_REACH * float(pose.call("size")))
	if hit.is_empty() or Vector3(best.point).distance_to(hit.point) > SMACK_NEAR: return {}
	var query := PhysicsRayQueryParameters3D.create(origin, hit.point, 1 | 8 | (1 << 17))
	if not cam.get_world_3d().direct_space_state.intersect_ray(query).is_empty(): return {}
	hit.flank = flank
	return hit


## The foreleg and the rear for `at`, or {"why": the reason} (hoof_pose.gd plan).
func _plan(at: Vector3) -> Dictionary:
	var cam := camera()
	if cam != null and at.is_finite() and cam.global_position.distance_to(at) > HUMAN_REACH * float(pose.call("size")): return {"why": "far"}
	return pose.call("plan", at)


static func _reach_words(why: String) -> String:
	match why:
		"high": return "Too high to reach with a hoof"
		"near": return "Step back a little to reach with a hoof"
	return "Step closer to reach with a hoof"


## Her foreleg's hoof-hold hit for `at` (pony_hoof_hold.gd candidate), driven by its hoof tip; {} for a hind leg.
func _hoof_hit(her: Node3D, at: Vector3) -> Dictionary:
	var hoof: Variant = her.get("hoof_hold")
	if not (hoof is Object): return {}
	var hit: Dictionary = (hoof as Object).call("candidate", at, HOOF_NEAR)
	if hit.is_empty(): return {}
	var profile: Variant = her.get("profile")
	var legs: Variant = (profile as Object).get("legs") if profile is Object else null
	if not (legs is Array) or int(hit.leg) >= (legs as Array).size(): return {}
	var leg: Dictionary = (legs as Array)[int(hit.leg)]
	if not str(leg.get("name", "")).begins_with("F"): return {}
	var fk: Array = (hoof as Object).call("globals")
	var tip: Vector3 = (fk[int(leg.end)] as Transform3D).origin
	return {"leg": int(hit.leg), "bone": int(leg.leaf), "anchor": (fk[int(leg.leaf)] as Transform3D).affine_inverse() * tip, "tip": tip,
		"side": "L" if str(leg.get("name", "")) == "FL" else "R"}


# Input.

func _input(event: InputEvent) -> void:
	# Releases reach this owner even when a panel takes the button (desktop_interactions.gd _input).
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_pressed = false
	if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if _switch_tool(): get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode in [KEY_H, KEY_K, KEY_C, KEY_G]:
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit: return
		if action in ["pet", "hoof"]: _return()


func _unhandled_input(event: InputEvent) -> void:
	if not _available() or FLIGHT_INPUT.reserves_mouse(event, rig): return
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_E:
		if action == "hoof":
			_return()
			get_viewport().set_input_as_handled()
			return
		if action.is_empty() and _social_free() and begin_hoof(_select()):
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
		if action.is_empty() and Time.get_ticks_msec() >= _slap_until and _social_free() and begin_smack(_flank_offer()):
			_slap_until = Time.get_ticks_msec() + SMACK_GAP_MS
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton) or not event.pressed or (event as InputEventMouseButton).button_index != MOUSE_BUTTON_LEFT: return
	if not action.is_empty(): return
	if is_instance_valid(carry) and bool(carry.call("busy")):
		# With a pony in the magic, a click is only a boop of her nose.
		if _social_free(true) and begin_touch(_held_boop_offer()): get_viewport().set_input_as_handled()
		return
	if _social_free():
		var offer := _select()
		if not offer.is_empty():
			if tool == "tongue":
				if begin_lick(_lick_offer(offer)):
					_pressed = true
					get_viewport().set_input_as_handled()
				return
			if begin_touch(offer):
				_pressed = true
				get_viewport().set_input_as_handled()
			return
	if begin_strike():
		get_viewport().set_input_as_handled()


# Actions.

## A boop or a stroke on `offer` (from _select), if a hoof reaches it. True when it began.
func begin_touch(offer: Dictionary) -> bool:
	if offer.is_empty() or not action.is_empty() or not _social_free(bool(offer.get("held", false))): return false
	var plan := _plan(offer.get("plan_at", offer.point))
	if not plan.has("side"): return false
	if not OWNER.claim(inventory, self): return false
	action = str(offer.kind)
	target = offer.target
	point = offer.point
	normal = offer.normal
	region = str(offer.get("region", ""))
	side = int(plan.side)
	phase = "reach"
	used = false
	_t = 0.0
	_weight = 0.0
	if action == "boop":
		last_boop = {"landed": false, "closest": INF, "rear_deg": rad_to_deg(float(plan.rear))}
	return true


## The wheel while the crosshair is on a pony in touch range: it switches between Hoof and Tongue. False (the wheel left
## to the game and the third-person zoom) anywhere else, while a touch runs, or while another activity holds the clicks
## (Stallion Parts' lick act on her rear zone among them).
func _switch_tool() -> bool:
	if not action.is_empty() or not _available() or not _social_free(): return false
	if _select().is_empty(): return false
	tool = "hoof" if tool == "tongue" else "tongue"
	print("[pony_player_interactions] touch tool: %s" % tool)
	return true


## Whether her `offer` can be licked (her nose, or any coat region) within a hoof's reach of the eyes, and she is not
## young (as the flank smack leaves young ponies out): {} when it can, else {"why": "young" | "where" | "far"}.
func _lick_fit(offer: Dictionary) -> Dictionary:
	var identity: Variant = (offer.target as Object).get("identity")
	if identity is Object and bool((identity as Object).get("filly")): return {"why": "young"}
	# The tongue reaches every coat region the hoof does, at the hoof's reach from the eyes (it is a disembodied tongue,
	# so the mouth's own reach does not limit it).
	if offer.kind != "boop" and str(offer.get("region", "")).is_empty(): return {"why": "where"}
	var cam := camera()
	if cam == null or cam.global_position.distance_to(offer.point) > HUMAN_REACH * float(pose.call("size")): return {"why": "far"}
	return {}


## The tongue's view of `offer`: a pick on her head within LICK_NOSE_NEAR of her nose is her nose (a boop offer).
func _lick_offer(offer: Dictionary) -> Dictionary:
	if offer.is_empty() or offer.kind != "pet" or str(offer.get("region", "")) != "head": return offer
	var boop: Variant = (offer.target as Node).get("boop_node")
	if not (boop is Node) or not is_instance_valid(boop): return offer
	var nose: Vector3 = (boop as Node).call("nose_world")
	var her_scale: Variant = (offer.target as Node).get("body_scale")
	var near := LICK_NOSE_NEAR * (float(her_scale) if her_scale is float and float(her_scale) > 0.0 else 1.0)
	if Vector3(offer.point).distance_to(nose) >= near: return offer
	var nosed := offer.duplicate()
	nosed.kind = "boop"
	nosed.point = nose
	return nosed


## A click with the tongue: her nose licked once (her boop), or, held, her coat licked along (her pet). True when it
## began.
func begin_lick(offer: Dictionary) -> bool:
	if offer.is_empty() or not action.is_empty() or not _social_free(): return false
	if not _lick_fit(offer).is_empty(): return false
	if not OWNER.claim(inventory, self): return false
	action = "lick_nose" if offer.kind == "boop" else "lick"
	target = offer.target
	point = offer.point
	normal = offer.normal
	region = "nose" if offer.kind == "boop" else str(offer.get("region", ""))
	phase = "reach"
	used = false
	_t = 0.0
	_weight = 0.0
	_lap = -1
	_slip = 0.0
	_goal = Vector3.INF
	last_lick = {"kind": action, "region": region, "landed": false, "laps": 0, "pets": 0}
	return true


## Right click on her flank: a forehoof smacks it. True when it began.
func begin_smack(offer: Dictionary) -> bool:
	if offer.is_empty() or not action.is_empty() or not _social_free(): return false
	var plan := _plan(offer.point)
	if not plan.has("side"): return false
	if not OWNER.claim(inventory, self): return false
	action = "slap"
	target = offer.target
	point = offer.point
	normal = offer.normal
	side = int(plan.side)
	phase = "wind"
	used = false
	_t = 0.0
	_weight = 0.0
	_smack_from = point + normal * SMACK_BACK * float(pose.call("size"))
	last_smack = {"landed": false, "closest": INF}
	return true


## E on her foreleg: her hoof comes up to meet the player's. True when it began.
func begin_hoof(offer: Dictionary) -> bool:
	if offer.is_empty() or not action.is_empty() or not _social_free(): return false
	var her: Node3D = offer.target
	var hit := _hoof_hit(her, offer.point)
	if hit.is_empty(): return false
	var meet := _hoof_meeting(her, hit)
	if not meet.is_finite(): return false
	var plan := _plan(meet + _toward_me(meet) * HOOF_TOUCH * float(pose.call("size")))
	if not plan.has("side"): return false
	var hoof: Object = her.get("hoof_hold")
	if not bool(hoof.call("begin", hit, meet)): return false
	if not OWNER.claim(inventory, self):
		hoof.call("release")
		return false
	action = "hoof"
	target = her
	point = meet
	side = int(plan.side)
	phase = "reach"
	used = false
	_t = 0.0
	_weight = 0.0
	_her_goal = meet
	# A spa client's hoof care is not a hoof-hold (desktop_interactions.gd _begin_hoof).
	if not her.has_meta("spa_client"): her.emit_signal("physical_reaction", "hoofhold")
	return true


## Where their hooves meet: out from the player's chest toward her foreleg's upper-arm joint, as near HOOF_MEET_AHEAD as
## a forehoof of his reaches (her hoof kept HOOF_HER_ROOM out from her own shoulder), HOOF_MEET_HEIGHT above her hoof;
## INF when their shoulders are too far apart for her hoof to come, or no such point is in his reach.
func _hoof_meeting(her: Node3D, hit: Dictionary) -> Vector3:
	var shoulders: PackedVector3Array = pose.get("pre_shoulder")
	if not shoulders[0].is_finite(): return Vector3.INF
	var mine := (shoulders[0] + shoulders[1]) * 0.5
	var hers := Vector3(hit.tip)
	var skeleton: Variant = her.get("skeleton")
	if skeleton is Skeleton3D:
		var bone := (skeleton as Skeleton3D).find_bone("pony_upperArm_" + str(hit.get("side", "R")))
		if bone >= 0: hers = (skeleton as Skeleton3D).global_transform * (skeleton as Skeleton3D).get_bone_global_pose(bone).origin
	var size := float(pose.call("size"))
	var her_size: float = float(her.get("body_scale")) if her.get("body_scale") is float else 1.0
	var toward := Vector3(hers.x - mine.x, 0.0, hers.z - mine.z)
	var span := toward.length()
	if span < 0.05 or span > HOOF_SPAN * (size + her_size) * 0.5: return Vector3.INF
	var height := Vector3(hit.tip).y + HOOF_MEET_HEIGHT * minf(her_size, size)
	var room := span - HOOF_HER_ROOM * her_size
	var near := maxf(HOOF_MEET_AHEAD * size, span - HOOF_HER_REACH * her_size)
	for ahead: float in [1.0, 1.1, 1.2, 0.9]:
		var meet := mine + toward / span * minf(near * ahead, room)
		meet.y = height
		if _plan(meet + _toward_me(meet) * HOOF_TOUCH * size).has("side"): return meet
	return Vector3.INF


func _toward_me(at: Vector3) -> Vector3:
	var body := avatar()
	if body == null: return Vector3.ZERO
	var d := body.global_position - at
	d.y = 0.0
	return d.normalized() if d.length_squared() > 1e-6 else Vector3.ZERO


## A trunk in view and in reach: the forehoof strikes it. True when it began.
func begin_strike() -> bool:
	if not action.is_empty() or (is_instance_valid(carry) and bool(carry.call("busy"))): return false
	var found := _trunk()
	if found.is_empty() or not found.has("id") or bool(found.get("blocked", false)) or not found.has("side"): return false
	if not OWNER.claim(inventory, self): return false
	action = "punch"
	phase = "wind"
	side = int(found.side)
	_punch_id = str(found.id)
	_punch_end = found.point
	_punch_dir = found.dir
	_punch_from = _punch_end - _punch_dir * PUNCH_REACH * float(pose.call("size"))
	target = null
	used = false
	_t = 0.0
	_weight = 0.0
	last_strike = {"id": _punch_id, "struck": false, "closest": INF}
	return true


func _activity() -> Node:
	var value: Variant = game.get("apple_bucking") if is_instance_valid(game) and "apple_bucking" in game else null
	return value as Node if value is Node and is_instance_valid(value) else null


## The tree in view: {target, point (where the camera ray met it), collider, text} plus, for a trunk: id, blocked, and
## when a hoof reaches its strike point, side, point (the strike point) and dir. A basket gives its hint only.
func _trunk() -> Dictionary:
	var activity := _activity()
	var cam := camera()
	if activity == null or cam == null or not is_instance_valid(activity.get("orchard")): return {}
	if not bool(activity.call("player_near_orchard", 8.0)): return {}
	var hands: Variant = activity.get("hands")
	if hands is Object and is_instance_valid(hands) and (hands as Object).has_method("available") and not bool((hands as Object).call("available", "desktop")): return {}
	var size := float(pose.call("size"))
	var reach := PICK_REACH * size
	var hit := _ray(cam.global_position, cam.global_position - cam.global_basis.z * maxf(reach, BASKET_LOOK))
	if hit.is_empty(): return {}
	var collider := hit.get("collider") as Node
	var baskets: Variant = activity.get("baskets")
	if collider != null and collider.get_parent() == activity and baskets is Dictionary:
		for id: String in baskets:
			if (baskets as Dictionary)[id] == collider:
				return {"target": collider, "text": BASKET_TEXT, "point": activity.call("basket_for", id), "visible_pick": true}
	if cam.global_position.distance_to(hit.position) > reach: return {}
	var orchard: Object = activity.get("orchard")
	var id: String = str(orchard.call("tree_from_hit", hit))
	var trees: Variant = activity.get("trees")
	if id.is_empty() or not (trees is Dictionary) or not (trees as Dictionary).has(id): return {}
	var tree: Dictionary = (trees as Dictionary)[id]
	if (activity.call("player_position") as Vector3).distance_to(tree.position) > 3.2: return {}
	var body_collider := hit.get("collider") as CollisionObject3D
	if body_collider == null or not hit.has("shape"): return {}
	# All trunks share one body: outline only the shape hit (apple_bucking_hands.gd _trunk_hint).
	var shape_node := body_collider.shape_owner_get_owner(body_collider.shape_find_owner(int(hit.shape))) as Node3D
	if not is_instance_valid(shape_node): return {}
	var found := {"target": shape_node, "point": hit.position, "collider": body_collider, "id": id, "visible_pick": true}
	if not bool(activity.call("can_strike", id)):
		var why := str(activity.call("strike_block_reason", id))
		if why.is_empty(): return {}
		found.text = why
		found.outline = null
		found.blocked = true
		return found
	# The point a standing pony strikes: the camera's point, or the trunk at STRIKE_HEIGHT straight ahead of her.
	var body := avatar()
	var ground := body.global_position.y if body != null else Vector3(hit.position).y
	var strike: Vector3 = hit.position
	if strike.y - ground > STRIKE_HEIGHT * size:
		var level := ground + STRIKE_HEIGHT * size
		var from := Vector3(cam.global_position.x, level, cam.global_position.z)
		var toward := Vector3(strike.x, level, strike.z) - from
		var low := _ray(from, from + toward.normalized() * (toward.length() + 0.4)) if toward.length() > 0.01 else {}
		if not low.is_empty() and str(orchard.call("tree_from_hit", low)) == id: strike = low.position
	var plan := _plan(strike)
	if not plan.has("side"):
		found.text = _reach_words(str(plan.get("why", "far"))) + " · Strike the trunk"
		found.outline = null
		return found
	var dir := strike - Vector3(cam.global_position.x, strike.y, cam.global_position.z)
	found.dir = dir.normalized() if dir.length_squared() > 1e-6 else -cam.global_basis.z
	found.side = int(plan.side)
	found.point = strike
	found.text = TRUNK_TEXT
	return found


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2)
	var exclude: Array[RID] = []
	for item: Variant in [rig, avatar()]:
		if item is CollisionObject3D and is_instance_valid(item): exclude.append((item as CollisionObject3D).get_rid())
	query.exclude = exclude
	return rig.get_world_3d().direct_space_state.intersect_ray(query)


# Per frame.

func _process(delta: float) -> void:
	if action.is_empty():
		return
	var body := avatar()
	var leaving := not _available() or body == null or (action != "punch" and not is_instance_valid(target))
	# A boop of the pony in the carry ends if she leaves the magic.
	if not leaving and action == "boop" and target.call("is_held") == true and (not is_instance_valid(carry) or carry.get("target") != target):
		leaving = true
	if not leaving and float(body.get("actual_speed")) > MOVE_CANCEL * float(pose.call("size")):
		leaving = true
	if leaving and phase != "return":
		_return()
	if leaving and (not is_instance_valid(pose) or body == null):
		_finish()
		return
	_t += delta
	if phase != "return":
		match action:
			"boop": _boop_step()
			"pet": _pet_step()
			"hoof": _hoof_step()
			"punch": _punch_step()
			"slap": _smack_step()
			"lick_nose", "lick": _lick_step(delta)
	elif action == "boop" and is_instance_valid(target):
		_watch_hoof()
	elif action in ["lick_nose", "lick"]:
		_lick_back(delta)
	if action.is_empty():
		return
	pose.set("side", side)
	pose.set("goal", _goal)
	pose.set("reach_weight", _weight)
	if phase == "return":
		pose.set("rear_goal", 0.0)
		_weight = _weight_from * (1.0 - smoothstep(0.0, 1.0, _t / RETURN_SECONDS))
		pose.set("reach_weight", _weight)
		if _t >= RETURN_SECONDS and float(pose.get("rear")) < 0.02:
			_finish()
	elif _goal.is_finite():
		var plan: Dictionary = pose.call("rear_for", side, _goal)
		if plan.has("rear"): pose.set("rear_goal", float(plan.rear))


func _tip() -> Vector3:
	var tips: PackedVector3Array = pose.get("posed_tip")
	return tips[clampi(side, 0, 1)]


func _boop_step() -> void:
	var boop: Variant = target.get("boop_node")
	if not (boop is Node) or not is_instance_valid(boop):
		_return()
		return
	var cam := camera()
	# A boop node without the nose press (Spike's spike_touch.gd) has no press_offset and no press().
	var offset: Variant = (boop as Node).get("press_offset")
	var nose: Vector3 = Vector3((boop as Node).call("nose_world")) + (Vector3(offset) if offset is Vector3 else Vector3.ZERO)
	var back := (cam.global_position - nose).normalized() if cam != null else Vector3.ZERO
	_watch_hoof()
	_goal = nose + back * BOOP_STANDOFF * float(pose.call("size"))
	var tip := _tip()
	var gap := tip.distance_to(_goal) if tip.is_finite() else INF
	if phase == "reach":
		_weight = smoothstep(0.0, 1.0, _t / BOOP_REACH)
		last_boop.closest = minf(float(last_boop.closest), gap)
		if _weight >= 1.0 and (gap < CONTACT or _t > BOOP_REACH + 0.9):
			# A desktop boop lands once the hoof is there (desktop_interactions.gd: her head turns to watch it come).
			if gap < BOOP_MISS:
				used = true
				target.call("boop")
				last_boop.landed = true
				last_boop.at = _t
			phase = "rest"
			_t = 0.0
	elif phase == "rest":
		if used and cam != null and (boop as Node).has_method("press"):
			(boop as Node).call("press", Vector3(nose.x - cam.global_position.x, 0.0, nose.z - cam.global_position.z))
		if _t >= BOOP_REST:
			_return()


func _pet_step() -> void:
	var current := _select()
	if not _pressed or current.is_empty() or current.target != target:
		_return()
		return
	point = current.point
	normal = current.normal
	region = str(current.get("region", region))
	var cam := camera()
	var goal := point + normal * 0.01
	if region in ["mane", "tail"]: goal -= normal * SOFT_SINK * float(pose.call("size"))
	if used and cam != null:
		# A small stroke along the touched surface (desktop_interactions.gd presentation).
		var tangent := cam.global_basis.x - normal * cam.global_basis.x.dot(normal)
		if tangent.length_squared() > 0.001:
			goal += tangent.normalized() * sin(_t * TAU / STROKE_SECONDS) * STROKE_SWAY * float(pose.call("size"))
	if not _plan(goal).has("side"):
		_return()
		return
	_goal = goal
	_weight = smoothstep(0.0, 1.0, _t / STROKE_REACH) if not used else 1.0
	var tip := _tip()
	if not used and _weight >= 1.0 and tip.is_finite() and tip.distance_to(goal) < CONTACT * 1.6:
		used = true
		_t = 0.0
	if used:
		var touch: Variant = target.get("touch_body")
		if touch is Node and is_instance_valid(touch): (touch as Node).call("desktop_pet", region)
		if is_instance_valid(words): words.call("touching", target, "stroke", region)


func _hoof_step() -> void:
	var hoof: Variant = target.get("hoof_hold")
	if not (hoof is Object) or not bool((hoof as Object).call("active")):
		_return()
		return
	(hoof as Object).call("update", _her_goal)
	var grip: Transform3D = (hoof as Object).call("grip")
	var hers := grip.origin
	point = hers
	_goal = hers + _toward_me(hers) * HOOF_TOUCH * float(pose.call("size"))
	_weight = smoothstep(0.0, 1.0, _t / STROKE_REACH)
	var tip := _tip()
	if not used and _weight >= 1.0 and tip.is_finite() and tip.distance_to(_goal) < CONTACT * 2.0:
		used = true


func _punch_step() -> void:
	match phase:
		"wind":
			var size := float(pose.call("size"))
			_goal = _punch_from + Vector3.UP * 0.04 * size
			_weight = smoothstep(0.0, 1.0, _t / PUNCH_WIND)
			if _t >= PUNCH_WIND:
				phase = "strike"
				_t = 0.0
		"strike":
			var k := clampf(_t / PUNCH_STRIKE, 0.0, 1.0)
			# To the bark and no further (a hoof inside the trunk would start the judging ray inside it).
			_goal = (_punch_from + Vector3.UP * 0.04 * float(pose.call("size"))).lerp(_punch_end - _punch_dir * 0.01, k * k)
			_weight = 1.0
			var tip := _tip()
			if tip.is_finite(): last_strike.closest = minf(float(last_strike.closest), tip.distance_to(_punch_end))
			if k >= 1.0:
				phase = "hold"
				_t = 0.0
		"hold":
			# Judged once the pose has drawn the hoof at the bark (a frame after the goal got there).
			if not used and _t > 0.03:
				used = true
				_judge_strike()
			if _t >= PUNCH_HOLD:
				_return()


## Her surface's "up" for a lap: the world's up laid along her coat (or her heading's, where the coat faces up).
func _coat_up(n: Vector3) -> Vector3:
	var up := Vector3.UP - n * Vector3.UP.dot(n)
	if up.length_squared() < 0.01 and is_instance_valid(target):
		var ahead := -target.global_basis.z
		up = ahead - n * ahead.dot(n)
	return up.normalized() if up.length_squared() > 1e-6 else Vector3.UP


## A lick in progress: the tongue on her, lapping up her coat (a nose lick: one lap; held: a lap every LAP_SECONDS while
## the click is held and the crosshair stays on her coat within reach).
func _lick_step(delta: float) -> void:
	var s := float(pose.call("size"))
	if action == "lick":
		if not _pressed:
			_return()
			return
		var current := _lick_offer(_select())
		if current.is_empty() or current.target != target or current.kind == "boop" or not _lick_fit(current).is_empty():
			# The crosshair slipping off her neck for a moment (a region's edge, her nose's pick) keeps the lick where it
			# was; LICK_SLIP seconds off ends it.
			_slip += delta
			if _slip > LICK_SLIP:
				_return()
				return
		else:
			_slip = 0.0
			point = current.point
			normal = current.normal
			region = str(current.get("region", region))
	else:
		var boop: Variant = target.get("boop_node")
		if boop is Node and is_instance_valid(boop): point = (boop as Node).call("nose_world")
		var cam := camera()
		if cam != null: normal = (cam.global_position - point).normalized()
	var seconds := NOSE_LICK_SECONDS if action == "lick_nose" else LAP_SECONDS
	var lap := int(_t / seconds)
	var u := fmod(_t, seconds) / seconds
	if action == "lick_nose" and lap >= 1:
		_return()
		return
	if lap != _lap:
		_lap = lap
		_lick_up = _coat_up(normal)
		if is_instance_valid(tongue): tongue.call("lap_sound", point, action == "lick_nose")
		last_lick.laps = int(last_lick.laps) + 1
	# Up her coat from a little below the point, pressed on it, lifted off at the top. A nose lick is that one stroke; a
	# held lick goes back down clear of her and is pressed on again at the bottom, each part starting where the last one
	# ended, so nothing jumps between laps.
	var sink := 0.004 * s if region != "mane" else SOFT_SINK * 0.5 * s
	var along := u - 0.5
	var off := smoothstep(0.7, 1.0, u)
	if action == "lick":
		if u < LAP_UP:
			var k := u / LAP_UP
			along = lerpf(-0.5, 0.5, smoothstep(0.0, 1.0, k))
			off = smoothstep(0.8, 1.0, k)
		else:
			var k := (u - LAP_UP) / (1.0 - LAP_UP)
			along = lerpf(0.5, -0.5, smoothstep(0.0, 1.0, k))
			off = 1.0 - smoothstep(0.75, 1.0, k)
	var tip := point + _lick_up * LAP_LENGTH * s * along + normal * (off * LAP_LIFT * s - sink)
	if is_instance_valid(tongue):
		tongue.call("show_at", tip, (-normal - _lick_up * 0.35).normalized(), _lick_up, s, 0.15 + 0.7 * (along + 0.5))
		tongue.call("strand_step", delta, tip, point, normal, target, s)
	_watch_point(tip)
	if not used and u > 0.15:
		used = true
		last_lick.landed = true
		if is_instance_valid(tongue): tongue.call("licked", target, region)
		if action == "lick_nose":
			target.call("boop")
	if used and is_instance_valid(words):
		words.call("touching", target, "lick", "nose" if action == "lick_nose" else region)
	if action == "lick" and used:
		var touch: Variant = target.get("touch_body")
		if touch is Node and is_instance_valid(touch):
			(touch as Node).call("desktop_pet", region)
			last_lick.pets = int(last_lick.pets) + 1


## The tongue drawn back off her as the lick ends (the strand stretches and breaks).
func _lick_back(delta: float) -> void:
	if not is_instance_valid(tongue) or not is_instance_valid(target): return
	var s := float(pose.call("size"))
	var k := clampf(_t / RETURN_SECONDS, 0.0, 1.0)
	var tip := point + normal * (LAP_LIFT * s + 0.06 * s * k)
	tongue.call("show_at", tip, -normal, _lick_up, s, 0.85 * (1.0 - k))
	tongue.call("strand_step", delta, tip, point, normal, target, s)
	if k >= 0.6: tongue.call("hide_tongue")


## Her eyes on the tongue (the marker her gaze code expects of a booping finger).
func _watch_point(at: Vector3) -> void:
	if not is_instance_valid(target) or not target.has_method("set_action_gaze"): return
	if not is_instance_valid(_gaze):
		_gaze = Node3D.new()
		_gaze.name = "BoopHoof"
		_gaze.set_meta("boop_finger", true)
		add_child(_gaze)
	_gaze.global_position = at
	if target.get("action_gaze_target") != _gaze: target.call("set_action_gaze", _gaze)


## Back off her coat, in to the flank point, a moment on it; at the contact the flank is picked again and the hoof must be
## within SMACK_NEAR of it, as desktop_interactions.gd _action_contact judges the human's hand; then her own
## desktop_impact (mark, sound, jiggle, blush, physical_reaction "flank_smack").
func _smack_step() -> void:
	var size := float(pose.call("size"))
	match phase:
		"wind":
			_goal = _smack_from
			_weight = smoothstep(0.0, 1.0, _t / SMACK_WIND)
			if _t >= SMACK_WIND:
				phase = "strike"
				_t = 0.0
		"strike":
			var k := clampf(_t / SMACK_STRIKE, 0.0, 1.0)
			_goal = _smack_from.lerp(point - normal * 0.01 * size, k * k)
			_weight = 1.0
			var tip := _tip()
			if tip.is_finite(): last_smack.closest = minf(float(last_smack.closest), tip.distance_to(point))
			if k >= 1.0:
				phase = "hold"
				_t = 0.0
		"hold":
			if not used and _t > 0.03:
				used = true
				var current := _flank_offer()
				var tip := _tip()
				last_smack.hoof_gap = tip.distance_to(current.point) if not current.is_empty() and tip.is_finite() else INF
				if not current.is_empty() and current.target == target and float(last_smack.hoof_gap) <= SMACK_NEAR:
					last_smack.landed = bool((current.flank as Node).call("desktop_impact", current))
					print("[pony_player_interactions] hoof smack: %s" % ("landed" if last_smack.landed else "refused"))
			if _t >= SMACK_HOLD:
				_return()


## As apple_bucking_hands.gd judges the human's punch at its contact: the hoof within PUNCH_REACH of the point the camera
## ray found, and a ray from the hoof (its middle, as the human's from the palm's centre) to PUNCH_PAST beyond that
## point finds that same tree first; then the orchard decides.
func _judge_strike() -> void:
	var activity := _activity()
	var tip := _tip()
	if activity == null or not tip.is_finite(): return
	last_strike.hoof_gap = tip.distance_to(_punch_end)
	if tip.distance_to(_punch_end) > PUNCH_REACH: return
	var hoof := tip - _punch_dir * HOOF_MIDDLE * float(pose.call("size"))
	var hit := _ray(hoof, _punch_end + (_punch_end - hoof).normalized() * PUNCH_PAST)
	var orchard: Object = activity.get("orchard")
	var id := str(orchard.call("tree_from_hit", hit)) if orchard != null else ""
	last_strike.ray_tree = id
	if id == _punch_id:
		var struck: bool = activity.call("strike", _punch_id, 1.0)
		last_strike.struck = struck
		print("[pony_player_interactions] hoof strike on %s: %s" % [_punch_id, "apples" if struck else "refused"])


## While a boop comes in, her eyes follow the hoof to her nose (desktop_interactions.gd _watch_finger): a marker at the
## hoof tip tagged "boop_finger", as her own gaze code expects of a booping finger.
func _watch_hoof() -> void:
	if not is_instance_valid(target) or not target.has_method("set_action_gaze"): return
	var tip := _tip()
	if not tip.is_finite(): return
	if not is_instance_valid(_gaze):
		_gaze = Node3D.new()
		_gaze.name = "BoopHoof"
		_gaze.set_meta("boop_finger", true)
		add_child(_gaze)
	_gaze.global_position = tip
	if target.get("action_gaze_target") != _gaze: target.call("set_action_gaze", _gaze)


## The leg goes back down; the touch ends on her side now (her stroke, her hoof).
func _return() -> void:
	if phase == "return": return
	if is_instance_valid(target):
		var touch: Variant = target.get("touch_body")
		if touch is Node and is_instance_valid(touch): (touch as Node).call("desktop_pet_end")
		if action == "hoof":
			var hoof: Variant = target.get("hoof_hold")
			if hoof is Object: (hoof as Object).call("release")
	phase = "return"
	_weight_from = _weight
	_t = 0.0


func _finish() -> void:
	if action.is_empty(): return
	if is_instance_valid(target):
		if is_instance_valid(_gaze) and target.get("action_gaze_target") == _gaze: target.call("set_action_gaze", null)
		var touch: Variant = target.get("touch_body")
		if touch is Node and is_instance_valid(touch): (touch as Node).call("desktop_pet_end")
		if action == "hoof":
			var hoof: Variant = target.get("hoof_hold")
			if hoof is Object and int((hoof as Object).get("leg_index")) >= 0: (hoof as Object).call("release")
	if is_instance_valid(pose):
		pose.set("reach_weight", 0.0)
		pose.set("rear_goal", 0.0)
		pose.set("goal", Vector3.INF)
	if is_instance_valid(tongue):
		tongue.call("hide_tongue")
		tongue.call("strand_clear")
	action = ""
	phase = ""
	target = null
	used = false
	_pressed = false
	_goal = Vector3.INF
	OWNER.release(inventory, self)


## Menus and alt-tab cancel the owner (desktop_action_owner.gd).
func cancel_desktop_activity() -> void:
	_return()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: cancel_desktop_activity()


func _exit_tree() -> void:
	_finish()


# Hints.

func interaction_hint() -> Dictionary:
	if not _available(): return {}
	if action == "hoof":
		return {"target": target, "point": point, "text": "E · Release hoof", "outline": null, "visible_pick": true}
	if action == "pet" and is_instance_valid(target):
		return {"target": target, "point": point, "text": "Hold click · Stroke " + region, "outline": null, "visible_pick": true}
	if action == "lick" and is_instance_valid(target):
		return {"target": target, "point": point, "text": "Hold click · Lick " + region, "outline": null, "visible_pick": true}
	if not action.is_empty(): return {}
	if is_instance_valid(carry) and bool(carry.call("busy")): return {}
	if _social_free():
		var offer := _select()
		if tool == "tongue": offer = _lick_offer(offer)
		if not offer.is_empty() and tool == "tongue":
			var fit := _lick_fit(offer)
			var said := ""
			if fit.is_empty(): said = "Click · Lick nose" if offer.kind == "boop" else "Hold click · Lick " + str(offer.region)
			elif fit.why == "far": said = "Step closer to lick"
			elif fit.why == "where": said = "Lick her nose or her coat"
			# A young pony: no lick is offered, as no smack is.
			offer.text = ("Tongue · " + said if not said.is_empty() else "Tongue") + "   Wheel · Hoof"
			offer.outline = null
			return offer
		if not offer.is_empty():
			var plan := _plan(offer.point)
			var text := ""
			if plan.has("side"):
				text = "Click · Boop" if offer.kind == "boop" else "Hold click · Stroke " + str(offer.region)
			else:
				text = _reach_words(str(plan.get("why", "far")))
			var hoof := _hoof_hit(offer.target, offer.point)
			if not hoof.is_empty():
				var meet := _hoof_meeting(offer.target, hoof)
				var fits := meet.is_finite() and _plan(meet + _toward_me(meet) * HOOF_TOUCH * float(pose.call("size"))).has("side")
				text += "   E · Hold hoof" if fits else "   Step closer to hold her hoof"
			if plan.has("side") and not _flank_offer().is_empty(): text += "   Right click · Smack"
			text += "   G · Carry in magic   Hold G · Bridal carry   Wheel · Tongue"
			offer.text = text
			offer.outline = null
			return offer
	var tree := _trunk()
	if tree.has("text"):
		tree.erase("side")
		return tree
	return {}
