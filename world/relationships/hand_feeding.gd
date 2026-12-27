extends Node
## Feeding a pony from the hand (dev 2026-09-29: "feeding mares food like oats from hand"). Hold
## any food at a pony’s mouth and confirm on the named offer. If she welcomes it she takes it, a crunch, a happy
## fluster, and she remembers that Anon fed her (a gift in her bond with him, a world event). A
## pony who is cross with him, or asked for space, turns her head away instead.
## Drinks and meals work too; a container (the oat pouch) stays in the hand, empty.
## Any giftable item works the same way (P2a, docs/MECHANICS_ARCHITECTURE_2026_11_01.md 4.1): a tea
## set, a book, a painting. She takes it, keeps it as her belonging (shown in her home) and the
## gifts module (world/mechanics/gifts/gifts.gd) scores it by her taste and tells her model.
const SFX := preload("res://world/audio/interaction_sounds.gd")
const FOLEY := preload("res://world/audio/props_catalogue.gd")
const FOOD := preload("res://world/food/food_interaction.gd")
const CATALOG := preload("res://world/food/food_catalog.gd")
const PLAYER_FORM := preload("res://world/life/player_form.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")
# Same group lookup as Mechanics.of, without importing the full job and
# wagon implementation merely to locate an existing service at run time.
const MEMORY := preload("res://world/mechanics/gifts/gift_memory.gd")
const POT := preload("res://world/pottery/vase_code.gd")
## Helping a pony, or being helped, into and out of clothes.
const DRESSING := preload("res://world/customization/thread/dressing_help.gd")
const REACH := 0.2
const HOLD_SECONDS := 0.8
var game: Node
var dressing: Node
var _held_at: Dictionary = {}   # side -> recipient, object, item ID, elapsed time
var _notice_script: Script
var _notice: Control
var _active_hand := ""
var _refused: Dictionary = {}   # pony id -> time of last refusal
## VR: side -> the pony who did not take what that hand holds; it is offered to her again only after
## the hand has left her muzzle (a refusal is not repeated every HOLD_SECONDS).
var _turned_down: Dictionary = {}
var _tick := 0.0

func setup(host: Node, notice_script: Script = null) -> void:
	game = host
	_notice_script = notice_script
	if is_instance_valid(game.get("inventory")): game.inventory.set_meta("hand_offers",self)
	add_to_group("hand_feeding")
	add_to_group("interaction_hint_sources")
	dressing=DRESSING.new()
	dressing.name="DressingHelp"
	add_child(dressing)
	dressing.setup(host,self)

## Desktop: holding food or a gift and looking at a pony's face within arm's reach. Kept tight
## so eating across a table from her (click) still eats instead of feeding her.
func desktop_target() -> Node3D:
	var inventory: Node = game.inventory
	if not inventory._desktop or not inventory.held.has("desktop") or _busy(inventory): return null
	var item: Variant = inventory.held.desktop
	if not is_instance_valid(item) or not _offerable(str(item.get_meta("item_id", ""))) or _reading(item): return null
	var camera: Camera3D = inventory.camera
	if not is_instance_valid(camera) or not camera.current: return null
	var best: Node3D = null
	var best_gap := .36
	for pony: Variant in game.mares:
		if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree() or bool(pony.get("sleeping")): continue
		var affection: Node = (pony as Node).get_node_or_null("Affection")
		if affection == null: continue
		var mouth: Vector3 = affection.mouth_point()
		var to := mouth - camera.global_position
		if to.length_squared()>1.85*1.85 or to.length_squared()<.01: continue
		var off := (to - (-camera.global_basis.z) * to.dot(-camera.global_basis.z)).length()
		var score := off + .044*to.length()
		if score >= best_gap or to.dot(-camera.global_basis.z) <= 0.0: continue
		if not _clear(pony,camera.global_position,mouth):continue
		best = pony; best_gap = score
	return best

## Anything giftable (world/inventory/item_tags.gd): food, wear, home goods, books, paintings.
func _offerable(id: String) -> bool:
	return ITEM_CATALOG.has_tag(id, "giftable")

## A book or letter open in the hand is being read, not offered.
static func _reading(item: Node) -> bool:
	for child: Node in item.get_children():
		if child.get("opened") == true: return true
	return false

