extends RefCounted
## Price, count and reminder come from the same stock rules as the world stalls.
const RECIPES:=preload("res://world/cooking/cooking_recipes.gd")
const EXCHANGE:=preload("res://world/inventory/exchange.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const MARKET:=preload("res://world/mechanics/market/market.gd")
const STATIONS:=preload("res://world/mechanics/stations/stations.gd")
const UPPER:=preload("res://world/food/cantertown_counters.gd")
const STALLS:={"Cooking stall":"cooking","Produce stall":"produce","Market bakery":"loaves","Feed stall":"pony-feed"}

static func needs(ui:Node)->Node:
	if not is_instance_valid(ui) or not ui.is_inside_tree():return null
	return ui.get_tree().get_first_node_in_group("player_needs")

static func pinned(ui:Node)->String:
	var n:=needs(ui)
	if n and n.get("meals")!=null:return str(n.meals.memo)
	return str(ui.get_meta("market_list","")) if ui else ""

static func pin(ui:Node,id:String)->void:
	if not id.is_empty() and RECIPES.named(id).is_empty():return
	var n:=needs(ui)
	if n and n.get("meals")!=null:n.meals.memo=id
	else:ui.set_meta("market_list",id)

static func count(ui:Node,recipe:Dictionary)->Array[Dictionary]:
	var amounts:={}
	for id:String in recipe.inputs:amounts[id]=int(amounts.get(id,0))+1
	var shopping:Array[Dictionary]=[]
	for id:String in amounts:
		var have:=EXCHANGE.have(ui.inventory,id)
		var number:int=amounts[id]
		var shop:=RECIPES.where(id)
		var stall:="horseville:market:"+str(STALLS[shop]) if shop in STALLS else ""
		var local:=UPPER.supplier(ui,FOOD.slug(id))
		if not local.is_empty():
			shop=local.title
			stall=local.id
		var price:=0 if stall.is_empty() else MARKET.live_price(ui,stall,id,FOOD.price_bits(id))
		var row:={"id":id,"name":RECIPES.title(id),"have":have,"qty":number,"shop":shop,"stall":stall,
			"cost":maxi(0,price)*maxi(0,number-have),"left":maxi(0,number-have)}
		shopping.append(row)
	return shopping

static func hint(ui:Node,id:String) -> String:
	var item:=id.trim_prefix("food:")
	if item=="red-apple":item="apple"
	var memo:=pinned(ui)
	if memo.is_empty():return ""
	var recipe:=RECIPES.named(memo)
	if recipe.is_empty():return ""
	for row:Dictionary in count(ui,recipe):
		if str(row.id).trim_prefix("food:")==item and row.left>0:return "For "+recipe.name+"  ·  need "+str(row.left)
	return ""

static func cook(ui:Node,recipe:Dictionary,station:Node3D)->Dictionary:
	if not is_instance_valid(ui) or not is_instance_valid(station) or not recipe.has("id"):return {"error":"Step back to the stove."}
	var official:=RECIPES.named(recipe.id)
	if official.is_empty():return {"error":"Choose a recipe first."}
	var result:=EXCHANGE.swap(ui.inventory,official.inputs,official.output)
	if not result.has("error"):
		if pinned(ui)==official.id:pin(ui,"")
		if station.is_inside_tree():STATIONS.note(station,"home_cooker","player",[str(official.output)])
	return result

