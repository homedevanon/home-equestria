extends "res://world/companions/adapter.gd"
## The speaker can look, borrow, return and place. A permanent gift from
## the player always comes from the normal physical handoff, never a plan.
const CERAMICS := preload("res://world/companions/ceramics.gd")
const SHOW := preload("res://world/companions/displays.gd")
const TX := preload("res://world/companions/transactions.gd")
var inventory: RefCounted
var display: RefCounted
var _remember := {}
var _next := 0.

func bind(owner: Node) -> void:
	super(owner)
	inventory = CERAMICS.new(service)
	display = SHOW.new(service)

func tools() -> Dictionary:
	return {"look":{"target":"handle"},"borrow_player":{"target":"handle"},"return":{},
		"find_item":{"type":["vase"],"?gift_from":["player","self","any"],"?which":["latest","remembered"]},
		"find_surfaces":{"item":"handle","?near":["window","kitchen","here"],"?only":["sill","sideboard","table","shelf","counter","any"]},
		"collect":{"item":"handle"},"place":{"item":"handle","target":"handle","?face":["room","player","blue_in"]},"pack":{}}

func _held(id: String, pony: Node3D) -> Dictionary:
	if not VIEW.near(pony,service.player(),3.5) or not inventory.custody(id).is_empty(): return {}
	var offer:Dictionary=inventory.held()
	if offer.is_empty() or not service.allowed("perception"):return {}
	var query:RefCounted=service.adapters.perception
	if not query.visible_anchor(pony,service.player()) or not query._visible(pony,offer.body,"held_item"):return {}
	return offer


func loan_snapshot(id:String)->Dictionary:
	var offer:=_held(id,service.actor(id))
	if offer.is_empty():return {}
	return {"side":offer.side,"token":offer.token,"item":offer.item,"body":weakref(offer.body)}


func same_loan(id:String,stamp:Dictionary)->bool:
	var offer:=_held(id,service.actor(id))
	return not offer.is_empty() and stamp.get("body") is WeakRef and stamp.body.get_ref()==offer.body and stamp.get("item")==offer.item and stamp.get("side")==offer.side and stamp.get("token")==offer.token

func choices(id: String, pony: Node3D) -> Dictionary:
	var holding: Dictionary = inventory.custody(id)
	if not holding.is_empty(): return {"verbs":["return"],"stamp":holding.get("receipt",""),"held":true}
	var offer := _held(id,pony)
	if offer.is_empty() or service.runs.has(id): return {}
	return {"verbs":["show_item","lend_item"],"stamp":[offer.token,offer.item,offer.body.get_instance_id()],"held":true}

func choose(id: String, verb: String) -> bool:
	if verb=="return":
		inventory.reclaim(id,TX.key())
		return true
	var pony: Node3D = service.actor(id)
	var offer := _held(id,pony)
	if offer.is_empty(): return false
	if verb=="show_item":
		if pony.has_method("set_action_gaze"): pony.set_action_gaze(offer.body)
		service.hint.emit(id,"Looking · Still yours")
		service.trace(id,"look","shown")
		_gaze[id] = {"pony":weakref(pony),"until":service.now+2.}
		return true
	if not service.invite(id,"loan"): return true
	var error: String = inventory.transfer(id,offer.side,offer.body,false,TX.key())
	if not error.is_empty():
		service.end_scope(id,"loan")
		service.hint.emit(id,"You kept the vase · "+error.replace("_"," "))
	else: service.hint.emit(id,"Holding it for you")
	return true

func invitations(id: String, pony: Node3D) -> Array:
	return ["loan"] if not _held(id,pony).is_empty() else []

func available(id: String, pony: Node3D, personal: bool) -> Dictionary:
	var menu := {}
	if not inventory.custody(id).is_empty(): menu["return"] = {}
	if not _held(id,pony).is_empty():
		menu.look = service.schema.look
		if not personal and (service.agreed(id,"loan") or service.brain.may_interrupt()):
			menu.borrow_player=service.schema.borrow_player
			menu["return"]={}
	if not display.belongings(id).is_empty():
		menu.find_item = service.schema.find_item
		var house: Node3D = service.home(id)
		if VIEW.near(house,pony,24.):
			for key in ["find_surfaces","collect","place","pack"]: menu[key] = service.schema[key]
	return menu

func observe(id: String, pony: Node3D, view: RefCounted) -> String:
	var out := PackedStringArray()
	if not inventory.custody(id).is_empty(): out.append("Holding your friend's vase. Return on request.")
	var offer := _held(id,pony)
	if not offer.is_empty():
		view.issue("held_vase",offer.body,{"item":offer.item,"token":offer.token},"Friend's vase")
		out.append("look leaves it in hand. borrow_player needs consent. Only a physical gift changes ownership.")
	var gifts := 0
	var made := 0
	for row: Dictionary in display.belongings(id):
		if row.get("from")=="player": gifts+=1
		else: made+=1
	if gifts+made>0:
		out.append("Your vases from your friend %d, others %d. find_item then find_surfaces returns a list. collect, approach a spot and place. only is strict. blue_in faces the blue paint into the room."%[gifts,made])
	return " ".join(out)