## Food she eats (consumed or emptied), not a thing she keeps.
static func _food(id: String) -> bool:
	return CATALOG.has(id) and CATALOG.can_consume(id)

## Desktop click while looking at her: offer what is in hand (briefcase_inventory.gd).
func desktop_offer() -> bool:
	var pony := desktop_target()
	if pony == null: return false
	var item: RigidBody3D = game.inventory.held.desktop
	_offer("desktop", item, pony, str(item.get_meta("item_id", "")))
	return true

func _busy(inventory: Node) -> bool:
	var body: Variant=inventory.get("player_body")
	if get_tree().paused or game.get("title_active")==true or game.get("player_sleeping")==true: return true
	for row in [["case","visible"],["inspector","active"],["customizer","opened"]]:
		var panel: Variant = inventory.get(row[0])
		if is_instance_valid(panel) and panel.get(row[1])==true: return true
	if is_instance_valid(body) and body.has_meta("vr_action_wheel_open"): return true
	return inventory.get("_quick_open")==true or inventory.get("hud_hidden")==true \
		or (is_instance_valid(body) and body.get("controls_locked")==true)

func _recipient(pony: Node) -> String:
	var id:=str(pony.get_meta("relationship_id",""))
	var identity:Variant=pony.get("identity")
	return str(identity.get("id")) if id=="" and is_instance_valid(identity) else id

func _name_of(pony: Node) -> String:
	var identity:Variant=pony.get("identity")
	if is_instance_valid(identity) and not str(identity.get("display_name")).strip_edges().is_empty():
		return str(identity.get("display_name"))
	var who:=_recipient(pony)
	return who.replace("_"," ").capitalize() if who!="" else "This pony"

func _message(title:String, detail:String, kind:String, side:="", progress:=-1.) -> bool:
	if _notice_script==null or not is_instance_valid(game) or not is_instance_valid(game.get("inventory")):return false
	var camera:=game.inventory.get("camera") as Camera3D
	if not is_instance_valid(camera) or not camera.is_inside_tree() or not camera.current:return false
	if _notice==null:
		_notice=_notice_script.new()
		_notice.attach(self,camera,not game.inventory._desktop)
	_notice.present(title,detail,kind,side,progress)
	_notice.tick(0.,game.inventory.held)
	return true

func incoming(pony:Node3D, id:String, where:String) -> bool:
	if not is_instance_valid(pony):return false
	return _message("From "+_name_of(pony),MEMORY.label(id)+(" · In hand" if where=="hand" else " · In your briefcase"),"gift")

func _verb(pony:Node, who:String, id:String) -> String:
	# Previews must never consume a deal or cancel a purchase offer.
	var hub:=_mechanics()
	if hub!=null:
		var gifts:Variant=hub.get("gifts")
		if is_instance_valid(gifts) and gifts.has_method("is_sale") and gifts.is_sale(pony,who,id):return "Serve"
		var market:Variant=hub.get("market")
		if is_instance_valid(market) and market.has_method("buy_offer_for") and not market.buy_offer_for(who,id).is_empty():return "Sell to"
	return "Feed" if _food(id) else "Give to"

func _familiar(who:String, id:String) -> String:
	var context:Node=game.get("world_context")
	var state:Variant=context.get("state") if is_instance_valid(context) else null
	if not state is Dictionary:return ""
	return MEMORY.known(MEMORY.recent(state.get("gift_log"),who),id)

func interaction_hint() -> Dictionary:
	var pony:=desktop_target()
	if pony==null:return {}
	var id:=str(game.inventory.held.desktop.get_meta("item_id",""))
	var who:=_recipient(pony)
	var action:=_verb(pony,who,id)
	var text:=action+" "+_name_of(pony)
	if action in ["Feed","Give to"]:
		var detail:=_familiar(who,id)
		if detail!="" and (detail.length()+text.length())<43:text+="  ·  "+detail
	text+=dressing.garment_hint(pony)
	return {"target":pony,"text":"Click · "+text,"point":pony.get_node("Affection").mouth_point(),"outline":null}

