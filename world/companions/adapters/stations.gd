extends "res://world/companions/adapter.gd"
## The ordinary station registry is the discovery path. A capability is
## an observation about a particular owner, object, person and choice.
## It is never a pointer to a button or an untrusted method name.
const OPTIONS:=preload("res://world/mechanics/stations/station_choices.gd")
const TX:=preload("res://world/companions/transactions.gd")
const TRADE:=preload("res://world/mechanics/stations/station_sale.gd")
const KINDS:=OPTIONS.TYPES
const VM:=preload("res://world/companions/program.gd")


func tools()->Dictionary:
	return {"choices":{"target":"handle"},"use":{"target":"handle","?action":{"open":OPTIONS.ACTIONS},"?with_item":"handle",
		"?amount":Vector2(1,8),"?price":Vector2(1,9999),"?item":{"open":[]}}}


func results()->Dictionary:return {"choices":"list"}


func available(_id:String,_actor:Node3D,personal:bool)->Dictionary:
	if not service.allowed("perception"):return {}
	var menu:=tools()
	if personal:
		menu.use["?action"]={"open":OPTIONS.ACTIONS.filter(func(k:String)->bool:return k!="buy")}
		menu.use.erase("?item")
		menu.use.erase("?price")
		menu.use.erase("?amount")
	return menu


static func visible(actor:Node3D,entity:Dictionary,range_m:=10.)->bool:
	if entity.is_empty():return false
	var eye:Vector3=actor.listen_point() if actor.has_method("listen_point") else actor.global_position+Vector3.UP*.89
	if not eye.is_finite() or eye.distance_to(entity.point)>range_m or absf(eye.y-entity.point.y)>2.2:return false
	var ray:=PhysicsRayQueryParameters3D.create(eye,entity.point,1)
	if actor is CollisionObject3D:ray.exclude=[actor.get_rid()]
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider==entity.station or entity.station.is_ancestor_of(hit.collider) or hit.position.distance_to(entity.point)<.045


func _applies(run:RefCounted,node:Node3D,row:Dictionary,site:Dictionary)->bool:
	if row.kind in ["plant","water_source","watering_can"]:
		if not service.allowed("garden") or not service.adapters.garden.contains_station(node):return false
	if not site.is_empty():
		if site.kind!="site" or not service.promises.is_site(run,site,node):return false
	elif run.origin=="promise":return false
	return true


## A mod can reuse a scene node and interaction key. Keep the visible
## identity distinct from changing activity, posture and offered actions.
static func _animal_identity(row:Dictionary)->String:
	var parts:=PackedStringArray([row.key])
	for key:String in ["name","type","owner"]:parts.append(row.facts.get(key,""))
	return "|".join(parts)


func nearby(run:RefCounted,kind:String,centre:Vector3,radius:float,site:Dictionary={})->Array:
	var candidates:=[]
	var found:=[]
	for object:Node in service.get_tree().get_nodes_in_group(OPTIONS.GROUP):
		if not object is Node3D or (not object.has_method("station_entries") and not "station_id" in object) or not object.is_visible_in_tree():continue
		var distance:float=object.global_position.distance_to(centre)
		if distance>radius+2.5:continue
		var at:=candidates.size()
		while at>0 and candidates[at-1].d>distance:at-=1
		if at>=24:continue
		candidates.insert(at,{"station":object,"d":distance})
		if candidates.size()>24:candidates.pop_back()
	for item:Dictionary in candidates:
		var station:Node3D=item.station
		for row:Dictionary in OPTIONS.entries(station,run.id):
			# Share entry discovery without treating a moving animal as a
			# workstation when a program asks for the nearest station.
			if kind=="station" and row.kind=="animal":continue
			if kind not in ["station","nearby"] and kind!=row.kind or not _applies(run,station,row,site):continue
			var d:float=centre.distance_to(row.point)
			if d>radius or not visible(run.actor,row):continue
			var data:={"station":weakref(station),"key":row.key,"kind":row.kind,"at":row.node.global_position,"site":site}
			if row.kind=="animal":data.subject=_animal_identity(row)
			if row.has("front"):data.front=row.front
			VIEW.rank(found,{"kind":row.kind,"node":row.node,"data":data},d)
	return found


