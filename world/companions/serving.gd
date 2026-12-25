extends Node3D
## A serving on the real worktop. Ledger ownership remains with the
## cook until the handoff commit succeeds. Never spawn a loose copy.
const MODEL:=preload("res://world/food/food_catalog.gd")
const SHAPE:=preload("res://world/food/food_interaction.gd")
const RECIPE:=preload("res://world/cooking/cooking_recipes.gd")
const HELD:=preload("res://world/mechanics/stations/held_items.gd")
const HAND:=preload("res://world/mechanics/hand_over.gd")
const STOCK:=preload("res://world/companions/provisions.gd")
const TX:=preload("res://world/companions/transactions.gd")
const GOODS:=preload("res://world/mechanics/gifts/belongings.gd")
const STOVE:=preload("res://world/life/day/actions/cook_at_home.gd")
var owner_id:=""
var serial:=""
var item:=""
var meal:Node3D
var service:Node
var counter:Node3D
var radius:=0.
var centre:=Vector3.ZERO
var _support:WeakRef
var _surface:WeakRef
var _basis:Transform3D



static func serial_of(row:Dictionary)->String:
	var receipt:Variant=row.get("receipt")
	var part:Variant=row.get("portion")
	if not receipt is String or receipt.length()!=24 or not receipt.is_valid_hex_number(false):return ""
	if not (part is int or part is float) or part<0 or part>7 or floorf(part)!=part:return ""
	return receipt+"_"+str(int(part))


static func _level(station:Node3D,origin:Vector3,body:Node3D)->float:
	var space:=station.get_world_3d().direct_space_state
	var at:=station.to_global(origin)
	var hit:=space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*.29,at-Vector3.UP*.11,1))
	if hit.get("collider")!=body or hit.normal.y<.985:return INF
	return station.to_local(hit.position).y


static func _can_rest(station:Node3D,at:Vector3,body:Node3D,extent:float,box:AABB)->bool:
	for step:Vector3 in [Vector3.ZERO,Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK,Vector3(-.707,0.,-.707),Vector3(.707,0.,-.707),Vector3(-.707,0.,.707),Vector3(.707,0.,.707)]:
		if absf(_level(station,at+extent*step,body)-at.y)>.006:return false
	var pose:=Transform3D(station.global_basis.orthonormalized(),station.to_global(at)+Vector3.UP*.008)
	return GOODS._clear(station.get_world_3d().direct_space_state,pose,box)


## Search the worktop from its free edge inward. Every point and rim
## must touch the authored countertop triangles. Reject the tap, sink,
## pan, other servings and objects left there by the player.
static func spot(station:Node3D,food:String,used:Array)->Dictionary:
	var kitchen:=station.get_parent()
	var solid:=kitchen.get_node_or_null("CookingCounterSolid") as Node3D
	if solid==null or not SHAPE.has(food):return {}
	var box:=SHAPE.item_bounds(food)
	var radius_m:=maxf(box.size.x,box.size.z)*.5+.008
	box.position.y=0.
	var pan:Vector3=station.pan.position
	var compact:=pan.x>-.45
	var deep:=.277 if compact else .382
	var edge:=.595 if compact else .87
	var left:float=pan.x+.20+radius_m
	var max_x:float=edge-radius_m
	var z:=deep-radius_m
	# The working surface is below the raised burner. Measure it.
	# Houses can carry another revision of the same furniture, and
	# using the pan's offset as a height estimate can leave food in air.
	var expected:=pan.y-.04
	var tests:=0
	while z>=-deep+radius_m:
		var x:=left
		while x<=max_x:
			var p:=Vector3(x,expected,z)
			if _gap(p,radius_m,used):
				tests+=1
				if tests>128:return {}
				p.y=_level(station,p,solid)
				if p.y>pan.y-.02 or p.y<pan.y-.07:
					x+=.035
					continue
				if _can_rest(station,p,solid,radius_m,box):return {"at":p,"radius":radius_m}
			x+=.017 if compact else .035
		z-=.026 if compact else .035
	return {}


static func _gap(p:Vector3,r:float,used:Array)->bool:
	for other:Dictionary in used:
		var separation:float=r+other.radius+.011
		if Vector2(p.x-other.at.x,p.z-other.at.z).length_squared()<separation*separation:return false
	return true


## The compact worktop may have no gap between a burner and a sink.
## Try the centre and a bounded grid of real, unobstructed table positions.
## Both the actual cook and the stove's normal stance must reach the spot.
## Reload cannot extend that reach or move the dish to a different table.
static func at_table(display:RefCounted,station:Node3D,food:String,used:Array,tops:Array,eye:Vector3,saved_key:="")->Dictionary:
	if not SHAPE.has(food):return {}
	var box:=SHAPE.item_bounds(food)
	box.position.y=0.
	var r:=maxf(box.size.x,box.size.z)*.5+.008
	var front:=STOVE.stove_front(station)+Vector3.UP*.9
	var space:=station.get_world_3d().direct_space_state
	for top:Dictionary in tops:
		if saved_key!="" and top.key!=saved_key:continue
		if minf(top.width,top.depth)<2.*r:continue
		# A three by three grid is enough for the eight-portion limit.
		var dx:=minf(float(top.width)*.5-r,2.*r+.023)
		var dz:=minf(float(top.depth)*.5-r,2.*r+.023)
		for offset:Vector2 in [Vector2.ZERO,Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN,Vector2(1,1),Vector2(1,-1),Vector2(-1,-1),Vector2(-1,1)]:
			var world:Vector3=top.top+top.basis*Vector3(dx*offset.x,0.,dz*offset.y)
			if front.distance_to(world)>1.92 or eye.distance_to(world)>1.92:continue
			var p:=station.to_local(world)
			if not _gap(p,r,used):continue
			var pose:=Transform3D(station.global_basis.orthonormalized(),world+Vector3.UP*.008)
			if display.check_pose(top,pose,box)!="":continue
			if not _can_rest(station,p,top.body,r,box):continue
			var aim:=pose.origin+Vector3.UP*box.size.y*.6
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(eye,aim,1)).is_empty():continue
			if not eye.is_equal_approx(front) and not space.intersect_ray(PhysicsRayQueryParameters3D.create(front,aim,1)).is_empty():continue
			return {"at":p,"radius":r,"table":top.key,"shape":top.shape,"furniture":top.furniture}
	return {}


