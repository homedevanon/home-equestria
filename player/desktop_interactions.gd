extends Node
## Contextual desktop actions. One active hand, with a supporting hand for carries.
## This adapter supplies deliberate commands and presentation targets, never XR tracking.
## Observers can display the available carry actions. An empty list ends the hint.
signal cradle_controls_changed(rows: Array)

const FLIGHT_INPUT := preload("res://player/wing_flight.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const OWNER := preload("res://player/desktop_action_owner.gd")
const TOUCH_REACH := 1.6
const CONTACT_SECONDS := .16
const STROKE := preload("res://player/desktop_stroke.gd")
const STATION_INPUT := preload("res://world/mechanics/stations/station_input.gd")
var _stroke: RefCounted
var _approaching := false
var _trailing := 0.
const SUPPORT := preload("res://player/carry_support.gd")
## Where his palms rest relative to her chest's side grips while carrying (negative = inside them).
const CARRY_PALM := -.03
## Bridal carry: how far below her spine and thighs his palms rest.
const CRADLE_UNDER := .1
## Boop while carrying (dev 2026-12-06: "add a feature to boop ponies while i'm holding them"): how
## far the view ray may pass from her nose and still aim at it.
const HELD_BOOP_AIM := .09
var camera: Camera3D
var body: Node3D
var inventory: Node
var interactor: Node
var _action := ""
var _target: Node3D
var _offer: Dictionary = {}
var _point := Vector3.ZERO
var _normal := Vector3.UP
var _time := 0.0
var _used := false
var _pressed := false
var _offered:=false
var _tap_age:=0.
var _tap_from:=Vector3.INF
var _hoof_anchor := Vector3.ZERO
var _slap_until := 0
var _avatar: Node
var _held_pose := false
var _cradle_rows_in := 0.0
var _cradle_rows: Array = []


func setup(view: Camera3D, movement: Node3D, items: Node, reach: Node) -> void:
	camera = view; body = movement; inventory = items; interactor = reach
	add_to_group("desktop_interactions")
	add_to_group("interaction_hint_sources")
	process_physics_priority = -30
	if is_instance_valid(interactor): interactor.desktop_actions = self
	call_deferred("_bind_presentation")


func _bind_presentation() -> void:
	if not is_instance_valid(inventory) or not "desktop_presentation" in inventory: return
	_avatar = inventory.desktop_presentation
	if is_instance_valid(_avatar) and _avatar.has_signal("action_contact") and not _avatar.action_contact.is_connected(_action_contact):
		_avatar.action_contact.connect(_action_contact)


func _present(kind: String, point: Vector3, normal: Vector3) -> bool:
	if not is_instance_valid(_avatar): _bind_presentation()
	if not is_instance_valid(_avatar): return false
	if kind=="pinch":
		if _used:
			_avatar.set_hold_target("right",Transform3D(camera.global_basis.orthonormalized(),point+normal*.032),"hold")
			_held_pose=true
			return true
		return _avatar.request_action("reach",point,normal)
	if kind in ["carry", "hoof_hold"]:
		var facing := camera.global_basis.orthonormalized()
		var right := point
		if kind == "carry":
			# A hand at her chest grip sinks into her chest whichever way she faces: hold her sides.
			var across := camera.global_basis.x * (_carry_half_width() + CARRY_PALM)
			right = point + across
			var left := point - across
			# Bridal carry: his left hand behind her upper back and neck, his right under her hind
			# legs, mid-gaskin (the hocks ride too high for his reach).
			var cradled := smoothstep(0.0, 1.0, interactor.cradle_amount())
			if cradled > 0.0:
				var pony: Node3D = interactor.held
				var size := float(pony.get("body_scale") if pony.get("body_scale") != null else 1.0)
				var pivot: Node3D = pony.get("pivot")
				var back: Vector3 = (pony.global_basis * pivot.transform.basis).orthonormalized() * Vector3.UP if pivot != null else Vector3.DOWN
				left = left.lerp(_bone_point(pony, ["pony_spine1", "pony_neck1"]) + back * CRADLE_UNDER * size, cradled)
				right = right.lerp(_bone_point(pony, ["pony_tibia_L", "pony_tibia_R", "pony_legLower_L", "pony_legLower_R"]) + Vector3.DOWN * CRADLE_UNDER * .6 * size, cradled)
			# Let the opposite palm support the weight. Keep the first
			# hand on the actual moving patch until a deliberate switch
			# to the two-arm cradle, even while typing or turning.
			var hold:Variant=interactor.get("coat_grip")
			if hold!=null and cradled<1.:
				if "coat_driver" in _avatar:_avatar.coat_driver=self
				var at:Vector3=hold.current(interactor.held)
				if at.is_finite():
					if hold.side=="left":left=at.lerp(left,cradled)
					else:right=at.lerp(right,cradled)
			_avatar.set_hold_target("left", Transform3D(facing, left), "hold")
		# A held boop: his right hand leaves its carry spot and comes back to it.
		if kind == "carry" and _action == "boop": _avatar.set_action_origin(Transform3D(facing, right))
		else: _avatar.set_hold_target("right", Transform3D(facing, right), "hold")
		_held_pose = true
		return true
	if kind == "pet" and _avatar.update_action_target(kind, point, normal): return true
	return _avatar.request_action(kind, point, normal)


## The average world position of these bones of hers (her grip point if none are found).
func _bone_point(pony: Node3D, names: Array) -> Vector3:
	var skeleton: Skeleton3D = pony.get("skeleton")
	var sum := Vector3.ZERO
	var found := 0
	for bone_name: String in names:
		var bone := skeleton.find_bone(bone_name) if skeleton != null else -1
		if bone < 0: continue
		sum += skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
		found += 1
	return sum / found if found > 0 else pony.get_grip_transform("chest").origin


## Half her chest's width, from her own side grips, so it fits foals and grown ponies alike.
func _carry_half_width() -> float:
	var pony: Node3D = interactor.held
	return pony.get_grip_transform("left_chest").origin.distance_to(pony.get_grip_transform("right_chest").origin) * .5


func busy() -> bool:
	return not _action.is_empty() or (is_instance_valid(interactor) and is_instance_valid(interactor.held))


func _human() -> bool:
	return not PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree()))


