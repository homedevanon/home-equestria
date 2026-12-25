extends RefCounted
## One action on a detached briefcase snapshot. Changing the contents of
## a rack, dressing, and taking payment each publish once or have no effect.
## The caller resolves the physical rail anew for each button or touch.
const PIECE := preload("res://world/customization/thread/piece.gd")
const RAIL := preload("res://world/customization/thread/rail.gd")
const FULL := "No room in the briefcase. Nothing changed."
const HUNG := "This wardrobe is full. Nothing changed."
const STALE := "That piece has moved."
const BUSY := "Put down the garment first."
const READ_ONLY := "Clothes cannot be saved right now."
const LAYER := "The vest goes over a day shirt. Remove the vest before changing to the suit."
const ROUTE := "Go to a wardrobe to do that."
var store:RefCounted
var profile:RefCounted
var site:String
var plan:Dictionary
var slots:Array
var held:Dictionary
var balance:int
var missing:=PackedStringArray()
var result:=""
var delivered:=""


func _init(bag:RefCounted,clothing:RefCounted,where:="")->void:
	store=bag
	profile=clothing
	site=where if RAIL.room(where) else ""
	_read()


func _read()->void:
	plan=RAIL.fresh(profile.saved) if store.tailoring.is_empty() else store.tailoring.duplicate(true)
	slots=store.slots.duplicate(true)
	held=store.loans.duplicate(true)
	balance=store.bits
	result=""
	missing.clear()
	delivered=""


func accessible()->bool:
	return store.writable and profile.writable and not profile.bathing


func _write()->String:
	if not accessible():return READ_ONLY
	if not PIECE.compatible(plan.wear):return LAYER
	if not store._save_case(slots,held,balance,plan):
		result=store.last_error if not store.last_error.is_empty() else READ_ONLY
		return result
	return ""


func enter()->String:
	_read()
	if site.is_empty():return ROUTE
	if not accessible():return READ_ONLY
	if plan.unpacked.is_empty() and not store.tailoring.is_empty():return ""
	for id:String in plan.unpacked:
		var error:=_put(id,true)
		if not error.is_empty():return error
	plan.unpacked.clear()
	return _write()


func rack()->Array:
	return plan.racks.get(site,[])


func _slot_of(item:String)->int:
	return slots.find_custom(func(row:Dictionary)->bool:return row.get("id","")==item)


func _reserved(index:int)->bool:
	for loan:Dictionary in held.values():
		if loan.slot==index and loan.get("equipped",false):return true
	return false


func _put(item:String,hang:bool,prefer:=-1)->String:
	if item.is_empty():return ""
	if hang:
		if site.is_empty():return ROUTE
		if rack().size()>=RAIL.CAPACITY:return HUNG
		if not plan.racks.has(site) and plan.racks.size()>=RAIL.MAX_SITES:return "Store this in a wardrobe you already use."
		plan.racks.get_or_add(site,[]).append(item)
		return ""
	var slot:=prefer if prefer>=0 and prefer<slots.size() and slots[prefer].is_empty() else slots.find({})
	if slot<0:return FULL
	slots[slot]={"id":item,"count":1}
	return ""


## A token is authority only for the same item that is still in this
## hand. Equipped quick slots lend a reference. A loose item owns a unit.
func _take(item:String,token:="")->String:
	var at:=_slot_of(item)
	if token!="":
		var loan:Dictionary=held.get(token,{})
		if loan.get("id","")!=item or loan.has("world_transform"):return STALE
		if loan.get("equipped",false):
			if at!=int(loan.slot) or at<0:return STALE
			slots[at]={}
		held.erase(token)
		return ""
	if at>=0:
		if _reserved(at):return BUSY
		slots[at]={}
		return ""
	if not site.is_empty() and item in rack():
		rack().erase(item)
		return ""
	return STALE


## Briefcase and direct hand use both work on the road. Wearing a
## replacement frees its pocket before the old piece needs that pocket.
func wear(item:String,token:="")->String:
	_read()
	if not PIECE.valid(item):return STALE
	var slot:=PIECE.slot(item)
	if slot=="shoes" and profile.saved.get("wing_sandals",false):return "Take off the wing sandals at a wardrobe first."
	var previous:String=plan.wear.get(slot,"")
	var prefer:=_slot_of(item)
	if not token.is_empty():prefer=int(held.get(token,{}).get("slot",-1))
	var error:=_take(item,token)
	if error!="":return error
	plan.wear[slot]=item
	if not PIECE.compatible(plan.wear):return LAYER
	error=_put(previous,not site.is_empty(),prefer)
	if error!="":return error
	return _write()


