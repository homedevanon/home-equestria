extends RefCounted
## Optional state for a real station owner. No spawner, character list,
## AI callback, or process loop. The scene supplies its permitted choices,
## its own point of contact and the actual animation response to a cue.
const HISTORY := preload("res://world/mechanics/stations/animal_history.gd")
const OPTIONS := preload("res://world/mechanics/stations/station_choices.gd")
const HAND := preload("res://world/mechanics/stations/held_items.gd")
const INPUT := preload("res://world/cooking/cooking_input.gd")
const TX := preload("res://world/companions/transactions.gd")
const SIGHT := preload("res://world/companions/adapters/stations.gd")
const STROKES := preload("res://world/minigames/spa/spa_strokes.gd")
const BRISTLES := Vector3(0.,0.,-.019)
const REACH := 2.38
const GRIP := .30

var _service: Node
var _station: Node3D
var _body: Node3D
var _coat: Node3D
var _epoch := -1
var _subject := {}
var _owner_actions := []
var _pending := {}
var _passes := STROKES.Passes.new(.07)
var _contact_time := 0.
var _last := Vector3.INF
var _owner_here := false


## A permanent provider namespace and an individual key come from game
## code only. Neither labels observed in the world nor model text bind a pet.
func bind(service: Node, station: Node3D, provider_id: String, key: String, cue: String = "", coat: Node3D = null, owner_actions: Array = []) -> bool:
	if not _subject.is_empty() or not is_instance_valid(service) or not service.is_inside_tree(): return false
	if not OPTIONS.label(provider_id) or not OPTIONS.label(key) or (cue != "" and not OPTIONS.label(cue)): return false
	if not is_instance_valid(station) or not station.is_inside_tree() or station.get_tree() != service.get_tree(): return false
	if owner_actions.size() > OPTIONS.LIMIT or not owner_actions.all(OPTIONS.label): return false
	var row := OPTIONS.entry(station,"player",key)
	if row.get("kind") != "animal" or not row.facts.has_all(["name","type","owner","awake"]): return false
	if coat != null and (not is_instance_valid(coat) or not row.node.is_ancestor_of(coat)): return false
	_subject = {"id":provider_id+":"+key, "identity":_identity(row,cue), "key":key,
		"owner":row.facts.owner, "cue":cue}
	_owner_actions = owner_actions.duplicate()
	_service = service
	_epoch = service.epoch
	_station = station
	_body = row.node
	_coat = coat
	_body.tree_exiting.connect(_retire,CONNECT_ONE_SHOT)
	return true


func _retire() -> void:
	cancel()
	_epoch = -1
	_owner_here = false


static func _identity(row: Dictionary, cue: String) -> String:
	# All components are station labels. The separator can never be data.
	return "|".join([row.facts.get("name",""),row.facts.get("owner",""),row.facts.get("type",""),cue])


func _current() -> bool:
	return _epoch >= 0 and is_instance_valid(_service) and _service.is_inside_tree() and _service.epoch == _epoch \
		and is_instance_valid(_service.game) and _service.game.get("companions") == _service \
		and is_instance_valid(_station) and _station.is_inside_tree() and not _station.is_queued_for_deletion() \
		and is_instance_valid(_body) and _body.is_inside_tree() and not _body.is_queued_for_deletion()


func history() -> Dictionary:
	return HISTORY.read(_service.transfers.records,_subject.id,_subject.identity) if _current() else {}


func trained() -> bool:
	return _subject.get("cue","") != "" and history().get("lessons",0) == HISTORY.LESSONS


func _entry(who: String) -> Dictionary:
	if not _current(): return {}
	var row := OPTIONS.entry(_station,who,_subject.key)
	if row.get("kind") != "animal" or row.node != _body or _identity(row,_subject.cue) != _subject.identity: return {}
	return row


func _awake(who: String, row: Dictionary) -> bool:
	if row.is_empty() or row.facts.get("awake") != true: return false
	var actor: Node3D = _service.actor(who)
	return is_instance_valid(actor) and actor.is_visible_in_tree() and actor.get("sleeping") != true \
		and actor.get_world_3d() == _body.get_world_3d()


## No update loop needed. If the player steps away before rewarding,
## another resident can resume play when the offer expires.
func _reserved() -> bool:
	return not _pending.is_empty() and _current() and _service.day() == _pending.day and _service.now < _pending.deadline


## The scene can call this from its existing local attention tick. A
## greeting belongs to the visible owner entering, once per encounter.
func owner_arrived() -> bool:
	var who: String = _subject.get("owner","")
	var row := _entry(who)
	var present := _awake(who,row) and SIGHT.visible(_service.actor(who),row,3.5)
	var arrived := present and not _owner_here
	_owner_here = present
	return arrived and not _reserved() and row.facts.get("available",true)


