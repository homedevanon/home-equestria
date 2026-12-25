extends "res://world/companions/adapter.gd"
## A proposal reserves no body. The player still activates the tap. Only
## that edge can begin a shared bath, after a fresh check of both exits.
const SPOTS := preload("res://world/household/bath_places.gd")
const FIX := preload("res://world/companions/fixtures.gd")
const TX := preload("res://world/companions/transactions.gd")
var baths := {}
var _previews := {}
var washes := {}
var outcomes := {}

func _tap(pony: Node3D) -> Node3D:
	var tub:=_tub(pony)
	if _near(pony,tub): return tub
	return FIX.near(pony,["basin","shower"],2.35)

func _can_wash(pony: Node3D, spot: Node3D) -> bool:
	if not is_instance_valid(pony) or not washes.is_empty() or not baths.is_empty() or not is_instance_valid(pony.get("touch_body")):return false
	if not _near(pony,spot):return false
	var room:=spot.get_parent()
	return not spot.has_meta("drinking") and room.wash.session.is_empty() and not room.has_meta("company_wash") and not room.active(spot.get_meta("fixture_id"))

func _begin_wash(id: String, goal: String) -> String:
	if not service.agreed(id,"wash"): return "permission_revoked"
	var pony: Node3D=service.actor(id)
	var spot:=_tap(pony)
	if not _can_wash(pony,spot): return "busy"
	var key: String="wash_"+TX.key()
	if not service.claim(["washing_hands","wash_"+str(spot.get_instance_id())],id,key,160.):return "busy"
	service.company.release(id,pony,"washing")
	if not FIX.take(pony,spot,key):
		service.give_up(key)
		return "busy"
	var activity:=preload("res://world/companions/wash_brush.gd").new()
	service.add_child(activity)
	if not activity.begin(service,id,spot,goal,key):
		FIX.release(pony,key)
		service.give_up(key)
		activity.stop()
		return "busy"
	washes[id]=activity
	outcomes.erase(id)
	service.trace(id,"wash","ready")
	return ""

func _stop_washing(id: String) -> void:
	var active: Variant=washes.get(id)
	washes.erase(id)
	if not is_instance_valid(active):return
	if active.stage=="done": outcomes[id]=active._key
	if is_instance_valid(active.pony): FIX.release(active.pony,active._key)
	service.give_up(active._key)
	active.stop()


func _player_body() -> Node3D:
	var ui: Node=game.get("inventory")
	return ui.get("player_body") as Node3D if is_instance_valid(ui) else null

func _tub(pony: Node3D) -> Node3D:
	return FIX.near(pony,["bath"],2.65)

func _near(pony: Node3D,tub: Node3D) -> bool:
	if not FIX.usable(pony,tub,2.4) or not FIX.usable(service.player(),tub,3.,true): return false
	var body:=_player_body()
	return body!=null and not is_instance_valid(body.get("seat")) and not body.has_meta("washing") and not pony.has_meta("seating") and not pony.has_meta("express_passenger")

func _layout(pony: Node3D,tub: Node3D,preview := true) -> Dictionary:
	if not _near(pony,tub) or not tub.get_parent().wash.session.is_empty(): return {}
	if preview and tub.has_meta("bath_invitation"): return {}
	var key := tub.get_instance_id()
	var prior: Dictionary = _previews.get(key,{})
	if preview and prior.get("actor")==pony.get_instance_id() and prior.until>service.now: return prior.plan
	var plan:=SPOTS.pair(tub,pony,_player_body())
	if not plan.is_empty() and (pony.global_position.distance_to(plan.front)>1.8 or _player_body().global_position.distance_to(plan.exit)>2.1): plan={}
	if _previews.size()>=12: _previews.clear()
	_previews[key]={"actor":pony.get_instance_id(),"until":service.now+.45,"plan":plan.duplicate()}
	return plan

func tools() -> Dictionary:
	return {"bathe":{"?seconds":Vector2(10.,300.)},"leave_bath":{},
		"wash":{"?part":["coat","mane","either"]},"turn_around":{},"stop_wash":{}}

func invitations(id: String, pony: Node3D) -> Array:
	if not baths.is_empty() or service.occupied(id): return []
	var tub:=_tub(pony)
	var result: Array=[]
	if _can_wash(pony,_tap(pony)): result.append("wash")
	if tub!=null and not _layout(pony,tub).is_empty(): result.append("bath")
	return result

