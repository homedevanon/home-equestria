extends "res://world/companions/adapter.gd"
## A cook owns her supplies, a short claim on the actual hob and each
## serving until somebody accepts it. Passing through a kitchen earns nothing.
const FIX := preload("res://world/companions/fixtures.gd")
const STOCK := preload("res://world/companions/provisions.gd")
const TX := preload("res://world/companions/transactions.gd")
const COOK := preload("res://world/life/day/actions/cook_at_home.gd")
const RECIPES := preload("res://world/cooking/cooking_recipes.gd")
const PANTRY := preload("res://world/cooking/pantry.gd")
const INDEX := preload("res://world/cooking/cooking_index.gd")
const SOUND := preload("res://world/audio/interaction_sounds.gd")
const STATIONS := preload("res://world/mechanics/stations/stations.gd")
const ITEMS := preload("res://world/inventory/item_catalog.gd")
const FOOD := preload("res://world/food/food_interaction.gd")
const HAND := preload("res://world/mechanics/hand_over.gd")
const FIELDS:=preload("res://world/companions/expressions.gd")
const SERVING:=preload("res://world/companions/serving.gd")
const HANDOFF:=preload("res://world/companions/parcel_handoff.gd")
const VISIT:=preload("res://world/companions/counter_visit.gd")
const REQUEST:=preload("res://world/companions/shop_request.gd")
var _pantry_goods:=[]
var servings:={}
var _next_space:={}
var _plates := {}
var _effects := {}
var _dining := {}
var _courses := {}
var _next := 0.

func tools() -> Dictionary:
	var recipes := []
	var goods := ["cider"]
	for recipe in RECIPES.RECIPES:
		recipes.append(recipe.id)
		for item: String in recipe.inputs:
			var slug := item.trim_prefix("food:").replace("-","_")
			if slug not in goods: goods.append(slug)
	_pantry_goods=goods.duplicate()
	var products:=REQUEST.products()
	for slug:String in products:
		if slug not in goods:goods.append(slug)
	return {"check_pantry":{}, "pantry":{}, "find_stove":{},"buy":{"item":goods,"?amount":Vector2(1,8)},
		"give_item":{"item":products,"amount":Vector2(1,8),"to":["player"]},
		"capacity":{"recipe":recipes,"?mode":["stored","shared"]},"offer_portion":{"batch":"handle","guest":"handle","?group":"group"},
		"cook":{"recipe":recipes+["pinned"],"?servings":Vector2(1,8),"?group":"group","?mode":["stored","shared"]},"set_out":{"target":"handle"},
		"serve":{"recipe":recipes+["pinned"]},"eat":{"recipe":recipes+["pinned"]}}

func results()->Dictionary:return {"pantry":"pantry","cook":"handle","capacity":"number","buy":"bool","give_item":"bool"}


func snapshot(id:String)->Dictionary:
	var counts:={}
	var row:=_row(id)
	for name:String in FIELDS.SUPPLIES:
		var amount:Variant=row.stock.get(FIELDS.SUPPLIES[name],0)
		if not service.VM.number(amount,0.,STOCK.MAX) or amount!=floorf(amount):return {}
		counts[name]=int(amount)
	counts.space=maxi(0,8-row.dishes.size()-int(row.has("tasting")))
	return counts


func invitations(id: String, pony: Node3D) -> Array:
	var kinds := []
	var row := _row(id)
	if not row.dishes.is_empty() or (not STOCK.can_make(row).is_empty() and VIEW.near(pony,_stove(id,pony),12.)): kinds.append("meal")
	return kinds

# Preparing a batch and making it public are distinct permissions.
# A storage-only request narrows this turn's menu before validation,
# including every nested branch, routine and recovery. It grants nothing.
static func hold_serving(words:String)->bool:
	var text:=words.to_lower().replace("’","'")
	if RegEx.create_from_string(r"\b(?:don't|do not|never|without|not to) (?:serve|serving|offer|offering|set(?:ting)? (?:it |them |that |those )?out)\b").search(text)!=null:return true
	if RegEx.create_from_string(r"\b(?:serve|offer|set (?:\w+ ){0,3}out)\b").search(text)!=null:return false
	# Reserving what remains is meaningful without a date or time.
	if RegEx.create_from_string(r"\b(?:save|keep|reserve|store|pack|put aside) (?:the |any |all )?(?:remaining|leftovers?|rest|remainder|other (?:ones?|portions?|servings?|bowls?)|extras?)\b").search(text)!=null: return true
	if "for later" not in text:return false
	return RegEx.create_from_string(r"\b(?:save|keep|leave|store|pack|reserve|put aside)\b[^.?!\n]{0,90}\bfor later\b").search(text)!=null