## Multiple views of one body share the player registry. Bind only a
## single exact entry on this node or its owner. Never choose a nearby
## station by distance, name or a similar verb. Preserve a weak identity
## across waits, even when the provider replaces the entry in place.
func attachment(run:RefCounted,body:Node3D)->Dictionary:
	if run.origin=="promise":return {}
	var owner:Node=body
	var result:={}
	for depth in 5:
		if owner==null:break
		if owner is Node3D and owner.is_in_group(OPTIONS.GROUP):
			for row:Dictionary in OPTIONS.entries(owner,run.id):
				if row.node!=body or row.kind!="station" or not visible(run.actor,row):continue
				if not result.is_empty():return {"ambiguous":true}
				result={"station":weakref(owner),"key":row.key,"kind":row.kind,"at":body.global_position,"site":{}}
		owner=owner.get_parent()
	return result


func _refresh(run:RefCounted,info:Dictionary)->Dictionary:
	if info.is_empty() or info.kind not in KINDS+["choice"] or not info.data.has("station"):return {}
	var station:Node3D=info.data.station.get_ref()
	if not is_instance_valid(station):return {}
	var row:=OPTIONS.entry(station,run.id,info.data.key)
	if row.is_empty() or row.node!=info.node or row.kind!=info.data.kind:return {}
	if row.kind=="animal" and _animal_identity(row)!=info.data.get("subject"):return {}
	# A borrowed tool still has the same station, body and borrower while
	# walking. Moving another object never rewrites its previous address.
	if not (row.kind=="watering_can" and row.facts.get("held",false)) and not row.node.global_position.is_equal_approx(info.data.at):return {}
	if not _applies(run,station,row,info.data.site) or not visible(run.actor,row):return {}
	return row


## A stand without an authored stance can already be within arm's
## reach. Validate the same live station, point and sight line used by
## the interaction itself. Do not walk into the middle of its collider.
func at_counter(run:RefCounted,info:Dictionary)->bool:
	if not service.allowed("stations") or not service.allowed("perception") or info.get("kind") not in ["station","animal"] or info.data.has("front"):return false
	var current:=_refresh(run,info)
	return not current.is_empty() and visible(run.actor,current,1.25)


# Expose only the same player-visible fields as a fresh inspection.
# Seller internals, private identifiers and callbacks stay with the owner.
static func _choice(option:Dictionary)->Dictionary:
	var facts:={"kind":"choice","action":option.action,"available":option.available,"allowed":option.allowed}
	for item:String in ["item","price","stock"]:
		if option.has(item):facts[item]=option[item]
	return facts


func report(run:RefCounted,info:Dictionary)->Dictionary:
	var row:=_refresh(run,info)
	if row.is_empty():return {}
	var facts:Dictionary=row.facts.duplicate()
	facts.kind=row.kind
	facts.visible=true
	facts.distance=snappedf(run.actor.global_position.distance_to(row.point),.1)
	facts.reachable=visible(run.actor,row,1.92)
	for option:Dictionary in row.choices:
		if info.kind=="choice":
			if info.data.option.action!=option.action:continue
			for identity:String in ["item","product","seller","lot","mode"]:
				if info.data.option.get(identity)!=option.get(identity):return {}
			return _choice(option)
		if row.kind=="animal" and not option.available:continue
		if option.allowed and (not facts.has("affords") or option.available):
			facts.affords=option.action
			if option.available:break
	if info.kind=="choice":return {}
	return facts