func _available() -> bool:
	if not is_instance_valid(camera) or not is_instance_valid(body) or not is_instance_valid(inventory): return false
	if get_tree().paused or body.get("controls_locked") == true or body.get_meta("knocked_down", false): return false
	if body.get("flying") == true or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return false
	if not _human(): return false
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return false
	return true


## Why can_accept_world_action() is false, for the log (Anon 2026-12-03: "G is not working").
func refusal() -> String:
	if not is_instance_valid(camera) or not is_instance_valid(body) or not is_instance_valid(inventory): return "no camera/body/inventory"
	if get_tree().paused: return "paused"
	if body.get("controls_locked") == true: return "controls locked"
	if body.get_meta("knocked_down", false): return "knocked down"
	if body.get("flying") == true: return "flying"
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return "mouse not captured"
	if not _human(): return "not in human form"
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return "typing in %s" % focus.get_path()
	if inventory.held.has("desktop"): return "hand holds %s" % str(inventory.held.get("desktop"))
	if inventory.holding_case == "desktop": return "holding the case"
	var owner: Variant = inventory.get_meta("desktop_activity_owner") if inventory.has_meta("desktop_activity_owner") else null
	if is_instance_valid(owner) and owner != self: return "desktop owned by %s (%s)" % [owner.get_path(), owner.get_script().resource_path if owner.get_script() else "?"]
	return "none"


func can_accept_world_action() -> bool:
	if not _available() or inventory.held.has("desktop") or inventory.holding_case == "desktop": return false
	var owner: Variant = inventory.get_meta("desktop_activity_owner") if inventory.has_meta("desktop_activity_owner") else null
	return not is_instance_valid(owner) or owner == self


func _social_free() -> bool:
	if not can_accept_world_action() or (is_instance_valid(interactor) and is_instance_valid(interactor.held)): return false
	var host: Node = inventory.get_parent()
	var kisser: Variant = host.get("kisser") if "kisser" in host else null
	if is_instance_valid(kisser) and is_instance_valid(kisser.get("_active")): return false
	if STATION_INPUT.owns_touch(inventory,"desktop"): return false
	var cuddle: Node = get_tree().get_first_node_in_group("cuddle_input")
	return not is_instance_valid(cuddle) or not is_instance_valid(cuddle.current)


func _ponies() -> Array:
	var host: Node = inventory.get_parent()
	var actors: Variant = host.get("mares") if "mares" in host else null
	return actors if actors is Array else []


func _clear_to(point: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1 | 8 | (1 << 17))
	return camera.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _touch_limit() -> float:
	if is_instance_valid(_avatar) and is_instance_valid(_avatar.avatar):
		return minf(TOUCH_REACH, _avatar.MAX_REACH*float(_avatar.avatar.model_scale))
	return TOUCH_REACH


func carry_offer(distance:float)->Dictionary:
	if not _social_free():return {}
	return _select(false,distance)


# Lower the standing eye only after a deliberate press. A longer arm could
# select through a wall or above a shelf. The moving patch still has to be
# visible and within the arm's original reach before the hand touches it.
## A hoof or a lower leg asks for a deeper bend than her back does.
const LEAN := .43
const HOOF_LEAN := .62
func _lowering_room(deepest := LEAN) -> float:
	if not is_instance_valid(interactor) or not "contact_lean" in interactor: return 0.
	if not body is DesktopPlayerNative or body.headset_view or not body.is_on_floor(): return 0.
	if body.crouching or is_instance_valid(body.seat) or body.get("lying")==true: return 0.
	if body.swimming.active or body.has_meta("lay_hold") or body.has_meta("kiss_hold"): return 0.
	if body.get("_eye_height") == null: return 0.
	return minf(deepest, maxf(0., float(body._eye_height)-.92))


