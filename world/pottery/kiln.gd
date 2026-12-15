extends RefCounted
## Use the current world's painting folder and the player-owned item transaction.
## A paint file is immutable. Interrupted writes never replace a previous design.
const CODE:=preload("res://world/pottery/vase_code.gd")
const REGISTRY:=preload("res://world/painting/painting_registry.gd")
const PANEL:="res://world/pottery/wheel.gd"

static func path(key:String)->String:
	return REGISTRY.path("vase_"+key+".png")

static func read(id:String)->Image:
	var key:=CODE.glaze(id)
	if key.is_empty():return null
	var src:=path(key)
	if src.is_empty() or not FileAccess.file_exists(src):return null
	var f:=FileAccess.open(src,FileAccess.READ)
	if not f or f.get_length()>524288:return null
	var data:=f.get_buffer(f.get_length())
	if data.size()<28 or CODE.digest(data)!=key:return null
	f.close()
	var img:=Image.new()
	if img.load_png_from_buffer(data)!=OK or img.get_size()!=CODE.DIMS:return null
	img.convert(Image.FORMAT_RGBA8)
	return img

static func preserve(original:String,img:Image)->String:
	if not CODE.valid(original) or img==null or img.get_size()!=CODE.DIMS:return ""
	var base:=original.left(34)
	if img.get_used_rect().size==Vector2i.ZERO:return base
	var data:=img.save_png_to_buffer()
	if data.is_empty():return ""
	var key:=CODE.digest(data)
	var next:=base+":"+key
	var src:=path(key)
	if src.is_empty():return ""
	if FileAccess.file_exists(src):return next if read(next)!=null else ""
	if DirAccess.make_dir_recursive_absolute(src.get_base_dir())!=OK:return ""
	var staging:=src+"."+Crypto.new().generate_random_bytes(6).hex_encode()+".tmp"
	var f:=FileAccess.open(staging,FileAccess.WRITE)
	if not f:return ""
	f.store_buffer(data)
	f.flush()
	var ok:=f.get_error()==OK
	f.close()
	if not ok or DirAccess.rename_absolute(staging,src)!=OK:return ""
	return next if read(next)!=null else ""

static func owns(ui:Node,id:String)->bool:
	if not is_instance_valid(ui) or not CODE.valid(id):return false
	var store:RefCounted=ui.inventory
	for i in store.slots.size():
		if store.slots[i].get("id","")==id and store.available(i)==1:return true
	for side:String in ui.held:
		var item:Node=ui.held.get(side)
		if not is_instance_valid(item) or item.get_meta("item_id","")!=id:continue
		var token:=str(item.get_meta("token",""))
		if store.loans.get(token,{}).get("id","")==id:return true
	return false

static func finish(ui:Node,original:String,texture:Image)->bool:
	if not owns(ui,original) or not ui.inventory.writable:return false
	var id:=preserve(original,texture)
	if id.is_empty():return false
	if id==original:return true
	var next:Array=ui.inventory.slots.duplicate(true)
	var checked:Dictionary=ui.inventory.loans.duplicate(true)
	var changed:=0
	var holding:Node
	for side:String in ui.held:
		var item:Node=ui.held.get(side)
		if not is_instance_valid(item) or item.get_meta("item_id","")!=original:continue
		var token:=str(item.get_meta("token",""))
		if not checked.has(token) or checked[token].id!=original:return false
		if not checked[token].get("equipped",false):changed+=1
		checked[token].id=id
		holding=item
	for slot:Dictionary in next:
		if slot.get("id","")==original:
			slot.id=id
			changed+=1
	if changed!=1 or not ui.inventory._commit(next,checked):return false
	if is_instance_valid(holding):
		holding.set_meta("item_id",id)
		for v:Node in holding.get_children():
			if v.has_method("reglaze"):v.reglaze(id)
		ui._refresh_holding()
	return true

static func in_hand(ui:Node,side:String)->String:
	if not is_instance_valid(ui):return ""
	var thing:Node=ui.held.get(side)
	if not is_instance_valid(thing):return ""
	var id:=str(thing.get_meta("item_id",""))
	return id if CODE.valid(id) else ""

static func options(ui:Node)->Array[String]:
	var ids:Array[String]=[]
	for hand:String in ["desktop","left","right"]:
		var id:=in_hand(ui,hand)
		if id!="":ids.append(id)
	for i in ui.inventory.slots.size():
		var id:=str(ui.inventory.slots[i].get("id",""))
		if CODE.valid(id) and ui.inventory.available(i)>0:ids.append(id)
	return ids

static func open(ui:Node,spot:Node3D,clay:=true,id:="",wheel:Array=[])->bool:
	if not is_instance_valid(spot) or not is_instance_valid(ui) or ui.has_node("WorkSurface"):return false
	if not clay and (id=="" or not owns(ui,id)):return false
	var sheet:Control=load(PANEL).new()
	sheet.ui=ui
	sheet.spot=spot
	sheet.original=id
	sheet.parts=wheel
	return preload("res://world/household/work_surface.gd").present(ui,spot,sheet)!=null

