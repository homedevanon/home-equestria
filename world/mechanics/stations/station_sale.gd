extends RefCounted
## A physical counter may publish a finite lot of an ordinary catalogue
## food for any actor. The same quote, payment and delivery apply to a
## click, a grip or a checked program. No direct writes to scene stock.
const CASH:=preload("res://world/mechanics/ledger.gd")
const STORE:=preload("res://world/inventory/inventory_store.gd")
const STOCK:=preload("res://world/companions/provisions.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const TX:=preload("res://world/companions/transactions.gd")
const OPTIONS:=preload("res://world/mechanics/stations/station_choices.gd")
const MAX_LOTS:=256


static func quote(service:Node,lot:String,seller:String,item:String,price:int,initial:int,delivery_day:=-1)->Dictionary:
	if not OPTIONS.label(lot) or not CASH.valid_endpoint(seller) or not seller.begins_with(CASH.BUSINESS):return {}
	if not FOOD.has(item) or FOOD.retired(item) or FOOD.is_empty_container(item):return {}
	if not is_instance_valid(service) or initial<0 or initial>9999 or price<1 or price>9999:return {}
	item=STORE.CATALOG.canonical(item)
	var record:Variant=service.transfers.records.get("station_lots",{}).get(lot)
	var left:=initial
	if record!=null:
		if not record is Dictionary or record.get("product")!=item or record.get("seller")!=seller:return {}
		var n:Variant=record.get("count")
		if not (n is int or n is float) or not is_finite(float(n)) or n<0 or n>9999 or int(n)!=n:return {}
		var previous:Variant=record.get("delivery_day",-1)
		if not (previous is float or previous is int) or not is_finite(float(previous)) or int(previous)!=previous:return {}
		if delivery_day<int(previous):return {}
		if delivery_day==int(previous):left=int(n)
	return {"delivery_day":delivery_day,"mode":"purchase","action":"buy","available":left>0,"stock":left,"item":FOOD.slug(item).replace("-","_"),
		"product":item,"price":price,"seller":seller,"lot":lot}


static func _store(records:Dictionary,bag:RefCounted,id:String,item:String,number:int,charge:int)->String:
	if id==CASH.PLAYER:
		if bag.bits<charge:return "unaffordable"
		for i in number:
			var at:=STORE._place(bag.slots,item,-1)
			if at<0:return "no_space"
			STORE._add_unit(bag.slots,at,{"id":item})
		bag.bits-=charge
	else:
		var supplies:=STOCK.edit(records,id)
		for i in number:
			if not STOCK.room_for(supplies,item):return "no_space"
			supplies.stock[item]=int(supplies.stock.get(item,0))+1
	return ""


static func purchase(service:Node,id:String,row:Dictionary,offered:Dictionary,amount:int,price:int,receipt:String)->String:
	if not is_instance_valid(service) or not is_instance_valid(row.get("station")) or not CASH.valid_endpoint(id):return "target_changed"
	if id!=CASH.PLAYER and (not CASH._is_pony(id) or not is_instance_valid(service.actor(id))):return "permission_revoked"
	if service.transfers.receipts.has(receipt) or CASH.receipt_done(service.game,receipt):return "already_done"
	if amount<1 or amount>8 or price<1 or price>9999 or receipt.length()!=24 or not receipt.is_valid_hex_number(false):return "bad_arguments"
	var current:=OPTIONS.entry(row.station,id,row.key)
	if current.is_empty() or current.node!=row.node or current.kind!=row.kind:return "target_changed"
	var deal:=OPTIONS.select(current,"buy")
	if deal.is_empty() or deal.mode!="purchase":return "unavailable"
	if not deal.allowed or offered.get("allowed",true)!=true:return "permission_revoked"
	for key:String in ["seller","lot","item","product"]:
		if not deal.has(key) or deal[key]!=offered.get(key):return "target_changed"
	if deal.get("delivery_day",-1)!=offered.get("delivery_day",-1):return "target_changed"
	if deal.price!=price or price!=offered.get("price"):return "changed_price"
	if not deal.available or deal.stock<amount:return "out_of_stock"
	if not FOOD.has(deal.product) or FOOD.retired(deal.product) or FOOD.is_empty_container(deal.product):return "unavailable"
	if not deal.seller.begins_with(CASH.BUSINESS) or FOOD.slug(deal.product).replace("-","_")!=deal.item:return "unavailable"
	var cost:=price*amount
	if CASH.balance(service.game,id)<cost:return "unaffordable"
	var settle:=func(stage_payment:Callable)->String:
		var stage:=func(records:Dictionary,context:Dictionary,bag:RefCounted)->String:
			var lots:Dictionary=records.get("station_lots",{})
			if lots.size()>=MAX_LOTS and deal.lot not in lots:return "no_space"
			if lots.has(deal.lot):
				var old:Variant=lots[deal.lot]
				if not old is Dictionary or old.get("seller")!=deal.seller or old.get("product")!=deal.product:return "target_changed"
				var batch:int=int(deal.get("delivery_day",-1))
				var last_delivery:int=int(old.get("delivery_day",-1))
				if last_delivery>batch:return "target_changed"
				if batch==last_delivery and old.get("count")!=deal.stock:return "out_of_stock"
			var reason:=_store(records,bag,id,deal.product,amount,cost)
			if reason!="":return reason
			lots[deal.lot]={"seller":deal.seller,"product":deal.product,"count":deal.stock-amount}
			if deal.get("delivery_day",-1)>=0:lots[deal.lot].delivery_day=deal.delivery_day
			records.station_lots=lots
			stage_payment.call(context)
			return ""
		return service.transfers.commit(receipt,"station_purchase",stage)
	var sale:={"actor":id,"target":deal.seller,"item":deal.product,"count":amount,"amount":cost,"ref":deal.lot}
	var status:=CASH.transfer(service.game,id,deal.seller,cost,"sale",{"receipt":receipt,"item":deal.product,"cap":false,
		"station_settlement":settle,"facts":[["bought",sale]]})
	if status in ["","busy","out_of_stock","no_space","target_changed","save_failed","unaffordable"]:return status
	return "unavailable"
