extends Node
## The player's hands can bring the orchard's own tray closer to a drop.
## Only the settled footprint moves. Fruit ownership and pay stay in the ledger.
const OWNER := preload("res://player/desktop_action_owner.gd")
const FLIGHT := preload("res://player/wing_flight.gd")
const TARGETS := preload("res://world/inventory/grab_targets.gd")
const SFX := preload("res://world/audio/interaction_sounds.gd")
const MAX_OFFSET := 5.5
const INVALID := Transform3D(Basis.IDENTITY, Vector3.INF)
const RIM := Vector3(.324,.298,0)
const REACH := 2.5
const LIFT_S := .28
const LOWER_S := .22
var activity: Node3D
var inventory: Node
var tree_id := ""
var side := ""
var basket: StaticBody3D
var _from := Transform3D.IDENTITY
var _heading := 0.0
var _local_grip := Vector3.ZERO
var _elapsed := 0.0
var _lower_t := -1.0
var _lower_start := Transform3D.IDENTITY
var _lower_to := INVALID
var _blocked := false

func setup(owner_activity: Node3D, ui: Node) -> void:
	activity = owner_activity
	inventory = ui
	set_physics_process(false)
	process_physics_priority = -57
	if is_instance_valid(inventory):
		add_to_group("grab_providers")
		add_to_group("interaction_hint_sources")
		add_to_group("desktop_item_presentations")

static func valid_sites(sites: Variant, trees: Dictionary) -> bool:
	if not sites is Dictionary or sites.size() > trees.size(): return false
	for id: Variant in sites:
		if not id is String or not trees.has(id): return false
		var point: Variant = sites[id]
		if not point is Array or point.size() != 3: return false
		for v: Variant in point:
			if not (v is int or v is float) or not is_finite(float(v)): return false
		if absf(point[2]) > PI + .001 or Vector2(point[0],point[1]).length() > MAX_OFFSET + .001: return false
	return true

## Test the new spot, including both skids, on release and after loading a save.
## The bottom follows the slope without changing the width of the opening.
static func ground(activity_node: Node3D, id: String, center: Vector3, heading: float) -> Transform3D:
	if not center.is_finite() or not is_finite(heading) or not activity_node.trees.has(id): return INVALID
	var tree: Vector3 = activity_node.trees[id].position
	if Vector2(center.x - tree.x,center.z - tree.z).length() > MAX_OFFSET: return INVALID
	var own: CollisionObject3D = activity_node.baskets.get(id)
	var except: Array[RID] = []
	if is_instance_valid(own): except.append(own.get_rid())
	var space := activity_node.get_world_3d().direct_space_state
	var probe := Vector3(center.x,tree.y,center.z)
	var down := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 1.32, probe + Vector3.DOWN * 2.12, 1, except)
	var hit := space.intersect_ray(down)
	if hit.is_empty() or hit.normal.y < .938: return INVALID
	if not hit.collider is Terrain3D:
		if not hit.collider is StaticBody3D or hit.collider is AnimatableBody3D: return INVALID
		if is_instance_valid(WorldTerrain.instance):
			var ground_y := WorldTerrain.instance.height_at(hit.position)
			if not is_finite(ground_y) or absf(ground_y - hit.position.y) > .16: return INVALID
		elif absf(hit.position.y - tree.y) > .17 + .275 * Vector2(center.x-tree.x,center.z-tree.z).length(): return INVALID
	var level := Basis(Vector3.UP,heading)
	var right: Vector3 = level.x.slide(hit.normal).normalized()
	if not right.is_finite(): return INVALID
	var result := Transform3D(Basis(right,hit.normal,right.cross(hit.normal)),hit.position)
	for x in [-.23,.23]:
		for z in [-.234,.234]:
			var foot: Vector3 = result * Vector3(x,0,z)
			down.from = foot + Vector3.UP * .11
			down.to = foot - Vector3.UP * .055
			var support := space.intersect_ray(down)
			if support.is_empty() or absf(support.position.y - foot.y) > .045: return INVALID
	# No setting the basket down on another apple to count it, an actor or another tray.
	var box := BoxShape3D.new()
	box.size = Vector3(.724,.41,.635)
	var check := PhysicsShapeQueryParameters3D.new()
	check.shape = box
	check.transform = result.translated_local(Vector3.UP * .252)
	check.collision_mask = 1 | 2 | 8 | 2048
	check.exclude = except
	if not space.intersect_shape(check, 1).is_empty(): return INVALID
	return result

