extends "res://world/companions/adapter.gd"
## The physical wheel supplies one lump at a time. Only firing produces a
## tradeable piece. Helpers use the same authored profiles as the player.
const CODE := preload("res://world/pottery/vase_code.gd")
const POT := preload("res://world/pottery/vase.gd")
const TX := preload("res://world/companions/transactions.gd")
const ART := preload("res://world/companions/ceramics.gd")
const FIX := preload("res://world/companions/fixtures.gd")
const NAMES := preload("res://world/names/names.gd")
const SHAPES := ["plum","bottle","rice_jar","tulip","fig"]
const GROUND := ["porcelain","terracotta","celadon","heather","rose","midnight","buttercup"]
const PACE := {"slow":.88,"steady":1.7,"brisk":2.5}
var work := {}
var _shared := {}
var _last := 0.

func tools() -> Dictionary:
	return {"find_wheel":{},"spin":{"?pace":PACE.keys()},"shape":{"form":SHAPES,"?finish":GROUND},
		"adjust_clay":{"part":["foot","belly","neck","lip","height"],"amount":Vector2(0.,1.)},
		"fire":{},"swap":{}}

func _spot(pony: Node3D) -> Node3D: return FIX.near(pony,["pottery"],9.)

func _joint_ok(id: String, spot: Node3D) -> bool:
	return FIX.usable(service.actor(id),spot) and FIX.usable(service.player(),spot,3.,true) and not spot.has_meta("companion_wheel")

func _draft(id: String) -> Dictionary:
	var row: Variant = service.transfers.records.get("wheel_drafts",{}).get(id)
	if not row is Dictionary or not row.get("values") is Array or row.values.size()!=6 or not row.get("stamp") is String: return {}
	if row.stamp.length()!=24 or not row.stamp.is_valid_hex_number(false): return {}
	for i in 6:
		if not service.VM.number(row.values[i],0.,1. if i<5 else 6.): return {}
	row.values[5] = int(row.values[5])
	return row

func _new(id: String, both: bool) -> Dictionary:
	var key := id if not both else "player+"+id
	var draft := _draft(key)
	if not draft.is_empty(): return draft
	draft = {"stamp":TX.key(),"values":CODE.SAMPLES[0].duplicate(),"shaped":false,"spin":"steady"}
	service.transfers.records.get_or_add("wheel_drafts",{})[key] = draft
	return draft

func _fire(id: String, stamp: String, item: String, both: bool) -> String:
	var key := "player+"+id if both else id
	var stage := func(records: Dictionary,state: Dictionary,bag: RefCounted) -> String:
		var row: Dictionary = records.get("wheel_drafts",{}).get(key,{})
		if row.get("stamp")!=stamp or row.get("shaped")!=true or not CODE.valid(item): return "no_clay"
		if TX.owned_count(state,bag,item,records)!=0: return "conflict"
		if both:
			if not service.agreed(id,"wheel"): return "permission_revoked"
			if bag.grant(item,1)<0: return "no_space"
		else:
			var entry := TX.add(state,id,item,"self",service.day())
			if entry.is_empty(): return "no_space"
			entry.managed_display = true
		var record := ART.record(records,item,"player" if both else id)
		if both: record.helper = id
		record.firing = stamp
		records.wheel_drafts.erase(key)
		return "" if TX.owned_count(state,bag,item,records)==1 else "conflict"
	return service.transfers.commit(stamp,"fire",stage)

func invitations(id: String, pony: Node3D) -> Array:
	var spot := _spot(pony)
	return ["wheel"] if spot!=null and _joint_ok(id,spot) else []

func choices(id: String, pony: Node3D) -> Dictionary:
	var spot := _spot(pony)
	if spot==null or not _joint_ok(id,spot) or (not _shared.is_empty() and not _shared.has(id)): return {}
	return {"verbs":["leave_wheel" if service.agreed(id,"wheel") else "join_wheel"],"stamp":spot.get_instance_id(),"distance":spot.global_position.distance_to(pony.global_position)}

func choose(id: String, verb: String) -> bool:
	if verb=="leave_wheel":
		service.end_scope(id,"wheel")
		return true
	var spot := _spot(service.actor(id))
	if not _joint_ok(id,spot): return false
	if service.invite(id,"wheel"): service.hint.emit(id,"Use the wheel · We'll make one together")
	return true

func available(id: String, _pony: Node3D, _personal: bool) -> Dictionary:
	if _shared.has(id): return {"swap":{}}
	var data := tools()
	data.erase("swap")
	return data

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	if _shared.has(id): return "You are working together. You can ask to swap roles."
	var spot := _spot(pony)
	if spot==null or spot.has_meta("companion_wheel"): return ""
	var note := "Pottery wheel nearby. find_wheel and approach. spin, shape and fire to make your own vase. The wheel supplies clay."
	var draft := _draft(id)
	if not draft.is_empty(): note+=" Your wet clay is still here."
	return note

