extends RefCounted
## Each household member has a small personal supply. Initial stock is
## deterministic and becomes a saved, finite balance on the first change.
const RECIPE := preload("res://world/cooking/cooking_recipes.gd")
const MARKET := preload("res://world/mechanics/market/market.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const CHECK := preload("res://world/companions/transactions.gd")
const CIDER := "food:sweet-apple-acres-cider"
const EMPTY_MUG := "food-empty:sweet-apple-acres-cider"
const FOOD := preload("res://world/food/food_catalog.gd")
const NEEDS := preload("res://world/life/player_needs.gd")
const EFFECTS := preload("res://world/cooking/meal_effects.gd")
const YOUNG := preload("res://world/population/pony_population_config.gd").FILLIES
const MAX := 32

static func initial(id: String) -> Dictionary:
	var stock := {}
	var a := absi(hash("provisions/"+id)) % RECIPE.RECIPES.size()
	for index in [a,(a+5)%RECIPE.RECIPES.size()]:
		for item: String in RECIPE.RECIPES[index].inputs:
			stock[item] = int(stock.get(item,0))+2
	return {"stock":stock,"dishes":[],"effects":{},"drunk":0.,"as_of":0.}

static func read(records: Dictionary, id: String) -> Dictionary:
	var row: Variant = records.get("kitchen",{}).get(id)
	if not row is Dictionary: return initial(id)
	if not row.get("stock") is Dictionary or not row.get("dishes") is Array or not row.get("effects") is Dictionary: return initial(id)
	return row

static func edit(records: Dictionary, id: String) -> Dictionary:
	if not records.has("kitchen"): records.kitchen = {}
	var row := read(records,id)
	records.kitchen[id] = row
	return row

## A portion taken out on a possible round trip keeps room to come
## back. A later shopping or cooking command cannot fill the last spot.
static func room_for(row: Dictionary,item:String)->bool:
	var held:int=int(row.stock.get(item,0))+int(row.get("packed_crop")==item)
	var parcels:Variant=row.get("parcels",{})
	if not parcels is Dictionary:return false
	for package:Variant in parcels.values():
		if not package is Dictionary:return false
		var count:Variant=package.get("count")
		if not (count is int or count is float) or count<1 or count>8 or count!=int(count):return false
		if package.get("product")==item:held+=int(count)
	return held<MAX


static func missing(row: Dictionary, meal: Dictionary) -> Array:
	var left: Dictionary = row.stock.duplicate()
	var out := []
	for item in meal.inputs:
		var count := int(left.get(item,0))
		if count <= 0: out.append(item)
		else: left[item] = count-1
	return out

## The recipe owner determines how many whole portions fit today's
## supplies and remaining storage, including repeated ingredients.
static func capacity(row:Dictionary,recipe:Dictionary)->int:
	var official:=RECIPE.named(str(recipe.get("id","")))
	if official.is_empty() or official.inputs.is_empty():return 0
	var count:=maxi(0,8-row.dishes.size()-int(row.has("tasting")))
	var need:={}
	for item:String in official.inputs:need[item]=int(need.get(item,0))+1
	for item:String in need:
		var available:Variant=row.stock.get(item,0)
		if not (available is int or available is float) or not is_finite(available) or available<0 or available>MAX or available!=floorf(available):return 0
		count=mini(count,floori(float(available)/float(need[item])))
	return count


static func can_make(row: Dictionary) -> Array:
	var choices := []
	for r: Dictionary in RECIPE.RECIPES:
		if missing(row,r).is_empty(): choices.append(r.id)
	return choices

static func finish(row: Dictionary, recipe: Dictionary, now: float, receipt: String) -> String:
	if row.dishes.size()+int(row.has("tasting")) >= 8: return "no_space"
	var official := RECIPE.named(str(recipe.get("id","")))
	if official.is_empty() or not missing(row,official).is_empty(): return "no_ingredients"
	for item in official.inputs: row.stock[item] = int(row.stock[item])-1
	row.dishes.append({"id":official.output,"made":now,"receipt":receipt})
	return ""

## What became of a cooked batch. Cooking, setting out, taking and eating
## are four events, each counted by whoever committed it. A cook can say
## that breakfast is ready without claiming that anybody ate it. These
## counts describe the past only. They never make or release a serving.
const BATCHES := 4
const STAGES := ["cooked","placed","taken","eaten"]

static func batches(row: Dictionary) -> Array:
	var out := []
	var saved: Variant = row.get("batches",[])
	if not saved is Array: return out
	for raw: Variant in saved:
		if not raw is Dictionary or not raw.get("receipt") is String or not raw.get("meal") is String: continue
		if RECIPE.named(raw.meal).is_empty() or not _whole(raw.get("day"),1.e7): continue
		var most := 8.
		for stage: String in STAGES:
			# Nobody takes more than was cooked, or eats more than was taken.
			if not _whole(raw.get(stage),most): most = -1.; break
			if stage!="placed": most = float(raw[stage])
		if most>=0.: out.append(raw)
	return out.slice(-BATCHES)

static func _whole(value: Variant, most: float) -> bool:
	return (value is int or value is float) and value>=0 and value<=most and value==floorf(value)

static func log_batch(row: Dictionary, meal: String, receipt: String, count: int, day: int) -> void:
	var list := batches(row)
	list.append({"receipt":receipt,"meal":meal,"day":day,"cooked":count,"placed":0,"taken":0,"eaten":0})
	row.batches = list.slice(-BATCHES)

static func tally(row: Dictionary, receipt: Variant, stage: String, count := 1) -> void:
	for entry: Dictionary in batches(row):
		if entry.receipt!=receipt: continue
		var most: int = int(entry.taken) if stage=="eaten" else int(entry.cooked)
		entry[stage] = mini(int(entry[stage])+count,most)
		return


## Use the same exact dish and batch for preflight and commit. Recheck
## the transaction's own copy before removing anything.
static func serving(row:Dictionary,recipe:Dictionary,batch:="")->Dictionary:
	for dish in row.dishes:
		if dish is Dictionary and dish.get("id")==recipe.output and (batch.is_empty() or batch==dish.get("receipt")):
			return dish
	return {}


static func eat(row: Dictionary, recipe: Dictionary, now: float, batch := "") -> String:
	var dish:=serving(row,recipe,batch)
	if dish.is_empty():return "missing_serving"
	row.dishes.erase(dish)
	tally(row,dish.get("receipt"),"taken")
	tally(row,dish.get("receipt"),"eaten")
	var effects := EFFECTS.new()
	effects.ate(recipe.output,now)
	row.effects.merge(effects.until,true)
	row.last_meal = recipe.id
	row.last_ate = now
	return ""


static func drunk(row: Dictionary, now: float) -> float:
	return clampf(float(row.get("drunk",0.))-maxf(0.,now-float(row.get("as_of",now)))*NEEDS.SOBER_PER_HOUR,0.,NEEDS.PASS_OUT_DRUNK)

static func adult(id: String, pony: Node3D) -> bool:
	var identity: Variant = pony.get("identity")
	return id not in YOUNG and is_instance_valid(identity) and identity.get("filly")==false

static func drink(row: Dictionary, now: float, water: bool) -> String:
	var level := drunk(row,now)
	if not water:
		if level >= 2.5: return "declined"
		if int(row.stock.get(CIDER,0))<1: return "missing_serving"
		row.stock[CIDER] = int(row.stock[CIDER])-1
		row.stock[EMPTY_MUG] = int(row.stock.get(EMPTY_MUG,0))+1
		level += float(NEEDS.ALCOHOL[CIDER])
	row.last_drink="water" if water else "cider"
	row.as_of = now
	row.drunk = level
	return ""


## Finish one bought cup of whatever it holds and keep the cup. Only cider with alcohol counts
## towards her level.
static func finish_cup(row: Dictionary, item: String, now: float) -> String:
	if CATALOG.canonical(item)==CATALOG.canonical(CIDER): return drink(row,now,false)
	if int(row.stock.get(item,0))<1: return "missing_serving"
	var left := FOOD.empty_id(item)
	if left.is_empty() or not FOOD.definition(item).get("drink",false): return "unavailable"
	row.stock[item] = int(row.stock[item])-1
	row.stock[left] = int(row.stock.get(left,0))+1
	row.last_drink = FOOD.slug(item)
	return ""

## Browse live shelves. A purchase keeps the quote and slot identity for
## a second stock/price check at arm's length. Only her own purse is used.
static func quote(market: Node, pony: Node3D, id: String, item: String) -> Dictionary:
	if market==null or not market.economy_on(): return {}
	var best := {}
	var distance := INF
	for display: String in market.table():
		var seller := MARKET.seller_for(display)
		if seller==id or seller.is_empty(): continue
		var node: Node3D = market._live_display(display)
		if node==null or not node.is_inside_tree(): continue
		var gap := node.global_position.distance_to(pony.global_position)
		if gap>45. or gap>=distance: continue
		for stock: Array in market.stock_rows(display):
			if CATALOG.canonical(str(stock[1])) != CATALOG.canonical(item): continue
			var object: Node3D
			if node.has_method("stock_rows"):
				for entry: Dictionary in node.stock_rows():
					if entry.get("key")==stock[0] and is_instance_valid(entry.get("node")):object=entry.node; break
			if object==null or object.is_queued_for_deletion():continue
			var cost: int = market.price_for(display,item,MARKET.list_price(item))
			if cost<=0: continue
			distance = gap
			best = {"node":node,"product":object,"price":cost,"display":display,"key":stock[0],"item":item,"seller":seller}
			break
	return best

static func can_reach(pony: Node3D, quote_row: Dictionary) -> bool:
	if not is_instance_valid(pony) or not is_instance_valid(quote_row.get("product")): return false
	var item: Node3D=quote_row.product
	if not item.is_inside_tree() or item.is_queued_for_deletion():return false
	var eye:=pony.global_position+Vector3.UP*.92
	var at:=item.global_position+Vector3.UP*.065
	if eye.distance_to(at)>2.65:return false
	var wall:=pony.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye,at,1))
	return wall.is_empty() or wall.collider==item or wall.position.distance_to(at)<.095

