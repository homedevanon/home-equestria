extends "res://world/companions/adapter.gd"
## Small typed requests to existing action owners. Nobody may select a
## method, raw target id, permission, or callback from the program text.
## Synchronous outcomes can arrive during commit. Acknowledgement alone
## never means that a movement or transaction succeeded.
const WARDROBE:=preload("res://world/characters/accessories/pony_wardrobe.gd")
const CLOTHES:=["take_off","put_on"]
const CALLS:=["call_pony","send_pony"]
var _pending:={}


# The active wardrobe is the clothing authority. A mod can name a personal
# piece here without making it transferable, buyable or usable by others.
# Runtime calls still intersect these names with actual worn / stowed items.
static func _personal_kinds(actor:Node=null)->Array:
	var tree:=Engine.get_main_loop() as SceneTree
	if tree==null:return []
	var mods:=tree.root.get_node_or_null("Mods")
	if mods==null or not mods.has_method("filter"):return []
	var values:Variant=mods.filter("hoofscript.personal_clothes",[],{"actor":actor,"schema":actor==null})
	var out:=[]
	if values is Array:
		for raw in values:
			if raw is String and raw.length()>=3 and raw.length()<=36 and raw.is_valid_identifier() and raw.to_lower()==raw and raw not in WARDROBE.KINDS and raw not in out:
				out.append(raw)
	return out


func tools()->Dictionary:
	var kinds:=[]
	for name:String in WARDROBE.KINDS:kinds.append(_name(name))
	for kind:String in _personal_kinds():
		if kind not in kinds:kinds.append(kind)
	return {"magic_show":{},"send_letter":{"to":["celeste"]},"take_off":{"kind":kinds},"put_on":{"kind":kinds},"call_pony":{"pony":"handle"},"send_pony":{"pony":"handle","target":"handle"}}


static func _name(kind:String)->String:
	return "club_scarf" if kind==WARDROBE.FITTED.CLUB_SCARF else kind.replace("-","_")


func _clothes()->Node:
	return service.get_tree().get_first_node_in_group("pony_wardrobe") if service.is_inside_tree() else null


func _can_announce(id:String,actor:Node3D)->bool:
	if not is_instance_valid(actor) or not is_instance_valid(service.actions) or not is_instance_valid(actor.get("identity")) or actor.identity.id!=id:return false
	var unit:Node=service.actions.executors.get(id)
	if not is_instance_valid(unit) or unit.actor!=actor or not unit.has_method("_trixie_show"):return false
	var event:Node=unit._trixie_show()
	return is_instance_valid(event) and event.has_method("call_public_show") and event.TRIXIE==id and event.call_public_show(true)


func available(id:String,actor:Node3D,_personal:bool)->Dictionary:
	var menu:={}
	if _can_announce(id,actor):menu.magic_show=service.schema.magic_show
	if actor.has_method("send_letter") and actor.has_method("write_for") and actor.has_method("cancel_letter") and actor.has_signal("letter_result"):
		menu.send_letter=service.schema.send_letter
	if service.allowed("perception") and service.actions.has_method("cancel_pony_call"):
		for key:String in CALLS:menu[key]=service.schema[key]
	var closet:=_clothes()
	if closet!=null and not actor.has_meta("bathing_owner") and is_instance_valid(actor.get("identity")) and actor.identity.id==id:
		# In a single program an item may be removed and put back on.
		# Preserve both signatures, then check each state at execution.
		var pieces:=[]
		var personal:=_personal_kinds(actor)
		for kind:String in actor.get_meta("wardrobe",{}).keys()+closet.taken_off().get(id,[]):
			if (kind in WARDROBE.KINDS or kind in personal) and _name(kind) not in pieces:pieces.append(_name(kind))
		if not pieces.is_empty():
			for key:String in CLOTHES:menu[key]={"kind":pieces}
	return menu


func _wear(run:RefCounted,op:Dictionary)->Dictionary:
	var closet:=_clothes()
	var pony:Node3D=run.actor
	if closet==null or pony.has_meta("bathing_owner") or not is_instance_valid(pony.get("identity")) or pony.identity.id!=run.id:return fail("unavailable")
	var on:bool=op.tool=="put_on"
	var removed:Array=closet.taken_off().get(run.id,[]).duplicate()
	var source:Array=removed if on else pony.get_meta("wardrobe",{}).keys()
	var kind:=""
	var personal:=_personal_kinds(pony)
	for candidate:String in source:
		if (candidate not in WARDROBE.KINDS and candidate not in personal) or _name(candidate)!=op.args.kind:continue
		if kind!="":return fail("ambiguous_item")
		kind=candidate
	if kind=="" or (kind not in personal and not WARDROBE.has_fit(pony,kind)):return fail("missing_item")
	if not on and pony.find_child("Wear_"+kind+"*",true,false)==null:return fail("target_changed")
	var actual:Array=removed if on else closet.wanted(run.id,closet._season()).keys()
	# The ordinary speech path also understands categories like hat.
	# Only an exact, single piece can be changed from a program.
	if WARDROBE.match_item(kind,actual)!=[kind]:return fail("target_changed")
	var response:=_commit(run,op,{"type":op.tool,"kind":kind},{})
	if response.status!="ok":return response
	if (pony.find_child("Wear_"+kind+"*",true,false)!=null)!=on:
		if kind in personal:closet.set_worn(run.id,kind,not on)
		elif removed.is_empty():closet.taken_off().erase(run.id)
		else:closet.taken_off()[run.id]=removed
		closet.dress(pony,run.id,closet._season())
		return fail("no_fit")
	return ok(null,"worn" if on else "removed")