## Ordinary purchases draw only from the resident's own wallet. During
## spoken errands the older single-item shorthand and generic station
## sales consume the same explicit allowance and receipt.
func order(id:String,pony:Node3D,grant:Dictionary)->Dictionary:
	if grant.get("amount")!=1 or not is_instance_valid(game.get("mechanics")) or not is_instance_valid(game.mechanics.get("market")):return {}
	var slug:String=grant.get("item","")
	if slug not in _pantry_goods:return {}
	if slug=="cider" and (not service.allowed("drinks") or not STOCK.adult(id,pony) or STOCK.drunk(_row(id),_hours())>=2.5):return {}
	var quote:=STOCK.quote(game.mechanics.market,pony,id,_item(slug))
	if quote.is_empty() or quote.price>grant.limit or not STOCK.can_reach(pony,quote):return {}
	return quote


## A remembered recipe and a live observation of the household pantry
## are different. Use the same test when advertising a query and again
## at dispatch. Borrowing someone's cooker doesn't expose their pantry.
func _at_pantry(id:String,pony:Node3D)->bool:
	var house:Node3D=service.home(id)
	return is_instance_valid(house) and house.has_method("contains") and house.contains(pony.global_position) and VIEW.near(pony,COOK.stove_of(house),12.)


func available(id: String, pony: Node3D, personal: bool) -> Dictionary:
	var row := _row(id)
	var options := []
	var dishes := []
	var menu := {}
	if VIEW.near(pony,_stove(id,pony),12.):
		if _at_pantry(id,pony):
			menu.check_pantry = {}
			menu.pantry={}
			menu.capacity=service.schema.capacity
		menu.find_stove = {}
		options = STOCK.can_make(row)
		if service.agreed(id,"meal") and is_instance_valid(game.get("inventory")) and not PANTRY.pinned(game.inventory).is_empty():
			options.append("pinned")
		if not options.is_empty():
			menu.cook = {"recipe":options,"?servings":[1,2],"?group":"group"}
			menu.set_out={"target":"handle"}
			dishes = options.duplicate()
	for dish: Variant in row.dishes:
		if not dish is Dictionary: continue
		var recipe := RECIPES.named(str(dish.get("id","")))
		if not recipe.is_empty() and recipe.id not in dishes: dishes.append(recipe.id)
	if not dishes.is_empty():
		menu.eat = {"recipe":dishes}
		if service.agreed(id,"meal") or service.brain.may_interrupt(): menu.serve = {"recipe":dishes}
	if personal and is_instance_valid(game.get("mechanics")) and is_instance_valid(game.mechanics.get("market")):
		var goods := []
		for slug: String in _pantry_goods:
			if slug=="cider" and (not service.allowed("drinks") or not STOCK.adult(id,pony) or STOCK.drunk(row,_hours())>=2.5): continue
			if not STOCK.quote(game.mechanics.market,pony,id,_item(slug)).is_empty(): goods.append(slug)
		if not goods.is_empty(): menu.buy = {"item":goods}
	return menu

func _item(slug: String) -> String:
	if slug=="cider": return STOCK.CIDER
	for recipe in RECIPES.RECIPES:
		for item: String in recipe.inputs:
			if item.trim_prefix("food:").replace("-","_")==slug: return item
	return ""

func _recipe(raw: String) -> Dictionary:
	if raw=="pinned":
		if not is_instance_valid(game.get("inventory")): return {}
		raw = PANTRY.pinned(game.inventory)
	return RECIPES.named(raw)

func _hours() -> float: return service.day()*24.+service.hour()

func predicates() -> Array: return ["can_cook","has_flour","has_drink","hungry_guest","player_downstairs"]

func _stove(id: String, pony: Node3D) -> Node3D:
	var house: Node3D = service.home(id)
	if house != null and house.has_method("place_id"):
		var cooker := COOK.stove_of(house)
		if cooker != null: return cooker
	if service.agreed(id,"meal"):
		var close := INDEX.near(pony.global_position,3.5)
		if not close.is_empty(): return close[0]
	return null

func _row(id: String) -> Dictionary: return STOCK.read(service.transfers.records,id)

func facts(id: String, pony: Node3D) -> Dictionary:
	var row := _row(id)
	var person: Node3D = service.player()
	var awake: bool = game.get("player_sleeping")!=true
	var here := false
	if awake and VIEW.near(person,pony,12.):
		var room: Node3D = service.home(id)
		# Use the same floor, not just a short straight-line distance
		# through a ceiling or the wall of a house.
		var feet := person.global_position
		var body: Node3D = game.get("player")
		if is_instance_valid(body) and body!=person: feet.y = body.global_position.y
		else: feet.y -= 1.5
		feet.y += .12
		here = room!=null and room.has_method("contains") and room.contains(pony.global_position+Vector3.UP*.12) and room.contains(feet) and absf(feet.y-pony.global_position.y)<1.1
	return {"can_cook":not STOCK.can_make(row).is_empty(),"has_flour":int(row.stock.get("food:flour",0))>0,
		"has_drink":int(row.stock.get(STOCK.CIDER,0))>0,"hungry_guest":service.agreed(id,"meal"),
		"player_downstairs":here}

