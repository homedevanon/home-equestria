extends "res://world/companions/adapter.gd"
## The player decides which checked-out portions go in this pan. A
## companion may supply the missing portions from her own cupboard. No
## routine can reach into a bag, buy on credit or switch a contribution.
const STATE := preload("res://world/cooking/cooking_state.gd")
const PIN := preload("res://world/cooking/pantry.gd")
const RECIPES := preload("res://world/cooking/cooking_recipes.gd")
const INDEX := preload("res://world/cooking/cooking_index.gd")
const TX := preload("res://world/companions/transactions.gd")
const STOCK := preload("res://world/companions/provisions.gd")
const FIX := preload("res://world/companions/fixtures.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const STATIONS := preload("res://world/mechanics/stations/stations.gd")
var pans := {}

func tools() -> Dictionary:
	return {"prepare_pan":{"role":["prep","stove"]}}

func _bill(pantry: Dictionary, amounts: Array) -> bool:
	for item: String in amounts:
		if int(pantry.get(item,0))<=0: return false
		pantry[item]=int(pantry[item])-1
	return true

func _quote(id: String, pony: Node3D, owned := "") -> Dictionary:
	var ui: Node=game.get("inventory")
	if not service.allowed("kitchen") or ui==null or not is_instance_valid(pony) or not ui.get("inventory") is RefCounted: return {}
	var recipe:=RECIPES.named(PIN.pinned(ui))
	if recipe.is_empty() or not VIEW.near(pony,service.player(),3.5):return {}
	var bag: RefCounted=ui.inventory
	var kitchen: RefCounted=service.adapters.kitchen
	for stove in INDEX.near(pony.global_position,3.):
		if stove.get_meta("companion_pan","")!=owned or stove.heat or not kitchen._reachable(stove,pony):continue
		if not VIEW.near(stove.pan,service.player(),2.6):continue
		var heat:=STATE.mark(bag,stove.station_id)
		if heat.is_empty() or heat.heat or heat.elapsed>0.:continue
		var tokens:=STATE.tokens(bag,stove.station_id)
		var missing: Array=recipe.inputs.duplicate()
		var mark: Array=[stove.get_instance_id(),recipe.id]
		var valid:=true
		for token in tokens:
			var loan: Dictionary=bag.loans[token]
			var item: Variant=ui.loose.get(token)
			if loan.id not in missing or not is_instance_valid(item) or item.get_meta("item_id","")!=loan.id or not VIEW.near(item,stove.pan,.58) or loan.get("equipped",false) or loan.has("bites"):
				valid=false
				break
			missing.erase(loan.id)
			mark.append([token,loan.id,item.get_instance_id()])
		if not valid: continue
		var row: Dictionary=kitchen._row(id)
		var rest: Dictionary=row.stock.duplicate()
		if not _bill(rest,missing): continue
		var extra: bool=row.dishes.size()<8 and _bill(rest,recipe.inputs)
		mark.append(extra)
		return {"stamp":mark,"ref":weakref(stove),"tokens":tokens,"supply":missing,"recipe":recipe,"extra":extra}
	return {}

func _title(data: Dictionary) -> String:
	return str(data.recipe.name)+(" ×2" if data.extra else " ×1")

func choices(id: String, pony: Node3D) -> Dictionary:
	if pans.has(id):return {"verbs":["stop_cooking"],"stamp":pans[id].key,"distance":0.}
	if service.runs.has(id) or service.occupied(id):return {}
	var quote:=_quote(id,pony)
	if quote.is_empty():return {}
	return {"verbs":["cook_shared","prep_shared"],"stamp":quote.stamp,"title":_title(quote),"distance":0.}

func choose(id: String, verb: String) -> bool:
	if verb=="stop_cooking":
		service.invalidate(id,"stopped")
		return true
	var live:=_quote(id,service.actor(id))
	if live.is_empty():return false
	if not service.invite(id,"cooking"):return true
	var t: Dictionary=service.ticket(id,"direct")
	if t.is_empty():return false
	var role:="prep" if verb=="prep_shared" else "stove"
	t.confirmation={"stamp":live.stamp,"role":role}
	var steps := [{"tool":"prepare_pan","args":{"role":role}}]
	if live.extra:steps.append({"tool":"eat","args":{"recipe":live.recipe.id}})
	var result: String=service.submit(t,{"version":1,"goal":"cook_together","steps":steps})
	if result!="ok":service.end_scope(id,"cooking")
	return result=="ok"

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	if pans.has(id): return "Cooking together. The pan is in use."
	var data:=_quote(id,pony)
	if data.is_empty(): return ""
	return "Friend already put ingredients for "+_title(data)+" in the pan. prepare_pan asks permission for those portions. You supply "+str(data.supply.size())+" ingredients. Role prep lets your friend turn the heat. Role stove puts you in charge of the heat." + (" A separate portion will be yours to eat." if data.extra else " One portion for your friend.")

func available(id: String, pony: Node3D, _personal: bool) -> Dictionary:
	if not pans.has(id) and not _quote(id,pony).is_empty() and service.brain.may_interrupt():return tools()
	return {}

func start(run: RefCounted,op: Dictionary) -> Dictionary:
	var data:=_quote(run.id,run.actor)
	if data.is_empty():return fail("target_changed")
	op.stamp=data.stamp
	if run.origin=="direct":
		if run.confirmation.get("stamp")!=op.stamp or run.confirmation.get("role")!=op.args.role: return fail("permission_revoked")
		return _take(run,op,data)
	var message:=_title(data)+(" · You turn heat" if op.args.role=="prep" else " · I cook")
	if not service.propose(run.id,"cooking",false,message):return fail("declined")
	run.invitation=service.offers[run.id].key
	return pending()

func _take(run: RefCounted,op: Dictionary,data: Dictionary) -> Dictionary:
	if data.get("stamp")!=op.stamp: return fail("target_changed")
	if not service.agreed(run.id,"cooking"):return fail("permission_revoked")
	var station: Node3D=data.ref.get_ref()
	var claims:=["hob_%d"%station.get_instance_id(),"cupboard_"+run.id]
	for token in data.tokens: claims.append("portion_"+token)
	if not service.claim(claims,run.id,op.key,96.): return fail("occupied")
	if not FIX.take(run.actor,station,op.key): return fail("busy")
	station.bind(game.inventory)
	station.set_meta("companion_pan",op.key)
	op.deadline=service.now+86.
	op.receipt=TX.key()
	op.working=data
	op.working.merge({"key":op.key,"heated":false,"actor":weakref(run.actor),"visuals":[],"sound":0,
		"role":op.args.role,"elapsed":0.,"last":service.now,"start":service.now+1.8,"prepared":false})
	pans[run.id]=op.working
	service.adapters.kitchen._pack(run.id)
	service.hint.emit(run.id,_title(data)+" · Getting ingredients ready")
	return pending()

func _turn(station: Node3D,ui: Node,id: String) -> bool:
	var data: Dictionary=pans.get(id,{})
	if ui!=game.inventory or data.is_empty() or data.ref.get_ref()!=station or not data.prepared or data.role!="prep":return false
	if not service.agreed(id,"cooking") or _quote(id,service.actor(id),data.key).get("stamp")!=data.stamp:return false
	_heat(data,not data.heated)
	service.hint.emit(id,("Cooking · " if data.heated else "Heat off · ")+_title(data))
	return true

func _heat(data: Dictionary,on: bool) -> void:
	var stove: Node3D=data.ref.get_ref()
	var actor: Node3D=data.actor.get_ref()
	data.last=service.now
	data.heated=on
	if stove!=null:
		stove.set_meta("shared_heat",on)
		stove.recipe_heat(on)
	if actor==null:return
	if data.sound!=0: SOUND.stop_loop(actor,data.sound,.15)
	data.sound=0
	if on and not service._manual_clock:
		var event:="prop_simmer_loop" if data.recipe.id in ["vegetable_noodles","pear_porridge"] else "prop_sizzle_loop"
		data.sound=SOUND.start_loop(actor,event,{"intensity":.5})

func _prep(run: RefCounted,data: Dictionary,station: Node3D) -> void:
	var i: int=data.tokens.size()
	for item: String in data.supply:
		var offset:=Vector3(-.085 if i%2==0 else .085,0.,-.085 if i<2 else .085)
		var visual: Node3D=service.adapters.kitchen._present(station,item,offset)
		if visual!=null:data.visuals.append(weakref(visual))
		i+=1
	data.prepared=true
	if data.role=="prep":
		station.set_meta("shared_knob",_turn.bind(run.id))
		service.hint.emit(run.id,"Ready · Turn the stove knob")
	else:
		_heat(data,true)
		service.hint.emit(run.id,"Cooking · "+_title(data))

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if not op.has("working"):
		if service.offers.has(run.id):return pending()
		if service.members.get(run.id,{}).get("agreement")!=run.invitation:return fail("permission_revoked")
		return _take(run,op,_quote(run.id,run.actor))
	var data: Dictionary=op.working
	var station: Node3D=data.ref.get_ref()
	if not service.agreed(run.id,"cooking") or not pans.has(run.id):return fail("permission_revoked")
	if station==null or not FIX.work_at(run.actor,station.pan,op.key) or _quote(run.id,run.actor,op.key).get("stamp")!=op.stamp:return fail("target_changed")
	if not data.prepared:
		if service.now>=data.start:_prep(run,data,station)
		return pending()
	if not data.heated:return pending()
	if data.sound!=0 and not SOUND.update_loop(run.actor,data.sound,{"intensity":.5},station.pan.global_position):data.sound=0
	data.elapsed+=maxf(0.,service.now-data.last)
	data.last=service.now
	station.shared_timer(maxf(0.,data.recipe.seconds-data.elapsed))
	if data.elapsed<data.recipe.seconds:return pending()
	return _finish(run,op,data,station)

func _finish(run: RefCounted, op: Dictionary,data: Dictionary,station: Node3D) -> Dictionary:
	var token: String=data.tokens[0]
	var output: RigidBody3D=station.prepare_output(token,data.recipe)
	if output==null:return fail("unavailable")
	var pose:=output.global_transform
	var apply:=func(records: Dictionary,_context: Dictionary,bag: RefCounted) -> String:
		if _quote(run.id,run.actor,op.key).get("stamp")!=op.stamp or STATE.tokens(bag,station.station_id)!=data.tokens:return "target_changed"
		var row:=STOCK.edit(records,run.id)
		if not _bill(row.stock,data.supply):return "no_ingredients"
		if not STATE.exchange(bag,station.station_id,token,pose,data.recipe.id,data.supply):return "conflict"
		if data.extra:
			var error:=STOCK.finish(row,data.recipe,service.adapters.kitchen._hours(),op.receipt)
			if not error.is_empty():return error
		row.last_batch={"id":data.recipe.id,"day":service.day(),"receipt":op.receipt,"role":data.role,"player_parts":data.tokens.size(),"portions":2 if data.extra else 1}
		return ""
	var error: String=service.transfers.commit(op.receipt,"prepared",apply,Callable(),data.recipe.id)
	if not error.is_empty():
		output.queue_free()
		return pending() if error=="busy" else fail(error)
	station.publish_output(data.tokens,token,output)
	PIN.pin(game.inventory,"")
	if not service._manual_clock: STATIONS.note(station,"home_cooker",run.id if data.role=="stove" else "player",[str(data.recipe.output)])
	_stop(run.id)
	service.end_scope(run.id,"cooking")
	service.adapters.kitchen.at_table(run.id,data.recipe.id,op.receipt)
	service.hint.emit(run.id,"Ready in the pan · "+_title(data))
	return ok(null,"prepared")

func _stop(id: String) -> void:
	var data: Dictionary=pans.get(id,{})
	if data.is_empty():return
	pans.erase(id)
	var station: Node3D=data.ref.get_ref()
	if station!=null and station.get_meta("companion_pan","")==data.key:
		_heat(data,false)
		station.remove_meta("shared_heat")
		station.remove_meta("shared_knob")
		station.remove_meta("companion_pan")
		station.refresh()
	elif data.sound!=0 and data.actor.get_ref()!=null:SOUND.stop_loop(data.actor.get_ref(),data.sound,.15)
	for ref: WeakRef in data.visuals:
		var visual: Node3D=ref.get_ref()
		if visual!=null:visual.hide(); visual.queue_free()
	FIX.release(data.actor.get_ref(),data.key)
	service.give_up(data.key)

func cancel(run: RefCounted,_op: Dictionary) -> void:
	_stop(run.id)
	service.end_scope(run.id,"cooking")

func release(id: String,_actor: Node3D,_reason: String) -> void:_stop(id)
func end_activity(id: String,scope: String) -> void:
	if scope=="cooking":_stop(id)

func occupied(id: String) -> bool:return pans.has(id)
func restore(_raw: Dictionary) -> void:
	for id in pans.keys():_stop(id)
