extends RefCounted
## The briefcase, the wearer and each physical rail have exclusive custody
## of a piece. The three saved looks per rail own no objects.
const PIECE := preload("res://world/customization/thread/piece.gd")
const CAPACITY := 32
const MAX_PIECES := 320
const MAX_SITES := 64
const SAVED := 3


static func room(key:Variant)->bool:
	if not key is String or key.is_empty() or key.length()>126:return false
	for c:String in key:
		if c.unicode_at(0)<32 or c=="|" or c=="\\" or c=="/":return false
	return true


static func fresh(profile:Dictionary)->Dictionary:
	var plan:={"version":1,"wear":{},"racks":{},"looks":{},"unpacked":[]}
	for id:String in PIECE.STOCK:
		var name:String={"sew:suit":"top","sew:pants":"trousers","sew:shoes":"shoes"}[id]
		if profile.get("worn",{}).get(name,true):plan.wear[PIECE.STOCK[id]]=id
		else:plan.unpacked.append(id)
	return plan


static func _unique(seen:Dictionary,item:Variant)->bool:
	if not PIECE.valid(item):return false
	var uid:=PIECE.serial(item)
	if seen.has(uid):return false
	seen[uid]=item
	return true


static func _saved(looks:Variant)->bool:
	if not looks is Array or looks.size()>SAVED:return false
	for outfit:Variant in looks:
		if outfit==null:continue
		if not outfit is Dictionary:return false
		for key:Variant in outfit:
			if key not in PIECE.SLOTS:return false
			var uid:Variant=outfit[key]
			if not uid is String:return false
			if PIECE.STOCK.has(PIECE.PREFIX+uid):
				if PIECE.STOCK[PIECE.PREFIX+uid]!=key:return false
			elif not PIECE.hex_text(uid,20):return false
	return true


static func future(doc:Variant)->bool:
	if not doc is Dictionary or not doc.get("tailoring") is Dictionary:return false
	var n:Variant=doc.tailoring.get("version")
	return (n is int or n is float) and n>1


static func locations(plan:Dictionary,seen:Dictionary)->bool:
	if plan.is_empty():return true
	if plan.get("version")!=1 or not plan.get("wear") is Dictionary or not plan.get("racks") is Dictionary:return false
	if not plan.get("looks") is Dictionary or not plan.get("unpacked") is Array:return false
	if plan.racks.size()>MAX_SITES or plan.looks.size()>MAX_SITES or plan.unpacked.size()>PIECE.STOCK.size():return false
	for id:Variant in plan.unpacked:
		if not id is String or not PIECE.STOCK.has(id) or not _unique(seen,id):return false
	for part:Variant in plan.wear:
		var item:Variant=plan.wear[part]
		if part not in PIECE.SLOTS or not _unique(seen,item) or PIECE.slot(item)!=part:return false
	if not PIECE.compatible(plan.wear):return false
	for site:Variant in plan.racks:
		var row:Variant=plan.racks[site]
		if not room(site) or not row is Array or row.size()>CAPACITY:return false
		for id:Variant in row:
			if not _unique(seen,id):return false
	for site:Variant in plan.looks:
		if not room(site) or not _saved(plan.looks[site]):return false
	return seen.size()<=MAX_PIECES


static func _entry(row:Dictionary,seen:Dictionary,slot:bool)->bool:
	var item:Variant=row.get("id","")
	if not item is String or not item.begins_with(PIECE.PREFIX):return true
	if row.has("bites") or (slot and row.get("count")!=1):return false
	if not slot and row.get("equipped",false):return true
	return _unique(seen,item)


## Supply the already validated bag. A checked-out equipped reference points
## at a real stack and counts exactly once. A loose body counts on its own.
static func valid(doc:Dictionary,seen:Dictionary={})->bool:
	var plan:Variant=doc.get("tailoring",{})
	if not plan is Dictionary or not locations(plan,seen):return false
	for row:Dictionary in doc.slots:
		if not _entry(row,seen,true):return false
	for item:Dictionary in doc.checked_out.values():
		if not _entry(item,seen,false):return false
	for parked:Dictionary in doc.get("parked",[]):
		if not _entry(parked.entry,seen,parked.kind=="slot"):return false
	for id:String in PIECE.STOCK:
		var stock:Variant=seen.get(PIECE.serial(id))
		if stock!=(null if plan.is_empty() else id):return false
	return seen.size()<=MAX_PIECES


static func world_unique(bag:Dictionary,context:Dictionary)->bool:
	var seen:={}
	if not valid(bag,seen):return false
	var block:Variant=context.get("pony_belongings",{})
	if not block is Dictionary:return true
	for list:Variant in block.values():
		if not list is Array:continue
		for row:Variant in list:
			if not row is Dictionary:continue
			var id:Variant=row.get("id","")
			if id is String and id.begins_with(PIECE.PREFIX) and (id in PIECE.STOCK or not _unique(seen,id)):return false
	return true