## Keep the four outcomes apart, so a cook asked about breakfast can tell
## a plate that is still waiting from one somebody took or finished.
func _table_facts(row: Dictionary) -> String:
	var text := ""
	for batch: Dictionary in STOCK.batches(row).slice(-2):
		if int(batch.day)!=service.day(): continue
		var waiting := 0
		for dish: Variant in row.dishes:
			if dish is Dictionary and dish.get("receipt")==batch.receipt and dish.has("set_out") and dish.get("day")==service.day(): waiting += 1
		text += "Today's %s %d cooked, %d set out, %d still there, %d taken, %d eaten. "%[batch.meal,batch.cooked,batch.placed,waiting,batch.taken,batch.eaten]
	return text

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	var row := _row(id)
	var level := STOCK.drunk(row,_hours())
	var text := ""
	var missed: Variant = row.get("missed")
	if missed is Dictionary and service.day()-int(missed.get("day",-10)) in [0,1,2] and service.VM.identifier(missed.get("habit")) and service.VM.identifier(missed.get("meal")):
		text += "After "+missed.habit+", "+str(missed.meal)+" went cold"+(" while your friend slept in" if missed.get("slept")==true else " before it was eaten")+". "
	if level>.05: text += "You've had cider. You feel %s. "%("unsteady" if level>1.6 else "a little tipsy")
	if float(row.effects.get("charm",0))>_hours(): text += "You feel at ease in conversation. "
	if float(row.effects.get("wings",0))>_hours(): text += "Your meal gave you temporary flight. "
	var ready := PackedStringArray()
	for dish in row.dishes:
		if dish is Dictionary:
			var meal := RECIPES.named(str(dish.get("id","")))
			if not meal.is_empty(): ready.append(meal.id+(" (cold)" if _hours()-float(dish.get("made",0))>1. else ""))
	if not ready.is_empty(): text+="Servings "+", ".join(ready)+". "
	text += _table_facts(row)
	if _stove(id,pony) != null and VIEW.near(pony,_stove(id,pony),12.):
		var options := STOCK.can_make(row)
		var ready_count := PackedStringArray()
		for choice: String in options.slice(0,4):
			var meal := RECIPES.named(choice)
			var sets := 2
			for item: String in meal.inputs: sets = mini(sets,int(row.stock.get(item,0)))
			ready_count.append(choice+" ×"+str(sets))
		text += "Stove nearby. Supplies for "+(", ".join(ready_count) if not ready_count.is_empty() else "no complete recipe")+". "
		if service.agreed(id,"meal") and is_instance_valid(game.get("inventory")):
			var pinned := PANTRY.pinned(game.inventory)
			if not pinned.is_empty(): text += "Shared recipe "+pinned+". "
		if row.has("last_guest"): text += "Last shared dish "+str(row.last_guest)+"."
	if not text.is_empty() and not STOCK.can_make(row).is_empty():
		text += "Cook makes one serving by default. Eat uses one. Serve offers one to your friend and waits for consent. "
	if text.is_empty() and service.agreed(id,"meal"): text = "You can shop for ingredients at a nearby stall."
	return text

func _go(run: RefCounted, op: Dictionary, target: Node3D, front: Vector3) -> Dictionary:
	if run.actor.global_position.distance_to(front)<=1.4: return _at(run,op)
	var token: String = run.view.issue("fixture",target,{"front":front})
	if token.is_empty(): return fail("target_changed")
	op.walk = {"key":op.key+"_walk","args":{"target":token},"tool":"approach"}
	return service.company.start(run,op.walk)

## The pan displays the same food scenes and offsets as player cooking.
## Presentation has no inventory token. The cook's finite stock is its
## single owner until a checkpoint exchanges it for a serving.
func _present(stove: Node3D, item: String, offset: Vector3) -> Node3D:
	var scene := ITEMS.scene(item)
	if scene==null: return null
	var visual := scene.instantiate() as Node3D
	if visual==null: return null
	if visual.has_method("prepare") and not visual.prepare():
		visual.free()
		return null
	var pose: Transform3D = stove.pan.global_transform.orthonormalized()
	var height := FOOD.rest_height(item,pose.basis) if FOOD.has(item) else .035
	pose.origin += pose.basis*(offset+Vector3.UP*(.025+height))
	stove.pan.add_child(visual)
	visual.global_transform = pose
	stove.presentation(visual,true)
	return visual

func _pack(id: String) -> void:
	var plate: Dictionary = _plates.get(id,{})
	if plate.is_empty(): return
	_plates.erase(id)
	var visual: Node3D = plate.ref.get_ref()
	if visual!=null:
		visual.hide()
		visual.queue_free()

func _group_valid(run:RefCounted,op:Dictionary)->bool:
	if not op.args.has("group"):return true
	var refs:Array=op.args.group
	return op.args.get("servings",1)<=refs.size() and service.adapters.perception.current_guests(run,refs,true)