func choices(id: String, pony: Node3D) -> Dictionary:
	if baths.has(id): return {"verbs":["leave_bath"],"stamp":baths[id].key,"distance":0.}
	if washes.has(id): return {"verbs":["turn_around","stop_wash"] if washes[id].stage=="brush" else ["stop_wash"],"stamp":washes[id]._key,"distance":0.}
	if not baths.is_empty() or service.runs.has(id) or service.occupied(id): return {}
	var tub:=_tap(pony)
	if tub==null:return {}
	var verbs: Array=[]
	if _can_wash(pony,tub): verbs.append("wash_friend")
	if tub.get_meta("action","")=="bath" and not _layout(pony,tub).is_empty(): verbs.append("share_tub")
	if verbs.is_empty():return {}
	return {"verbs":verbs,"stamp":tub.get_instance_id(),"distance":pony.global_position.distance_to(tub.global_position)}

func choose(id: String, verb: String) -> bool:
	if verb=="stop_wash":
		service.end_scope(id,"wash")
		return true
	if verb=="turn_around":
		if not washes.has(id) or washes[id].stage!="brush":return false
		washes[id].turn()
		return true
	if verb=="wash_friend":
		if not service.invite(id,"wash"):return true
		var error:=_begin_wash(id,"either")
		if not error.is_empty():
			service.end_scope(id,"wash")
			service.hint.emit(id,"Step closer with a free hand.")
		return true
	if verb=="leave_bath":
		service.end_scope(id,"bath")
		return true
	if not service.invite(id,"bath"): return true
	var result:=_reserve(id,120.)
	if not result.is_empty():
		service.end_scope(id,"bath")
		service.hint.emit(id,"We need two clear places and room to get out.")
	return true

func _reserve(id: String, duration: float) -> String:
	if not baths.is_empty() or not service.agreed(id,"bath"): return "busy"
	var pony: Node3D=service.actor(id)
	var tub:=_tub(pony)
	if tub==null or tub.has_meta("bath_invitation") or _layout(pony,tub,false).is_empty(): return "no_space"
	var owner: String="bath_"+TX.key()
	if not service.claim(["tub_"+str(tub.get_instance_id()),"tub_player","tub_guest"],id,owner,40.+duration): return "busy"
	service.company.release(id,pony,"bathing")
	if not FIX.take(pony,tub,owner):
		service.give_up(owner)
		return "busy"
	tub.set_meta("bath_invitation",weakref(self))
	baths[id]={"spot":weakref(tub),"key":owner,"actor":weakref(pony),"until":service.now+30.,"duration":duration}
	service.hint.emit(id,"Use the bath to get in together")
	return ""

func entry(spot: Node3D, body: Node3D) -> Dictionary:
	if body!=_player_body(): return {}
	for id in baths:
		var row: Dictionary=baths[id]
		if row.spot.get_ref()!=spot or row.has("wash") or service.now>=row.until: continue
		var pony: Node3D=row.actor.get_ref()
		if pony==null or service.actor(id)!=pony or not service.agreed(id,"bath") or not service.willing(id): return {}
		var seats: Node=service.adapters.places._host()
		if seats==null or not seats.phase(pony).is_empty(): return {}
		var live:=_layout(pony,spot,false)
		if live.is_empty() or not FIX.face(pony,spot,row.key): return {}
		live.merge({"id":id,"pony":pony,"seats":seats,"owner":row.key})
		return live
	return {}

func entered(plan: Dictionary, wash: RefCounted) -> void:
	var row: Dictionary=baths[plan.id]
	row.wash=weakref(wash)
	row.until=service.now+row.duration
	row.arrival=service.now+12.
	row.resting=false
	service.trace(plan.id,"bath","entering")
	service.hint.emit(plan.id,"Stand to get out · Your friend can stay")

func _end(id: String) -> void:
	var row: Dictionary=baths.get(id,{})
	if row.is_empty(): return
	baths.erase(id)
	var tub: Node3D=row.spot.get_ref()
	if tub!=null: tub.remove_meta("bath_invitation")
	var wash: RefCounted=row.wash.get_ref() if row.has("wash") else null
	if wash!=null: wash.leave_guest()
	if wash==null or not wash.participants.has("guest"): FIX.release(row.actor.get_ref(),row.key)
	service.give_up(row.key)
	service.trace(id,"bath","left" if row.get("resting",false) else "cancelled")

