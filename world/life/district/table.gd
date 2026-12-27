extends Node3D
## A real serving at the kitchen pass, then at the west cafe table. The
## friends use floor seats. Anon's own chair stays free throughout.
const FOOD := preload("res://world/food/food_catalog.gd")
const HELD := preload("res://world/mechanics/stations/held_items.gd")
const HAND := preload("res://world/mechanics/hand_over.gd")
const TX := preload("res://world/companions/transactions.gd")
var town: Node
var plate: Node3D
var _shown := ""
var courses := {}
const SERVICE := preload("res://world/buildings/sugarcube/afternoon_tea.scn")
const TOP := Vector3(-3.8,1.631,1.60)
var _tea: Node3D
var _pieces := {}
var _invitation: MeshInstance3D
var _setting: Node3D
var _booked:={}
const PLACES:={"lunch":[7,6],"tea":[2,1,3]}


func setup(owner: Node) -> void:
	town=owner
	add_to_group("mechanics_station_nodes")
	position=TOP
	_tea=Node3D.new()
	_tea.name="TeaService"
	town.room.add_child(_tea)
	var scene:=SERVICE.instantiate()
	for obj: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		_pieces[str(obj.name)]=obj.mesh
	scene.free()
	_invitation=_piece("Card",Vector3(-2.32,1.952,-.446),.23,_tea)
	var title:=Label3D.new()
	title.name="Occasion"
	title.text="Afternoon tea\nToday at four"
	title.position=Vector3(0,.126,.017)
	title.pixel_size=.00077
	title.font_size=46
	title.modulate=Color("663653")
	title.outline_size=0
	title.double_sided=false
	title.visibility_range_end=9.
	_invitation.add_child(title)
	_setting=Node3D.new()
	_setting.name="Places"
	_tea.add_child(_setting)
	_piece("Pennants",Vector3(-5.05,.904,1.58),PI*.5,_setting)
	_piece("Mat",TOP,0.,_setting)
	_piece("Pot",TOP+Vector3(-.139,.011,-.139),.32,_setting)
	_piece("Sugar",TOP+Vector3(.031,.011,-.213),0.,_setting)
	_piece("Spoon",TOP+Vector3(.187,.012,.063),-.24,_setting)
	for n in 3:
		var a:=1.64*n-.04
		_piece("Cup",TOP+Vector3(cos(a)*.304,.011,sin(a)*.30),-a,_setting)
	_tea.hide()


func _piece(part: String, at: Vector3, angle: float, parent: Node3D) -> MeshInstance3D:
	var piece:=MeshInstance3D.new()
	piece.name=part
	piece.mesh=_pieces[part]
	piece.position=at
	piece.rotation.y=angle
	piece.visibility_range_end=27.
	parent.add_child(piece)
	return piece


## The same two cafe tables are used by ordinary customers. Set aside
## just the scheduled floor places as the party sets off. Never evict
## an existing diner. Both player chairs are independent of this list.
func places(row:Dictionary, hour:float)->void:
	for kind:String in PLACES:
		var event:Dictionary=row.events.get(kind,{})
		var open:bool=not event.is_empty() and not event.get("ended",false) and hour>=event.leave-.25 and hour<event.end
		if not open:
			if _booked.has(kind):_release(kind)
			continue
		if _booked.has(kind):continue
		var names:Array=event.members.keys()
		names.sort()
		var seats:=[]
		for i in mini(names.size(),PLACES[kind].size()):
			var seat:Node3D=town.room.get_node_or_null("PonyFloorSeat"+str(PLACES[kind][i]))
			if seat==null or seat.get("for_player")!=false:continue
			seat.set_meta(&"table_booking",{"table":weakref(self),"kind":kind,"guest":names[i]})
			seats.append(seat)
		_booked[kind]=seats


func _release(kind:String)->void:
	for candidate:Variant in _booked[kind]:
		if not is_instance_valid(candidate) or not candidate.has_meta(&"table_booking"):continue
		if candidate.get_meta(&"table_booking").table.get_ref()==self:candidate.remove_meta(&"table_booking")
	_booked.erase(kind)


func _exit_tree()->void:
	for kind:String in _booked.keys():_release(kind)


func reset() -> void:
	for kind:String in _booked.keys():_release(kind)
	if is_instance_valid(_tea):_tea.hide()
	for guest: String in courses.keys(): _clear(guest)
	_reset_dish()


func _reset_dish() -> void:
	_shown=""
	if is_instance_valid(plate):
		plate.hide()
		plate.queue_free()
	plate=null


func _clear(id: String) -> void:
	var node: Node3D = courses[id]
	if is_instance_valid(node):
		node.hide()
		node.queue_free()
	courses.erase(id)