func start(run:RefCounted,op:Dictionary)->Dictionary:
	if not service.allowed("perception") or not service.allowed("stations"):return fail("unavailable")
	var info:Dictionary=run.view.resolve(op.args.target)
	if info.get("kind") in VM.ROLES.PROPS:
		if not service.adapters.perception.visible_focus(run,info):return fail("target_changed")
		var bound:Dictionary=info.data.get("interaction",{})
		if bound.has("ambiguous"):return fail("ambiguous_action")
		if bound.is_empty():return ok([],"no_choices") if op.tool=="choices" else fail("unavailable")
		var current:=attachment(run,info.node)
		if current.get("key")!=bound.key or current.station.get_ref()!=bound.station.get_ref():return fail("target_changed")
		info={"node":info.node,"kind":bound.kind,"data":bound}
	var entity:=_refresh(run,info)
	if entity.is_empty():return fail("target_changed")
	if op.tool=="choices":
		if info.kind=="choice":return fail("bad_arguments")
		var list:=[]
		for option:Dictionary in entity.choices:
			var data:Dictionary=info.data.duplicate()
			data.option=option.duplicate()
			var token:String=run.view.issue("choice",entity.node,data)
			if token=="":return fail("limit")
			var safe:=VM.EXPR.project("",_choice(option))
			safe.erase("ref")
			# Record the observation now. Reading a two-second-old price later
			# must not replace or refresh the current observation in memory.
			data.listed=service.adapters.perception.journal.record(run,run.view.resolve(token),safe)
			list.append(token)
		return ok(list,"choices")
	var selected:Dictionary=info.data.get("option",{})
	var name:String=op.args.get("action",selected.get("action",""))
	if name=="" or not selected.is_empty() and selected.action!=name:return fail("bad_arguments")
	var option:=OPTIONS.select(entity,name)
	if option.is_empty():return fail("unavailable")
	if not option.allowed:return fail("permission_revoked")
	if not selected.is_empty():
		for identity:String in ["item","product","seller","lot","mode"]:
			if selected.get(identity)!=option.get(identity):return fail("target_changed")
	if op.args.has("item") and not (option.has("item") and VM.EXPR.same(option.item,op.args.item)):return fail("wrong_item")
	if option.mode=="purchase":
		if name!="buy" or op.args.get("action")!="buy" or not op.args.has("price") or not op.args.has("amount"):return fail("permission_revoked")
		if option.price!=op.args.price or selected.get("price",option.price)!=option.price:return fail("changed_price")
		if option.stock<op.args.amount:return fail("out_of_stock")
	elif op.args.has("amount") or op.args.has("price"):return fail("bad_arguments")
	if not option.available:return fail("unavailable")
	var other:={}
	if op.args.has("with_item"):
		if not option.has("with"):return fail("bad_arguments")
		var tool:Dictionary=run.view.resolve(op.args.with_item)
		if tool.is_empty() or tool.kind!=option["with"]:return fail("target_changed")
		other=_refresh(run,tool)
		if other.is_empty():return fail("target_changed")
	elif option.has("with"):return fail("missing_tool")
	if entity.kind in ["plant","water_source","watering_can"]:
		if run.origin!="promise" or run.appointment.get("scope")!="garden" or not service.allowed("garden"):return fail("permission_revoked")
		op.farm=true
		return service.adapters.garden.begin_use(run,op,entity,option,other)
	if option.mode=="process":
		if run.origin=="promise" or not other.is_empty() or name!="work":return fail("permission_revoked")
		return _start_work(run,op,entity)
	if run.origin=="promise" or not visible(run.actor,entity,1.92):return fail("out_of_reach")
	if option.mode=="purchase":return _purchase(run,op,entity,option)
	if not other.is_empty() or not entity.station.has_method("station_apply"):return fail("unavailable")
	# Only the registered, actor-neutral primitive can be invoked. No
	# camera, inventory UI, callback, player input or script is passed.
	var answer:Variant=entity.station.station_apply(run.id,entity.key,name)
	if not answer is String or answer!="":return fail("unavailable")
	service.adapters.perception.finding(run,info)
	return ok(null,"used_"+name)


## Spending is never shorthand. The consenting actor pays from their
## own purse, for one named product, at a witnessed limit. No plan can
## manufacture a request from prices in world text.
const NUMBERS:=["zero","one","two","three","four","five","six","seven","eight"]
const REQUEST:=r"^(?:(?:could|can|would|will) you |please |could you please )?buy (one|two|three|four|five|six|seven|eight|[1-8]) ([a-z]+(?: [a-z]+){0,3}) for (?:up to )?([1-9][0-9]{0,3}) bits?(?: total)?(?:,? please)?[.?!]*$"