func _free() -> bool:
	return is_instance_valid(activity) and is_instance_valid(inventory) and is_instance_valid(inventory.camera) \
		and is_instance_valid(inventory.player_body) and not inventory.player_body.controls_locked \
		and inventory.has_method("_quick_blocked") and not inventory._quick_blocked() and not activity.ledger._committing

func _can_move(id: String) -> bool:
	if not tree_id.is_empty() or not activity.ledger.trees.has(id) or not activity.baskets.has(id): return false
	var aj: Node = activity.collector
	if is_instance_valid(aj) and is_instance_valid(aj.target) and str(aj.target.get_meta("tree_id", "")) == id \
		and aj.phase in ["lift","basket","deposit"]: return false
	# Don't take the tray out from under an apple already falling over its rim.
	var tray: Node3D = activity.baskets[id]
	for apple: RigidBody3D in activity.loose.values():
		if not is_instance_valid(apple): continue
		var local := tray.to_local(apple.global_position)
		if absf(local.x) < .36 and absf(local.z) < .31 and local.y > -.04 and local.y < .86: return false
	return true

func _clear(from: Vector3, to: Vector3, target: CollisionObject3D) -> bool:
	var excluded: Array[RID] = [target.get_rid()]
	if inventory.player_body is CollisionObject3D: excluded.append(inventory.player_body.get_rid())
	return activity.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,to,1,excluded)).is_empty()

func desktop_offer() -> Dictionary:
	if not _free() or not inventory._desktop or not tree_id.is_empty() or inventory.hand_busy("desktop"): return {}
	if activity.baskets.is_empty() or not activity.player_near_orchard(8.0): return {}
	var cam: Camera3D = inventory.camera
	var hit: Dictionary = activity.hands._ray(cam.global_position, cam.global_position - cam.global_basis.z * REACH)
	var id: String = activity.hands._basket_id(hit.get("collider"))
	if id.is_empty() or not _can_move(id): return {}
	return {"target":activity.baskets[id],"id":id,"point":hit.position,"visible_pick":true,
		"text":"Click / E · Carry apple basket"}

