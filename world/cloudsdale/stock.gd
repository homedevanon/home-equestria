extends RefCounted
## What the five market stalls and the bar of Cloudsdale sell, and where each thing stands. Every
## good, meal and book is one the game already has. The places are measured on the counters the art
## models, clear of the wares that are part of the model, in the stall's own frame: +Z is the street,
## heights count from the counter top. The counters themselves are listed in places.json.
## The two shop owners mount these like the counters of the capital (world/shop/shop_world.gd and
## world/food/food_world.gd). With no released city nothing here is ever mounted, listed or ordered.
const PREFIX:="cloudsdale:"
const GROUP:=&"cloudsdale_city"
const BOOKS:="cloudsdale:market:books"
const LIB:=preload("res://world/books/book_library.gd")
## Counters stand ready from this far away, and then until the city's zone goes.
const NEAR:=140.
## A pony this close to a counter is in the city. The town lies more than five hundred metres below.
const HERE:=400.
## Three bound books and two scrolls lie on the book table.
const TITLES:=[3,2]
## `hours` are for whoever works there. As everywhere, the goods themselves can always be paid for.
const SHOPS:={
	"market-tent":{"title":"Market tent","hours":[9.,18.]},
	"market-books":{"title":"Book stall","hours":[9.,18.]},
	"market-sweets":{"title":"Sweet stall","hours":[9.,18.]},
	"market-flowers":{"title":"Flower stall","hours":[9.,18.]},
	"market-pies":{"title":"Pie stall","hours":[9.,18.]},
	"pie":{"title":"Pie in the Sky","hours":[9.,20.]},
}
## Sheets lie flat with their foot to the reader. A posy lies with its blooms to the street.
enum {FLAT=1,ALONG,POSY,TURNED}
## `slots`: x, height, z. `cards`: x, z. `queue`: where a customer stands. The order of `items` is part
## of the saved stock, so new goods go last.
const GOODS:Array[Dictionary]=[
	{"id":"cloudsdale:market:tent","shop":"market-tent","board":"counter","top":.93,"pickup":{"place":"market"},
		"items":["goods:cottage-tea-set","goods:clock","goods:moonstone","wear:goggles:0","goods:quill","goods:paper-floral","goods:paper-hearts","notebook"],
		"slots":[Vector3(-.62,0,-.66),Vector3(-.12,0,-.7),Vector3(.38,0,-.72),Vector3(.8,0,-.7),
			Vector3(-.8,.004,-.24),Vector3(-.26,.007,-.085),Vector3(.25,.007,-.085),Vector3(.8,0,-.165)],
		"lie":{4:ALONG,5:FLAT,6:FLAT},
		"cards":[Vector2(-.62,-.455),Vector2(-.12,-.6),Vector2(.38,-.59),Vector2(.8,-.557),
			Vector2(-.8,-.125),Vector2(-.01,-.15),Vector2(.5,-.15),Vector2(1.,-.15)],
		"queue":[Vector3(0,0,.65),Vector3(-.6,0,.65),Vector3(.6,0,.65)]},
	{"id":"cloudsdale:market:flowers","shop":"market-flowers","board":"counter","top":.768,"pickup":{"place":"market"},
		"items":["garden-daisy","garden-bluebell","garden-poppy","goods:potted-plant"],
		"slots":[Vector3(-1.24,.0625,-.6),Vector3(-.64,.0625,-.605),Vector3(-.36,.0625,-.6),Vector3(.61,0,-.395)],
		"lie":{0:POSY,1:POSY,2:POSY,3:TURNED},
		"cards":[Vector2(-1.24,-.18),Vector2(-.64,-.18),Vector2(-.36,-.18),Vector2(.61,-.185)],
		"queue":[Vector3(0,0,.55),Vector3(-.6,0,.55),Vector3(.6,0,.55)]},
	{"id":BOOKS,"shop":"market-books","board":"table","top":.86,"pickup":{"place":"bookshop"},
		"items":[],"daily_titles":true,
		"slots":[Vector3(1.03,0,-3.29),Vector3(1.34,0,-3.29),Vector3(1.65,0,-3.29),Vector3(.56,0,-2.565),Vector3(1.22,0,-2.565)],
		"cards":[Vector2(1.03,-3.08),Vector2(1.34,-3.08),Vector2(1.65,-3.08),Vector2(.86,-2.565),Vector2(1.52,-2.565)],
		"queue":[Vector3(.95,0,-2.)]},
]
const FOOD:Array[Dictionary]=[
	{"id":"cloudsdale:market:sweets","shop":"market-sweets","board":"counter","top":.88,"place":"market",
		"menu":["cupcake","candy-apple","sprinkle-donut","blueberry-muffin","caramel-apple","cherry-danish"],
		"slots":[Vector3(-1.075,0,-.845),Vector3(-.685,0,-.845),Vector3(-.295,0,-.845),Vector3(.095,0,-.845),Vector3(.485,0,-.845),Vector3(.875,0,-.845)],
		"cards":[Vector2(-.873,-.845),Vector2(-.483,-.845),Vector2(-.093,-.845),Vector2(.297,-.845),Vector2(.687,-.845),Vector2(1.077,-.845)],
		"queue":[Vector3(.3,0,-.05),Vector3(-.4,0,-.05),Vector3(.95,0,-.05)]},
	{"id":"cloudsdale:market:pies","shop":"market-pies","board":"table","top":.802,"place":"market",
		"menu":["apple-pie","strawberry-cake-slice","apple-fritter","croissant"],
		"slots":[Vector3(-.18,0,-.9),Vector3(1.03,0,-.62),Vector3(1.03,0,-.36),Vector3(-.57,0,-.18)],
		"cards":[Vector2(-.18,-.66),Vector2(1.03,-.51),Vector2(1.03,-.21),Vector2(-.35,-.17)],
		"queue":[Vector3(0,0,.6),Vector3(-.6,0,.6),Vector3(.6,0,.6)]},
	{"id":"cloudsdale:pie:front","shop":"pie","board":"counter-front","top":1.14,"place":"",
		"menu":["apple-pie","cherry-danish","apple-fritter","strawberry-cake-slice","rainbow-pie"],
		"slots":[Vector3(.17,0,-2.46),Vector3(1.28,0,-2.03),Vector3(1.7,0,-2.03),Vector3(2.12,0,-2.03),Vector3(2.92,0,-2.46)],
		"cards":[Vector2(.17,-2.2),Vector2(1.482,-2.03),Vector2(1.902,-2.03),Vector2(2.322,-2.03),Vector2(2.92,-2.2)],
		"queue":[Vector3(.9,.17,-1.05),Vector3(1.86,.17,-1.05)]},
	{"id":"cloudsdale:pie:side","shop":"pie","board":"counter-side","top":1.14,"place":"",
		"menu":["diner-coffee","sunflower-smoothie"],
		"slots":[Vector3(-.17,0,-3.21),Vector3(-.17,0,-2.76)],
		"cards":[Vector2(-.45,-3.21),Vector2(-.45,-2.76)],
		"queue":[Vector3(-1.45,.17,-3.03)]},
]
static var _lists:Array[PackedStringArray]=[]
static var _revision:=-1