func _lower_to(at: Vector3, limit: float, room: float) -> float:
	var delta := camera.global_position-at
	var horizontal := delta.x*delta.x+delta.z*delta.z
	var comfortable := limit*.911
	if room<=0. or delta.y<=0. or horizontal >= comfortable*comfortable: return 0.
	var drop := delta.y - sqrt(comfortable*comfortable-horizontal)
	var now:=float(body.get_meta("lean_down",0.))
	if drop <= 0. or drop+now>room: return 0.
	if not _clear_to(camera.global_position-Vector3.UP*drop): return 0.
	return drop+now


## Her nose when he points at it, near enough for his arm or for his arm after a small bend, else {}.
## Asked before stroking: standing, her nose is often just out of reach, and the bend for a stroke took
## the click, so a boop aimed from above petted her instead (player, 27 December).
func _boop_offer(best: Dictionary, origin: Vector3, end: Vector3, limit: float, room: float) -> Dictionary:
	var boop: Node = best.target.get("boop_node")
	if not is_instance_valid(boop): return {}
	var nose: Vector3 = boop.nose_world()
	if not nose.is_finite(): return {}
	var pointed:=Vector3(best.point).distance_to(nose)<.065
	if not pointed and best.get("region","") in ["head","mane"] and boop.has_method("aimed_at_nose"):
		pointed=origin.distance_to(nose)<=limit+room and boop.aimed_at_nose(origin,end) and _clear_to(nose)
	if not pointed: return {}
	var offer := best.duplicate()
	offer.kind = "boop"; offer.point = nose
	if origin.distance_to(nose) > limit*.986:
		var dip := _lower_to(nose,limit,room)
		if dip > 0.: offer.lower = dip
		elif origin.distance_to(nose) > limit: return {}
	return offer


func _select(slap: bool = false, carry_reach := 0., stroke := false, hint := false, deepest := LEAN) -> Dictionary:
	var origin := camera.global_position
	var limit := _touch_limit()
	var room := _lowering_room(deepest) if stroke else 0.
	var reach := minf(TOUCH_REACH,limit+room)
	if carry_reach>0.:reach=carry_reach
	elif hint and is_instance_valid(interactor):reach=interactor.REACH
	var end := origin - camera.global_basis.z * reach
	var closest := reach + .001
	var best: Dictionary = {}
	for actor: Variant in _ponies():
		if not is_instance_valid(actor) or not actor.is_inside_tree() or not actor.is_visible_in_tree(): continue
		var max_d:=reach+1.6 if carry_reach>0. or hint else 3.
		if actor.global_position.distance_squared_to(origin) > max_d*max_d or actor.is_held(): continue
		var touch: Node = actor.get("touch_body")
		if not is_instance_valid(touch): continue
		var hit: Dictionary = touch.desktop_preview(origin, end) if hint and touch.has_method("desktop_preview") else touch.desktop_offer(origin, end)
		if hit.is_empty(): continue
		var distance: float = origin.distance_to(hit.point)
		if distance >= closest: continue
		closest = distance; best = hit
	if best.is_empty(): return {}
	if carry_reach>0.:return best
	if not slap:
		var nose_offer := _boop_offer(best,origin,end,limit,room)
		if not nose_offer.is_empty(): return nose_offer
	if closest>limit:
		var dip := _lower_to(best.point,limit,room)
		if dip>0.:
			best.kind="pet"
			best.lower=dip
			return best
		if hint and SUPPORT.available(best.target) and SUPPORT.clear(best.target,origin,best.point):
			best.kind="carry"
			return best
		return {}
	if slap:
		var identity: Resource = best.target.get("identity")
		if identity != null and bool(identity.get("filly")): return {}
		var flank: Node = best.target.get_node_or_null("FlankTouch")
		if flank == null:
			for child: Node in best.target.get_children():
				if child.has_method("desktop_impact"): flank = child; break
		if flank == null: return {}
		var hit: Dictionary = flank.desktop_offer(origin, end)
		if hit.is_empty() or not _clear_to(hit.point): return {}
		# A head/leg between the eye and rear patch remains an obstruction.
		if Vector3(best.point).distance_to(hit.point) > .16: return {}
		hit.flank = flank
		return hit
	var boop: Node = best.target.get("boop_node")
	best.kind = "pet"
	if stroke and closest>limit*.945:
		var ease:=_lower_to(best.point,limit,room)
		if ease>0.:best.lower=ease
	if str(best.get("region",""))=="head" and is_instance_valid(boop) and boop.has_method("cheek_at"):
		var pad:String=boop.cheek_at(best.point)
		if pad!="":best.pad=pad
	return best


func _claim() -> void:
	OWNER.claim(inventory, self)


func _unclaim() -> void:
	OWNER.release(inventory, self)


func cancel_desktop_activity() -> void:
	if _keeps_cradle(): return
	_finish()
	if _carry_waits_for_ground(): return
	if is_instance_valid(interactor) and is_instance_valid(interactor.held): interactor._drop()


## Bridal carried, she stays in his arms through chat, menus and alt-tab: only he puts her down
## (G, or carrying her normally first). Knocked down, flying or in pony form still lets go.
func _keeps_cradle() -> bool:
	return is_instance_valid(interactor) and is_instance_valid(interactor.held) and interactor.cradled 		and is_instance_valid(camera) and is_instance_valid(body) and not body.get_meta("knocked_down", false) 		and body.get("flying") != true and _human()