## Use in station_entries when advertising a public choice. Use
## actor_check again at the point where station_apply would play its clip.
func choice(who: String, action: String, available: bool) -> Dictionary:
	var allowed: bool = _current() and action not in HISTORY.TOOLS and (action not in _owner_actions or who == _subject.owner)
	var ready := available and not _reserved() and (action != "trick" or trained())
	return {"mode":"local","action":action,"allowed":allowed,"available":ready}


func actor_check(who: String, action: String) -> String:
	if who == "player" or action in HISTORY.TOOLS or not _current() or not _service.allowed("perception") or not _service.allowed("stations"): return "permission_revoked"
	if action in _owner_actions and who != _subject.owner: return "permission_revoked"
	var row := _entry(who)
	if not _awake(who,row) or not row.facts.get("available",true) or _reserved(): return "unavailable"
	if not SIGHT.visible(_service.actor(who),row,1.92): return "out_of_reach"
	var offer := OPTIONS.select(row,action)
	if offer.get("mode") != "local" or offer.has("with") or not offer.allowed: return "permission_revoked"
	if not offer.available or (action == "trick" and not trained()): return "unavailable"
	return ""


## Call when releasing a brush, losing contact or receiving a stop.
## A cue can continue after a click, but it still needs the original tin.
func cancel() -> void:
	_pending.clear()
	_passes.reset()
	_contact_time = 0.
	_last = Vector3.INF