## The released city, loaded or not, or null.
static func town()->Node3D:
	var tree:=Engine.get_main_loop() as SceneTree
	if tree==null or not tree.has_group(GROUP):return null
	for city:Node in tree.get_nodes_in_group(GROUP):
		if not city.is_queued_for_deletion():return city as Node3D
	return null

## The tables while the city is released, for the lists that also cover counters nobody has loaded.
static func goods()->Array[Dictionary]:
	if town()==null:return []
	return GOODS

static func food()->Array[Dictionary]:
	if town()==null:return []
	return FOOD

static func title(display_id:String)->String:
	for row:Dictionary in GOODS+FOOD:
		if row.id==display_id:return SHOPS[row.shop].title
	return "Market stall"

static func art(key:String)->Dictionary:
	var city:=town()
	return city.places().get("shops",{}).get(key,{}) if city!=null else {}

## {"pos","yaw"} of the art's list as a frame.
static func frame(row:Dictionary)->Transform3D:
	return Transform3D(Basis(Vector3.UP,deg_to_rad(float(row.yaw))),Vector3(row.pos[0],row.pos[1],row.pos[2]))

## The modelled stall in the loaded zone, or null.
static func stall(key:String)->Node3D:
	var city:=town()
	var path:=str(art(key).get("node",""))
	if city==null or path=="" or not is_instance_valid(city.body):return null
	for content:Node in city.body.get_children():
		var found:=content.get_node_or_null(path) as Node3D
		if found!=null:return found
	return city.body.get_node_or_null(path) as Node3D