func supported()->bool:
	if _support==null:return true
	var shape:CollisionShape3D=_support.get_ref()
	var furniture:Node3D=_surface.get_ref()
	if not is_instance_valid(furniture) or not furniture.is_inside_tree() or furniture.is_queued_for_deletion() or furniture.has_meta("occupied_top"):return false
	if not is_instance_valid(shape) or not shape.is_inside_tree() or shape.disabled or shape.is_queued_for_deletion():return false
	if not _basis.is_equal_approx(shape.global_transform) or not is_instance_valid(counter):return false
	var body:=shape.get_parent() as StaticBody3D
	if not is_instance_valid(body) or body.is_queued_for_deletion() or (body.collision_layer&1)==0:return false
	var box:=SHAPE.item_bounds(item)
	box.position.y=0.
	return _can_rest(counter,centre,body,radius,box)


func present(s:Node,cook:String,station:Node3D,dish:Dictionary,where:Dictionary)->bool:
	service=s
	counter=station
	owner_id=cook
	serial=serial_of(dish)
	item=dish.id
	var scene:=MODEL.scene(item)
	if scene==null or serial.is_empty():return false
	meal=scene.instantiate()
	if not meal.prepare():
		meal.free()
		return false
	add_child(meal)
	radius=where.radius
	centre=where.at
	if where.has("table"):
		_support=weakref(where.shape)
		_surface=weakref(where.furniture)
		_basis=where.shape.global_transform
	counter.add_child(self)
	global_transform=Transform3D(station.global_basis.orthonormalized(),station.to_global(centre))
	meal.position.y=SHAPE.rest_height(item,Basis.IDENTITY)
	add_to_group("mechanics_station_nodes")
	return true


func dismiss()->void:
	if is_queued_for_deletion():return
	hide()
	if is_in_group("mechanics_station_nodes"):remove_from_group("mechanics_station_nodes")
	queue_free()


func _home()->String:
	if not is_instance_valid(service):return ""
	var house:Node3D=service.home(owner_id)
	if not is_instance_valid(house) or STOVE.stove_of(house)!=counter:return ""
	return str(house.place_id())


static func eligible(row:Dictionary,site:String,day:int)->bool:
	return not site.is_empty() and row.get("set_out")==site and row.get("day")==day and row.get("id") is String and not RECIPE.named(row.id).is_empty() and not serial_of(row).is_empty()


func station_hint(ui:Node,side:String)->Dictionary:
	if not is_visible_in_tree() or not is_instance_valid(meal) or not is_instance_valid(service) or not service.allowed("kitchen"):return {}
	if not service.awake() or ui.hand_busy(side):return {}
	var at:=to_global(Vector3.UP*(.014+SHAPE.item_bounds(item).size.y*.5))
	var reach:Vector3
	if side=="desktop":
		if not HELD.looking_at(ui,at,maxf(radius,.072),2.25):return {}
		reach=ui.camera.global_position
	else:
		reach=HELD.point(ui,side)
		if not reach.is_finite() or reach.distance_to(at)>.17:return {}
	if not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(reach,at,1)).is_empty():return {}
	if not supported():return {}
	var site:=_home()
	for dish:Dictionary in STOCK.read(service.transfers.records,owner_id).dishes:
		if dish.id==item and serial_of(dish)==serial and eligible(dish,site,service.day()):
			return {"target":self,"point":at,"text":("Click" if side=="desktop" else "Grip")+" · Take "+RECIPE.named(item).name,"outline":meal}
	return {}


func take()->Dictionary:
	if not is_instance_valid(service) or not service.awake() or not service.allowed("kitchen"):return {}
	if not supported():return {}
	var site:=_home()
	var result:={}
	var stage:=func(records:Dictionary,_context:Dictionary,bag:RefCounted)->String:
		var row:=STOCK.edit(records,owner_id)
		for i in row.dishes.size():
			var dish:Dictionary=row.dishes[i]
			if dish.id!=item or serial_of(dish)!=serial or not eligible(dish,site,service.day()):continue
			var slot:int=bag.grant(item)
			if slot<0:return "no_space"
			result.slot=slot
			row.dishes.remove_at(i)
			STOCK.tally(row,dish.get("receipt"),"taken")
			return ""
		return "target_changed"
	var status:String=service.transfers.commit(TX.key(),"take_serving",stage)
	if status!="":return {"error":status}
	dismiss()
	return result


func station_use(ui:Node,side:String,down:bool)->bool:
	if not down:return true
	if station_hint(ui,side).is_empty():return false
	var taken:=take()
	if taken.has("slot"):HAND.take_granted(ui,taken.slot,side)
	else:service.hint.emit(owner_id,"No room in your briefcase." if taken.get("error")=="no_space" else "That serving stayed on the counter.")
	return true