## Typing in the chat box (world/ui/chat_box.gd sets the player's "chat_typing" meta) keeps an
## ordinary carry too (player board #44: Enter dropped the mare he carried): the chat's movement
## lock is not a reason to let go. Menus, alt-tab, knocked down, flying or pony form still do.
func _keeps_carry() -> bool:
	if _keeps_cradle(): return true
	if not is_instance_valid(body) or not body.get_meta("chat_typing", false) or get_tree().paused: return false
	return is_instance_valid(interactor) and is_instance_valid(interactor.held) and is_instance_valid(camera) \
		and not body.get_meta("knocked_down", false) and body.get("flying") != true and _human()


## A carried pony is never let go by the chat box, a menu, the map or alt-tab while he is in
## the air or she is held out over a drop (thread 43671981: Starlight fell into the pit outside
## Cantertown when he wing-flew with her and typed to her). That release waits until he stands on
## ground with ground close under her; his own G tap or throw still lets go at once, and knocked
## down, debug fly or pony form still let go as before.
func _carry_waits_for_ground() -> bool:
	if not is_instance_valid(interactor) or not is_instance_valid(interactor.held) or not is_instance_valid(body): return false
	if body.get_meta("knocked_down", false) or body.get("flying") == true or not _human(): return false
	var wings: Variant = body.get("wing_flight")
	if wings is Object and (wings as Object).get("active") == true: return true
	if body is CharacterBody3D and not (body as CharacterBody3D).is_on_floor(): return true
	return over_drop(interactor.held, [body])

## Ground she would fall onto is this far below her when let go: more is a drop.
const SAFE_DROP := 1.6

## True when nothing solid lies within SAFE_DROP metres straight below `pony`.
static func over_drop(pony: Node3D, exclude_bodies: Array = []) -> bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or pony.get_world_3d() == null: return false
	var excluded: Array[RID] = []
	for item: Variant in [pony] + exclude_bodies:
		if item is CollisionObject3D and is_instance_valid(item): excluded.append((item as CollisionObject3D).get_rid())
	var from := pony.global_position + Vector3.UP * .2
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * (SAFE_DROP + .2))
	query.exclude = excluded
	return pony.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _begin(action: String, offer: Dictionary) -> bool:
	if offer.is_empty() or not _action.is_empty() or not _social_free(): return false
	if action == "pet":
		var stroke := STROKE.new()
		if not stroke.start(offer): return false
		_stroke = stroke
	_action = action; _target = offer.target; _offer = offer
	_point = offer.point; _normal = offer.normal; _time = 0.0; _used = false
	_claim()
	if action in ["pet","boop","hoof_hold"] and offer.has("lower"):
		if not OWNER.available(inventory,self) or not is_instance_valid(_avatar) or _avatar.is_busy():
			_finish()
			return false
		interactor.contact_lean=offer.lower
		_approaching=true
		return true
	if not _present(action, _point, _normal): _finish(); return false
	return true


func _begin_hoof(offer: Dictionary) -> bool:
	if offer.is_empty() or not _social_free(): return false
	var hoof: RefCounted = offer.target.get("hoof_hold")
	if hoof == null: return false
	var hit: Dictionary = hoof.candidate(offer.point, .12)
	if hit.is_empty(): return false
	# Standing, her hooves are below his arm: he bends down first and takes the hoof when he is there.
	if offer.has("lower"): return _begin("hoof_hold", offer)
	if not hoof.begin(hit, offer.point): return false
	if not _begin("hoof_hold", offer):
		hoof.release(); return false
	_hoof_taken()
	return true


func _hoof_taken() -> void:
	_hoof_anchor = camera.to_local(_point)
	if not _target.has_meta("spa_client"): _target.physical_reaction.emit("hoofhold")   # spa care is not a hoof-hold


## Bending down to her nose or her hoof. The hand goes out once the spot is within his arm.
func _approach_step() -> void:
	var at := _point
	if _action == "boop":
		var boop: Node = _target.get("boop_node")
		at = boop.nose_world() if is_instance_valid(boop) else Vector3.INF
	if not at.is_finite() or _time > .85 or _lowering_room(HOOF_LEAN) <= 0. or not _clear_to(at): _finish(); return
	_point = at
	if camera.global_position.distance_to(at) > _touch_limit()*.986: return
	_approaching = false; _time = 0.
	if _action == "hoof_hold":
		var hoof: RefCounted = _target.get("hoof_hold")
		var hit: Dictionary = hoof.candidate(at, .16) if hoof != null else {}
		if hit.is_empty() or not hoof.begin(hit, at): _finish(); return
		if not _present("hoof_hold", at, _normal): _finish(); return
		_hoof_taken()
	elif not _present(_action, at, (camera.global_position - at).normalized()): _finish()