func attached(card: Control) -> void:
	for id: String in service.members:
		if not service.agreed(id,"wheel") or not _joint_ok(id,card.spot) or not _shared.is_empty(): continue
		var owner: String = "wheel_%s"%TX.key()
		var pony: Node3D = service.actor(id)
		service.company.release(id,pony,"working")
		if not FIX.take(pony,card.spot,owner): continue
		var draft := _new(id,true)
		var goal: Array = CODE.SAMPLES[absi(hash(id+draft.stamp))%CODE.SAMPLES.size()].duplicate()
		var personal := _draft(id)
		if not personal.is_empty(): goal = personal.values.duplicate()
		_shared[id] = {"card":weakref(card),"actor":weakref(pony),"owner":owner,"goal":goal}
		card.partner_id = id
		card.partner_name = NAMES.display_name(id,id.capitalize())
		card.clay = draft.stamp
		card.values = draft.values.duplicate()
		card._preview()
		card.status="Turn the wheel to help."
		service.trace(id,"wheel","together")
		return

func keep_draft(card: Control) -> void:
	if not _shared.has(card.partner_id) or _shared[card.partner_id].card.get_ref()!=card: return
	var draft := _draft("player+"+str(card.partner_id))
	if draft.get("stamp")!=card.clay: return
	draft.values = card.values.duplicate()
	draft.shaped = true

func shape_together(card: Control, delta: float) -> void:
	var data: Dictionary = _shared.get(card.partner_id,{})
	if data.is_empty() or data.card.get_ref()!=card: return
	var next: Array = data.goal
	for i in 5: card.values[i] = move_toward(card.values[i],next[i],delta*.21)
	card.values[5] = next[5]
	card.changed_since = true
	card.status = "Shaping · Swap roles to take over"
	card._preview()
	keep_draft(card)

func _finish(id: String, close: bool) -> void:
	var data: Dictionary = _shared.get(id,{})
	if data.is_empty(): return
	_shared.erase(id)
	FIX.release(data.actor.get_ref(),data.owner)
	var card: Control = data.card.get_ref()
	if card!=null:
		card.partner_id = ""
		card.partner_name = ""
		if close: card.dismiss.emit()

func fire_together(card: Control, item: String) -> String:
	var id: String = card.partner_id
	var data: Dictionary = _shared.get(id,{})
	if data.is_empty() or data.card.get_ref()!=card or not _joint_ok(id,card.spot): return "permission_revoked"
	var error := _fire(id,card.clay,item,true)
	if error.is_empty():
		_finish(id,false)
		service.end_scope(id,"wheel")
		service.trace(id,"fire","made_together")
	return error

func detached(card: Control) -> void:
	var id: String = card.partner_id
	if not _shared.has(id) or _shared[id].card.get_ref()!=card: return
	_finish(id,false)
	service.end_scope(id,"wheel")

