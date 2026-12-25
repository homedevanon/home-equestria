extends RefCounted
## Hand use. A player can lift the folded garment from the case and
## release against the front of the body. A trigger is sufficient at any
## reach. Both ways transfer the same token. No world gesture rewrites a look.
const PIECE:=preload("res://world/customization/thread/piece.gd")
const RAIL:=preload("res://world/customization/thread/wardrobe.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
var _contact:={}
var _last:={}
var _pull:={}


static func say(ui:Node,text:String)->void:
	if is_instance_valid(ui.hotbar) and ui.hotbar.has_method("set_message"):
		ui.hotbar.set_message(text)
	elif ui.has_method("_panel_note"):ui._panel_note(text)


static func _front(ui:Node,point:Vector3,cap:=false)->bool:
	if not is_instance_valid(ui.camera) or not point.is_finite():return false
	var eye:Transform3D=ui.camera.global_transform
	var scale:=clampf(float(ui.avatar.model_scale),.6,1.5) if is_instance_valid(ui.avatar) and "model_scale" in ui.avatar else 1.
	var up:=eye.origin+Vector3.UP*(.089*scale)
	if cap and point.distance_to(up)<.169*scale:return true
	var fwd:=(-eye.basis.z).slide(Vector3.UP).normalized()
	if fwd.length_squared()<.1:return false
	var offset:=(point-eye.origin)/scale
	return absf(offset.dot(fwd.cross(Vector3.UP)))<.175 and offset.dot(fwd)>-.06 and offset.dot(fwd)<.198 and offset.y>-.476 and offset.y<-.135


func equip(ui:Node,item:Node)->bool:
	if not is_instance_valid(item) or not item.is_inside_tree() or ui._pony():return false
	var which:Variant=ui.held.find_key(item)
	if which==null:return false
	var side:=str(which)
	var token:=str(item.get_meta("token",""))
	var id:=str(item.get_meta("item_id",""))
	if token.is_empty() or not PIECE.valid(id) or not is_instance_valid(ui.avatar):return false
	if ui.customizer.opened or ui.clothing.bathing:return false
	var bag:=RAIL.new(ui.inventory,ui.clothing)
	var previous:String=bag.plan.wear.get(PIECE.slot(id),"")
	var problem:=bag.wear(id,token)
	if problem!="":
		say(ui,problem)
		return false
	remember(id,previous)
	ui.held.erase(side)
	ui.loose.erase(token)
	ui._track.erase(side)
	ui._claim(side,false)
	ui._haptic(side)
	item.queue_free()
	ui._refresh_holding()
	_contact.erase(side)
	SFX.play_at(ui,"prop_clothing",ui.camera.global_position)
	say(ui,"Wearing "+PIECE.label(id)+(". Press U for Undo." if side=="desktop" else ". Grip your chest and pull away to undo."))
	return true


func remember(id:String,previous:String)->void:
	_last={"id":id,"old":previous}
	_pull.clear()


func reversible(ui:Node)->bool:
	if _last.is_empty() or ui._pony() or ui.clothing.bathing:return false
	return ui.inventory.tailoring.get("wear",{}).get(PIECE.slot(_last.id))==_last.id


func undo(ui:Node)->bool:
	if not reversible(ui):return false
	var bag:=RAIL.new(ui.inventory,ui.clothing)
	var error:=bag.take_off(_last.id,true) if _last.old=="" else bag.wear(_last.old)
	if error!="":
		say(ui,error)
		return false
	_last.clear()
	_pull.clear()
	SFX.play_at(ui,"prop_clothing",ui.camera.global_position)
	say(ui,"Previous clothes restored.")
	return true


func cancel(side:String)->void:
	_contact.erase(side)
	_pull.erase(side)


func touch(ui:Node,side:String,item:Node,sample:Dictionary,dt:float)->bool:
	if not is_instance_valid(item) or not sample.get("active",false) or ui._desktop or ui._pony() or ui.customizer.opened or ui.case.visible:
		cancel(side)
		return false
	var id:=str(item.get_meta("item_id",""))
	var pose:Transform3D=sample.pose
	if not PIECE.valid(id) or not pose.is_finite() or not _front(ui,pose.origin,PIECE.slot(id)=="hat"):
		_contact.erase(side)
		return false
	var token:=str(item.get_meta("token",""))
	var row:Dictionary=_contact.get(side,{})
	if row.get("item")!=item.get_instance_id() or row.get("token")!=token:
		row={"item":item.get_instance_id(),"token":token,"time":0.,"armed":false}
		_contact[side]=row
	if float(sample.grip)>.45:
		row.time+=minf(.05,dt)
		if not row.armed and row.time>=.2:
			row.armed=true
			ui._haptic(side)
			say(ui,"Release here to wear "+PIECE.label(id)+".")
	elif float(sample.grip)<=.25:
		_contact.erase(side)
		if row.armed and ui._pressed.get(side,false):
			if not equip(ui,item):item.set_meta("stash_rejected",true)
			return true
	return false


## An empty-hand grip must start on the lapel and move outwards. The
## scanner calls this only after wrist, hotbar, case and world owners.
func pull(ui:Node,side:String,sample:Dictionary,grip:bool)->bool:
	if not grip or not sample.get("active",false) or not reversible(ui) or ui.case.visible or ui.customizer.opened or ui.hand_busy(side):
		_pull.erase(side)
		return false
	var position:Vector3=sample.pose.origin
	if not position.is_finite():return false
	if not ui._pressed[side] and _front(ui,position):
		_pull[side]={"start":position,"id":_last.id}
	if not _pull.has(side):return false
	var row:Dictionary=_pull[side]
	if position.distance_to(row.start)>.50 or row.id!=_last.id:
		_pull.erase(side)
		return false
	var forward:Vector3=(-ui.camera.global_basis.z).slide(Vector3.UP).normalized()
	if (position-Vector3(row.start)).dot(forward)>.14:
		_pull.erase(side)
		if undo(ui):ui._haptic(side)
	return true
