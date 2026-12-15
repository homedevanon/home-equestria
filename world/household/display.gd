extends RefCounted
## One display loan at the end of the studio bench. Taking it off the shelf
## moves the same pot back into the bag, or leaves it in place on failure.
const POTS := preload("res://world/pottery/vase_code.gd")
const PAINTINGS := preload("res://world/painting/painting_registry.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const AIM := preload("res://world/books/shelf_aim.gd")
const SFX := preload("res://world/audio/interaction_sounds.gd")

static func token(room:Node3D,key:String)->String:
	return "exhibit_"+str(room.addr).sha256_text().left(18)+"_"+key

static func placed(room:Node3D,key:String)->bool:
	if not is_instance_valid(room.ui) or not room.ui.get("inventory"):return false
	var loan:Dictionary=room.ui.inventory.loans.get(token(room,key),{})
	return loan.get("furnishing_home","")==room.addr

static func show_vase(r:Node3D,key:String,ui:Node)->bool:
	if not is_instance_valid(ui) or ui.get("inventory")==null:return false
	var s:RefCounted=ui.inventory
	var id:=token(r,key)
	var shelf:StaticBody3D=r.items[key]
	var spec:Dictionary=r.rows[key]
	if placed(r,key):
		if not s.put(id):
			r.notice(key,"Make a little room in your case.")
			return true
		var old:Node3D=ui.loose.get(id)
		if is_instance_valid(old):old.queue_free()
		ui.loose.erase(id)
		ui._refresh_holding()
		r.notice(key,"Safely back in your case.")
		SFX.play_at(shelf,"stow")
		return true
	if s.loans.has(id):
		# A player picked the display straight up. The original loan still owns it.
		r.notice(key,"Put the first vase away to free the shelf.")
		return true
	var choice:=-1
	for i in s.slots.size():
		var vase:=str(s.slots[i].get("id",""))
		if not POTS.valid(vase) or s.available(i)<1:continue
		if choice<0 or not POTS.glaze(vase).is_empty():choice=i
	if choice<0:
		r.notice(key,"Pack a vase to display it here.")
		return true
	if s.placed_count()>=s.MAX_PLACED:
		r.notice(key,"Take another item off display first.")
		return true
	var ceramic:=str(s.slots[choice].id)
	var next:Array=s.slots.duplicate(true)
	var loans:Dictionary=s.loans.duplicate(true)
	var pose:=shelf.global_transform*Transform3D(Basis.IDENTITY,Vector3(float(spec.width)*-.082,float(spec.height)+.003,-.06))
	next[choice]={}
	loans[id]={"id":ceramic,"slot":choice,"furnishing_home":r.addr,"world_transform":s.encode_pose(pose)}
	if not s._commit(next,loans):
		r.notice(key,"The vase is still in your case.")
		return true
	ui._sync_dropped_items()
	ui._refresh_holding()
	r.notice(key,"Your vase is in the window.")
	SFX.play_at(shelf,"stow")
	return true

static func book(r:Node3D,key:String,ui:Node,side:String)->bool:
	var spot:Node3D=r.items[key]
	var row:=spot.get_node_or_null("BookStack")
	if not is_instance_valid(ui) or row==null or not row.has_meta("book_rows"):
		r.notice(key,"This shelf is empty.")
		return true
	var top:=AIM.stack_slot(row,false)
	if not is_instance_valid(top):
		r.notice(key,"Return a book to fill the shelf.")
		return true
	if not ui.has_method("_take_shelf_book"):return false
	var pose:Transform3D=ui.camera.global_transform if side=="desktop" else ui.hand_sample(side).get("pose",Transform3D.IDENTITY)
	if ui._take_shelf_book(side,top,pose):
		var item:Node3D=ui.held[side]
		var volume:=item.get_node_or_null("BookItem")
		if volume!=null and not volume.opened:volume.open_book()
	return true

static func owned_prints(ui:Node)->Array[String]:
	var options:Array[String]=[]
	if is_instance_valid(ui) and ui.get("inventory")!=null:
		for slot:Dictionary in ui.inventory.slots:
			var id:=str(slot.get("id",""))
			if CATALOG.is_art(id) and not id in options:options.append(id)
	return options

static func print_on_wall(r:Node3D,key:String,turn:=false)->void:
	var item:Node3D=r.items[key]
	var old:=item.get_node_or_null("Mounted")
	if old!=null:
		item.remove_child(old)
		old.queue_free()
	var id:=str(r.state.get("@"+key,""))
	var choices:=owned_prints(r.ui)
	if turn:
		var j:=choices.find(id)
		if j+1<choices.size():id=choices[j+1]
		else:id=""
		if id=="":r.state.erase("@"+key)
		else:r.state["@"+key]=id
		SFX.play_at(item,"page")
	var display:=not id.is_empty() and PAINTINGS.is_art(id)
	for p:Dictionary in r.parts[key]:
		if p.kind=="art":p.node.visible=not display
	if not display:return
	var model:=CATALOG.scene(id).instantiate() as Node3D
	model.name="Mounted"
	model.art_id=PAINTINGS.art_id(id)
	var data:=PAINTINGS.art(model.art_id)
	model.orient=str(data.get("orient","P"))
	model.photo=PAINTINGS.is_photo(model.art_id)
	var size:=4.32 if model.photo else (.914 if model.orient=="L" else .744)
	model.scale=Vector3.ONE*size
	model.position.z=.043
	item.add_child(model)