func _begin(run: RefCounted, spot: Node3D, op: Dictionary) -> String:
	if not FIX.usable(run.actor,spot): return "out_of_reach"
	if _shared.has(run.id) or service.agreed(run.id,"wheel"): return "busy"
	if work.has(run.id): return "" if work[run.id].spot.get_ref()==spot else "busy"
	if spot.has_meta("companion_wheel") or is_instance_valid(game.get("inventory")) and game.inventory.has_node("WorkSurface") and game.inventory.get_node("WorkSurface").source==spot: return "busy"
	var room := spot.get_parent()
	var key: String = spot.get_meta("fixture_id")
	if not FIX.take(run.actor,spot,op.key): return "busy"
	spot.set_meta("companion_wheel",op.key)
	room.set_meta("company_wheel",op.key)
	var draft := _new(run.id,false)
	var row := {"owner":op.key,"spot":weakref(spot),"actor":weakref(run.actor),"angle":0.,"parts":room.parts[key],"speed":0.}
	work[run.id] = row
	for part: Dictionary in row.parts:
		if part.get("action")!="vase": continue
		part.node.hide()
		var model := POT.new()
		spot.add_child(model)
		model.transform = part.rest
		model.apply(draft.values)
		row.model = weakref(model)
	return ""

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	var spot := _spot(run.actor)
	if spot==null: return fail("no_wheel")
	if op.tool=="find_wheel":
		var front := FIX.stance(run.actor,spot)
		if not front.is_finite(): return fail("unreachable")
		return ok(run.view.issue("wheel",spot,{"front":front}))
	if op.tool=="swap":
		if not _shared.has(id): return fail("permission_revoked")
		var card: Control = _shared[id].card.get_ref()
		if card==null: return fail("target_changed")
		card.status = "Swap roles when you're ready."
		card.queue_redraw()
		return ok(null,"suggested")
	var error := _begin(run,spot,op)
	if not error.is_empty(): return fail(error)
	var row: Dictionary = work[id]
	var draft := _draft(id)
	match op.tool:
		"spin":
			draft.spin = op.args.get("pace","steady")
			row.speed = PACE[draft.spin]
			return ok(null,"turning")
		"shape","adjust_clay":
			if row.speed<=0.: return fail("not_turning")
			op.from = draft.values.duplicate()
			op.to = draft.values.duplicate()
			if op.tool=="shape":
				op.to = CODE.SAMPLES[SHAPES.find(op.args.form)].duplicate()
				if op.args.has("finish"): op.to[5] = GROUND.find(op.args.finish)
			else: op.to[service.schema.adjust_clay.part.find(op.args.part)] = op.args.amount
			op.seconds = 4.1/row.speed
			return pending()
		"fire":
			if not draft.get("shaped",false): return fail("no_clay")
			op.item = CODE.fresh(draft.values)
			op.stamp = draft.stamp
			op.ready = service.now+1.5
			return pending()
	return fail("unavailable")

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	var row: Dictionary = work.get(run.id,{})
	if row.is_empty() or not FIX.usable(run.actor,row.spot.get_ref()): return fail("out_of_reach")
	if op.tool=="fire":
		if service.now<op.ready: return pending()
		var result := _fire(run.id,op.stamp,op.item,false)
		if result=="busy": return pending()
		if result.is_empty():
			service.library.remember(run.id,"last_made",TX.instance(op.item))
			_stop(run.id)
			return ok(null,"fired")
		return fail(result)
	var ratio := clampf((service.now-op.started)/op.seconds,0.,1.)
	var draft := _draft(run.id)
	if draft.is_empty(): return fail("target_changed")
	for i in 5: draft.values[i] = lerpf(op.from[i],op.to[i],ratio)
	draft.values[5] = op.to[5]
	if row.has("model"):
		var model: Node3D = row.model.get_ref()
		if model!=null: model.apply(draft.values)
	if ratio<1.: return pending()
	draft.shaped=true
	return ok(null,"shaped")

func _stop(id: String) -> void:
	var row: Dictionary = work.get(id,{})
	if row.is_empty(): return
	work.erase(id)
	if row.has("model"):
		var model: Node3D = row.model.get_ref()
		if model!=null: model.queue_free()
	var spot: Node3D = row.spot.get_ref()
	if spot!=null and spot.get_meta("companion_wheel","")==row.owner:
		for part: Dictionary in row.parts:
			if not is_instance_valid(part.node): continue
			if part.get("action")=="turn": part.node.transform = part.rest
			if part.get("action")=="vase": part.node.show()
		spot.remove_meta("companion_wheel")
		if spot.get_parent().get_meta("company_wheel","")==row.owner: spot.get_parent().remove_meta("company_wheel")
	FIX.release(row.actor.get_ref(),row.owner)

func tick(now: float) -> void:
	var dt := clampf(now-_last,0.,.35)
	_last=now
	for id in work.keys():
		var row: Dictionary = work[id]
		var pony: Node3D = row.actor.get_ref()
		var spot: Node3D = row.spot.get_ref()
		if not FIX.usable(pony,spot) or not FIX.face(pony,spot,row.owner):
			_stop(id)
			continue
		row.angle = wrapf(row.angle+dt*row.speed,-PI,PI)
		for part: Dictionary in row.parts:
			if part.get("action")=="turn" and is_instance_valid(part.node): part.node.transform = Transform3D(Basis(Vector3.UP,row.angle)*part.rest.basis,part.rest.origin)
		if row.has("model") and row.model.get_ref()!=null: row.model.get_ref().rotation.y = row.angle
	for id in _shared.keys():
		var card: Control = _shared[id].card.get_ref()
		var pony: Node3D = _shared[id].actor.get_ref()
		if card==null or not service.agreed(id,"wheel") or not _joint_ok(id,card.spot) or service.interrupted(id,pony) or not FIX.face(pony,card.spot,_shared[id].owner):
			_finish(id,true)
			service.end_scope(id,"wheel")

func control_tokens(id:String)->Dictionary:
	return {"swap":_shared[id].owner} if _shared.has(id) else {}


func occupied(id: String) -> bool: return work.has(id) or _shared.has(id)
func settled(run: RefCounted, _result: String) -> void: _stop(run.id)
func release(id: String, _pony: Node3D, reason: String) -> void:
	_stop(id)
	if reason!="superseded": _finish(id,true)
func end_activity(id: String, scope: String) -> void:
	if scope=="wheel": _finish(id,true)
func restore(_raw: Dictionary) -> void:
	for id in work.keys(): _stop(id)
	for id in _shared.keys(): _finish(id,true)