func _cancel(side:String) -> void:
	var row:Dictionary=_held_at.get(side,{})
	_held_at.erase(side)
	if _active_hand==side:
		_active_hand=""
		if _notice!=null:_notice.stop(true)
	if is_instance_valid(row.get("pony")) and row.pony.has_method("set_action_gaze"):
		row.pony.set_action_gaze(null)

func _physics_process(delta: float) -> void:
	if game==null or not is_instance_valid(game.get("inventory")):return
	var inventory: Node=game.inventory
	if _notice!=null and _notice.visible:_notice.tick(delta,inventory.held)
	# A desktop offer is always an explicit click. Never accrue time on a gaze.
	if inventory._desktop or (inventory.held.is_empty() and _held_at.is_empty() and _turned_down.is_empty()):return
	_tick+=delta
	if _tick<.075:return
	var dt:=minf(.12,_tick)
	_tick=0.
	var busy:=_busy(inventory)
	for side:String in ["left","right"]:
		var held:Variant=inventory.held.get(side)
		var item:RigidBody3D=held as RigidBody3D if is_instance_valid(held) else null
		var id:=str(item.get_meta("item_id","")) if is_instance_valid(item) else ""
		if busy or not is_instance_valid(item) or not _offerable(id) or _reading(item):
			_cancel(side)
			_turned_down.erase(side)
			continue
		var pony:=_pony_at(item.global_position)
		if pony==null:
			_cancel(side)
			_turned_down.erase(side)
			continue
		var turn:=[pony.get_instance_id(),item.get_instance_id(),id]
		if _turned_down.get(side,[])==turn:continue
		_turned_down.erase(side)
		# One deliberate offer at a time. A second item cannot finish with the first.
		if _active_hand!="" and _active_hand!=side:
			_turned_down[side]=turn
			continue
		var row:Dictionary=_held_at.get(side,{})
		if row.get("key",[])!=turn:
			_cancel(side)
			_active_hand=side
			var who:=_recipient(pony)
			var verb:=_verb(pony,who,id)
			var description:=MEMORY.label(id)
			if verb in ["Give to","Feed"]:
				var familiar:=_familiar(who,id)
				if not familiar.is_empty() and description.length()+familiar.length()<25:
					description+=" · "+familiar
			row={"pony":pony,"key":turn,"seconds":0.,"title":verb+" "+_name_of(pony),"item":description}
			_held_at[side]=row
			if pony.has_method("set_action_gaze"):pony.set_action_gaze(item)
		else:
			row.seconds+=dt
		var progress := minf(1.,float(row.seconds)/HOLD_SECONDS)
		var next := " · Pull back to cancel" if progress<1. else " · Squeeze trigger"
		row.shown = _message(row.title,row.item+next,"gift",side,progress)
		row.ready = progress>=1.

## Called by the held-item input owner before a book, outfit, food or tool
## can also use the same trigger. A held or reconnected trigger never arms.
func handoff_input(side: String, item: RigidBody3D, sample: Dictionary, edge: bool) -> bool:
	var row: Dictionary = _held_at.get(side,{})
	if row.is_empty(): return false
	var pose: Transform3D = sample.get("pose",Transform3D.IDENTITY)
	if not sample.get("active",false) or not pose.is_finite() or _busy(game.inventory) or not is_instance_valid(item) or game.inventory.held.get(side)!=item or _reading(item):
		_cancel(side)
		return false
	var id := str(item.get_meta("item_id",""))
	var pony: Node3D = row.pony if is_instance_valid(row.pony) else null
	if pony==null or row.key!=[pony.get_instance_id(),item.get_instance_id(),id] or _pony_at(item.global_position)!=pony:
		_cancel(side)
		return false
	var down := float(sample.get("trigger",0.))
	if down<=.3:
		row.armed = row.get("ready",false) and row.get("shown",false)
		return false
	if down<=.65: return false
	var ready: bool = edge and row.get("armed",false) and row.get("shown",false) and is_instance_valid(_notice) and _notice.visible
	row.armed = false
	if not ready: return true
	_cancel(side)
	_turned_down[side] = row.key
	_offer(side,item,pony,id)
	return true