func _input(event: InputEvent) -> void:
	# Only the original press reserves a drag. Moving the hand over the
	# coat must not rotate the camera, seek a new pony or become a grab.
	if event is InputEventMouseMotion and _pressed and _stroke != null and _action == "pet":
		if not _available() or OWNER.current(inventory) != self or FLIGHT_INPUT.reserves_mouse(event,body):
			_finish()
			return
		_stroke.drag(event.relative)
		get_viewport().set_input_as_handled()
		return
	# Releases must reach this owner even when a panel consumes the original button.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_pressed = false
		if _offered:_withdraw_finger()
		if _action in ["pet","pinch"]: _finish()
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_H, KEY_K, KEY_C, KEY_G]:
		# Letters typed into the chat box (world/ui/chat_box.gd) are words, not hug/kiss/grab keys.
		var focus := get_viewport().gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit: return
		if _action in ["pet", "pinch", "hoof_hold"]: _finish()


func _unhandled_input(event: InputEvent) -> void:
	if not _available() or FLIGHT_INPUT.reserves_mouse(event, body): return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		if _action == "hoof_hold":
			_finish(); get_viewport().set_input_as_handled(); return
		if _social_free():
			var offer := _select(false,0.,true,false,HOOF_LEAN)
			if _begin_hoof(offer): get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index == MOUSE_BUTTON_LEFT and is_instance_valid(interactor) and is_instance_valid(interactor.held):
		if _begin_held_boop(): get_viewport().set_input_as_handled()
		return
	if not _social_free() or not _action.is_empty(): return
	if event.button_index == MOUSE_BUTTON_LEFT:
		var offer := _select(false,0.,not event.shift_pressed)
		if event.shift_pressed and offer.has("pad"):
			# Only start this gesture on the initial press. Refusal
			# must not turn a cheek squeeze into a different action.
			_pressed=_begin("pinch",offer)
			get_viewport().set_input_as_handled()
		elif not offer.is_empty() and _begin(offer.kind, offer):
			_pressed = true; get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_RIGHT and Time.get_ticks_msec() >= _slap_until:
		var offer := _select(true)
		if _begin("slap", offer):
			_slap_until = Time.get_ticks_msec() + 450
			get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	_update_cradle_controls(delta)
	# Input and hints choose on demand. With no carry, action, hand pose
	# or ownership to release, both availability branches leave us idle.
	if (not is_instance_valid(interactor) or not is_instance_valid(interactor.held)) and _settled_idle(): return
	if not _available():
		if _keeps_carry():
			if not _action.is_empty(): _finish()
			_present("carry", interactor.held.get_grip_transform("chest").origin, -camera.global_basis.z)
			return
		if not _settled_idle(): _finish()
		if _carry_waits_for_ground():
			# Held on until he has landed (_carry_waits_for_ground); the drop below runs then.
			if is_instance_valid(camera): _present("carry", interactor.held.get_grip_transform("chest").origin, -camera.global_basis.z)
			return
		if is_instance_valid(interactor) and is_instance_valid(interactor.held): interactor._drop()
		return
	if is_instance_valid(interactor) and is_instance_valid(interactor.held):
		_claim()
		var grip: Transform3D = interactor.held.get_grip_transform("chest")
		_present("carry", grip.origin, -camera.global_basis.z)
		if _action == "boop":
			_time += delta
			_watch_finger()
			# Ended (his hand is back at her side) or cut short: both hands hold her again at once.
			if _target != interactor.held or not is_instance_valid(_avatar) or not _avatar.is_busy() or _time >= 2.5:
				_finish(); _claim(); _present("carry", grip.origin, -camera.global_basis.z)
		return
	if _action.is_empty():
		_clear_hold_pose(); _unclaim(); return
	if not is_instance_valid(_target) or not _target.is_inside_tree() or camera.global_position.distance_to(_point) > TOUCH_REACH + .3:
		_finish(); return
	_time += delta
	if _approaching and _action in ["boop","hoof_hold"]: _approach_step(); return
	if _action == "boop": _watch_finger(delta)
	if _action == "hoof_hold":
		var hoof: RefCounted = _target.get("hoof_hold")
		if hoof == null or not hoof.active(): _finish(); return
		var goal: Vector3 = camera.to_global(_hoof_anchor)
		if not _clear_to(goal): _finish(); return
		hoof.update(goal); _point = hoof.grip().origin
		_present("hoof_hold", _point, _normal)
		return
	if _action=="pinch":
		if not _pressed or _time>1.34 or not is_instance_valid(_target.get("boop_node")):
			_finish()
			return
		var fresh:=_select()
		if fresh.is_empty() or fresh.target!=_target or fresh.get("pad","")!=_offer.pad or fresh.point.distance_to(_point)>.079:
			_finish()
			return
		if _used:
			var tip:Vector3=_target.boop_node.keep_pinch("desktop")
			if not tip.is_finite() or not _clear_to(tip):
				_finish()
				return
			_point=tip
			_present("pinch",tip,_normal)
		elif _time>.57:_finish()
		return
	if _action == "pet":
		if not _pressed or _stroke == null or not _social_free() or OWNER.current(inventory) != self:
			_finish()
			return
		if _approaching:
			if _time>.68 or _lowering_room()<=0.:
				_finish()
				return
			var contact: Dictionary = _stroke.sample(camera,_target,TOUCH_REACH,delta,true)
			if contact.is_empty():
				_finish()
				return
			_point=contact.point
			_normal=contact.normal
			_offer=contact
			if camera.global_position.distance_to(_point)>_touch_limit()*.986:return
			_approaching=false
			if not _present("pet",_point,_normal):_finish()
			return
		# She shifts, or the stroke runs down her side: bend a little further rather than let go.
		if camera.global_position.distance_to(_point) > _touch_limit()*.965:
			var more := _lower_to(_point,_touch_limit(),_lowering_room(HOOF_LEAN))
			if more > 0.: interactor.contact_lean = maxf(interactor.contact_lean, more)
		var current: Dictionary = _stroke.sample(camera, _target, _touch_limit(), delta)
		if current.is_empty() or not is_instance_valid(_avatar) or not _avatar.update_action_target("pet",current.point,current.normal):
			_finish()
			return
		_point = current.point; _normal = current.normal; _offer = current
		if _used:
			var touch: Node = _target.get("touch_body")
			# The palm may trail a quick stroke for a moment.
			_trailing = _trailing + delta if _avatar.hand_frame("right").origin.distance_to(_point) > .16 else 0.
			if _trailing > .5:
				_finish()
				return
			if is_instance_valid(touch):
				touch.desktop_pet(str(current.region))
				if touch.has_method("desktop_stroke"):
					touch.desktop_stroke(_point, _stroke.slide, _stroke.speed, delta)
		return
	# A boop ends when his arm is back at his side (desktop_anon.gd times it), not by snapping back.
	if _action == "boop":
		if not is_instance_valid(_avatar) or not _avatar.is_busy() or _time >= 2.5: _finish()
		return
	if (_used and _time >= .4) or _time >= 1.0: _finish()


