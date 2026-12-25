extends RefCounted
## A parcel really leaves the sender's cupboard. Nothing is charged to the
## player. A workday, like an ordinary market sale, is part of the world
## snapshot. No forced save or model request on a resident's grocery run.
const STOCK := preload("res://world/companions/provisions.gd")
const RECIPE := preload("res://world/cooking/cooking_recipes.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const MARKET := preload("res://world/mechanics/market/market.gd")
const ITEMS := preload("res://world/inventory/item_catalog.gd")
const FOOD := preload("res://world/food/food_catalog.gd")
const SUPPLY := {"carrot":"carrot_pancakes","apple":"apple_fritter","food:strawberry":"berry_cake"}
const SHOPS := {"lunch":["horseville:sugarcube:pastries","horseville:sugarcube:bakery"],"errand":["horseville:market:produce"]}


static func find_crop(records: Dictionary, grower: String) -> String:
	var stock: Dictionary = STOCK.read(records,grower).stock
	for item in SUPPLY:
		if stock.get(item,0) is int or stock.get(item,0) is float:
			if stock.get(item,0) >= 1 and stock[item] <= STOCK.MAX:return item
	return ""


static func pack(records: Dictionary,day: Dictionary,id: String) -> bool:
	if not day.parcel.is_empty():return day.parcel.get("from")==id and day.parcel.get("state")=="carried"
	var item := find_crop(records,id)
	if item.is_empty():return false
	var source:=STOCK.edit(records,id)
	var stock: Dictionary = source.stock
	stock[item] = int(stock[item])-1
	source.packed_crop=item
	day.parcel = {"item":item,"from":id,"to":day.host,"state":"carried"}
	return true


static func give(records: Dictionary,day: Dictionary,delivered: bool) -> bool:
	var parcel: Dictionary = day.parcel
	if parcel.get("state")!="carried" or not SUPPLY.has(parcel.get("item","")): return false
	var holder: String = parcel.to if delivered else parcel.from
	var stock: Dictionary = STOCK.edit(records,holder).stock
	var count := int(stock.get(parcel.item,0))
	if count>=STOCK.MAX or count<0:return false
	stock[parcel.item] = count+1
	var source:=STOCK.edit(records,parcel.from)
	if source.get("packed_crop")==parcel.item:source.erase("packed_crop")
	parcel.state = "delivered" if delivered else "returned"
	return true


## The ordinary recipe owns the counts. One cooked dish moves from the
## kitchen into the gathering. No extra serving is left in the pantry.
static func bake(records: Dictionary,day: Dictionary,hours: float) -> bool:
	if not day.dish.is_empty():return false
	var options := []
	if day.parcel.get("state")=="delivered" and SUPPLY.has(day.parcel.get("item")):
		options.append(SUPPLY[day.parcel.item])
	options.append_array(["berry_cake","cinnamon_roll","garden_toast"])
	var kitchen := STOCK.edit(records,day.host)
	for code: String in options:
		var recipe := RECIPE.named(code)
		if not STOCK.missing(kitchen,recipe).is_empty():continue
		var batch := "supper_"+str(int(day.day))
		if not STOCK.finish(kitchen,recipe,hours,batch).is_empty():return false
		var dish: Dictionary = kitchen.dishes.pop_back()
		kitchen.tasting=batch
		day.dish = {"batch":batch,"id":dish.id,"made":hours,"recipe":code,"where":"counter"}
		return true
	return false


static func leftover(records: Dictionary,day: Dictionary) -> void:
	if not day.dish.get("where") in ["counter","table"]:return
	var kitchen := STOCK.edit(records,day.host)
	if kitchen.dishes.size() >= 8:return
	kitchen.dishes.append({"id":day.dish.id,"receipt":day.dish.batch,"made":day.dish.made})
	day.dish.where="kitchen"
	take_tray(records,day)


static func take_tray(records:Dictionary,day:Dictionary)->void:
	var kitchen:=STOCK.edit(records,day.host)
	if kitchen.get("tasting")==day.dish.batch:kitchen.erase("tasting")


## An NPC purchase uses a real, saleable slot, live or unloaded, and the
## same ledger as shops. Only a successful sale becomes food. Callers
## establish presence and the open window immediately before calling.
static func purchase(game: Node, records: Dictionary, event: Dictionary,id: String) -> String:
	if not event.members.has(id) or not SHOPS.has(event.kind) or event.food.has(id):return ""
	var market: Node = game.mechanics.market
	if market==null or not market.economy_on():return ""
	var context: Node = game.get("world_context")
	if not is_instance_valid(context) or context.get("_read_only")==true:return ""
	var receipt := "district_%s_%s" % [event.key,id]
	if LEDGER.receipt_done(game,receipt):return ""
	var row := STOCK.edit(records,id)
	for display: String in SHOPS[event.kind]:
		var seller := MARKET.seller_for(display)
		if seller.is_empty() or seller==id:continue
		for slot: Array in market.stock_rows(display):
			var item := ITEMS.canonical(slot[1])
			if not FOOD.can_consume(item) or ITEMS.has_tag(item,"alcohol") or ITEMS.has_tag(item,"drink"): continue
			if event.kind=="errand" and not STOCK.room_for(row,item):continue
			var amount: int = market.price_for(display,item,MARKET.list_price(item))
			if amount<=0 or amount>LEDGER.balance(game,id):continue
			if not market.take_key(display,slot[0]):continue
			var facts := [["bought",{"actor":id,"target":seller,"item":item,"count":1,"amount":amount,"ref":display}]]
			var reason := LEDGER.transfer(game,id,seller,amount,"sale",{"item":item,"receipt":receipt,"facts":facts})
			if not reason.is_empty():
				market.restock_keys(display,[slot[0]])
				return ""
			event.food[id] = {"id":item,"seller":seller,"price":amount,"key":slot[0],"display":display}
			if event.kind=="errand":
				row.stock[item] = int(row.stock.get(item,0))+1
			else:
				row.last_meal = item
				row.last_ate = game.mechanics.clock_hours()
			return item
	return ""
