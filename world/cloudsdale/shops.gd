extends Node
## The market stalls and the bar "Pie in the Sky" of Cloudsdale, for whoever wants to work or shop
## there. The goods and their places are in stock.gd. Selling, the purse, the prices, the refill at
## 06:00 and the saved stock belong to the shop owners of the game (world/shop/shop_world.gd and
## world/food/food_world.gd), who mount these counters as soon as this part is open.
const STOCK:=preload("res://world/cloudsdale/stock.gd")
## How far a clerk may stand from the place the art gives her.
const AT_POST:=.9
static var _known:={}
static var _city_id:=0

## Every shop of the released city by the art's own key, with or without its zone loaded; {} without
## a released city. All places are in the world: {"id","at","face"}, `face` is where one looks from there.
##   title, hours [opens, closes], counter (the display that carries the counter), displays,
##   service (behind the counter, the first one is for the clerk), customers (before the counter),
##   stand (every other place the art gives), seats (stools, "at" is the seat's height).
static func venues()->Dictionary:
	var city:=STOCK.town()
	if city==null:return {}
	if _city_id==city.get_instance_id() and not _known.is_empty():return _known
	_city_id=city.get_instance_id()
	_known={}
	var root:Vector3=city.data.root
	for key:String in STOCK.SHOPS:
		var listed:=STOCK.art(key)
		if listed.is_empty():continue
		var site:=STOCK.frame(listed.at)
		var row:={"id":key,"title":STOCK.SHOPS[key].title,"hours":STOCK.SHOPS[key].hours,"counter":"","displays":[],"customers":[],
			"service":_places(root,listed.get("service",[])),"stand":_places(root,listed.get("stand",[])),"seats":_places(root,listed.get("seat",[]))}
		for shelf:Dictionary in STOCK.GOODS+STOCK.FOOD:
			if shelf.shop!=key:continue
			if row.counter=="":row.counter=shelf.id
			row.displays.append(shelf.id)
			for board:Dictionary in listed.counter:
				if not str(board.id).ends_with("/"+str(shelf.board)):continue
				# Counters turn their +Z to the customer.
				var ahead:=STOCK.frame(board).basis*Vector3.FORWARD
				for at:Vector3 in shelf.queue:row.customers.append({"id":shelf.id,"at":root+site*at,"face":ahead})
		_known[key]=row
	return _known

static func _places(root:Vector3,rows:Array)->Array:
	return rows.map(func(row:Dictionary)->Dictionary:
		var at:=STOCK.frame(row)
		return {"id":row.id,"at":root+at.origin,"face":at.basis*Vector3.BACK})

## [opens, closes] when `at` is a working place behind this counter, else [].
static func post(display_id:String,at:Vector3)->Array:
	for shop:Dictionary in venues().values():
		if not display_id in shop.displays:continue
		for row:Dictionary in shop.service:
			if row.at.distance_squared_to(at)<=AT_POST*AT_POST:return shop.hours
	return []

func open(_city:Node3D,_body:Node3D)->void:
	_clear_cloth()

## The solid box of the flower table is as high as the steps behind it, 23 cm above the cloth. A look,
## a hand or a hoof to a posy on the cloth would stop in the air, so here it ends at the cloth.
func _clear_cloth()->void:
	var stand:=STOCK.stall("market-flowers")
	var solid:=stand.get_node_or_null("Walls/market_flowers_solid-table") as CollisionShape3D if stand!=null else null
	if solid==null or not solid.shape is BoxShape3D:return
	var cloth:=.768
	for row:Dictionary in STOCK.GOODS:
		if row.shop=="market-flowers":cloth=row.top
	var box:=solid.shape.duplicate() as BoxShape3D
	var spare:=solid.position.y+box.size.y*.5-cloth
	if spare<=.01 or spare>=box.size.y:return
	box.size.y-=spare
	solid.position.y-=spare*.5
	solid.shape=box