func _action_contact(kind: String, _at: Vector3, _side: String) -> void:
	if _used or not _available() or not is_instance_valid(_target): return
	if _action=="pinch" and kind=="reach":
		var fresh:=_select()
		if not _pressed or fresh.is_empty() or fresh.target!=_target or fresh.get("pad","")!=_offer.pad:return
		if not is_instance_valid(_avatar) or _avatar.hand_frame(_side).origin.distance_to(fresh.point)>.14:return
		if not _target.boop_node.pinch(fresh.point,_offer.pad,"desktop"):return
		_used=true
		_point=fresh.point
		_normal=fresh.normal
		return
	if kind!=_action:return
	# A desktop boop always lands (dev 2026-10-14): her head turns to watch the finger come in,
	# so a fresh pick at contact time often found her cheek or nothing and the boop was lost.
	if kind == "boop":
		_used = true
		_target.boop()
		# Only a prolonged, physical nose press offers a return. Tap
		# and release still performs the original single action.
		if _pressed and is_instance_valid(_avatar) and _avatar.has_method("show_finger") and _avatar.has_method("offered_tip") and not _target.get("_held"):
			var node:Node=_target.get("boop_node")
			if is_instance_valid(node) and node.has_method("offer_tap") and _clear_to(_at):
				_tap_from=_avatar.fingertip(_side)
				_offered=node.offer_tap("desktop",_avatar.offered_tip(_side))
				_tap_age=0.
		return
	var current: Dictionary = _offer if kind == "pet" and _stroke != null and _pressed else _select(kind == "slap")
	if kind == "pet" and (not _pressed or not _clear_to(_point)): return
	if current.is_empty() or current.target != _target: return
	if is_instance_valid(_avatar) and _avatar.hand_frame(_side).origin.distance_to(current.point) > .16: return
	_used = true; _point = current.point; _normal = current.normal
	if kind == "boop" and str(current.get("kind", "")) == "boop": _target.boop()
	elif kind == "slap": current.flank.desktop_impact(current)


## Her nose, when he carries her and looks at it within reach: {target, point, normal, kind}, else {}.
func _held_boop_offer() -> Dictionary:
	if not is_instance_valid(interactor) or not is_instance_valid(interactor.held) or not _action.is_empty(): return {}
	var pony: Node3D = interactor.held
	var boop: Node = pony.get("boop_node")
	if not is_instance_valid(boop): return {}
	var nose: Vector3 = boop.nose_world()
	var origin := camera.global_position
	var forward := -camera.global_basis.z
	var along := (nose - origin).dot(forward)
	if along <= 0.0 or along > TOUCH_REACH: return {}
	if (origin + forward * along).distance_to(nose) > HELD_BOOP_AIM: return {}
	return {"target": pony, "point": nose, "normal": (origin - nose).normalized(), "kind": "boop"}


## Boop the pony he carries: his right hand leaves its carry spot, boops her nose and goes back.
## She stays held: the carry joint holds her, his hands only show it.
func _begin_held_boop() -> bool:
	var offer := _held_boop_offer()
	if offer.is_empty() or not can_accept_world_action() or not is_instance_valid(_avatar): return false
	_avatar.clear_hold_target("right")
	if not _avatar.request_action("boop", offer.point, offer.normal, "right"): return false
	_action = "boop"; _target = offer.target; _offer = offer
	_point = offer.point; _normal = offer.normal; _time = 0.0; _used = false
	_present("carry", _target.get_grip_transform("chest").origin, -camera.global_basis.z)
	return true


