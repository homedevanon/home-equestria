extends RefCounted
## A work surface can transform only intact portions physically stowed in the case.
## A rejected transaction leaves both the case and all outstanding loans unchanged.
const ITEMS := preload("res://world/inventory/item_catalog.gd")

static func have(store:RefCounted,id:String) -> int:
	if store==null:return 0
	var total:=0
	for i in store.slots.size():
		var s:Dictionary=store.slots[i]
		if s.has("bites") or s.is_empty() or ITEMS.canonical(s.id)!=id:continue
		total+=store.available(i)
	return total

static func prepare(store:RefCounted,inputs:Array,output:String)->Dictionary:
	if not store or not store.writable:return {"error":"Open a writable save to make this."}
	if not ITEMS.has(output):return {"error":"This item is unavailable."}
	var next:Array=store.slots.duplicate(true)
	var removed:={}
	for unit:String in inputs:
		var used:=false
		for i in next.size():
			var slot:Dictionary=next[i]
			if slot.is_empty() or slot.has("bites") or ITEMS.canonical(slot.id)!=ITEMS.canonical(unit):continue
			var spent:int=removed.get(i,0)
			if spent>=store.available(i):continue
			removed[i]=spent+1
			slot.count=int(slot.count)-1
			if int(slot.count)==0:next[i]={}
			used=true
			break
		if not used:return {"error":"Pack the missing ingredients first."}
	var to:=-1
	for i in next.size():
		var s:Dictionary=next[i]
		if s.is_empty():
			if to<0:to=i
		elif not s.has("bites") and ITEMS.canonical(s.id)==output and int(s.count)<ITEMS.stack(output):
			to=i
			break
	if to<0:return {"error":"Make room in your case first."}
	if next[to].is_empty():next[to]={"id":output,"count":0}
	next[to].count=int(next[to].count)+1
	return {"slots":next,"slot":to}

static func swap(store:RefCounted,inputs:Array,output:String)->Dictionary:
	# Always re-read after an animation. Nothing is reserved while browsing or stirring.
	var plan:=prepare(store,inputs,output)
	if plan.has("error"):return plan
	if not store._commit(plan.slots,store.loans):return {"error":"Couldn’t pack it. You still have your ingredients."}
	return {"slot":plan.slot,"id":output}