func _lunch(event: Dictionary) -> void:
	for id: String in courses.keys():
		var member: Dictionary = event.get("members",{}).get(id,{})
		if not member.get("present",false) or member.get("elapsed",5.)>=5.:_clear(id)
	if not event.get("met",false):return
	for id: String in event.food:
		var member: Dictionary = event.members[id]
		if not member.present or member.elapsed>=5. or courses.has(id):continue
		var actor: Node3D = town.service.actor(id)
		if actor==null:continue
		var item: String = event.food[id].id
		var scene:=FOOD.scene(item)
		if scene==null:continue
		var dish: Node3D=scene.instantiate()
		if not dish.prepare():
			dish.free()
			continue
		var top: Vector3 = town.lunch_top()
		var toward: Vector3=town.room.to_local(actor.global_position)-top
		toward.y=0.
		town.room.add_child(dish)
		dish.position = top+toward.normalized()*.26+Vector3.UP*preload("res://world/food/food_interaction.gd").rest_height(item,Basis.IDENTITY)
		courses[id]=dish


func display(row: Dictionary,hour: float) -> void:
	places(row,hour)
	var tea: Dictionary=row.events.get("tea",{})
	_tea.visible=not tea.is_empty() and hour>=9. and hour<tea.get("end",0.) and tea.get("result")!="cancelled"
	_invitation.visible=_tea.visible and hour<tea.get("at",0.)
	if _invitation.visible and _invitation.get_meta("printed_day",-2)!=row.day and town.has_method("birthday_guest"):
		var person:String=town.birthday_guest(tea.members.keys(),row.day)
		_invitation.get_node("Occasion").text=("Afternoon tea" if person.is_empty() else "Birthday tea")+"\nToday at four"
		_invitation.set_meta("printed_day",row.day)
	_setting.visible=_tea.visible and (row.events.get("prepare",{}).get("result","planned") not in ["planned","cancelled","missed"] or tea.get("met",false))
	if row.events.has("lunch") and (not courses.is_empty() or row.events.lunch.met and not row.events.lunch.get("ended",false)):
		_lunch(row.events.lunch)
	var where: String=row.dish.get("where","")
	if not where in ["counter","table"]:
		if not _shown.is_empty():_reset_dish()
		return
	if where==_shown:return
	_reset_dish()
	_shown=where
	position=TOP+Vector3(.011,.012,.066) if where=="table" else Vector3(-3.44,1.85,-3.38)
	var meal:=FOOD.scene(row.dish.id)
	if meal==null:return
	plate=meal.instantiate()
	if not plate.prepare():
		plate.free()
		return
	add_child(plate)
	plate.position.y=preload("res://world/food/food_interaction.gd").rest_height(row.dish.id,Basis.IDENTITY)


func station_hint(ui: Node,side: String) -> Dictionary:
	if _shown!="table" or not is_instance_valid(plate) or not is_instance_valid(town) or not town.ready_today():return {}
	if ui.hand_busy(side) or not town.service.awake():return {}
	var reach:=global_position+Vector3.UP*.09
	if side=="desktop":
		if not HELD.looking_at(ui,reach,.25,2.5):return {}
	elif HELD.point(ui,side).distance_squared_to(reach)>.105:return {}
	var row: Dictionary=town.data()
	if row.dish.get("where")!="table" or row.player=="no" or not row.events.get("tea",{}).get("met",false):return {}
	return {"target":self,"point":reach+Vector3.UP*.19,"text":("Click" if side=="desktop" else "Grip")+" · Try "+FOOD.definition(row.dish.id).get("name","a serving"),"outline":plate}


func station_use(ui: Node,side: String,down: bool) -> bool:
	if not down:return true
	if station_hint(ui,side).is_empty():return false
	var key: String=town.BOOK.KEY
	var batch: String=town.data().dish.batch
	var out:={}
	var prepare:=func(records: Dictionary,_ctx: Dictionary,store: RefCounted) -> String:
		var day: Dictionary=records.get(key,{})
		if not town.BOOK.valid(day) or day.dish.get("batch")!=batch or day.dish.get("where")!="table":return "target_changed"
		if day.player=="no" or town.runner._card_hours()>=day.events.tea.end:return "closed"
		out.slot=store.grant(day.dish.id)
		if out.slot<0:return "no_space"
		day.dish.where="player"
		town.FOOD.take_tray(records,day)
		return ""
	var result: String=town.service.transfers.commit(TX.key(),"tea",prepare)
	if result.is_empty():
		_reset_dish()
		HAND.take_granted(ui,out.slot,side)
	else:
		town.service.hint.emit("","No room in the briefcase." if result=="no_space" else "The serving stayed on the table.")
	return true
