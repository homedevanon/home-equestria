extends "res://world/companions/adapter.gd"
## Each toast is an invitation for one round. One mug stays in the
## player's hand. The other belongs to the adult who bought or brought it.
const STOCK := preload("res://world/companions/provisions.gd")
const TX := preload("res://world/companions/transactions.gd")
const FIX := preload("res://world/companions/fixtures.gd")
const CARE := preload("res://world/life/day/pony_snack.gd")
const CATALOG := preload("res://world/food/food_catalog.gd")
const MOVE := preload("res://world/household/motion.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const FORM := preload("res://world/life/player_form.gd")
var rounds := {}
var active := {}

func tools() -> Dictionary:return {"toast":{},"sip":{},"water":{}}

func _row(id: String) -> Dictionary: return STOCK.read(service.transfers.records,id)
func _time() -> float: return service.day()*24.+service.hour()
func _level(id: String) -> float: return STOCK.drunk(_row(id),_time())
func _full(id: String) -> bool: return int(_row(id).stock.get(STOCK.CIDER,0))>0

func _tap(pony: Node3D) -> Node3D:
	var tap:=FIX.near(pony,["sink","basin"],2.2)
	if tap==null or not FIX.usable(pony,tap,2.2) or tap.get_parent().has_meta("company_wash"): return null
	return tap

func _held() -> String:
	var ui: Node=game.get("inventory")
	if not is_instance_valid(ui) or not ui.get("held") is Dictionary or not ui.get("inventory") is RefCounted:return ""
	if FORM.is_young(FORM.active(service.get_tree())):return ""
	for item in ui.held.values():
		if not is_instance_valid(item) or not item.is_inside_tree() or item.get_meta("item_id","")!=STOCK.CIDER:continue
		var token: String=item.get_meta("token","")
		if ui.inventory.loans.get(token,{}).get("id")==STOCK.CIDER:return token
	return ""

func _shop(id: String,pony: Node3D) -> Dictionary:
	if not service.allowed("kitchen") or not is_instance_valid(game.get("mechanics")):return {}
	var market: Node=game.mechanics.get("market")
	if market==null:return {}
	var purchase:=STOCK.quote(market,pony,id,STOCK.CIDER)
	if purchase.is_empty() or not STOCK.can_reach(pony,purchase):return {}
	return purchase

func invitations(id: String, pony: Node3D) -> Array:
	return ["drink"] if STOCK.adult(id,pony) and _full(id) and _level(id)<2.5 and not _held().is_empty() else []

func choices(id: String, pony: Node3D) -> Dictionary:
	if active.has(id):return {"verbs":["stop_drink"],"stamp":active[id].key,"held":true}
	if service.runs.has(id) or service.occupied(id) or not VIEW.near(pony,service.player(),3.):return {}
	var token:=_held()
	if not token.is_empty() and STOCK.adult(id,pony):
		var stamp: Array=[token,pony.get_instance_id()]
		if _full(id):return {"verbs":["raise_mug"],"stamp":stamp,"held":true}
		var shop:=_shop(id,pony)
		if not shop.is_empty():
			return {"verbs":["get_cider"],"title":"Her mug · %d bits"%shop.price,
				"stamp":stamp+[shop.key,shop.display,shop.price,shop.product.get_instance_id()],"held":true}
	if _level(id)>0. and service.paired(id):
		var faucet:=_tap(pony)
		if faucet!=null:return {"verbs":["offer_water"],"stamp":faucet.get_instance_id(),"distance":.01}
	return {}

func choose(id: String, verb: String) -> bool:
	if verb=="stop_drink":
		service.invalidate(id,"stopped")
		return true
	if verb=="offer_water":
		if not service.willing(id):
			service.hint.emit(id,"No thanks.")
			return true
		return service.direct(id,"water")=="ok"
	if _level(id)>=2.5:
		service.hint.emit(id,"Enough cider · Water next")
		service.trace(id,"toast","declined")
		return true
	var actor: Node3D=service.actor(id)
	if not STOCK.adult(id,actor) or _held().is_empty():return false
	var shop:=_shop(id,actor) if verb=="get_cider" else {}
	if not shop.is_empty() and STOCK.LEDGER.balance(game,id)<int(shop.price):
		service.hint.emit(id,"I don't have enough bits.")
		return true
	if not service.invite(id,"drink"): return true
	var t: Dictionary=service.ticket(id,"direct")
	if t.is_empty():return false
	t.confirmation={"token":_held(),"purchase":shop}
	var steps: Array=[]
	if not shop.is_empty():steps.append({"tool":"buy","args":{"item":"cider"}})
	steps.append_array([{"tool":"toast"},{"tool":"sip"}])
	var result: String=service.submit(t,{"version":1,"goal":"one_round","steps":steps})
	if result!="ok":service.end_scope(id,"drink")
	return result=="ok"

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	var notes:=PackedStringArray()
	var level:=_level(id)
	if STOCK.adult(id,pony):
		if level>=2.5: notes.append("Enough cider. You can ask for water, rest or head home.")
		elif _full(id):
			notes.append("Your cider is separate. sip consumes one.")
			if not _held().is_empty(): notes.append("Your friend holds cider. Propose drink then wait for accepted to toast. Toast does not consume.")
		elif not _held().is_empty() and not _shop(id,pony).is_empty(): notes.append("Cider at the counter. Buy your own with your own bits if you want.")
	if _tap(pony)!=null:notes.append("Water within reach.")
	return " ".join(notes)

func available(id: String, pony: Node3D, _personal: bool) -> Dictionary:
	var menu:={}
	if _tap(pony)!=null:menu.water={}
	if STOCK.adult(id,pony) and _full(id) and _level(id)<2.5:
		menu.sip={}
		if not _held().is_empty() and (service.agreed(id,"drink") or service.brain.may_interrupt()):menu.toast={}
	return menu

func _raise(pony: Node3D,op: Dictionary) -> bool:
	if pony.has_node("PonyCarry"):return false
	var body:=CARE.hold(pony,CATALOG.scene(STOCK.CIDER),Transform3D.IDENTITY,false)
	if body==null:return service._manual_clock
	op.cup=weakref(body)
	var visual: Node3D=body._visual
	if visual==null or not visual.prepare():return false
	var at: Vector3=visual.mouth_local()
	var tilt := Basis(Vector3.RIGHT,deg_to_rad(-38. if op.tool=="sip" else -5.))
	var lip := Vector3(0.,-.014,-.056) if op.tool=="sip" else Vector3(.014,-.045,-.126)
	body.offset=Transform3D(tilt,lip-tilt*at)
	body.glide_from(Transform3D(Basis.IDENTITY,Vector3(.05,-.23,-.1)-at),.36)
	return true

func start(run: RefCounted,op: Dictionary) -> Dictionary:
	var pony: Node3D=run.actor
	var id: String=run.id
	var water: bool=op.tool=="water"
	var tap:=_tap(pony) if water else null
	if water:
		if tap==null:return fail("out_of_reach")
		if tap.get_parent().active(tap.get_meta("fixture_id")):return fail("busy")
		if not service.claim(["tap_"+str(tap.get_instance_id())],id,op.key,7.):return fail("busy")
		op.tap=weakref(tap)
	else:
		if not STOCK.adult(id,pony):return fail("permission_revoked")
		if _level(id)>=2.5:return fail("declined")
		if not _full(id):return fail("missing_serving")
		if op.tool=="toast":
			if not service.agreed(id,"drink") or not VIEW.near(pony,service.player(),3.):return fail("permission_revoked")
			var token:=_held()
			if token.is_empty() or run.confirmation.get("token",token)!=token:return fail("missing_serving")
			rounds[id]={"token":token,"player":false,"pony":false,"until":service.now+75.}
	if not pony.has_meta("seated") and not pony.has_meta("express_passenger"):
		var target: Node3D=tap if water else service.player() if op.tool=="toast" else pony
		if target==null or not FIX.take(pony,target,op.key):return fail("busy")
	op.receipt=TX.key()
	op.end=service.now+1.55+minf(.8,_level(id)*.28)
	op.deadline=service.now+6.
	active[id]={"key":op.key,"tool":op.tool}
	if water:
		var room:=tap.get_parent()
		MOVE.parts(room.parts[tap.get_meta("fixture_id")],true,true,"liquid")
		MOVE.water(tap,true,"basin")
		tap.set_meta("drinking",op.key)
	elif not _raise(pony,op):return fail("busy")
	if op.tool=="toast":
		if pony.has_method("set_action_gaze"):pony.set_action_gaze(service.player())
		service.hint.emit(id,"Cheers · Your mug is yours")
	return pending()

func poll(run: RefCounted,op: Dictionary) -> Dictionary:
	var id: String=run.id
	var pony: Node3D=run.actor
	var water: bool=op.tool=="water"
	if active.get(id,{}).get("key")!=op.key:return fail("superseded")
	if op.has("cup") and not is_instance_valid(op.cup.get_ref()):return fail("target_changed")
	if water:
		var tap: Node3D=op.tap.get_ref()
		if tap==null or not FIX.usable(pony,tap,2.2) or tap.get_meta("drinking","")!=op.key:return fail("out_of_reach")
	elif not STOCK.adult(id,pony):return fail("permission_revoked")
	if op.tool=="toast":
		var round_now: Dictionary=rounds.get(id,{})
		if round_now.is_empty() or not service.agreed(id,"drink") or not VIEW.near(pony,service.player(),3.) or not _full(id):return fail("permission_revoked")
		if not round_now.player and _held()!=round_now.token:return fail("target_changed")
	if service.now<op.end:return pending()
	if op.tool=="toast":
		_stop(run,op)
		return ok(null,"toasted")
	var take:=func(records: Dictionary,_state: Dictionary,_bag: RefCounted) -> String:
		return STOCK.drink(STOCK.edit(records,id),_time(),water)
	var result: String=service.transfers.commit(op.receipt,op.tool,take)
	if result=="busy":return pending()
	if not result.is_empty():return fail(result)
	if not service._manual_clock:SOUND.play_event(pony,"prop_sip",{"intensity":.7},pony.global_position+Vector3.UP*.75)
	service.adapters.kitchen._apply(id,pony)
	if not water and rounds.has(id):
		rounds[id].pony=true
		_shared(id)
	_stop(run,op)
	if not water:service.end_scope(id,"drink")
	return ok(null,"drank_water" if water else "sipped")

func _shared(id: String) -> void:
	var pair: Dictionary=rounds.get(id,{})
	if not pair.get("player",false) or not pair.get("pony",false):return
	rounds.erase(id)
	if not VIEW.near(service.actor(id),service.player(),4.) or not service.paired(id):return
	STOCK.edit(service.transfers.records,id).shared_drink_day=service.day()
	service.trace(id,"drink","both_sipped")

func player_drank() -> void:
	var ui: Node=game.get("inventory")
	if ui==null or not ui.get("held") is Dictionary: return
	for id in rounds.keys():
		for item in ui.held.values():
			if is_instance_valid(item) and item.get_meta("token","")==rounds[id].token and item.get_meta("item_id","")==STOCK.CIDER:
				rounds[id].player=true
				_shared(id)
				break

func _stop(run: RefCounted,op: Dictionary) -> void:
	if op.has("cup"):
		var cup: Node3D=op.cup.get_ref()
		if cup!=null and not cup.is_queued_for_deletion():
			cup.hide()
			if cup.get_parent()!=null:cup.get_parent().remove_child(cup)
			cup.queue_free()
	if op.has("tap"):
		var tap: Node3D=op.tap.get_ref()
		if tap!=null and tap.is_inside_tree() and tap.get_meta("drinking","")==op.key:
			tap.remove_meta("drinking")
			MOVE.parts(tap.get_parent().parts[tap.get_meta("fixture_id")],false,true,"liquid")
			MOVE.water(tap,false,"basin")
	var pony: Node3D=run.actor
	if pony!=null and op.tool=="toast" and pony.get("action_gaze_target")==service.player() and pony.has_method("set_action_gaze"):pony.set_action_gaze(null)
	FIX.release(pony,op.key)
	active.erase(run.id)

func cancel(run: RefCounted,op: Dictionary) -> void:
	_stop(run,op)
	rounds.erase(run.id)
	if op.tool!="water":service.end_scope(run.id,"drink")

func settled(run: RefCounted,result: String) -> void:
	if run.activity=="drink" and result!="done":
		rounds.erase(run.id)
		service.end_scope(run.id,"drink")

func release(id: String, _pony: Node3D, reason: String) -> void:
	if reason!="superseded":rounds.erase(id)

func tick(now: float) -> void:
	for id in rounds.keys():
		if now>=rounds[id].until or not service.paired(id): rounds.erase(id)

func restore(_raw: Dictionary) -> void:
	rounds.clear()
	active.clear()