func _at(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	if op.tool=="buy":
		if run.spent:return fail("already_done")
		var result := STOCK.buy(service,id,op.quote,op.receipt)
		if result=="":run.spent=true
		return ok(true,"bought") if result=="" else fail(result)
	var station: Node3D = op.station.get_ref()
	if station == null or _stove(id,run.actor)!=station or not _reachable(station,run.actor): return fail("out_of_reach")
	var nav: Node = run.actor.get_node_or_null("Navigator")
	if nav==null or station.heat or not station.accepted_ids().is_empty() or station.has_meta("companion_pan"): return fail("busy")
	var duration:=float(op.recipe.seconds)*int(op.get("rounds",1))
	if not service.claim(["hob_%d"%station.get_instance_id()],id,op.key,maxf(65.,duration+5.)): return fail("busy")
	if not _group_valid(run,op):return fail("changed_group")
	if not _room_for_batch(run,op,station):return fail("no_space")
	if STOCK.capacity(_row(id),op.recipe)<op.args.get("servings",1):return fail("no_ingredients")
	nav.command_owner = op.key
	if nav.command_owner != op.key: return fail("busy")
	nav.stay()
	FIX.work_at(run.actor,station.pan,op.key)
	station.set_meta("companion_pan",op.key)
	station.recipe_heat(true)
	for who in _plates.keys():
		if _plates[who].station.get_ref()==station: _pack(who)
	op.visuals = []
	for i in op.recipe.inputs.size():
		var point := Vector3(-.085 if i%2==0 else .085,0.,-.085 if i<2 else .085)
		var visual := _present(station,op.recipe.inputs[i],point)
		if visual!=null: op.visuals.append(weakref(visual))
	op.sound = SOUND.start_loop(run.actor,"prop_sizzle_loop",{"intensity":.5}) if not service._manual_clock and not run.quietly else 0
	op.ready = service.now+float(op.recipe.seconds)
	return pending()

func _reachable(station: Node3D, pony: Node3D) -> bool:
	var goal := COOK.stove_front(station)
	if goal.distance_to(pony.global_position)>1.75: return false
	var point := pony.global_position+Vector3.UP*.72
	var query := PhysicsRayQueryParameters3D.create(point,goal+Vector3.UP*.72,1)
	return pony.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	var row := _row(id)
	op.receipt = TX.key()
	if op.tool=="give_item":return HANDOFF.start(run,op)
	if op.tool=="buy" and not run.order.is_empty():return VISIT.start(run,op)
	if op.args.has("recipe"):
		op.recipe = _recipe(op.args.recipe)
		if op.recipe.is_empty(): return fail("unknown_recipe")
	match op.tool:
		"set_out":return _offer_batch(run,op)
		"offer_portion":
			if run.origin!="promise":return fail("permission_revoked")
			if op.args.has("group"):
				var refs:Array=op.args.group
				if op.args.guest not in refs or not service.adapters.perception.current_guests(run,refs,true):return fail("changed_group")
				var cooked:Dictionary=run.view.resolve(op.args.batch,"batch")
				if cooked.is_empty() or cooked.data.count!=refs.size():return fail("wrong_amount")
			elif not service.adapters.perception.current_guests(run,[op.args.guest],false):return fail("unavailable")
			var person:Dictionary=run.view.resolve(op.args.guest)
			var key:String=person.data.guest
			if key in run.findings.get("offered",[]):return fail("already_offered")
			var result:=_offer_batch(run,op,true)
			if result.status=="ok":
				if not run.findings.has("offered"):run.findings.offered=[]
				run.findings.offered.append(key)
			return result
		"check_pantry","pantry","capacity":
			if not _at_pantry(id,run.actor):return fail("out_of_reach")
			if op.tool=="check_pantry":return ok(null,"checked") if not STOCK.can_make(row).is_empty() else fail("no_ingredients")
			if op.tool=="capacity":
				var count:=STOCK.capacity(row,op.recipe)
				if count>0 and op.args.get("mode")=="shared":
					var home:Node3D=service.home(id)
					var counter:=COOK.stove_of(home)
					if not _reachable(counter,run.actor):return fail("out_of_reach")
					if _room(home,counter,run.actor,op.recipe.output).is_empty():return ok(0,"no_room")
				return ok(count,"counted")
			var amounts:=snapshot(id)
			return ok(amounts,"counted") if not amounts.is_empty() else fail("unavailable")
		"find_stove","cook":
			var stove := _stove(id,run.actor)
			if stove==null: return fail("no_stove")
			var front := COOK.stove_front(stove)
			if op.tool=="find_stove": return ok(run.view.issue("stove",stove,{"front":front}))
			var count := int(op.args.get("servings",1))
			if count!=op.args.get("servings",1) or count<1 or count>8:return fail("bad_arguments")
			if count>2:
				op.rounds=ceili(float(count)*.5)
				op.deadline=service.now+90.+float(op.recipe.seconds)*op.rounds
			if not _group_valid(run,op):return fail("changed_group")
			if row.dishes.size()+int(row.has("tasting"))+count>8: return fail("no_space")
			if STOCK.capacity(row,op.recipe)<count:return fail("no_ingredients")
			op.station = weakref(stove)
			return _go(run,op,stove,front)
		"buy":
			if op.args.get("amount",1)!=1:return fail("wrong_amount")
			if run.spent:return fail("already_done")
			if run.origin=="request":
				var grant:Dictionary=run.spending
				if run.directed or run.retries!=0 or run.spoken_group or run.spoken_turn<0 or run.asked_aloud or grant.is_empty() or not grant.has("quote"):return fail("permission_revoked")
				if grant.item!=op.args.item or grant.amount!=1:return fail("wrong_item")
				if int(grant.quote.price)>int(grant.limit):return fail("over_budget")
				op.receipt=grant.receipt
			elif run.origin not in ["direct","self"] or run.retries!=0:
				# A saved program cannot acquire a standing payment grant.
				return fail("permission_revoked")
			if not is_instance_valid(game.get("mechanics")) or not is_instance_valid(game.mechanics.market): return fail("no_market")
			var item := _item(op.args.item)
			if item == STOCK.CIDER and (not service.allowed("drinks") or not STOCK.adult(id,run.actor) or STOCK.drunk(row,_hours())>=2.5): return fail("permission_revoked")
			var quote := STOCK.quote(game.mechanics.market,run.actor,id,item)
			if quote.is_empty(): return fail("out_of_stock")
			if run.origin=="direct" and run.confirmation.get("purchase",{})!=quote:return fail("target_changed")
			if run.origin=="request" and run.spending.quote!=quote:return fail("target_changed")
			op.quote = quote
			var front:=STOCK.counter_front(run.actor,quote)
			if not front.is_finite():return fail("unreachable")
			return _go(run,op,quote.product,front)
		"serve":
			if not VIEW.near(run.actor,service.player(),3.5): return fail("out_of_reach")
			if STOCK.serving(row,op.recipe).is_empty():return fail("missing_serving")
			if not service.agreed(id,"meal"):
				if not service.propose(id,"meal",false,op.recipe.name): return fail("declined")
				run.invitation = service.offers[id].key
				op.deadline = service.now+36.
				return pending()
			return _serve(run,op)
		"eat":
			var batch: String=_courses[id].receipt if _at_table(id,op.recipe.id) and _courses[id].get("unserved",false) else ""
			if STOCK.serving(row,op.recipe,batch).is_empty():return fail("missing_serving")
			var eat := func(data: Dictionary, _state: Dictionary, _bag: RefCounted) -> String:
				return STOCK.eat(STOCK.edit(data,id),op.recipe,_hours(),batch)
			var result: String = service.transfers.commit(op.receipt,"eat",eat)
			if result!="": return fail(result)
			_pack(id)
			_apply(id,run.actor)
			if run.actor.has_method("mouth_hold"): run.actor.mouth_hold(.5,.75)
			if not batch.is_empty():_courses[id].unserved=false
			if (service.agreed(id,"meal") or _at_table(id,op.recipe.id)) and VIEW.near(run.actor,service.player(),4.): _participated(id,false,op.recipe.id)
			return ok(null,"ate")
	return fail("unavailable")

## Preflight shows whether the first serving of this batch can be put out
## now. A compact counter can replenish the others as guests take them.
## This is an observation, not a reservation. Publishing measures again.
func _room(home:Node3D,station:Node3D,actor:Node3D,item:String)->Dictionary:
	var occupied:=_occupied(station)
	var space:=SERVING.spot(station,item,occupied)
	if not space.is_empty():return space
	var display:RefCounted=service.adapters.keepsakes.display
	var eye:=actor.global_position+Vector3.UP*.9
	var tops:Array=display.meal_tops(home,eye)
	return SERVING.at_table(display,station,item,occupied,tops,eye)


## A caller preparing a shared batch can require one usable place before
## heating and again at commit. Only a later set_out can publish food.
func _room_for_batch(run:RefCounted,op:Dictionary,station:Node3D)->bool:
	if op.args.get("mode")!="shared":return true
	var home:Node3D=service.home(run.id)
	return is_instance_valid(home) and COOK.stove_of(home)==station and not _room(home,station,run.actor,op.recipe.output).is_empty()


## A batch is the exact output of one successful recipe in this
## routine. Nobody can publish other dishes or a previous ownership.
## An offer sets out one portion for self-service. The guest remains
## free to ignore it. It never puts food in someone else's inventory.
func _offer_batch(run:RefCounted,op:Dictionary,single:=false)->Dictionary:
	var seen:Dictionary=run.view.resolve(op.args.batch if single else op.args.target,"batch")
	var home:Node3D=service.home(run.id)
	if seen.is_empty() or not is_instance_valid(home):return fail("target_changed")
	var station:Node3D=seen.node
	if COOK.stove_of(home)!=station or not _reachable(station,run.actor):return fail("out_of_reach")
	var site:=str(home.place_id())
	var portion:Dictionary=seen.data
	if not service.transfers.receipts.has(portion.receipt):return fail("target_changed")
	# No serving capacity means the dishes stay in the cook's bag. A
	# promise must never claim that an invisible batch is ready to take.
	var space:=_room(home,station,run.actor,portion.item)
	if space.is_empty():return fail("no_space")
	var publish:=func(records:Dictionary,_state:Dictionary,_bag:RefCounted)->String:
		var row:=STOCK.edit(records,run.id)
		var marked:=0
		for dish:Dictionary in row.dishes:
			if dish.get("receipt")!=portion.receipt:continue
			if single and dish.has("set_out"):continue
			if dish.id!=portion.item or dish.has("set_out") or SERVING.serial_of(dish)=="":return "target_changed"
			if space.has("table"):dish.table=space.table
			dish.set_out=site
			dish.day=service.day()
			marked+=1
			if single:
				STOCK.tally(row,portion.receipt,"placed")
				return ""
		if single or marked!=portion.count:return "missing_serving"
		STOCK.tally(row,portion.receipt,"placed",marked)
		return ""
	var status:String=service.transfers.commit(op.receipt,"set_out",publish)
	if status!="":return fail(status)
	_pack(run.id)
	_sync_servings(run.id,true)
	return ok(null,"offered_one" if single else "set_out_"+str(portion.count))


## A shared kitchen has a single physical surface across owners.
func _occupied(station:Node3D,except_id:="")->Array:
	var result:=[]
	for owner:String in servings:
		if owner==except_id:continue
		for weak:WeakRef in servings[owner].values():
			var portion:Node3D=weak.get_ref()
			if is_instance_valid(portion) and not portion.is_queued_for_deletion() and portion.counter==station:
				result.append({"at":portion.centre,"radius":portion.radius})
	return result


## One model per real serving. Space is finite. A second row can
## replenish a small counter only after somebody takes a portion.
func _sync_servings(id:String,force:=false)->void:
	var row:=_row(id)
	var visible:Dictionary=servings.get(id,{})
	var eligible:={}
	var station:Node3D
	for raw:Variant in row.dishes:
		if not raw is Dictionary or not raw.has("set_out") or raw.get("day")!=service.day():continue
		var home:Node3D=service.home(id)
		if not is_instance_valid(home) or not home.has_method("place_id"):continue
		if not SERVING.eligible(raw,str(home.place_id()),service.day()):continue
		station=COOK.stove_of(home)
		if is_instance_valid(station):eligible[SERVING.serial_of(raw)]=raw
	if eligible.is_empty() and visible.is_empty():return
	var occupied:=_occupied(station,id) if station!=null else []
	for key:String in visible.keys():
		var dish:Node3D=visible[key].get_ref()
		if not is_instance_valid(dish) or dish.is_queued_for_deletion() or not eligible.has(key) or dish.counter!=station or not dish.supported():
			if is_instance_valid(dish):dish.dismiss()
			visible.erase(key)
			force=true
		else:occupied.append({"at":dish.centre,"radius":dish.radius})
	if eligible.is_empty():
		servings.erase(id)
		_next_space.erase(id)
		return
	if visible.size()==eligible.size() or not force and service.now<_next_space.get(id,0.):return
	_next_space[id]=service.now+8.
	var full:={}
	var tables:={}
	for key:String in eligible:
		if visible.has(key):continue
		var dish:Dictionary=eligible[key]
		var table:Variant=dish.get("table","")
		if not table is String or table.length()>96:continue
		var slot:String=dish.id+"#"+table
		if full.has(slot):continue
		var where:Dictionary
		if table=="":
			where=SERVING.spot(station,dish.id,occupied)
		else:
			var display:RefCounted=service.adapters.keepsakes.display
			var eye:=COOK.stove_front(station)+Vector3.UP*.9
			if not tables.has(table):
				tables[table]=display.meal_tops(service.home(id),eye,table)
			where=SERVING.at_table(display,station,dish.id,occupied,tables[table],eye,table)
		if where.is_empty():
			full[slot]=true
			continue
		var node:=SERVING.new()
		if not node.present(service,id,station,dish,where):
			node.free()
			continue
		visible[key]=weakref(node)
		occupied.append(where)
	servings[id]=visible


func _serve(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	if not service.awake() or not service.permitted(run,op) or not service.agreed(id,"meal") or not VIEW.near(run.actor,service.player(),3.5):
		return fail("permission_revoked")
	var granted := {}
	var stage := func(records: Dictionary, _state: Dictionary, store: RefCounted) -> String:
		var row := STOCK.edit(records,id)
		for dish in row.dishes:
			if dish.get("id") != op.recipe.output: continue
			granted.slot = store.grant(op.recipe.output)
			if granted.slot<0: return "no_space"
			row.dishes.erase(dish)
			STOCK.tally(row,dish.get("receipt"),"taken")
			return ""
		return "missing_serving"
	var error: String = service.transfers.commit(op.receipt,"serve",stage)
	if not error.is_empty(): return fail(error)
	_pack(id)
	var where := HAND.take_granted(game.inventory,granted.slot) if service.controls.input_ready() else "briefcase"
	service.hint.emit(id,op.recipe.name+(" · In hand" if where=="hand" else " · In your briefcase"))
	return ok(null,"served")

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.get("hand_over",false):return HANDOFF.poll(run,op)
	if op.get("purchase",false):return VISIT.poll(run,op)
	if op.has("walk"):
		var status: Dictionary = service.company.poll(run,op.walk)
		if status.status!="ok": return status
		op.erase("walk")
		return _at(run,op)
	if op.tool=="serve": return pending() if service.offers.has(run.id) else _serve(run,op)
	var station: Node3D = op.station.get_ref()
	var nav: Node = run.actor.get_node_or_null("Navigator")
	if station==null or not _reachable(station,run.actor) or _stove(run.id,run.actor)!=station: return fail("target_changed")
	if nav==null or nav.command_owner!=op.key or station.get_meta("companion_pan","")!=op.key or station.heat or not station.accepted_ids().is_empty(): return fail("superseded")
	if service.now<op.ready:
		FIX.work_at(run.actor,station.pan,op.key)
		if op.sound!=0 and not SOUND.update_loop(run.actor,op.sound,{"intensity":.5},station.global_position): op.sound = 0
		return pending()
	# Each physical pan still heats at most two servings. The batch
	# is one transaction. No partially debited or free duplicate pan
	# if the request is withdrawn or the checkpoint fails.
	if not _group_valid(run,op):return fail("changed_group")
	if op.get("rounds",1)>1:
		op.rounds-=1
		op.ready=service.now+float(op.recipe.seconds)
		service.trace(run.id,"batch","pan_finished",op.key)
		return pending()
	if not _room_for_batch(run,op,station):return fail("no_space")
	var stage := func(records: Dictionary, _state: Dictionary, _bag: RefCounted) -> String:
		var row := STOCK.edit(records,run.id)
		for i in int(op.args.get("servings",1)):
			var error := STOCK.finish(row,op.recipe,_hours(),op.receipt)
			if not error.is_empty(): return error
			var serving: Dictionary = row.dishes.back()
			serving.habit = run.goal
			serving.portion=i
			serving.asleep = game.get("player_sleeping")==true and VIEW.near(run.actor,service.player(),12.)
		STOCK.log_batch(row,op.recipe.id,op.receipt,int(op.args.get("servings",1)),service.day())
		return ""
	var result: String = service.transfers.commit(op.receipt,"cook",stage)
	if result=="busy": return pending()
	if not result.is_empty(): return fail(result)
	_stop(run,op)
	_pack(run.id)
	var dish := _present(station,op.recipe.output,Vector3.ZERO)
	if dish!=null: _plates[run.id] = {"ref":weakref(dish),"station":weakref(station),"until":service.now+45.}
	if not service._manual_clock: STATIONS.note(station,"home_cooker",run.id,[str(op.recipe.output)])
	var result_handle:String=run.view.issue("batch",station,{"receipt":op.receipt,"item":op.recipe.output,"count":int(op.args.get("servings",1))})
	return ok(result_handle,"cooked")

func _stop(run: RefCounted, op: Dictionary) -> void:
	for ref: WeakRef in op.get("visuals",[]):
		var visual: Node3D = ref.get_ref()
		if visual!=null:
			visual.hide()
			visual.queue_free()
	if op.has("walk"): service.company.cancel(run,op.walk)
	if op.get("hand_over",false):HANDOFF.release(run,op)
	if op.has("station"):
		var stove: Node3D = op.station.get_ref()
		if is_instance_valid(stove) and stove.get_meta("companion_pan","")==op.key:
			stove.remove_meta("companion_pan")
			stove.recipe_heat(false)
	var pony: Node3D = run.actor
	if not is_instance_valid(pony): return
	FIX.clear_focus(pony,op.key)
	if op.get("sound",0)!=0: SOUND.stop_loop(pony,op.sound,.2)
	var nav := pony.get_node_or_null("Navigator")
	if nav != null and nav.command_owner==op.key:
		nav.command_owner = ""
		if "face_point" in nav: nav.face_point = Vector3.INF

func cancel(run: RefCounted, op: Dictionary) -> void: _stop(run,op)

## A jointly made dish allows the game to record eating that particular
## meal. This does not grant a new serving, drink or inventory permission.
func at_table(id: String, dish: String, receipt: String) -> void:
	_dining.erase(id)
	_courses[id]={"dish":dish,"receipt":receipt,"until":service.now+180.,"uid":service.members.get(id,{}).get("uid"),
		"unserved":_row(id).get("last_batch",{}).get("portions",0)==2}

func _at_table(id: String, dish: String) -> bool:
	var row: Dictionary=_courses.get(id,{})
	return row.get("dish")==dish and service.paired(id) and service.now<row.until and service.members[id].uid==row.uid

func _participated(id: String, is_player: bool, dish: String) -> void:
	var row: Dictionary = _dining.get(id,{})
	if row.is_empty() or service.now-row.at>180.: row={"at":service.now}
	row["player" if is_player else "pony"] = dish
	_dining[id]=row
	if not row.has("player") or not row.has("pony"): return
	_dining.erase(id)
	_courses.erase(id)
	STOCK.edit(service.transfers.records,id).last_guest = row.player
	var bonds: Node = game.get("relationship_runtime")
	if bonds!=null: bonds.shared_activity("meal",service.player().global_position,"company_meal_"+TX.key(),[id])
	service.trace(id,"meal","ate_together")

## A dish in the briefcase carries no serial. Credit the newest batch the
## friend took a portion from and has not finished. Without one, the food
## came from somewhere else and no cook hears about it.
func _portion_eaten(dish: String) -> void:
	var newest := {}
	var cook: Dictionary
	for id: String in service.transfers.records.get("kitchen",{}):
		var row := _row(id)
		for batch: Dictionary in STOCK.batches(row):
			if batch.meal!=dish or batch.taken<=batch.eaten or service.day()-int(batch.day) not in [0,1]: continue
			if not newest.is_empty() and int(newest.day)>int(batch.day): continue
			newest = batch
			cook = row
	if not newest.is_empty(): STOCK.tally(cook,newest.receipt,"eaten")

func player_ate(item: String) -> bool:
	if item==STOCK.CIDER:
		if service.allowed("drinks"):service.adapters.drinks.player_drank()
		return true
	var shared := false
	var recipe:=RECIPES.named(item)
	var dish: String=recipe.get("id",item)
	_portion_eaten(dish)
	for id: String in service.members:
		if service.agreed(id,"meal") or _at_table(id,dish):
			shared = true
			if VIEW.near(service.actor(id),service.player(),4.): _participated(id,true,dish)
	return shared

func _apply(id: String, pony: Node3D) -> void:
	var row := _row(id)
	var effect := 1.2 if float(row.effects.get("pace",0.))>_hours() else 1.
	var level := STOCK.drunk(row,_hours())
	var wings := float(row.effects.get("wings",0.))>_hours()
	if level>0. or effect!=1. or wings:
		pony.set_meta(&"companion_pace",effect*maxf(.52,1.-level*.15))
		pony.set_meta(&"companion_wings",wings)
		_effects[id] = weakref(pony)
	else:
		if pony.get_meta(&"companion_wings",false) and is_instance_valid(pony.get("flight")) and pony.flight.active() and not pony.identity.has_wings(): pony.flight.land()
		pony.remove_meta(&"companion_pace")
		pony.remove_meta(&"companion_wings")
		_effects.erase(id)

func end_activity(id: String, scope: String) -> void:
	if scope=="meal": _dining.erase(id)

func release(id: String, _actor: Node3D, reason: String) -> void:
	if reason!="superseded": _courses.erase(id)
	if reason!="superseded" or (not service.agreed(id,"meal") and not _courses.has(id)):
		_dining.erase(id)
		_pack(id)
func tick(now: float) -> void:
	for id in _dining.keys():
		var actor: Node3D = service.actor(id)
		if not service.awake() or not VIEW.near(actor,service.player(),4.) or service.interrupted(id,actor) or now-_dining[id].at>180.:
			_dining.erase(id)
	if now<_next: return
	_next=now+2.
	for id in _courses.keys():
		if not _at_table(id,_courses[id].dish):
			_courses.erase(id)
			_dining.erase(id)
	for id: String in _plates.keys():
		var station: Node3D = _plates[id].station.get_ref()
		if now>_plates[id].until or not VIEW.near(service.actor(id),station,4.) or station.heat or not station.accepted_ids().is_empty(): _pack(id)
	for id: String in service.transfers.records.get("kitchen",{}):
		_sync_servings(id)
		var pony: Node3D = service.actor(id)
		if pony==null: continue
		_apply(id,pony)
		var row := _row(id)
		for dish in row.dishes:
			if not dish is Dictionary or dish.get("cooled")==true or not service.VM.identifier(dish.get("habit")): continue
			if _hours()-float(dish.get("made",_hours()))<=1.: continue
			var recipe := RECIPES.named(str(dish.get("id","")))
			if recipe.is_empty() or not VIEW.near(pony,_stove(id,pony),12.): continue
			dish.cooled = true
			var slept: bool = dish.get("asleep")==true and game.get("player_sleeping")==true and VIEW.near(pony,service.player(),12.)
			row.missed = {"habit":dish.habit,"meal":recipe.id,"day":service.day(),"slept":slept}
			var why := "asleep" if slept else "unserved"
			service.library.note(id,dish.habit,"food_cold",why,service.day())
			service.trace(id,dish.habit,"food_cold")

func restore(_raw: Dictionary) -> void:
	for list:Dictionary in servings.values():
		for ref:WeakRef in list.values():
			var dish:Node3D=ref.get_ref()
			if is_instance_valid(dish):dish.dismiss()
	servings.clear()
	_next_space.clear()
	_next=0.
	for id in _plates.keys(): _pack(id)
	for ref: WeakRef in _effects.values():
		var pony: Node = ref.get_ref()
		if pony!=null:
			pony.remove_meta(&"companion_pace")
			pony.remove_meta(&"companion_wings")
	_effects.clear()
	_dining.clear()
	_courses.clear()