func control_tokens(id:String)->Dictionary:
	if washes.has(id):
		var stamp:String=washes[id]._key
		return {"turn_around":stamp,"stop_wash":stamp}
	if baths.has(id):return {"leave_bath":baths[id].key}
	return {}


func occupied(id: String) -> bool: return baths.has(id) or washes.has(id)

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	if baths.has(id): return "You may leave the bath independently. No permission to wash."
	if washes.has(id):return "Washing "+washes[id].stage+". You can turn around or stop at any time."
	var choices:=invitations(id,pony)
	var lines:=PackedStringArray()
	if "wash" in choices: lines.append("To ask for help washing, propose wash and wait for accepted before wash. Choose coat or mane. Your friend does the brushing, rinsing and drying.")
	if "bath" in choices: lines.append("Bath fits two. Propose bath and wait for accepted before bathe. Your friend must use the tap. No permission to touch.")
	return " ".join(lines)

func available(id: String, pony: Node3D, _personal: bool) -> Dictionary:
	var menu := {}
	var choices:=invitations(id,pony)
	if washes.has(id): return {"turn_around":{},"stop_wash":{}}
	if baths.has(id): menu.leave_bath={}
	if "bath" in choices and (service.agreed(id,"bath") or service.brain.may_interrupt()): menu.bathe=tools().bathe
	if "wash" in choices and (service.agreed(id,"wash") or service.brain.may_interrupt()): menu.wash=tools().wash
	return menu

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.tool in ["stop_wash","turn_around"]:
		if not washes.has(run.id):return fail("unavailable")
		return ok() if choose(run.id,op.tool) else fail("busy")
	if op.tool=="wash":
		var error:=_begin_wash(run.id,op.args.get("part","either"))
		if not error.is_empty():return fail(error)
		op.brush=washes[run.id]._key
		op.deadline=service.now+155.
		return pending()
	if op.tool=="leave_bath":
		if not baths.has(run.id): return fail("unavailable")
		service.end_scope(run.id,"bath")
		return ok(null,"left")
	if not service.agreed(run.id,"bath"): return fail("permission_revoked")
	var result:=_reserve(run.id,float(op.args.get("seconds",120.)))
	if not result.is_empty(): return fail(result)
	op.deadline=service.now+44.
	return pending()

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.tool=="wash":
		if outcomes.get(run.id)==op.brush:
			outcomes.erase(run.id)
			return ok(null,"washed")
		if washes.has(run.id) and washes[run.id]._key==op.brush: return pending()
		return fail("withdrawn")
	if not baths.has(run.id): return fail("withdrawn")
	return ok(null,"soaking") if baths[run.id].get("resting",false) else pending()

func cancel(run: RefCounted, op: Dictionary) -> void:
	if op.tool=="wash":service.end_scope(run.id,"wash")
	if op.tool=="bathe": service.end_scope(run.id,"bath")

func end_activity(id: String, scope: String) -> void:
	if scope=="wash": _stop_washing(id)
	if scope=="bath": _end(id)

func release(id: String, _pony: Node3D, reason: String) -> void:
	if reason!="superseded":
		_end(id)
		_stop_washing(id)

func tick(now: float) -> void:
	for id in baths.keys():
		var row: Dictionary=baths[id]
		var pony: Node3D=row.actor.get_ref()
		var tub: Node3D=row.spot.get_ref()
		var leave: bool=now>=row.until or pony==null or tub==null or service.actor(id)!=pony or not service.agreed(id,"bath") or service.interrupted(id,pony)
		if not leave and not row.has("wash"):
			leave=not _near(pony,tub) or not FIX.face(pony,tub,row.key)
		elif not leave:
			var wash: RefCounted=row.wash.get_ref()
			if wash==null or wash.participants.get("guest",{}).get("owner")!=row.key: leave=true
			elif not row.resting:
				var seats: Node=service.adapters.places._host()
				var pose: Dictionary=pony.posture_status()
				if seats!=null and seats.phase(pony)=="seated" and pose.kind=="sit" and pose.settled:
					row.resting=true
					service.trace(id,"bath","seated")
				elif now>=row.arrival: leave=true
			elif not VIEW.near(pony,service.player(),5.): leave=true
		if leave:
			_end(id)
			service.end_scope(id,"bath")

func restore(_raw: Dictionary) -> void:
	for id in washes.keys():_stop_washing(id)
	outcomes.clear()
	for id in baths.keys(): _end(id)
	_previews.clear()