func grab_offer(hand: String, sample: Dictionary) -> Dictionary:
	if not _free() or inventory._desktop or not tree_id.is_empty() or activity.baskets.is_empty(): return {}
	if hand not in ["left","right"] or not bool(sample.get("active",false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var palm: Vector3 = sample.get("grip_position",pose.origin)
	if not pose.is_finite() or not palm.is_finite(): return {}
	if not activity.player_near_orchard(8.0): return {}
	var best := TARGETS.REACH
	var offer := {}
	for id: String in activity.baskets:
		var tray: StaticBody3D = activity.baskets[id]
		if tray.global_position.distance_squared_to(palm) > .56 or not _can_move(id): continue
		for end in [-1.,1.]:
			var point := tray.to_global(Vector3(RIM.x * end,RIM.y,0))
			var gap := palm.distance_to(point)
			if gap >= best or not _clear(palm,point,tray): continue
			best = gap
			offer = {"id":id,"target":tray,"point":point,"end":end,"distance":gap,"requires_press":true,
				"text":hand.capitalize()+" grip · Carry apple basket"}
	return offer

func grab_take(hand: String, offer: Dictionary, sample: Dictionary) -> bool:
	var current := grab_offer(hand, sample)
	if current.is_empty() or current.target != offer.get("target") or current.end != offer.get("end"): return false
	return _take(hand, current)

func _take(hand: String, offer: Dictionary) -> bool:
	if offer.is_empty() or not _free() or inventory.hand_busy(hand): return false
	var id := str(offer.id)
	if not _can_move(id) or activity.baskets[id] != offer.target: return false
	if hand == "desktop":
		if not OWNER.claim(inventory,self): return false
	else:
		var palm: Node = inventory.hands.get(hand)
		if not is_instance_valid(palm): return false
		palm.set_meta("tray_owner",self)
	side = hand
	inventory._claim(side,true)
	tree_id = id
	basket = offer.target
	_from = basket.global_transform
	_heading = atan2(-_from.basis.x.z,_from.basis.x.x)
	_local_grip = Vector3(RIM.x * float(offer.get("end",1.)),RIM.y,0)
	basket.collision_layer = 0
	activity._unregister_basket(id)
	_elapsed = 0.
	_lower_t = -1.
	_blocked = false
	inventory._haptic(side)
	SFX.play_event(basket,"prop_pickup",{"material":"wood"})
	set_physics_process(true)
	return true

func _carry_transform() -> Transform3D:
	var cam: Camera3D = inventory.camera
	var origin: Vector3
	if side == "desktop":
		if OWNER.current(inventory) != self: return INVALID
		var view := -cam.global_basis.z
		if not view.is_finite(): return INVALID
		if Vector2(view.x,view.z).length_squared() > .004: _heading = atan2(-view.x,-view.z)
		var forward := Vector3.FORWARD.rotated(Vector3.UP,_heading)
		var foot: Vector3 = activity.player_position()
		origin = cam.global_position + forward * .565
		origin.y = maxf(foot.y + .17,cam.global_position.y - .716 + clampf(view.y,-.60,.16)*.315)
	else:
		var sample: Dictionary = inventory.hand_sample(side)
		var pose: Transform3D = sample.get("pose",Transform3D.IDENTITY)
		var palm: Vector3 = sample.get("grip_position",pose.origin)
		if not bool(sample.get("active",false)) or not pose.is_finite() or not palm.is_finite(): return INVALID
		if float(sample.get("grip",0.)) < .25:
			_set_down()
			return basket.global_transform if is_instance_valid(basket) else INVALID
		origin = palm - Basis(Vector3.UP,_heading)*_local_grip
	if not origin.is_finite() or cam.global_position.distance_to(origin) > 2.54: return INVALID
	var delta := origin - Vector3(activity.trees[tree_id].position)
	if Vector2(delta.x,delta.z).length() > MAX_OFFSET+.40: return INVALID
	if not _clear(cam.global_position,origin+Vector3.UP*.19,basket): return INVALID
	return Transform3D(Basis(Vector3.UP,_heading),origin)

func _present() -> void:
	if side != "desktop" or not is_instance_valid(inventory.desktop_presentation): return
	for hand in ["left","right"]:
		var offset := Vector3(RIM.x * (1 if hand == "right" else -1),RIM.y,0)
		inventory.desktop_presentation.set_hold_target(hand,basket.global_transform.translated_local(offset),"hold")

func _physics_process(delta: float) -> void:
	if tree_id.is_empty(): return
	if not _free() or not is_instance_valid(basket) or not activity.trees.has(tree_id):
		cancel_carry()
		return
	if _lower_t >= 0.:
		_lower_t += delta
		basket.global_transform = _lower_start.interpolate_with(_lower_to,smoothstep(0.,LOWER_S,_lower_t))
		_present()
		if _lower_t >= LOWER_S:
			var safe := ground(activity,tree_id,_lower_to.origin,_heading)
			if safe.origin.is_finite(): _finish(safe, true)
			else: cancel_carry()
		return
	var next := _carry_transform()
	if tree_id.is_empty() or _lower_t >= 0.: return
	if not next.origin.is_finite():
		cancel_carry()
		return
	_elapsed += delta
	basket.global_transform = _from.interpolate_with(next,smoothstep(0.,LIFT_S,_elapsed))
	_present()

func _set_down() -> void:
	if tree_id.is_empty() or _lower_t >= 0.: return
	if _elapsed < .12:
		cancel_carry()
		return
	var held := basket.global_position
	# Lower beyond the player's toes. A full-size desktop capsule extends
	# further forward than the hands would leave room for at chest height.
	if side == "desktop": held -= basket.global_basis.z * .16
	_lower_to = ground(activity,tree_id,held,_heading)
	if not _lower_to.origin.is_finite() or absf(held.y - _lower_to.origin.y) > 1.92 \
			or not _clear(basket.global_position+Vector3.UP*.16,_lower_to.origin+Vector3.UP*.16,basket):
		if side != "desktop": cancel_carry()
		else: _blocked = true
		return
	_lower_start = basket.global_transform
	_lower_t = 0.

func _finish(location: Transform3D, moved: bool) -> void:
	if tree_id.is_empty(): return
	set_physics_process(false)
	var id := tree_id
	tree_id = ""
	if is_instance_valid(basket):
		basket.global_transform = location
		basket.collision_layer = 1
	if is_instance_valid(inventory):
		if side == "desktop" and OWNER.current(inventory) == self:
			for hand in ["left","right"]:
				if is_instance_valid(inventory.desktop_presentation): inventory.desktop_presentation.clear_hold_target(hand)
			OWNER.release(inventory,self)
			inventory._claim(side,false)
		elif side != "desktop":
			var palm: Node = inventory.hands.get(side)
			if is_instance_valid(palm) and palm.has_meta("tray_owner") and palm.get_meta("tray_owner") == self:
				palm.remove_meta("tray_owner")
				inventory._claim(side,false)
	if is_instance_valid(activity) and activity.is_inside_tree() and activity.baskets.get(id) == basket:
		activity._register_basket_navigation()
		if moved:
			var d := location.origin - Vector3(activity.trees[id].position)
			activity._sites[id] = [d.x,d.z,_heading]
			SFX.play_event(basket,"prop_place",{"material":"wood"})
			if is_instance_valid(inventory): inventory._haptic(side)
			activity.changed.emit()
	side = ""
	basket = null
	_lower_t = -1.

func cancel_carry() -> void:
	_finish(_from,false)

func cancel_desktop_activity() -> void:
	if side == "desktop": cancel_carry()

func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(inventory) or not inventory._desktop or not tree_id.is_empty(): return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or FLIGHT.reserves_mouse(event,inventory.player_body): return
	if get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit: return
	var take: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	take = take or event is InputEventKey and event.physical_keycode == KEY_E and event.pressed and not event.echo
	if take and _take("desktop",desktop_offer()): get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if side != "desktop" or not _free() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	if FLIGHT.reserves_mouse(event,inventory.player_body): return
	if get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_I, KEY_U, KEY_TAB, KEY_J: cancel_carry(); return
			KEY_Q, KEY_E: _set_down()
			KEY_G, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5: pass
			_: return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed: _set_down()
		get_viewport().set_input_as_handled()

func interaction_hint() -> Dictionary:
	if not tree_id.is_empty() and is_instance_valid(basket):
		var message := "Click / E / Q · Set down by this tree" if side == "desktop" else "Release grip · Set down by this tree"
		if _blocked: message = "Find clear ground near this tree, then click"
		return {"target":basket,"text":message,"point":basket.global_position,"outline":null}
	return desktop_offer()

func item_presentation() -> Dictionary:
	if side != "desktop" or not is_instance_valid(basket): return {}
	return {"action":"place" if _lower_t >= 0.0 else "hold","held":basket,"target":basket,"point":basket.global_position,"helper":true,"progress":0.0}

func _exit_tree() -> void:
	cancel_carry()