func _pony_at(point: Vector3) -> Node3D:
	if not point.is_finite():return null
	var best:Node3D
	var radius2:=pow(REACH*1.5,2)
	for pony:Variant in game.mares:
		if not is_instance_valid(pony) or not pony.is_inside_tree() or not pony.is_visible_in_tree() or bool(pony.get("sleeping")):continue
		if pony.global_position.distance_squared_to(point)>6.25:continue
		var affection:Node=pony.get_node_or_null("Affection")
		if affection==null or not affection.has_method("mouth_point"):continue
		var mouth:Vector3=affection.mouth_point()
		var gap:=mouth.distance_squared_to(point)
		if not mouth.is_finite() or gap>=radius2:continue
		if not _clear(pony,point,mouth):continue
		# An XR controller can pass through the wall even when the player cannot.
		var eye:=game.inventory.get("camera") as Camera3D
		if is_instance_valid(eye) and eye.current and not _clear(pony,eye.global_position,mouth):continue
		best=pony
		radius2=gap
	return best

func _clear(pony:Node3D, start:Vector3, mouth:Vector3) -> bool:
	if start.distance_squared_to(mouth)<.00001:return true
	var excluded:Array[RID]=[]
	for hand:Variant in game.inventory.held.values():
		if is_instance_valid(hand) and hand is CollisionObject3D:excluded.append(hand.get_rid())
	var player:Variant=game.inventory.get("player_body")
	if player is CollisionObject3D:excluded.append(player.get_rid())
	if pony is CollisionObject3D:excluded.append(pony.get_rid())
	var ray:=PhysicsRayQueryParameters3D.create(start,mouth,1,excluded)
	return pony.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _offer(side: String, item: RigidBody3D, pony: Node3D, id: String) -> void:
	# Re-check the physical loan before any irreversible sale, wear or food action.
	var bag:Node=game.inventory
	if not is_instance_valid(item) or bag.held.get(side)!=item or not _offerable(id):return
	var loan:Dictionary=bag.inventory.loans.get(str(item.get_meta("token","")),{})
	if loan.is_empty() or ITEM_CATALOG.canonical(loan.id)!=ITEM_CATALOG.canonical(id):return
	if is_instance_valid(game.get("world_context")) and game.world_context.get("_read_only")==true:
		_message("Gift stayed with you","This world is read only.","info")
		return
	if bag.get("_eat_time") is Dictionary:bag._eat_time.erase(side)
	if id.begins_with("wear:"):
		_give_wear(side, item, pony, id); return
	if not _food(id):
		_give_item(side, item, pony, id); return
	var pony_id := _recipient(pony)
	var bonds: Node = game.world_context.get("player_bonds") if game.world_context != null else null
	if not _willing(pony, pony_id): return
	var sale := _sale(pony_id, id, pony)
	if sale < 0:
		_message("Offer ended","You still have "+MEMORY.label(id)+".","info")
		return
	var inventory: Node = game.inventory
	var token := str(item.get_meta("token", ""))
	var store: RefCounted = inventory.inventory
	if not store.loans.has(token): return
	var empty :=CATALOG.empty_id(id) if CATALOG.has(id) else ""
	if empty.is_empty():
		if not store.consume(token): return
		inventory.held.erase(side); inventory.loose.erase(token); inventory._track.erase(side); inventory._claim(side, false)
		item.queue_free(); inventory._refresh_holding()
	else:
		# A modded prop without a replaceable vessel cannot safely be emptied.
		var visual:Node3D=item.get_meta("food_visual") as Node3D if item.has_meta("food_visual") else null
		if not is_instance_valid(visual) or not visual.has_method("show_empty") or not visual.has_method("configure_body") \
				or item.get_child_count()==0 or not item.get_child(0) is CollisionShape3D:
			_message("Kept in hand","This container can’t be emptied.","info")
			return
		if not store.replace_held(token, empty): return
		item.set_meta("item_id", empty)
		visual.food_id = empty; visual.show_empty()
		FOOD.configure(item, visual, item.get_child(0) as CollisionShape3D)
		inventory._refresh_holding()
	SFX.play_event(pony, FOLEY.food_cue_for_item(id), {"intensity": .7}, pony.get_node("Affection").mouth_point())
	inventory._haptic(side)
	var expressions: Variant = pony.get("expressions")
	if expressions != null and expressions.has_method("fluster"): expressions.fluster(0.8)
	# Spike chomps it (his mouth opens for the bite).
	if pony.has_method("mouth_hold"): pony.mouth_hold(0.4, 0.8)
	if pony.has_method("set_action_gaze"): pony.set_action_gaze(game._find_camera(game.player))
	var name: String = str(CATALOG.definition(id).get("name", id)) if CATALOG.has(id) else id
	if bonds != null and pony_id != "" and sale == 0:
		bonds.experience(pony_id, "gift", "fed_%d" % Time.get_ticks_usec())
		# AnonPony has no hand to feed from (world/life/player_form.gd).
		var memory := "Anon offered you %s." if PLAYER_FORM.is_pony(PLAYER_FORM.active(get_tree())) else "Anon fed you %s from his hand."
		game.world_context.record("gift", memory % name.to_lower(), [pony_id, "player"], [pony_id, "player"])
	_after_gift(pony, pony_id, id, "feed", sale)
	print("[feeding] %s ate %s from Anon's hand" % [pony_id, id])