func _outcome(event:Dictionary,key:String)->void:
	if event.get("id")!=key or not _pending.has(key):return
	if _pending[key] in ["completed","cancelled","failed"]:return
	_pending[key]=event.get("status","failed")


func _detach(op:Dictionary)->void:
	_pending.erase(op.key)
	if not op.has("issuer"):return
	var unit:Node=op.issuer.get_ref()
	if is_instance_valid(unit) and unit.outcome.is_connected(op.callback):unit.outcome.disconnect(op.callback)
	op.erase("issuer")
	op.erase("callback")


func _commit(run:RefCounted,op:Dictionary,action:Dictionary,targets:Dictionary)->Dictionary:
	var unit:Node=service.executor(run.id)
	if not is_instance_valid(unit) or unit.actor!=run.actor:return fail("unloaded_actor")
	if unit._latest_turn>service.turn():return fail("superseded")
	action.id=op.key
	op.issuer=weakref(unit)
	op.callback=_outcome.bind(op.key)
	_pending[op.key]=""
	unit.outcome.connect(op.callback)
	var why:String=service.commit_command(run,op,action,targets,service.turn())
	if not why.is_empty():return fail("unavailable")
	if _pending.get(op.key,"")=="":return fail("not_accepted")
	return poll(run,op)


func _request_peer(run:RefCounted,op:Dictionary)->Dictionary:
	if not service.allowed("perception") or not service.actions.has_method("cancel_pony_call"):return fail("permission_revoked")
	var seen:RefCounted=service.adapters.perception
	var peer:Dictionary=run.view.resolve(op.args.pony,"pony")
	if not seen.visible_person(run.actor,peer):return fail("out_of_sight")
	var other:String=service.controls.resident(peer.node)
	if other=="" or other==run.id:return fail("target_changed")
	if peer.node.get("sleeping")==true:return fail("asleep")
	if service.interrupted(other,peer.node) or service.paired(other) or service.runs.has(other) or service.occupied(other):return fail("busy")
	var receiver:Node=service.executor(other)
	if receiver==null or not receiver.movement.is_empty():return fail("busy")
	var action:={"type":op.tool,"pony_id":other}
	var targets:={other:peer.node}
	op.recipient=other
	op.to=run.id
	if op.tool=="send_pony":
		var destination:Dictionary=run.view.resolve(op.args.target)
		if not seen.visible_person(run.actor,destination):return fail("out_of_sight")
		op.to="player" if destination.kind=="player" else service.controls.resident(destination.node)
		if op.to=="" or op.to==other:return fail("target_changed")
		action.target_id=op.to
		targets[op.to]=destination.node
	op.deadline=service.now+92.
	return _commit(run,op,action,targets)


func start(run:RefCounted,op:Dictionary)->Dictionary:
	if op.tool=="magic_show":
		if not _can_announce(run.id,run.actor):return fail("unavailable")
		return _commit(run,op,{"type":"magic_show"},{})
	if op.tool=="send_letter":
		if op.args.to!="celeste" or not run.actor.has_method("write_for") or not run.actor.has_method("cancel_letter") or not run.actor.has_signal("letter_result"):return fail("unavailable")
		if run.id!=str(run.actor.identity.id):return fail("target_changed")
		op.deadline=service.now+10.
		return _commit(run,op,{"type":"send_letter"},{})
	if op.tool in CLOTHES:return _wear(run,op)
	if op.tool in CALLS:return _request_peer(run,op)
	return fail("unavailable")


func poll(run:RefCounted,op:Dictionary)->Dictionary:
	var unit:Node=op.issuer.get_ref()
	if not is_instance_valid(unit) or unit.actor!=run.actor or service.actions.executors.get(run.id)!=unit:return fail("unloaded_actor")
	var state:String=_pending.get(op.key,"")
	if state=="cancelled":return fail("superseded")
	if state=="failed" and op.tool=="magic_show":return fail("unavailable")
	if state=="failed":return fail("letter_not_sent" if op.tool=="send_letter" else "unreachable")
	if op.tool in CALLS:
		if not service.allowed("perception"):return fail("permission_revoked")
		var peer:Node3D=run.view.resolve(op.args.pony,"pony").get("node")
		if peer==null or service.actor(op.recipient)!=peer:return fail("target_changed")
		if service.interrupted(op.recipient,peer) or service.paired(op.recipient) or service.runs.has(op.recipient):return fail("busy")
		if op.tool=="send_pony":
			var target:Node3D=service.player() if op.to=="player" else service.actor(op.to)
			if target==null or target!=run.view.resolve(op.args.target).get("node"):return fail("target_changed")
	if state!="completed":return pending()
	_detach(op)
	if op.tool=="magic_show":return ok(null,"announced")
	if op.tool=="send_letter":return ok(null,"sent")
	return ok(null,"arrived" if op.tool in CALLS else "ok")


func cancel(_run:RefCounted,op:Dictionary)->void:
	if op.has("issuer") and op.tool=="send_letter":
		var actor:Node3D=_run.actor
		if is_instance_valid(actor) and actor.has_method("cancel_letter"):actor.cancel_letter(op.key)
	if op.has("issuer") and op.tool in CALLS:
		var unit:Node=op.issuer.get_ref()
		if unit!=null:service.actions.cancel_pony_call(unit,op.key)
	_detach(op)