static func counter_front(pony: Node3D, quote_row: Dictionary) -> Vector3:
	if can_reach(pony,quote_row):return pony.global_position
	var nav:=pony.get_node_or_null("Navigator")
	if nav==null:return Vector3.INF
	var at: Vector3=quote_row.product.global_position
	var axis: Vector3=quote_row.node.global_basis.z
	axis.y=0.
	axis=axis.normalized()
	var best:=Vector3.INF
	var nearest:=INF
	for turn: float in [0.,.65,-.65,1.45,-1.45,PI]:
		for d: float in [1.15,1.67,2.]:
			var front: Vector3=nav.command_target_floor(at+axis.rotated(Vector3.UP,turn)*d+Vector3.UP*.24)
			if not front.is_finite() or at.y-front.y<.28 or at.y-front.y>1.78:continue
			var dist:=front.distance_squared_to(pony.global_position)
			if dist>=nearest or not preload("res://world/companions/book_loans.gd").clear_floor(pony,front):continue
			var test:=PhysicsRayQueryParameters3D.create(front+Vector3.UP*.92,at+Vector3.UP*.065,1)
			if not pony.get_world_3d().direct_space_state.intersect_ray(test).is_empty():continue
			best=front
			nearest=dist
	return best

static func buy(service: Node, id: String, quote_row: Dictionary, receipt: String) -> String:
	var game: Node = service.game
	var market: Node = game.mechanics.market
	if service.transfers.receipts.has(receipt): return "already_done"
	if not is_instance_valid(quote_row.get("node")): return "target_changed"
	var check := quote(market,service.actor(id),id,quote_row.item)
	if check != quote_row: return "target_changed"
	if not can_reach(service.actor(id),check): return "out_of_reach"
	if LEDGER.balance(game,id)<int(check.price): return "unaffordable"
	if not market.take_key(check.display,check.key): return "target_changed"
	var settle := func(payment: Callable) -> String:
		var stage := func(records: Dictionary, state: Dictionary, _case: RefCounted) -> String:
			var pantry:=edit(records,id)
			var stock: Dictionary = pantry.stock
			if not room_for(pantry,check.item): return "no_space"
			payment.call(state)
			stock[check.item] = int(stock.get(check.item,0))+1
			return ""
		return service.transfers.commit(receipt,"shop",stage)
	var result := LEDGER.transfer(game,id,check.seller,int(check.price),"sale",
		{"receipt":receipt,"item":check.item,"companion_settlement":settle,
		"facts":[["bought",{"actor":id,"target":check.seller,"item":check.item,"count":1,"amount":check.price,"ref":check.display}]]})
	if result != "":
		market.restock_keys(check.display,[check.key])
		return result if result in ["no_space","save_failed","busy"] else "unaffordable"
	return ""
