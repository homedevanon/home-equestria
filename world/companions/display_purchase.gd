extends RefCounted
## A sale of distinct, physical items on one registered display.
## The public menu can lead a pony to the counter. Only here, in reach,
## can the actor see which portions remain and commit an exact trade.
const STOCK:=preload("res://world/companions/provisions.gd")
const REQUEST:=preload("res://world/companions/shop_request.gd")
const CASH:=preload("res://world/mechanics/ledger.gd")
const HAND:=preload("res://world/mechanics/hand_over.gd")
const VIEW:=preload("res://world/companions/observations.gd")
const TX:=preload("res://world/companions/transactions.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const MAX_PARCELS:=12


static func permitted(run:RefCounted)->bool:
	var service:Node=run.service
	return run.origin=="request" and run.retries==0 and not run.spoken_group and run.spoken_turn>=0 and not run.asked_aloud \
		and not run.order.is_empty() and not run.waiting_price and (run.order.limit>0 or run.order.get("collect",false) and not run.directed) and run.matches() \
		and is_instance_valid(service.player()) and run.order.viewer.get_ref()==service.player() \
		and service.runs.get(run.id)==run and service.allowed("stations") and service.allowed("kitchen") \
		and not service.interrupted(run.id,run.actor) and service.awake()


static func check_args(run:RefCounted,op:Dictionary)->String:
	if not permitted(run):return "permission_revoked"
	var request:Dictionary=run.order
	if op.args.get("item")!=request.item:return "wrong_item"
	if op.tool=="give_item":
		if op.args.get("to")!="player":return "wrong_recipient"
		if op.args.get("amount")!=request.share:return "wrong_amount"
	else:
		if request.get("collect",false):return "permission_revoked"
		if op.args.get("amount")!=request.amount:return "wrong_amount"
		if run.spent:return "already_done"
	return ""


static func _unit(market:Node,shelf:Node3D,request:Dictionary)->int:
	var list_price:=FOOD.price_bits(request.product) if FOOD.has(request.product) else REQUEST.ITEMS.price_bits(request.product)
	return market.price_for(shelf.display_id,request.product,list_price)


static func _lines(shelf:Node3D,request:Dictionary,actor:Node3D,market:Node)->Dictionary:
	var eligible:={}
	for row:Array in market.stock_rows(shelf.display_id):
		if REQUEST.MARKET.ITEM_CATALOG.canonical(row[1])==request.product:
			eligible[row[0]]=true
	var result:={}
	var matching:=0
	for sale:Dictionary in shelf.stock_rows():
		if not eligible.has(sale.key) or REQUEST.MARKET.ITEM_CATALOG.canonical(sale.id)!=request.product:continue
		var body:Node3D=sale.node
		if not is_instance_valid(body) or body.get_parent()!=shelf or not body.is_inside_tree() or body.is_queued_for_deletion():continue
		if not body.is_visible_in_tree() or body.get_meta("item_id","")!=request.product:continue
		if FOOD.has(request.product):
			if not body.is_in_group("world_food") or not body.get_meta("food_for_sale",false) or body.get_meta("food_claiming",false):continue
		else:
			if not REQUEST.ITEMS.sellable(request.product) or request.share!=request.amount:continue
			if not body.is_in_group("shop_items") or not body.get_meta("for_sale",false) or body.get_meta("shop_claiming",false):continue
			if body.get_meta("shop_key","")!=sale.key or shelf._items.get(sale.key)!=body:continue
		matching+=1
		if not STOCK.can_reach(actor,{"product":body}):continue
		result[sale.key]=body.get_instance_id()
		if result.size()==request.amount:return {"keys":result}
	return {"error":"out_of_stock" if matching<request.amount else "out_of_reach"}


static func quote(run:RefCounted,market:Node,shelf:Node3D)->Dictionary:
	if not permitted(run) or run.spent or run.order.get("collect",false):return {"error":"permission_revoked"}
	var order:Dictionary=run.order
	if not is_instance_valid(market) or not market.economy_on():return {"error":"no_market"}
	if not is_instance_valid(shelf) or not shelf.is_inside_tree() or shelf.is_queued_for_deletion() or not shelf.has_method("publish_sale"):return {"error":"target_changed"}
	if not shelf.display_id in order.displays or market._live_display(shelf.display_id)!=shelf or not shelf.for_sale:return {"error":"target_changed"}
	var seller:=REQUEST.MARKET.seller_for(shelf.display_id)
	if not CASH.valid_endpoint(seller) or seller in [run.id,CASH.PLAYER]:return {"error":"permission_revoked"}
	var price:=_unit(market,shelf,order)
	if price<=0 or price*int(order.amount)>int(order.limit):return {"error":"over_budget"}
	var rows:=_lines(shelf,order,run.actor,market)
	if rows.has("error"):return rows
	return {"display":shelf.display_id,"actor":run.id,"owner":shelf.get_instance_id(),"seller":seller,"product":order.product,
		"price":price,"amount":order.amount,"keys":rows["keys"]}


static func checkout(run:RefCounted,market:Node,shelf:Node3D,expected:Dictionary)->String:
	var service:Node=run.service
	var game:Node=service.game
	var order:Dictionary=run.order
	if run.spent or service.transfers.receipts.has(order.receipt) or CASH.receipt_done(game,order.receipt):return "already_done"
	var deal:=quote(run,market,shelf)
	if deal.has("error"):return deal.error
	if deal!=expected:return "target_changed"
	var total:int=deal.amount*deal.price
	if CASH.balance(game,run.id)<total:return "unaffordable"
	var keys:Array=deal["keys"].keys()
	var section:="food" if FOOD.has(deal.product) else "shops"
	var debit_stock:=func(stock:Dictionary)->String:
		if not stock.get("displays") is Dictionary:return "save_failed"
		# ShopWorld writes changed shelves only. A first sale may introduce
		# an empty row only after confirming the live shelf is pristine.
		if section=="shops" and not stock.displays.has(deal.display):
			if not shelf.snapshot().taken.is_empty():return "target_changed"
			stock.displays[deal.display]={"display_id":deal.display,"taken":[]}
		if not stock.displays.get(deal.display) is Dictionary:return "target_changed"
		var row:Dictionary=stock.displays[deal.display]
		if section=="shops" and row!=shelf.snapshot():return "target_changed"
		if row.get("display_id")!=deal.display or not row.get("taken") is Array:return "target_changed"
		for k:String in keys:
			if k in row.taken:return "target_changed"
			row.taken.append(k)
		return ""
	var settlement:=func(pay:Callable)->String:
		var stage:=func(records:Dictionary,state:Dictionary,_bag:RefCounted)->String:
			var row:=STOCK.edit(records,run.id)
			var parcels:Variant=row.get("parcels",{})
			if not parcels is Dictionary or parcels.size()>=MAX_PARCELS:return "no_space"
			if parcels.has(order.receipt):return "already_done"
			if not REQUEST.reserved(records,run.id,order).is_empty():return "awaiting_collection"
			if section=="food":
				for i in deal.amount:
					if not STOCK.room_for(row,deal.product):return "no_space"
					row.stock[deal.product]=int(row.stock.get(deal.product,0))+1
				# Only the buyer's retained portion is a usable supply.
				row.stock[deal.product]-=int(order.share)
			elif deal.amount!=order.share or not STOCK.room_for(row,deal.product):return "no_space"
			row.parcels=parcels
			row.parcels[order.receipt]={"product":deal.product,"count":int(order.share),"recipient":"player","seller":deal.seller}
			pay.call(state)
			return ""
		return service.transfers.commit(order.receipt,"purchase",stage,Callable(),"",debit_stock,section)
	var err:=CASH.transfer(game,run.id,deal.seller,total,"sale",{"receipt":order.receipt,"item":deal.product,
		"companion_settlement":settlement,"facts":[["bought",{"actor":run.id,"target":deal.seller,"item":deal.product,"count":deal.amount,"amount":total,"ref":deal.display}]]})
	if not err.is_empty():return err if err in ["busy","save_failed","target_changed","no_space","already_done"] else "payment_failed"
	# GameSaves performs the checkpoint synchronously. No world tick can
	# intervene between the identity check above and this publication.
	run.spent=true
	order.paid=total
	shelf.publish_sale(keys)
	service.trace(run.id,"purchase","bought_"+str(order.amount))
	run._debug("Purchase","%d × %s · %d bits"%[order.amount,order.item,total])
	return ""


static func deliver(run:RefCounted,op:Dictionary,reach_metres:float)->String:
	var check:=check_args(run,op)
	if not check.is_empty():return check
	var service:Node=run.service
	var order:Dictionary=run.order
	if not run.spent and not order.get("collect",false):return "not_purchased"
	if order.get("delivered",false):return "already_done"
	var receiver:Node3D=service.player()
	var reach:=VIEW.player_reach(run.actor,receiver,reach_metres)
	if not reach.is_empty():return reach
	var start:Vector3=run.actor.global_position+Vector3.UP*.86
	var end:Vector3=receiver.global_position
	var wall:=PhysicsRayQueryParameters3D.create(start,end,1)
	if not run.actor.get_world_3d().direct_space_state.intersect_ray(wall).is_empty():return "out_of_sight"
	var granted:={}
	var give:=func(records:Dictionary,_state:Dictionary,bag:RefCounted)->String:
		var row:=STOCK.edit(records,run.id)
		if not row.get("parcels") is Dictionary:return "missing_item"
		var parcel:Variant=row.parcels.get(order.receipt)
		if not parcel is Dictionary or parcel.get("product")!=order.product or parcel.get("recipient")!="player" or parcel.get("count")!=order.share:return "missing_item"
		granted.slot=bag.grant(order.product,int(order.share))
		if granted.slot<0:return "no_space"
		row.parcels.erase(order.receipt)
		if row.parcels.is_empty():row.erase("parcels")
		return ""
	var err:String=service.transfers.commit(op.receipt,"give_item",give)
	if not err.is_empty():return err
	order.delivered=true
	var where:=HAND.take_granted(service.game.inventory,granted.slot) if service.controls.input_ready() else "briefcase"
	service.hint.emit(run.id,"%d × %s"%[order.share,REQUEST.MARKET.ITEM_CATALOG.definition(order.product).name]+(" · In hand" if where=="hand" else " · In your briefcase"))
	return ""