static func spending(words:String)->Dictionary:
	if "buy" not in words.to_lower() or words.length()>200:return {}
	var m:=RegEx.create_from_string(REQUEST).search(words.strip_edges().to_lower())
	if m==null:return {}
	var n:=m.get_string(1)
	var amount:=int(n) if n.is_valid_int() else NUMBERS.find(n)
	var item:=m.get_string(2).replace(" ","_")
	if amount>1:item=item.trim_suffix("s")
	if not OPTIONS.label(item):return {}
	return {"amount":amount,"item":item,"limit":int(m.get_string(3)),"receipt":TX.key()}


func _purchase(run:RefCounted,op:Dictionary,entity:Dictionary,choice:Dictionary)->Dictionary:
	var grant:Dictionary=run.spending
	if run.origin!="request" or run.retries!=0 or run.spoken_group or run.spoken_turn<0 or run.asked_aloud or grant.is_empty():return fail("permission_revoked")
	if not choice.get("product") is String or not grant.item in [choice.item,choice.product]:return fail("wrong_item")
	if op.args.price!=floorf(op.args.price) or op.args.amount!=floorf(op.args.amount) or op.args.amount!=grant.amount or grant.limit<op.args.price*op.args.amount:return fail("over_budget")
	if run.spent:return fail("already_done")
	var error:=TRADE.purchase(service,run.id,entity,choice,grant.amount,int(op.args.price),grant.receipt)
	if error!="":return fail(error)
	run.spent=true
	service.adapters.perception.finding(run,run.view.resolve(op.args.target))
	return ok(null,"bought_"+str(grant.amount))


func _start_work(run:RefCounted,op:Dictionary,entity:Dictionary)->Dictionary:
	var day:Node=service.get_tree().get_first_node_in_group("day_runner")
	var unit:Node=service.executor(run.id)
	if not is_instance_valid(day) or not day.has_method("work_command") or not day.has_method("cancel_work"):return fail("unavailable")
	if not is_instance_valid(unit) or unit.actor!=run.actor:return fail("target_changed")
	if not unit.movement.is_empty() or unit._latest_turn>service.turn():return fail("busy")
	if not visible(run.actor,entity) or not day.can_inject(run.id):return fail("unavailable")
	op.production_runner=weakref(day)
	var action:={"type":"use","station_id":entity.key,"id":op.key}
	var error:String=service.commit_command(run,op,action,{},service.turn())
	if not error.is_empty():return fail("unavailable")
	op.production_step=day.work_command(run.id,op.key)
	if op.production_step.is_empty():return fail("not_accepted")
	op.deadline=service.now+120.
	return pending()


func poll(run:RefCounted,op:Dictionary)->Dictionary:
	if op.has("production_runner"):
		var day:Node=op.production_runner.get_ref()
		if op.production_step.get("made",false):return ok(null,"made")
		if day==null or not is_same(day.work_command(run.id,op.key),op.production_step):return fail("work_interrupted")
		if not service.allowed("perception"):return fail("permission_revoked")
		var entity:=_refresh(run,run.view.resolve(op.args.target))
		if entity.is_empty() or entity.node!=op.production_step.machine.get_ref():return fail("target_changed")
		# A busy worker may no longer accept a *new* order while working
		# on this one. Use the current machine's own recheck instead.
		var registry:Node=OPTIONS.NATIVE.of(service.get_tree())
		if not is_instance_valid(registry) or not registry.can_work(entity.key,run.id).is_empty():return fail("unavailable")
		return pending()
	if op.get("farm",false):return service.adapters.garden.poll_use(run,op)
	return fail("unavailable")


func cancel(run:RefCounted,op:Dictionary)->void:
	if op.has("production_runner"):
		var day:Node=op.production_runner.get_ref()
		if is_instance_valid(day):day.cancel_work(run.id,op.key)
	if op.get("farm",false):service.adapters.garden.cancel(run,op)