## A pony who is cross with Anon (her own AI mood) or asked for space turns away, fillies too.
## True when she takes it. No bonds (fixtures) means she is willing.
func _willing(pony: Node3D, pony_id: String) -> bool:
	var bonds: Node = game.world_context.get("player_bonds") if game.world_context != null else null
	if bonds == null or pony_id.is_empty(): return true
	var record: Dictionary = bonds.record_for(pony_id)
	var cooldowns: Variant = record.get("cooldowns", {})
	var boundary: float = float((cooldowns as Dictionary).get("boundary", 0.0)) if cooldowns is Dictionary else 0.0
	if bonds.anger(pony_id) < 35.0 and bonds.now() >= boundary: return true
	_refused[pony_id] = Time.get_ticks_msec()
	_message(_name_of(pony)+" needs space","You kept your item. Try again later.","info")
	if pony.has_method("set_action_gaze"): pony.set_action_gaze(null)
	print("[feeding] %s turns away" % pony_id)
	return false

## Any other giftable thing (a tea set, a book, a painting): she takes it from his hand, it is
## hers from then on (her belongings, shown in her home) and she remembers who gave it.
func _give_item(side: String, item: RigidBody3D, pony: Node3D, id: String) -> void:
	var pony_id := _recipient(pony)
	if not _willing(pony, pony_id): return
	var sale := _sale(pony_id, id, pony)
	if sale < 0:
		_message("Offer ended","You still have "+MEMORY.label(id)+".","info")
		return
	var inventory: Node = game.inventory
	var token := str(item.get_meta("token", ""))
	var store: RefCounted = inventory.inventory
	var mech := _mechanics()
	if mech!=null and is_instance_valid(mech.get("belongings")) and mech.belongings.has_method("can_add") and not mech.belongings.can_add(pony_id):
		_message("No room with "+_name_of(pony),"You kept "+MEMORY.label(id)+".","info")
		return
	var receipt := ""
	var service: Node = game.get("companions")
	if ITEM_CATALOG.SEWN.valid(id):
		if not is_instance_valid(service) or sale!=0:
			_message("You kept the garment","Try again when the handoff is clear.","info")
			return
		receipt=service.transfers.key()
		var issue:String=service.transfers.give_piece(pony_id,side,item,receipt)
		if not issue.is_empty():
			_message("You kept the garment",issue.replace("_"," ").capitalize()+".","info")
			return
	elif POT.valid(id):
		if not is_instance_valid(service) or not service.adapters.has("keepsakes") or sale!=0:
			_message("You kept the vase","Can't transfer this piece right now.","info")
			return
		receipt = service.transfers.key()
		var problem: String = service.adapters.keepsakes.inventory.transfer(pony_id,side,item,true,receipt)
		if not problem.is_empty():
			_message("You kept the vase",problem.replace("_"," ").capitalize()+".","info")
			return
	elif not store.loans.has(token) or not store.consume(token): return
	inventory.held.erase(side); inventory.loose.erase(token); inventory._track.erase(side); inventory._claim(side, false)
	inventory._refresh_holding(); inventory._haptic(side)
	# The visible "she takes it": the thing glides to her mouth, then is gone.
	item.freeze = true; item.collision_layer = 0; item.collision_mask = 0
	var affection: Node = pony.get_node_or_null("Affection")
	if affection != null and affection.has_method("mouth_point") and item.is_inside_tree():
		var tween := item.create_tween().set_parallel(true)
		tween.tween_property(item, "global_position", affection.mouth_point(), .3).set_trans(Tween.TRANS_SINE)
		# Keep a large present out of the recipient's face as the item changes hands.
		for child:Node in item.get_children():
			if child is Node3D and not child is CollisionShape3D:
				tween.tween_property(child,"scale",child.scale*.14,.21).set_delay(.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.chain()
		tween.tween_callback(item.queue_free)
	else:
		item.queue_free()
	var expressions: Variant = pony.get("expressions")
	if expressions != null and expressions.has_method("fluster"): expressions.fluster(1.0)
	if pony.has_method("set_action_gaze"): pony.set_action_gaze(game._find_camera(game.player) if game.has_method("_find_camera") else null)
	if receipt.is_empty():
		if mech != null and mech.get("belongings") != null: mech.belongings.add(pony_id, id, "player")
	else:
		service.transfers.records.get("gift_reactions",{}).erase(receipt)
	_received_item(pony,pony_id,id,sale,receipt)
	print("[gift] %s took %s from Anon" % [pony_id, id])

## A crash after the world checkpoint but before presentation leaves a
## single pending receipt. Recover its facts silently, without another gift.
func _received_item(pony: Node3D, pony_id: String, id: String, sale: int, receipt: String, recovered := false) -> void:
	var mech := _mechanics()
	var name := str(ITEM_CATALOG.definition(id).get("name", "a gift"))
	var bonds: Node = game.world_context.get("player_bonds") if game.world_context != null else null
	var like: int = int(mech.gifts.liking(pony_id, id)) if mech != null and mech.get("gifts") != null else 0
	var event := "gift_"+receipt if not receipt.is_empty() else ""
	if bonds != null and like >= 0 and sale == 0: bonds.experience(pony_id,"gift","gift_%d"%Time.get_ticks_usec() if event.is_empty() else event)
	if sale == 0: game.world_context.record("gift", "Anon gave you %s." % (mech.gifts.phrase(id) if mech != null and mech.get("gifts") != null else name.to_lower()), [pony_id, "player"], [pony_id, "player"],event)
	if not recovered: _after_gift(pony, pony_id, id, "gift", sale)
	elif mech!=null and is_instance_valid(mech.get("gifts")): mech.gifts.received(pony,pony_id,id,"gift",true)

func _mechanics() -> Node:
	return get_tree().get_first_node_in_group(&"mechanics") if is_inside_tree() else null

## Her live [buy] offer for this item (market.gd buy_ready, P7): 1 a sale (she pays in
## gifts.received; no gift bond or gift memory), -1 she can no longer pay (she does not take it),
## 0 a plain gift. Serving a job customer her order (gifts.is_sale, the cider stand) is a sale too.
func _sale(pony_id: String, id: String, pony: Node = null) -> int:
	var mech := _mechanics()
	var gifts: Variant = mech.get("gifts") if mech != null else null
	if pony != null and gifts is Node and (gifts as Node).has_method("is_sale") and bool((gifts as Node).call("is_sale", pony, pony_id, id)): return 1
	var market: Variant = mech.get("market") if mech != null else null
	if not market is Node or not (market as Node).has_method("buy_ready"): return 0
	return int((market as Node).call("buy_ready", pony_id, id))

## After every successful gift (food, wear, anything else): the gifts module scores it by her
## taste, adds the "gave" fact, tells her model and lets her gaze go. Nothing without the hub.
func _after_gift(pony:Node3D, pony_id:String, id:String, ref:String, sale:int) -> void:
	var hub:=_mechanics()
	var feedback:=""
	if hub!=null and hub.get("gifts")!=null:
		hub.gifts.received(pony,pony_id,id,ref)
		if sale!=0:return # The till or job already owns the receipt.
		feedback=_familiar(pony_id,id)
	if sale!=0:return
	var recipient:=_name_of(pony)
	var heading:="Gift for "+recipient
	if ref=="feed":heading="Shared with "+recipient
	elif ref=="wear":heading=recipient+" put it on"
	var words:=MEMORY.label(id)
	if feedback!="":words+="  ·  "+feedback
	_message(heading,words,"check")

func _give_wear(side: String, item: RigidBody3D, pony: Node3D, id: String) -> void:
	var wardrobe: Node = get_tree().get_first_node_in_group("pony_wardrobe")
	var identity: Resource = pony.get("identity")
	if wardrobe == null or identity == null:
		_message("Can’t wear this","You kept "+MEMORY.label(id)+".","info")
		return
	var pony_id := str(identity.id)
	if not _willing(pony, pony_id): return
	var sale := _sale(pony_id, id, pony)
	if sale < 0:
		_message("Offer ended","You still have "+MEMORY.label(id)+".","info")
		return
	var inventory: Node = game.inventory
	var token := str(item.get_meta("token", ""))
	if not inventory.inventory.loans.has(token): return
	if not wardrobe.can_give(pony_id, id, pony):
		_decline_wear(pony, pony_id, id, wardrobe); return
	if not inventory.inventory.consume(token): return
	wardrobe.give(pony_id, id, pony)
	inventory.held.erase(side); inventory.loose.erase(token); inventory._track.erase(side); inventory._claim(side, false)
	item.queue_free(); inventory._refresh_holding(); inventory._haptic(side)
	wardrobe.dress(pony, pony_id, wardrobe._season())
	var expressions: Variant = pony.get("expressions")
	if expressions != null and expressions.has_method("fluster"): expressions.fluster(1.2)
	var name: String = str(preload("res://world/shop/shop_items.gd").definition(id).get("name", "gift")).to_lower()
	var mech := _mechanics()
	var what: String = str(mech.gifts.phrase(id)) if mech != null and mech.get("gifts") != null else "a " + name
	var bonds: Node = game.world_context.get("player_bonds")
	if bonds != null and sale == 0: bonds.experience(pony_id, "gift", "wear_%d" % Time.get_ticks_usec())
	if sale == 0: game.world_context.record("gift", "Anon gave you %s, and you are wearing it." % what, [pony_id, "player"], [pony_id, "player"])
	_after_gift(pony, pony_id, id, "wear", sale)
	print("[gift] %s now wears %s" % [pony_id, id])

## She cannot take this piece (pony_wardrobe.gd refusal(): the cup scarf is Anon's own, no fit for her
## body, she has it already...). It stays in his hand; she looks at it, the wrist line says why and
## her model hears it so she answers in character (gifts.gd declined()).
func _decline_wear(pony: Node3D, pony_id: String, id: String, wardrobe: Node) -> void:
	var reason := str(wardrobe.call("refusal", pony_id, id, pony)) if wardrobe.has_method("refusal") else ""
	# Read through the instance: a mod's subclass of the wardrobe still finds the base constant.
	var table: Variant = wardrobe.get("REFUSALS")
	var words: Variant = (table as Dictionary).get(reason) if table is Dictionary else null
	var her: String = str((words as Array)[0]) if words is Array else "it is not something you can wear."
	var why: String = str((words as Array)[1]) if words is Array else "she cannot wear it"
	var identity: Resource = pony.get("identity")
	var name := str(identity.get("display_name")) if identity != null and not str(identity.get("display_name")).is_empty() else pony_id.replace("_", " ").capitalize()
	var label := str(preload("res://world/shop/shop_items.gd").definition(id).get("name", "that")).to_lower()
	_message(name+" can’t wear this",why.left(1).to_upper()+why.substr(1)+". You kept it.","info")
	var bar: Variant = game.inventory.get("hotbar") if is_instance_valid(game.get("inventory")) else null
	if bar is Node and (bar as Node).has_method("set_message"): (bar as Node).call("set_message", "%s can't wear the %s: %s." % [name, label, why])
	if pony.has_method("set_action_gaze"): pony.set_action_gaze(game._find_camera(game.player) if game.has_method("_find_camera") else null)
	var mech := _mechanics()
	if mech != null and mech.get("gifts") != null and (mech.gifts as Node).has_method("declined"): mech.gifts.declined(pony, pony_id, id, her)
	print("[gift] %s cannot wear %s (%s)" % [pony_id, id, reason if not reason.is_empty() else "refused"])