func _find(run: RefCounted, args: Dictionary) -> Dictionary:
	var match_list := []
	var which: String = args.get("which","")
	var remembered: String = service.library.recall(run.id,"last_gift") if which=="remembered" else ""
	if run.program.has("save"):
		var bound: String = service.library.recall(run.id,run.program.save)
		if not bound.is_empty(): remembered = bound
	if which=="remembered" and remembered.is_empty(): return fail("missing_item")
	for row: Dictionary in display.belongings(run.id):
		if args.get("gift_from","any")!="any" and row.get("from")!=args.gift_from: continue
		if not remembered.is_empty() and TX.instance(row.id)!=remembered: continue
		match_list.append(row)
	if match_list.is_empty(): return fail("missing_item")
	if match_list.size()>1 and which!="latest":
		service.hint.emit(run.id,"Which vase did you mean?")
		return fail("ask")
	var item: String = match_list.back().id
	if not TX.valid_art(item): return fail("missing_glaze")
	var serial := TX.instance(item)
	var handle: String = run.view.issue("vase",run.actor,{"item":item,"serial":serial})
	if run.program.has("save"): _remember[run.id] = serial
	return ok(handle,"identified") if not handle.is_empty() else fail("target_changed")

func _owned(run: RefCounted, token: String) -> Dictionary:
	var info: Dictionary = run.view.resolve(token,"vase")
	if info.is_empty() or info.node!=run.actor: return {}
	var row: Dictionary = display.entry(run.id,info.data.serial)
	if row.get("id","")!=info.data.item: return {}
	return row

func _loan(run: RefCounted, op: Dictionary) -> Dictionary:
	var current := _held(run.id,run.actor)
	var info:Dictionary=run.view.resolve(op.args.target)
	if current.is_empty() or info.is_empty() or current.body!=info.node or info.data.get("token")!=current.token:return fail("target_changed")
	if info.kind=="held_item":
		if info.data.get("type")!="vase" or info.data.get("hand")!=current.side:return fail("target_changed")
	elif info.kind!="held_vase" or info.data.get("item")!=current.item:return fail("target_changed")
	if op.tool=="look":
		if run.actor.has_method("set_action_gaze"): run.actor.set_action_gaze(current.body)
		_gaze[run.id] = {"pony":weakref(run.actor),"until":service.now+2.}
		return ok(null,"observed")
	if not service.loan_agreed(run.id,run.invitation):
		if run.invitation!=0: return fail("permission_revoked")
		if not service.propose(run.id,"loan",false,"Lend vase"): return fail("declined")
		run.invitation = service.offers[run.id].key
		return pending()
	if run.invitation==0:return fail("permission_revoked")
	var problem: String = inventory.transfer(run.id,current.side,current.body,false,op.receipt)
	return ok(null,"borrowed") if problem.is_empty() else fail(problem)

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	var args: Dictionary = op.args
	op.receipt = TX.key()
	match op.tool:
		"look","borrow_player": return _loan(run,op)
		"return":
			var result: String = inventory.reclaim(id,op.receipt)
			return ok(null,"returned") if result.is_empty() else fail(result)
		"find_item": return _find(run,args)
		"pack":
			if not display.held.has(id):return fail("missing_item")
			_drop(id)
			return ok(null,"packed")
	var row := _owned(run,args.item)
	if row.is_empty(): return fail("missing_item")
	var home: Node3D = service.home(id)
	if home==null or not home.contains(run.actor.global_position+Vector3.UP*.09): return fail("not_home")
	match op.tool:
		"find_surfaces":
			var choices := []
			for s: Dictionary in display.find(home,run.actor,args):
				var token: String = run.view.issue("surface",s.shape,{"kind":s.kind,"key":s.key,"top":s.top,"home":s.home,"front":s.front,"item":row.id})
				if not token.is_empty(): choices.append(token)
			return ok(choices,"found") if not choices.is_empty() else fail("no_space")
		"collect":
			if not inventory.custody(id).is_empty() or display.held.has(id): return fail("busy")
			if not TX.valid_art(row.id): return fail("missing_glaze")
			var serial := TX.instance(row.id)
			if row.get("home")==home.place_id() and TX.STORE.valid_pose(row.get("pose")) and (not row.get("managed_display",false) or display.models.has(serial)):
				var pose: Transform3D = SHOW.frame(home)*TX.STORE.decode_pose(row.pose)
				if pose.origin.distance_to(run.actor.global_position)>2.2: return fail("out_of_reach")
			display.held[id]=row.id
			display.clear(serial)
			inventory.show(id,row.id)
			return ok(null,"carrying")
		"place":
			var info: Dictionary = run.view.resolve(args.target,"surface")
			if info.is_empty() or info.data.item!=row.id: return fail("target_changed")
			if not service.claim(["surface_"+str(info.node.get_instance_id())],id,op.key,4.): return fail("occupied")
			return _place(run,op,info)
	return fail("unavailable")

