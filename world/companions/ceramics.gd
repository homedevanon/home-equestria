extends RefCounted
## An instance ID stays fixed while the glaze, owner and holder may change.
## Drafts and carried presentations have no economy identity of their own.
const TX := preload("res://world/companions/transactions.gd")
const CODE := preload("res://world/pottery/vase_code.gd")
const VASE := preload("res://world/pottery/vase.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const HAND := preload("res://world/mechanics/hand_over.gd")
const CARE := preload("res://world/life/day/pony_snack.gd")
var service: Node
var carriers := {}

func _init(owner: Node) -> void: service = owner

static func record(records: Dictionary, item: String, maker: String) -> Dictionary:
	var art: Dictionary = records.get_or_add("ceramics",{})
	var serial := TX.instance(item)
	var info: Dictionary = art.get_or_add(serial,{"maker":maker,"owner":maker,"decorators":[]})
	info.item = item
	if not CODE.glaze(item).is_empty() and "player" not in info.decorators: info.decorators.append("player")
	return info

func custody(id: String) -> Dictionary:
	var row: Variant = service.transfers.records.get("custody",{}).get(id)
	if not row is Dictionary or not CODE.valid(str(row.get("item",""))) or row.get("owner")!="player" or row.get("holder")!=id: return {}
	return row

func held() -> Dictionary:
	var ui: Node = service.game.get("inventory")
	if ui==null or not ui.get("held") is Dictionary: return {}
	var selected := {}
	for side: String in ui.held:
		var body: Node = ui.held.get(side)
		if not is_instance_valid(body) or not body.is_inside_tree(): continue
		var item := str(body.get_meta("item_id",""))
		if not CODE.valid(item): continue
		var token := str(body.get_meta("token",""))
		if selected.size()>0: return {}
		if ui.inventory.loans.get(token,{}).get("id")==item:
			selected = {"side":side,"item":item,"token":token,"body":body}
	return selected

func transfer(id: String, side: String, body: Node3D, gift: bool, receipt: String) -> String:
	var ui: Node = service.game.get("inventory")
	if ui==null or not is_instance_valid(body) or ui.held.get(side)!=body or not body.is_inside_tree(): return "target_changed"
	if not service.willing(id): return "declined"
	if not gift:
		if not service.agreed(id,"loan"):return "permission_revoked"
		# The answer covers one attempt with this item. Even a failed
		# save cannot authorize a second handoff or a new item.
		service.end_scope(id,"loan")
	var token := str(body.get_meta("token",""))
	var item := str(body.get_meta("item_id",""))
	if not TX.valid_art(item): return "missing_glaze"
	var stage := func(records: Dictionary,state: Dictionary,bag: RefCounted) -> String:
		if bag.loans.get(token,{}).get("id")!=item or ui.held.get(side)!=body: return "target_changed"
		if TX.owned_count(state,bag,item,records)!=1: return "conflict"
		if not gift and records.get("custody",{}).has(id): return "busy"
		if not bag.consume(token): return "save_failed"
		var provenance := record(records,item,"player")
		if gift:
			var row := TX.add(state,id,item,"player",service.day())
			if row.is_empty(): return "no_space"
			row.managed_display = true
			provenance.owner = id
			provenance.giver = "player"
			provenance.gift = receipt
			records.get_or_add("gift_reactions",{})[receipt] = {"item":item,"owner":id}
		else:
			records.get_or_add("custody",{})[id] = {"holder":id,"owner":"player","item":item,"receipt":receipt}
		if TX.owned_count(state,bag,item,records)!=1: return "conflict"
		return ""
	var error: String = service.transfers.commit(receipt,"gift" if gift else "loan",stage)
	if not error.is_empty(): return error
	service.trace(id,"gift" if gift else "loan","transferred")
	if gift:
		service.library.remember(id,"last_gift",TX.instance(item))
	else:
		detach(ui,side,body,token)
		show(id,item)
	return ""

static func detach(ui: Node, side: String, body: Node3D, token: String) -> void:
	if ui.held.get(side)==body: ui.held.erase(side)
	ui.loose.erase(token)
	ui._track.erase(side)
	if ui.has_method("_claim"): ui._claim(side,false)
	if ui.has_method("_refresh_holding"): ui._refresh_holding()
	body.hide()
	body.queue_free()

func show(id: String, item: String) -> void:
	hide(id)
	var pony: Node3D = service.actor(id)
	if pony==null or not TX.valid_art(item): return
	var identity: Variant = pony.get("identity")
	var magic: bool = is_instance_valid(identity) and identity.has_method("has_horn") and identity.has_horn()
	if not magic and not pony.has_node("PonyCarry"):
		var rings := PackedVector2Array()
		var bounds := VASE.measure(CODE.shape(item),rings)
		var rim := 0.
		for point in rings:
			if point.y>=bounds.size.y-.013: rim=maxf(rim,point.x)
		var grip := Transform3D(Basis.IDENTITY,Vector3(0.,.012-bounds.size.y,-rim+.003))
		var carry := CARE.hold(pony,CATALOG.scene(item),grip,false)
		if carry!=null and is_instance_valid(carry._visual):
			carry._visual.apply(CODE.shape(item))
			carry._visual.reglaze(item)
			carriers[id] = {"ref":weakref(carry),"item":item}
			return
	if not magic: return
	var visual := VASE.new()
	visual.name = "KeptVase"
	visual.apply(CODE.shape(item))
	visual.reglaze(item)
	visual.position = Vector3(.38,.51,-.57)
	pony.add_child(visual)
	carriers[id] = {"ref":weakref(visual),"item":item}

func hide(id: String) -> void:
	if not carriers.has(id): return
	var body: Node3D = carriers[id].ref.get_ref()
	if body!=null:
		body.hide()
		body.queue_free()
	carriers.erase(id)

func give_back(id: String, item: String, receipt: String, returning: bool) -> Dictionary:
	if not TX.valid_art(item): return {"error":"missing_glaze"}
	var grant := {}
	var stage := func(records: Dictionary,state: Dictionary,bag: RefCounted) -> String:
		if TX.owned_count(state,bag,item,records)!=1: return "conflict"
		if returning:
			var old: Dictionary = records.get("custody",{}).get(id,{})
			if old.is_empty() or old.get("item")!=item or old.get("owner")!="player" or old.get("holder")!=id: return "target_changed"
			records.custody.erase(id)
		else:
			var rows := TX.rows(state,id)
			var index := rows.find_custom(func(row: Variant) -> bool: return row is Dictionary and row.get("id")==item)
			if index<0: return "missing_item"
			rows.remove_at(index)
		grant.slot = bag.grant(item,1)
		if grant.slot<0: return "no_space"
		var provenance := record(records,item,id)
		provenance.owner = "player"
		if not returning: provenance.giver = id
		if TX.owned_count(state,bag,item,records)!=1: return "conflict"
		return ""
	var error: String = service.transfers.commit(receipt,"return_loan" if returning else "received",stage)
	if not error.is_empty(): return {"error":error}
	hide(id)
	var where := HAND.take_granted(service.game.inventory,grant.slot) if service.controls.input_ready() else "briefcase"
	service.trace(id,"return" if returning else "give","transferred")
	return {"error":"","where":where}

func reclaim(id: String, receipt: String) -> String:
	var held_row := custody(id)
	if held_row.is_empty(): return "missing_item"
	var outcome := give_back(id,held_row.item,receipt,true)
	if outcome.error=="":
		service.end_scope(id,"loan")
		service.hint.emit(id,"Vase back in "+("hand" if outcome.where=="hand" else "your briefcase"))
	else: service.hint.emit(id,"Still holding it · "+("Case full" if outcome.error=="no_space" else "Couldn't return it"))
	return outcome.error
