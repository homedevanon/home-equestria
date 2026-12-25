extends "res://world/companions/adapter.gd"
## A single, spoken invitation to an existing gathering. It never pairs
## anybody, spends money, accepts for the player or moves the listener.


func tools() -> Dictionary:
	return {"invite_tea":{}}


func _today() -> Node:
	if not is_instance_valid(service) or not service.is_inside_tree():return null
	var town := service.get_tree().get_first_node_in_group("public_day")
	return town if town!=null and town.ready_today() else null


func _event(id: String, pony: Node3D) -> Dictionary:
	if not VIEW.near(pony,service.player(),4.) or service.interrupted(id,pony):return {}
	var town:=_today()
	if town==null:return {}
	var row: Dictionary=town.data()
	var e: Dictionary=row.events.get("tea",{})
	if e.is_empty() or row.host!=id or e.key!="d%d_tea"%service.day() or service.hour()>=e.at or service.hour()<8.:return {}
	if row.player!="none" or "tea" in service.declined(id) or service.offers.has(id) or not service.brain.may_interrupt():return {}
	if e.members[id].phase in town.R.CLOSED or e.result not in ["planned","open"]:return {}
	return e


func available(id: String,pony: Node3D,personal: bool) -> Dictionary:
	return {} if personal or _event(id,pony).is_empty() else tools()


func observe(id: String,pony: Node3D,view: RefCounted) -> String:
	var e:=_event(id,pony)
	if e.is_empty():return ""
	view.pin("tea",_today())
	return "You host Sugarcube Corner tea at 16:00. Only if asking them aloud to come, invite_tea() once. Attendance is optional."


func start(run: RefCounted,op: Dictionary) -> Dictionary:
	if op.tool!="invite_tea" or run.origin!="request" or run.spoken_turn!=service.turn():return fail("unavailable")
	var event:=_event(run.id,run.actor)
	var town:=_today()
	if event.is_empty() or not run.view.matches("tea",town):return fail("target_changed")
	if not service.propose(run.id,"tea",false,"Tea at Sugarcube Corner at 16:00"):return fail("declined")
	var proposal: Dictionary=service.offers.get(run.id,{})
	if not proposal.has("heard"):return fail("unavailable")
	proposal.occasion=event.key
	town.data().player="asked"
	town.changed()
	return ok(null,"asked")


func answer(id: String,offer: Dictionary,yes: bool) -> bool:
	var town:=_today()
	if town==null or offer.get("from_player",true) or not offer.has("heard"):return false
	var row: Dictionary=town.data()
	var event: Dictionary=row.events.get("tea",{})
	if event.is_empty() or row.host!=id or row.player!="asked" or offer.get("occasion")!=event.key:return false
	if service.hour()>=event.end or event.get("ended",false) or event.get("result")=="cancelled":return false
	row.player="yes" if yes else "no"
	town.changed()
	return true
