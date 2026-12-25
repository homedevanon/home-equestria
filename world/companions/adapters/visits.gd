extends "res://world/companions/adapter.gd"
## The outing outlasts one customer visit. No movement, payment, posture or
## filing happens here. The venue owns its normal queue and actual service.
var visits := {}


func control_tokens(id:String)->Dictionary:
	if not visits.has(id):return {}
	var entry:Dictionary=visits[id]
	var owner:Node=entry.customers.get_ref()
	if owner==null or not owner.has_companion_visit(id,entry.token):return {}
	return {"finish_visit":entry.token}


func occupied(id: String) -> bool:
	return visits.has(id)


func tools() -> Dictionary:
	return {"visit":{"activity":["dine","hooficure"]},"finish_visit":{}}


func available(id: String, pony: Node3D, personal: bool) -> Dictionary:
	if personal: return {}
	var offer := choices(id,pony)
	if offer.has("visit"): return {"finish_visit":{}}
	if offer.is_empty(): return {}
	return {"visit":{"activity":["dine" if offer.verbs[0]=="dine_here" else "hooficure"]}}


func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	var offer := choices(id,pony)
	if offer.is_empty(): return ""
	if offer.has("visit"): return "A customer here. finish_visit ends only this visit."
	# Make clear that the venue owns approach, queue, posture and release.
	if offer.verbs[0]=="dine_here":return "At the Hayburger. For a meal use only visit(dine). It orders, seats you and eats. Other seats bypass lunch"
	return "At the spa. For filing use only visit(hooficure). It walks you to a bath, seats you and raises each hoof. Other seats bypass care"


func start(run: RefCounted, op: Dictionary) -> Dictionary:
	if run.origin!="request" or run.spoken_turn!=service.turn(): return fail("permission_revoked")
	if op.tool=="finish_visit":
		if not control_tokens(run.id).has("finish_visit"):return fail("unavailable")
		release(run.id,run.actor,"visit_ended")
		return ok(null,"ended")
	var verb := "dine_here" if op.args.activity=="dine" else "offer_hooficure"
	return ok() if _start_visit(run.id,verb,true) else fail("unavailable")


func choices(id: String, pony: Node3D) -> Dictionary:
	return _choices(id,pony,false)


func _choices(id: String, pony: Node3D, starting: bool) -> Dictionary:
	if not service.paired(id) or not is_instance_valid(pony): return {}
	if visits.has(id):
		return {"verbs":["end_visit"],"visit":visits[id].token,"distance":0.}
	if (not starting and service.runs.has(id)) or service.occupied(id) or pony.has_meta("seating") or service.interrupted(id,pony): return {}
	var player: Node3D = service.player()
	if not VIEW.near(pony,player,4.) or not pony.is_inside_tree(): return {}
	for venue: Node3D in pony.get_tree().get_nodes_in_group("walk_in_interiors"):
		if not venue.business_open or not is_instance_valid(venue.get("customers")): continue
		if not venue.contains(pony.global_position) or not venue.contains(player.global_position): continue
		var verb := "offer_hooficure" if venue.is_in_group("spa_venue") else "dine_here"
		if not venue.customers.has_method("companion_visit"): continue
		if verb == "dine_here" and venue.get("_working") == true: continue
		return {"verbs":[verb],"venue":venue.get_instance_id(),"distance":2.5}
	return {}


func choose(id: String, verb: String) -> bool:
	return _start_visit(id,verb,false)


func _start_visit(id: String, verb: String, spoken: bool) -> bool:
	var pony: Node3D = service.actor(id)
	var offer := _choices(id,pony,spoken)
	if verb not in offer.get("verbs",[]): return false
	if verb == "end_visit":
		service.invalidate(id,"visit_ended")
		return true
	if not service.willing(id):
		service.hint.emit(id,"I can’t stay for that right now.")
		return false
	var venue := instance_from_id(offer.venue) as Node3D
	if not is_instance_valid(venue) or not is_instance_valid(venue.get("customers")): return false
	var customers: Node = venue.customers
	# Cancel only the outgoing companion movement and invalidate late replies.
	# No customer gets accepted on the basis of stale intent.
	if not spoken: service.invalidate(id,"starting_visit")
	var token: String = "%s/%d/%d" % [id, service.epoch, service.revision(id)]
	var why: String = customers.companion_visit(id,pony,token)
	if service.paired(id):service.members[id].erase("released")
	if not why.is_empty():
		service.trace(id,verb,"declined")
		service.hint.emit(id,why)
		return false
	visits[id] = {"customers":weakref(customers),"token":token,"actor":weakref(pony),"verb":verb}
	service.trace(id,verb,"started")
	service.changed.emit(id,"visiting")
	return true


func tick(_now: float) -> void:
	for id: String in visits.keys():
		var row: Dictionary = visits[id]
		var customers: Node = row.customers.get_ref()
		if is_instance_valid(customers) and customers.has_companion_visit(id,row.token): continue
		visits.erase(id)
		service.trace(id,row.verb,"released")
		service.changed.emit(id,"visit_ended")


func release(id: String, _actor: Node3D, reason: String) -> void:
	if not visits.has(id): return
	var row: Dictionary = visits[id]
	visits.erase(id)
	var customers: Node = row.customers.get_ref()
	if is_instance_valid(customers): customers.end_companion_visit(id,row.token,reason)