func pony_acquired() -> void:
	_claim()


func pony_released() -> void:
	_clear_hold_pose(); _unclaim()


func presentation() -> Dictionary:
	if is_instance_valid(interactor) and is_instance_valid(interactor.held):
		var pony: Node3D = interactor.held
		var grip: Transform3D = pony.get_grip_transform("chest")
		var hold:Variant=interactor.get("coat_grip")
		var where:Vector3=hold.current(pony) if hold!=null and not interactor.cradled else Vector3.INF
		return {"action": "carry", "target": pony, "point": where if where.is_finite() else grip.origin, "normal": -camera.global_basis.z,
			"helper": true, "progress": 1.0, "held": pony}
	if _action.is_empty() or not is_instance_valid(_target): return {}
	return {"action": _action, "target": _target, "point": _point, "normal": _normal,
		"helper": false, "progress": clampf(_time/CONTACT_SECONDS, 0.0, 1.0), "held": null}


func interaction_hint() -> Dictionary:
	if not _available(): return {}
	if is_instance_valid(interactor) and is_instance_valid(interactor.held) and interactor.cradled: return {}
	if is_instance_valid(interactor) and is_instance_valid(interactor.held):
		# "Tap"/"key" keep a bare B from reading as the VR B button icon.
		var key: String = get_node("/root/Settings").key_label("carry_turn", "B")
		var turn := "Hold %s key · Carry normally" % key if interactor.cradled else "Tap %s · Turn around   Hold %s key · Bridal carry" % [key, key]
		if not interactor.cradled and interactor._cradle_carry() == null: turn = "Tap %s · Turn around" % key
		var boop_hint := "Click · Boop   " if not _held_boop_offer().is_empty() else ""
		return {"target": interactor.held, "point": interactor.held.global_position,
			"text": boop_hint + "Tap G · Put down   Hold G, let go · Throw   %s   Hold K · Kiss" % turn, "outline": null, "visible_pick": true}
	if _action=="boop" and _offered:
		return {"target":_target, "point":_point, "text":"Release click · Withdraw finger", "outline":null, "visible_pick":true}
	if _action == "pet" and _pressed:
		return {"target":_target, "point":_point, "text":"Drag to stroke · Release to let go", "outline":null, "visible_pick":true}
	if _action == "hoof_hold":
		return {"target": _target, "point": _point, "text": "E · Release hoof", "outline": null, "visible_pick": true}
	if not _social_free(): return {}
	var offer := _select(false,0.,true,true)
	if offer.is_empty(): return {}
	if offer.kind=="carry":
		offer.text="G · Carry   Hold G · Bridal carry"
		offer.outline=null
		return offer
	var text := "Click · Boop" if offer.kind == "boop" else "Click and drag · Stroke " + str(offer.region)
	if offer.kind=="boop":
		var contact:Node=offer.target.get("boop_node")
		if is_instance_valid(contact) and contact.has_method("tap_hint") and contact.tap_hint() and is_instance_valid(_avatar) and _avatar.has_method("offered_tip") and _avatar.offered_tip("right").is_finite():
			text+="   Hold click · Offer finger"
	if offer.kind != "boop" and offer.has("lower") and camera.global_position.distance_to(offer.point)>_touch_limit():
		text="Hold and drag · Lean down to stroke"
	if offer.has("pad"):text+="   Shift + click · Pinch cheek"
	var hoof: RefCounted = offer.target.get("hoof_hold")
	if hoof != null and not hoof.candidate(offer.point, .12).is_empty(): text += "   E · Hold hoof"
	if not offer.has("lower"):
		if not _select(true).is_empty(): text += "   Right click · Smack"
	if SUPPORT.available(offer.target) and SUPPORT.clear(offer.target,camera.global_position,offer.point):
		text += "   G · Carry   Hold G · Bridal carry"
	var dresser := get_tree().get_first_node_in_group("dressing_help")
	if dresser != null: text += dresser.hint_for(offer.target)
	var counter := get_tree().get_first_node_in_group("house_controls")
	if counter != null: text += counter.order_hint(offer.target)
	offer.text = text; offer.outline = null
	return offer


func _update_cradle_controls(delta: float) -> void:
	# Cheap carry checks first: _available() only matters while she is cradled (same result).
	var on: bool = is_instance_valid(interactor) and is_instance_valid(interactor.held) and interactor.cradled and _available()
	if not on:
		if not _cradle_rows.is_empty():
			_cradle_rows = []
			_cradle_rows_in = 0.0
			cradle_controls_changed.emit(_cradle_rows)
		return
	# Which rows apply changes with what is in front of him; checked a few times a second.
	_cradle_rows_in -= delta
	if _cradle_rows_in <= 0.0:
		_cradle_rows_in = .2
		var rest: Node = interactor.held.get_node_or_null("CradleRest")
		var bed: bool = rest != null and not rest.bed_spot(camera.global_position, -camera.global_basis.z).is_empty()
		var rows: Array = [["G", "tap", "Lay in bed" if bed else "Put down"], ["G", "hold", "Throw"],
			["K", "hold", "Kiss"], [get_node("/root/Settings").key_label("carry_turn", "B"), "hold", "Carry normally"]]
		if interactor.door_past_held() != null: rows.insert(0, ["E", "", "Open door"])
		if not _held_boop_offer().is_empty(): rows.insert(0, ["Click", "", "Boop"])
		if rows != _cradle_rows:
			_cradle_rows = rows
			cradle_controls_changed.emit(rows)