func _close(ui: Node, hand: String, tool: RigidBody3D, point: Vector3) -> bool:
	var eye: Node3D = _service.player()
	if not is_instance_valid(eye) or not eye.is_inside_tree() or eye.get_world_3d() != _body.get_world_3d(): return false
	var source := eye.global_position
	if not source.is_finite() or not point.is_finite() or source.distance_to(point) > REACH: return false
	if hand == "desktop":
		if ui.get("_desktop") != true or not HAND.looking_at(ui,point,.17,REACH): return false
	else:
		if ui.get("_desktop") == true or not ui.has_method("hand_sample"): return false
		var sample: Dictionary = ui.hand_sample(hand)
		if sample.get("active") != true or not sample.get("pose") is Transform3D: return false
		var pose: Transform3D = sample.pose
		if not pose.is_finite() or absf(pose.basis.determinant()) < .001: return false
		var palm: Variant = sample.get("grip_position",pose.origin)
		if not palm is Vector3 or not palm.is_finite() or palm.distance_to(point) > GRIP: return false
		if tool.global_position.distance_to(point) > GRIP: return false
	var skip: Array[RID] = [tool.get_rid()]
	if ui.get("player_body") is CollisionObject3D: skip.append(ui.player_body.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(source,point,1 | 8 | (1<<17),skip)
	ray.hit_from_inside = true
	var hit := _body.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider == _body or _body.is_ancestor_of(hit.collider)


func _authorized(action: String, hand: String, item: RigidBody3D, token: String) -> String:
	if not _current() or _service.game.get("player_sleeping") == true: return "unavailable"
	var ui: Node = _service.game.get("inventory")
	if not is_instance_valid(ui) or not ui.is_inside_tree() or not INPUT.allowed(ui): return "unavailable"
	if hand not in ["left","right","desktop"] or not is_instance_valid(item) or HAND.body(ui,hand) != item: return "target_changed"
	if not item.is_inside_tree() or item.is_queued_for_deletion() or not item.global_transform.is_finite() or item.get_world_3d() != _body.get_world_3d(): return "target_changed"
	var needed: String = HISTORY.TOOLS.get(action,"")
	if needed == "" or item.get_meta("token","") != token or item.get_meta("item_id","") != needed: return "target_changed"
	var loan: Dictionary = ui.inventory.loans.get(token,{})
	if loan.get("id") != needed or loan.has("world_transform") or loan.has("cooking"): return "target_changed"
	var row := _entry("player")
	if row.is_empty(): return "target_changed"
	if row.facts.get("awake") != true: return "rest"
	var point: Vector3 = row.point
	if action == "brush":
		if not is_instance_valid(_coat) or not _body.is_ancestor_of(_coat) or not _coat.is_visible_in_tree(): return "wrong_tool"
		point = _coat.global_position
	if not _close(ui,hand,item,point): return "out_of_reach"
	var option := OPTIONS.select(row,action)
	if option.get("mode") != "player" or not option.allowed or option.has("with"): return "permission_revoked"
	if not option.available: return "unavailable"
	if action == "reward" and (_subject.cue == "" or HISTORY.remaining(loan) <= 0): return "unavailable"
	return HISTORY.ready(history(),action,_service.day())


func _begin(action: String, hand: String) -> String:
	if not _current(): return "target_changed"
	if not _pending.is_empty():
		var last := _validate()
		if last == "": return "busy"
		cancel()
	var item := HAND.body(_service.game.get("inventory"),hand)
	if not is_instance_valid(item): return "wrong_tool"
	var token: Variant = item.get_meta("token","")
	if not token is String or token.is_empty(): return "target_changed"
	var error := _authorized(action,hand,item,token)
	if error != "": return error
	_pending = {"action":action,"hand":hand,"item":weakref(item),"token":token,"day":_service.day(),
		"receipt":TX.key(),"deadline":_service.now+8.,"response":false}
	return ""


func _validate() -> String:
	if _pending.is_empty() or not _current(): return "target_changed"
	if _service.day() != _pending.day or _service.now >= _pending.deadline: return "expired"
	return _authorized(_pending.action,_pending.hand,_pending.item.get_ref(),_pending.token)


## Start from a player's real gesture. Only an observed cue animation
## reaching its response marker can arm a reward, never a time delay.
func offer(hand: String) -> Dictionary:
	var reason := _begin("reward",hand)
	return {"reason":reason,"offer":_pending.receipt if reason == "" else ""}


func responded(offer_id: String) -> bool:
	if _pending.get("action") != "reward" or _pending.receipt != offer_id or _pending.response: return false
	if _validate() != "":
		cancel()
		return false
	_pending.response = true
	_pending.deadline = _service.now+5.
	return true


func reward(hand: String) -> String:
	if _pending.get("action") != "reward" or _pending.hand != hand: return "target_changed"
	var reason := _validate()
	if reason != "":
		cancel()
		return reason
	if not _pending.response: return "wait_for_cue"
	return _commit()


func serve(hand: String, slot := -1) -> String:
	if slot < -1: return "target_changed"
	var error := _begin("serve",hand)
	if error != "": return error
	var chosen := HISTORY.supply(_service.game.inventory.inventory,slot)
	if chosen < 0:
		cancel()
		return "ambiguous" if chosen == -2 else "empty"
	return _commit(chosen)


func begin_brush(hand: String) -> String:
	return _begin("brush",hand)


## Read actual bristles in the coat marker's frame. Body motion under a
## stationary brush, a tracking jump and lifting off cannot earn a pass.
func brush(hand: String, delta: float) -> String:
	if _pending.get("action") != "brush" or _pending.hand != hand: return "target_changed"
	var error := _validate()
	if error != "" or not is_finite(delta) or delta <= 0. or delta > .1:
		cancel()
		return error if error != "" else "lost_contact"
	var item: RigidBody3D = _pending.item.get_ref()
	var pose := _coat.global_transform
	if not pose.is_finite() or absf(pose.basis.determinant()) < .001:
		cancel()
		return "lost_contact"
	var tip := item.to_global(BRISTLES)
	var frame := pose.orthonormalized()
	var local := frame.affine_inverse()*tip
	if frame.basis.y.dot(item.global_basis.y.normalized()) < .57 or absf(local.x) > .064 or absf(local.z) > .092 or absf(local.y) > .029:
		cancel()
		return "lost_contact"
	var speed := _last.distance_to(tip)/delta if _last.is_finite() else 0.
	_last = tip
	_passes.feed(speed >= .015 and speed <= .55,local.z,delta)
	if speed >= .015 and speed <= .55: _contact_time += delta
	if _passes.passes < 3 or _contact_time < 1.08: return "pending"
	return _commit()


func _commit(slot := -1) -> String:
	var requested: Dictionary = _pending.duplicate()
	var item: RigidBody3D = requested.item.get_ref()
	var stage := func(records: Dictionary,_context: Dictionary,bag: RefCounted) -> String:
		if _pending.get("receipt") != requested.receipt: return "target_changed"
		var error := _validate()
		if error != "": return error
		return HISTORY.stage(records,bag,_subject,requested.action,requested.day,requested.token,slot)
	var result: String = _service.transfers.commit(requested.receipt,"care_"+requested.action,stage)
	if result == "" and requested.action == "reward": _release_empty(item,requested.hand,requested.token)
	if result not in ["busy","save_failed"] or requested.action == "serve": cancel()
	return result


func _release_empty(item: RigidBody3D, hand: String, token: String) -> void:
	if not _current(): return
	var ui: Node = _service.game.get("inventory")
	if not is_instance_valid(ui) or ui.inventory.loans.has(token) or HAND.body(ui,hand) != item: return
	ui.held.erase(hand)
	ui.loose.erase(token)
	ui._track.erase(hand)
	if ui.has_method("_claim"): ui._claim(hand,false)
	item.queue_free()
	if ui.has_method("_refresh_holding"): ui._refresh_holding()
