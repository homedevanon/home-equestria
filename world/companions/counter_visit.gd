extends RefCounted
## Local part of buying food. The author chooses where and how to travel.
## A nearby counter owns its advertised portion locations and its entrance.
## Every leg goes through the ordinary coordinator and navigator.
const SALE:=preload("res://world/companions/display_purchase.gd")
const A:=preload("res://world/companions/adapter.gd")
const LIMIT:=SALE.REQUEST.RANGE_METRES
const SUPPORT:=preload("res://world/navigation/streamed_support.gd")


static func _room(service:Node,shelf:Node3D)->Node3D:
	for venue:Node3D in service.get_tree().get_nodes_in_group("walk_in_interiors"):
		if venue.has_method("follow_passage") and venue.has_method("contains") and venue.contains(shelf.global_position):
			return venue
	return null


static func _shop(run:RefCounted,market:Node)->Node3D:
	var closest:=LIMIT
	var answer:Node3D
	for id:String in run.order.displays:
		var shelf:Node3D=market._live_display(id)
		if not is_instance_valid(shelf) or not shelf.is_inside_tree() or shelf.is_queued_for_deletion() or not shelf.has_method("customer_position"):continue
		var dist:float=run.actor.global_position.distance_to(shelf.global_position)
		if dist>closest:continue
		if is_equal_approx(dist,closest) and answer!=null:return null
		answer=shelf
		closest=dist
	return answer


static func start(run:RefCounted,op:Dictionary)->Dictionary:
	var why:=SALE.check_args(run,op)
	if not why.is_empty():return A.fail(why)
	var service:Node=run.service
	if not service.allowed("company") or not service.allowed("places"):return A.fail("permission_revoked")
	var mechanics:Node=service.game.get("mechanics")
	var market:Node=mechanics.get("market") if is_instance_valid(mechanics) else null
	if market==null or not market.economy_on():return A.fail("no_market")
	var shelf:=_shop(run,market)
	if shelf==null:return A.fail("no_counter_nearby")
	var landing:Vector3=run.order.get("last_landing",Vector3.INF)
	run.order.flown_out=landing.is_finite() and landing.distance_to(shelf.global_position)<=LIMIT
	var venue:=_room(service,shelf)
	var passage:Dictionary=venue.follow_passage() if venue!=null else {}
	if venue!=null and (not passage.get("open",false) or venue.get("_working")==true):return A.fail("counter_closed")
	var here:Vector3=run.actor.global_position
	var inbound:Array[Vector3]=[]
	var outbound:Array[Vector3]=[]
	if venue!=null and not venue.contains(here):
		var approach:Vector3=passage.sill+passage.out*2.10
		var aisle:Vector3=passage.sill-passage.out*2.63
		inbound.append_array([approach,aisle])
		outbound.append_array([aisle,approach,here])
	var at:Vector3=shelf.customer_position(run.order.product)
	if not at.is_finite():return A.fail("wrong_item")
	inbound.append(at)
	op.purchase=true
	op.shop=weakref(shelf)
	op.store=weakref(market)
	if venue!=null:op.venue=weakref(venue)
	op.targets=inbound
	op.outbound=outbound
	op.step=0
	op.phase="enter"
	op.result=""
	op.deadline=service.now+110.
	return _advance(run,op)


static func _advance(run:RefCounted,op:Dictionary)->Dictionary:
	var service:Node=run.service
	var actor:Node3D=run.actor
	var shelf:Node3D=op.shop.get_ref()
	var market:Node=op.store.get_ref()
	if not is_instance_valid(shelf) or not is_instance_valid(market) or not shelf.is_inside_tree() or shelf.is_queued_for_deletion():return A.fail("target_changed")
	if market._live_display(shelf.display_id)!=shelf:return A.fail("target_changed")
	var venue:Node3D=op.venue.get_ref() if op.has("venue") else null
	if op.has("venue") and (venue==null or not venue.is_inside_tree()):return A.fail("target_changed")
	while not op.targets.is_empty():
		var target:Vector3=op.targets.pop_front()
		if actor.global_position.distance_to(target)<.54:continue
		var nav:Node=actor.get_node_or_null("Navigator")
		if nav==null:return A.fail("no_path")
		var feet:Vector3=nav.command_target_floor(target+Vector3.UP*.16)
		# An absent physics column outside the camera window can still
		# have loaded, dry walkable terrain. A real obstruction wins.
		# This chooses only a goal. The navigator must find and walk a route.
		if not feet.is_finite() and actor is CharacterBody3D:
			feet=SUPPORT.footprint(actor,target,[actor.get_rid()])
		if not feet.is_finite() or absf(feet.y-target.y)>.46 or feet.distance_to(target)>.8:return A.fail("no_safe_footing")
		var token:String=run.view.issue("fixture",shelf,{"front":feet})
		if token.is_empty():return A.fail("limit")
		op.step+=1
		op.walk={"key":op.key+"_walk"+str(op.step),"args":{"target":token},"tool":"approach"}
		var result:Dictionary=service.company.start(run,op.walk)
		if result.status!="ok":return result
		op.erase("walk")
	if op.phase=="exit":
		if not str(op.result).is_empty():return A.fail(op.result)
		if venue!=null and not op.outbound.is_empty() and venue.contains(actor.global_position):return A.fail("still_inside")
		return A.ok(true,"bought_"+str(run.order.amount))
	if venue!=null:
		if not venue.contains(actor.global_position):return A.fail("out_of_reach")
		if not venue.business_open or venue.get("_working")==true:op.result="counter_closed"
	if op.phase=="enter" and op.result=="":
		var quote:=SALE.quote(run,market,shelf)
		if quote.has("error"):op.result=quote.error
		else:
			op.quote=quote
			op.phase="checkout"
			op.ready=service.now+.62
			run._debug("Counter","%d available at %d bits each"%[quote.amount,quote.price])
			return A.pending()
	if op.phase=="checkout" and op.result=="":
		if service.now<op.ready:return A.pending()
		op.result=SALE.checkout(run,market,shelf,op.quote)
		if not run.matches():return A.fail("cancelled")
	if op.result!="":run.order.failure=op.result
	op.phase="exit"
	op.targets=op.outbound.duplicate()
	return _advance(run,op)


static func poll(run:RefCounted,op:Dictionary)->Dictionary:
	if not SALE.permitted(run) or not run.service.allowed("company") or not run.service.allowed("places"):return A.fail("permission_revoked")
	if op.has("walk"):
		var moved:Dictionary=run.service.company.poll(run,op.walk)
		if moved.status!="ok":return moved
		op.erase("walk")
	return _advance(run,op)