## While a boop comes in, her eyes follow his fingertip to her nose (dev 2026-10-14). Her own
## attention does the looking (action gaze), so near her nose her eyes cross onto the finger.
var _finger: Node3D

func _withdraw_finger()->void:
	if not _offered:return
	if is_instance_valid(_target):
		var node:Node=_target.get("boop_node")
		if is_instance_valid(node) and node.has_method("cancel_tap"):node.cancel_tap("desktop")
	_offered=false

func _watch_finger(delta:=0.) -> void:
	if not is_instance_valid(_avatar) or not is_instance_valid(_target) or not _target.has_method("set_action_gaze"): return
	var tip: Vector3 = _avatar.fingertip(str(_avatar.get("active_side")))
	if not tip.is_finite(): return
	if not is_instance_valid(_finger):
		_finger = Node3D.new(); _finger.name = "BoopFinger"; _finger.set_meta("boop_finger", true); add_child(_finger)
	_finger.global_position = tip
	if _target.get("action_gaze_target") != _finger: _target.set_action_gaze(_finger)
	# The finger goes to her nose where it is now, and after contact pushes it in a little
	# (dev 2026-10-29).
	var boop: Node = _target.get("boop_node")
	if not is_instance_valid(boop): return
	if not boop.has_method("nose_world"): return
	if _offered:
		_tap_age+=delta
		var toward:Vector3=boop.tap_point()
		var present:=_pressed and toward.is_finite() and _clear_to(toward) and OWNER.current(inventory)==self
		if present and _avatar.show_finger(_tap_from.lerp(toward,smoothstep(.02,.26,_tap_age))):
			boop.follow_tap("desktop",_avatar.offered_tip(str(_avatar.active_side)),true,delta)
			if not boop.tap_point().is_finite():_offered=false
		else:_withdraw_finger()
		return
	# Once the return ends, withdraw from that point without a second
	# trip to the nose during the regular hand animation.
	if _tap_age>0.:return
	var nose: Vector3 = boop.nose_world()
	if not nose.is_finite(): return
	# Some actors have a touch point without a deformable muzzle.
	var offset := Vector3.ZERO
	if "press_offset" in boop and boop.has_method("press"):
		offset = boop.press_offset
		if _used and tip.distance_to(nose + offset) < .02:
			boop.press(Vector3(nose.x - camera.global_position.x, 0.0, nose.z - camera.global_position.z))
			offset = boop.press_offset
	_avatar.update_action_target("boop", nose + offset)

func _finish() -> void:
	_withdraw_finger()
	_tap_age=0.
	_tap_from=Vector3.INF
	if is_instance_valid(_target) and is_instance_valid(_finger) and _target.get("action_gaze_target") == _finger:
		_target.set_action_gaze(null)
	if is_instance_valid(_target):
		var touch: Node = _target.get("touch_body")
		if is_instance_valid(touch): touch.desktop_pet_end()
		if _action == "hoof_hold" and _target.get("hoof_hold") != null: _target.hoof_hold.release()
		if _action=="pinch" and is_instance_valid(_target.get("boop_node")):_target.boop_node.end_pinch("desktop")
	if not _action.is_empty() and is_instance_valid(_avatar): _avatar.cancel_action()
	_clear_hold_pose()
	if is_instance_valid(interactor) and "contact_lean" in interactor:interactor.contact_lean=0.
	_approaching=false
	_trailing = 0.
	_stroke = null
	_action = ""; _target = null; _offer = {}; _pressed = false; _used=false
	_unclaim()


## Already finished: _finish() would change nothing (W2 perf pass; it ran every tick while the
## desktop is unavailable, allocating a fresh _offer each time).
func _settled_idle() -> bool:
	return _action.is_empty() and _target == null and not _held_pose and not _pressed and _offer.is_empty() \
		and OWNER.current(inventory) != self


func refresh_palms(presentation:Node)->void:
	if not _held_pose or presentation!=_avatar or not is_instance_valid(interactor) or not is_instance_valid(interactor.held) or not is_instance_valid(camera) or interactor.get("coat_grip")==null or interactor.cradle_amount()>=1.:
		presentation.coat_driver=null
		return
	_present("carry",interactor.held.get_grip_transform("chest").origin,-camera.global_basis.z)


func _clear_hold_pose() -> void:
	if _held_pose and is_instance_valid(_avatar):
		if "coat_driver" in _avatar and _avatar.coat_driver==self:_avatar.coat_driver=null
		_avatar.clear_hold_target("right"); _avatar.clear_hold_target("left")
	_held_pose = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: cancel_desktop_activity()


func _exit_tree() -> void:
	_finish()
	if is_instance_valid(interactor) and is_instance_valid(interactor.held): interactor._drop()