func _place(run: RefCounted, op: Dictionary, info: Dictionary) -> Dictionary:
	if info.is_empty(): return fail("target_changed")
	var result: String = display.place(run.id,info.data.item,info,op.args.get("face","room"),op.receipt)
	if result=="busy": return pending()
	if not result.is_empty(): return fail(result)
	_drop(run.id)
	display.sync(service.now,true)
	service.hint.emit(run.id,"Vase placed · "+str(info.data.kind).capitalize())
	return ok(null,"placed")

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.tool=="place": return _place(run,op,run.view.resolve(op.args.target,"surface"))
	if service.offers.has(run.id): return pending()
	return _loan(run,op)

func _drop(id: String) -> void:
	if display.held.has(id):
		display.held.erase(id)
		inventory.hide(id)

func settled(run: RefCounted, result: String) -> void:
	if run.invitation!=0:service.give_up("loan_%d"%run.invitation)
	if result=="done" and _remember.has(run.id) and run.program.has("save"):
		service.library.remember(run.id,run.program.save,_remember[run.id])
	_remember.erase(run.id)
	_drop(run.id)

func end_activity(id: String, scope: String) -> void:
	if scope=="loan" and not inventory.custody(id).is_empty(): inventory.hide(id)

func release(id: String, _pony: Node3D, reason: String) -> void:
	_remember.erase(id)
	_drop(id)
	_clear_gaze(id)
	if reason!="superseded": inventory.hide(id)
	if reason in ["withdrawn","spoken_stop","left","declined","disabled"] and not inventory.custody(id).is_empty(): inventory.reclaim(id,TX.key())

var _gaze := {}
func _clear_gaze(id: String) -> void:
	var gaze: Dictionary = _gaze.get(id,{})
	_gaze.erase(id)
	if gaze.is_empty(): return
	var pony: Node3D = gaze.pony.get_ref()
	if pony!=null and pony.has_method("set_action_gaze"): pony.set_action_gaze(null)

func tick(now: float) -> void:
	for id in _gaze.keys():
		if now>=_gaze[id].until: _clear_gaze(id)
	if now<_next: return
	_next=now+.9
	display.sync(now)
	_recover_gifts()
	for id in service.transfers.records.get("custody",{}):
		var loan: Dictionary = inventory.custody(id)
		if loan.is_empty(): continue
		var carrier: Variant = inventory.carriers.get(id,{}).get("ref")
		if carrier!=null and carrier.get_ref()!=null: continue
		if VIEW.near(service.actor(id),service.player(),9.): inventory.show(id,loan.item)

func _recover_gifts() -> void:
	var pending: Dictionary = service.transfers.records.get("gift_reactions",{})
	if pending.is_empty(): return
	var receiver := service.get_tree().get_first_node_in_group("hand_feeding")
	if receiver==null or not receiver.has_method("_received_item"): return
	for key in pending.keys():
		var row: Variant = pending[key]
		if not row is Dictionary or not row.get("owner") is String or not row.get("item") is String:continue
		if service.transfers.receipts.get(key)!="gift": continue
		var id: String = row.owner
		if TX.CATALOG.SEWN.valid(row.item):
			var owners:Variant=service.game.world_context.state.get(TX.KEY,{})
			if owners is Dictionary and owners.get(id) is Array:
				for entry:Variant in owners[id]:
					if entry is Dictionary and entry.get("id")==row.item and entry.get("from")=="player":
						pending.erase(key)
						receiver._received_item(service.actor(id),id,row.item,0,key,true)
						break
			continue
		if not TX.CODE.valid(row.item):continue
		var serial := TX.instance(row.item)
		if service.transfers.records.get("ceramics",{}).get(serial,{}).get("gift")!=key or display.entry(id,serial).get("id")!=row.item: continue
		pending.erase(key)
		service.library.remember(id,"last_gift",serial)
		receiver._received_item(service.actor(id),id,row.item,0,key,true)

func restore(_raw: Dictionary) -> void:
	for id in _gaze.keys(): _clear_gaze(id)
	for id in inventory.carriers.keys(): inventory.hide(id)
	_remember.clear()
	display.reset()