## Rows for the counters that should be standing now and are not. A display hangs under its stall and
## leaves with the zone. Its stock stays with the owner that asks here.
static func racks(host:Node,displays:Dictionary,rows:Array[Dictionary])->Array[Dictionary]:
	var out:Array[Dictionary]=[]
	var city:=town()
	if city==null or not host.is_inside_tree() or city.part("shops")==null:return out
	var eye:=host.get_viewport().get_camera_3d()
	if not is_instance_valid(eye) or eye.get_world_3d()!=city.get_world_3d():return out
	for row:Dictionary in rows:
		if is_instance_valid(displays.get(row.id)):continue
		var listed:=art(row.shop)
		if listed.is_empty() or eye.global_position.distance_squared_to(city.data.root+frame(listed.at).origin)>NEAR*NEAR:continue
		var spec:=_mount(row,listed)
		if not spec.is_empty():out.append(spec)
	return out

static func _mount(row:Dictionary,listed:Dictionary)->Dictionary:
	var parent:=stall(row.shop)
	if parent==null or not parent.is_inside_tree() or parent.is_queued_for_deletion():return {}
	for board:Dictionary in listed.counter:
		if not str(board.id).ends_with("/"+str(row.board)):continue
		var rack:=frame(listed.at).affine_inverse()*frame(board)
		rack.origin.y=row.top
		var inside:=rack.affine_inverse()
		var spec:=row.duplicate()
		var up:=Vector3.UP*float(row.top)
		var surfaces:Array[Transform3D]=[]
		var cards:Array[Transform3D]=[]
		var queue:Array[Vector3]=[]
		for i:int in row.slots.size():
			surfaces.append(inside*Transform3D(_pose(int(row.get("lie",{}).get(i,0))),row.slots[i]+up))
			cards.append(inside*Transform3D(rack.basis,Vector3(row.cards[i].x,.002,row.cards[i].y)+up))
		for at:Vector3 in row.queue:queue.append(inside*at)
		spec.merge({"parent":parent,"at":rack.origin,"turn":rack.basis.get_euler().y,"counter":true,"table":false,"title":SHOPS[row.shop].title,
			"columns":row.slots.size(),"spacing":Vector2(.4,.4),"surfaces":surfaces,"cards":cards,"queue":queue},true)
		if row.has("menu"):
			var ids:=PackedStringArray()
			for slug:String in row.menu:ids.append("food:"+slug)
			spec.merge({"ids":ids,"preset":str(row.id).trim_prefix(PREFIX).replace(":","_"),"for_sale":true})
		else:spec.pickup={"place":row.pickup.place,"front":Vector2(queue[0].y,queue[0].z)}
		return spec
	return {}

static func _pose(lie:int)->Basis:
	match lie:
		FLAT:return Basis(Vector3.RIGHT,-PI*.5)
		ALONG,TURNED:return Basis(Vector3.UP,PI*.5)
		POSY:return Basis(Vector3.LEFT,Vector3.BACK,Vector3.UP)
	return Basis.IDENTITY

# ---- books ----

## Today's table, whole rows from the same bundled corpus as the bookshop in town. It starts half the
## catalogue further on, so the two stalls seldom show the same titles.
static func editions(day:int)->PackedStringArray:
	var seen:=LIB.revision
	if _revision!=seen or _lists.is_empty():
		_lists=[LIB.public_editions(false),LIB.public_editions(true)]
		_revision=LIB.revision
	var out:=PackedStringArray()
	for section:int in TITLES.size():
		var titles:=_lists[section]
		for i:int in TITLES[section]:
			out.append("" if i>=titles.size() else titles[posmod(titles.size()/2+day*int(TITLES[section])+i,titles.size())])
	return out

## The displays that sell bound titles, with the name a customer uses for them.
static func bookshops(known:Dictionary)->Dictionary:
	if town()!=null:known[BOOKS]="bookshop"
	return known

# ---- a friend's errand ----

## A friend asked to buy something. Up here she is told how far the counter is, and never the address
## of the market in the valley. Down there she is not offered a counter on the clouds.
## {} when only this city sells it and she is not in it.
static func order(pony:Node3D,request:Dictionary)->Dictionary:
	var city:=town()
	if city==null:return request
	var best:=INF
	var name_:=""
	var others:Array[String]=[]
	for id:String in request.displays:
		var row:=_row(id)
		if row.is_empty():
			others.append(id)
			continue
		var listed:=art(row.shop)
		if listed.is_empty():continue
		var gap:=pony.global_position.distance_to(city.data.root+frame(listed.at)*Vector3(row.queue[0]))
		if gap<best:
			best=gap
			name_=str(SHOPS[row.shop].title)
	if best<=HERE:
		request.counter=roundi(best)
		request.stall=name_
		return request
	request.displays=others
	return request if not others.is_empty() else {}

static func _row(display_id:String)->Dictionary:
	if display_id.begins_with(PREFIX):
		for row:Dictionary in GOODS+FOOD:
			if row.id==display_id:return row
	return {}