func take_off(item:String,to_case:=false)->String:
	_read()
	if not PIECE.valid(item):return STALE
	var slot:=PIECE.slot(item)
	if plan.wear.get(slot,"")!=item:return STALE
	plan.wear.erase(slot)
	if not PIECE.compatible(plan.wear):return LAYER
	var error:=_put(item,not to_case)
	if error!="":return error
	return _write()


func transfer(item:String,into_case:bool)->String:
	_read()
	if site.is_empty():return ROUTE
	if not PIECE.valid(item):return STALE
	if (item in rack())!=into_case:return STALE
	var error:=_take(item)
	if error!="":return error
	error=_put(item,not into_case)
	if error!="":return error
	return _write()


func remember(index:int)->String:
	_read()
	if site.is_empty() or index<0 or index>=RAIL.SAVED:return ROUTE
	var outfit:={}
	for slot:String in plan.wear:outfit[slot]=PIECE.serial(plan.wear[slot])
	var list:Array=plan.looks.get_or_add(site,[])
	while list.size()<=index:list.append(null)
	list[index]=outfit
	return _write()


func look(index:int)->Variant:
	var list:Array=plan.looks.get(site,[])
	return list[index] if index>=0 and index<list.size() else null


func _find(uid:String)->String:
	for id:String in plan.wear.values():
		if PIECE.serial(id)==uid:return id
	for id:String in rack():
		if PIECE.serial(id)==uid:return id
	for i in slots.size():
		var item:String=slots[i].get("id","")
		if PIECE.serial(item)==uid and not _reserved(i):return item
	return ""


## A missing shirt leaves a gap. Do not substitute another copy with
## the same pattern. Remove incoming pieces before hanging outgoing ones.
func recall(index:int)->String:
	_read()
	if site.is_empty():return ROUTE
	var outfit:Variant=look(index)
	if not outfit is Dictionary:return "Save a look here first."
	var result_set:={}
	for slot:String in PIECE.SLOTS:
		if not outfit.has(slot):continue
		var item:=_find(outfit[slot])
		if item.is_empty() or PIECE.slot(item)!=slot:
			missing.append(slot)
			continue
		result_set[slot]=item
	if not PIECE.compatible(result_set):
		missing.append("coat (needs shirt)")
		result_set.erase("coat")
	if result_set.has("shoes") and profile.saved.get("wing_sandals",false):return "Take off the wing sandals first."
	for slot:String in result_set:
		if result_set[slot]==plan.wear.get(slot):continue
		var error:=_take(result_set[slot])
		if error!="":return error
	for slot:String in plan.wear:
		var item:String=plan.wear[slot]
		if result_set.get(slot)==item:continue
		var error:=_put(item,true)
		if error!="":return error
	plan.wear=result_set
	return _write()


## Use the item itself to identify alternatives. This also works on
## an old checkpoint without activating the separate clothing slots.
func in_case()->Array[String]:
	var list:Array[String]=[]
	for i in slots.size():
		var id:String=slots[i].get("id","")
		if PIECE.valid(id) and not _reserved(i):list.append(id)
	return list


func purchase(item:String,put_on:=false,save_print:=Callable())->String:
	_read()
	if not accessible():return READ_ONLY
	if not PIECE.valid(item) or item in PIECE.STOCK:return "Choose a garment first."
	if balance<PIECE.PRICE:return "You need %d bits."%PIECE.PRICE
	if not site.is_empty():return "Commission this at Carousel Boutique."
	var slot:=PIECE.slot(item)
	var error:=""
	if put_on:
		var previous:String=plan.wear.get(slot,"")
		plan.wear[slot]=item
		if not PIECE.compatible(plan.wear):return LAYER
		error=_put(previous,false)
	else:
		error=_put(item,false)
	if error!="":return error
	if save_print.is_valid() and save_print.call()!=true:return "The picture could not be kept. No payment taken."
	balance-=PIECE.PRICE
	error=_write()
	if error=="":delivered=item
	return error
