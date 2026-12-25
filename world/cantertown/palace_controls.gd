extends Node3D
## The writing on a station is also its button. An ordinary hand or
## desktop action hits that button directly, even from the lower stance.
const SITE:=preload("res://world/household/surfaces.gd")
const KIT:=preload("res://world/express/workshop.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const RIDER:=preload("res://world/express/rider.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
var court:Node3D
var buttons:={}
var tag:=""
var until:=0
var message:=""
var toll:AudioStreamPlayer3D
var swing:Tween

func install(owner_court:Node3D,model:Node3D,doc:Dictionary)->void:
	court=owner_court
	name="Enamel"
	model.add_child(self)
	add_to_group("fixed_controls")
	for info:Dictionary in doc.labels:
		var here:=v(info.pos)
		KIT.label(self,info.text,here,info.width,info.height,info.colour,true,info.turn)
		if not info.below.is_empty():
			KIT.label(self,info.below,here-Vector3.UP*info.height*.857,info.width,info.height*.59,info.colour,false,info.turn)
	for bench:Array in doc.seats:
		KIT.bench(self,"Chair"+str(get_child_count()),v(bench[0]),bench[1]+PI,bench[4],bench[2],bench[3],int(bench[5]),true,false)
	for source:Dictionary in doc.lifts:
		for row:Dictionary in source.targets:
			var id:String=source.wing+"_"+str(int(source.id))+"_"+str(int(row.floor))
			var current:bool=int(source.id)==int(row.floor)
			var pt:=v(row.at)
			var label:=KIT.label(self,row.text,pt,row.size[0]*.787,row.size[1]*.597,"ffeba1" if current else "fff6ef",false,source.aim)
			var switch:=KIT.target(self,id,pt,Vector3(row.size[0],row.size[1],.063))
			switch.rotation.y=source.aim
			buttons[id]={"kind":"step","wing":source.wing,"destination":str(int(row.floor)),"label":label,"body":switch,"current":current}
	if doc.attrs.has("bell"):
		var grip:=KIT.target(self,"Bell",v(doc.attrs.bell)+Vector3.UP*.31,Vector3(.292,1.225,.349))
		toll=AudioStreamPlayer3D.new()
		toll.stream=preload("res://world/audio/soundscape/bell.ogg")
		toll.bus="SFX" if AudioServer.get_bus_index("SFX")>=0 else "Master"
		toll.volume_db=-18.
		toll.unit_size=3.
		toll.max_distance=48.
		toll.position=Vector3.UP*1.539
		grip.add_child(toll)
		buttons.Bell={"kind":"bell","body":grip,"label":model.get_node("Bellcord"),"cup":model.get_node("Peal")}
	if doc.attrs.has("seal"):
		var point:=v(doc.attrs.seal)
		var boss:=KIT.target(self,"Seal",point,Vector3(.612,.676,.248))
		buttons.Seal={"kind":"seal","body":boss,"label":boss}
	for table:Array in doc.service:
		var point:=v(table)
		var front:=KIT.target(self,"Service",point+Vector3(0.,.556,.061),Vector3(1.246,1.102,.186))
		buttons.Service={"kind":"hoist","body":front,"label":front,"at":point}

static func v(row:Array)->Vector3:return Vector3(row[0],row[1],row[2])

func prompt(id:String,_point:Vector3,_handle:="")->String:
	if not buttons.has(id):return ""
	if tag==id and Time.get_ticks_msec()<until:return message
	var entry:Dictionary=buttons[id]
	match entry.kind:
		"step":
			return "You’re here" if entry.current else "Lift to "+str(entry.label.text)
		"bell":return "Pull the bell rope"
		"seal":return "Touch the seal"
		"hoist":return "Send a dish upstairs" if entry.at.y<10. else "Send a dish downstairs"
	return ""

func outline(id:String)->Node:return buttons[id].label if buttons.has(id) else null

func _note(id:String,line:String)->bool:
	until=Time.get_ticks_msec()+2540
	tag=id
	message=line
	return true

func _delivery(id:String,entry:Dictionary,ui:Node)->bool:
	if not is_instance_valid(ui) or not ui.inventory:return false
	var from_here:Vector3=to_global(entry.at)
	var upstairs:bool=entry.at.y<10.
	var where:Vector3=court.hoist(upstairs)
	if not where.is_finite():return _note(id,"The kitchen lift is out of service.")
	var near:="";var best:=1.95
	for token:String in ui.loose:
		var meal:=ui.loose[token] as RigidBody3D
		if not is_instance_valid(meal) or meal in ui.held.values():continue
		var loan:Dictionary=ui.inventory.loans.get(token,{})
		if not loan.has("world_transform"):continue
		if meal.global_position.distance_squared_to(where)<.682:
			return _note(id,"There’s already something on the far tray.")
		var distance:=from_here.distance_squared_to(meal.global_position)
		if distance<best and FOOD.has(loan.id):
			best=distance
			near=token
	if near.is_empty():return _note(id,"Set a dish by the hatch first.")
	var plate:=ui.loose[near] as RigidBody3D
	var pose:=Transform3D(global_basis,where)
	# Only move an owned drop after its new position has been checkpointed.
	if not ui.inventory.update_drops({near:pose}):return _note(id,"The dish couldn’t be moved.")
	plate.global_transform=pose
	plate.linear_velocity=Vector3.ZERO
	plate.angular_velocity=Vector3.ZERO
	plate.sleeping=false
	plate.reset_physics_interpolation()
	AUDIO.play_at(entry.body,"stow")
	return _note(id,"Up to the dining room." if upstairs else "Down to the kitchen.")

func use_control(id:String,ui:Node,_side:String,_point:Vector3,_handle:="")->bool:
	if not buttons.has(id):return false
	var entry:Dictionary=buttons[id]
	if entry.kind=="bell":
		if swing and swing.is_running():return true
		var bell:Node3D=entry.cup
		var rope:Node3D=entry.label
		var at:=rope.position
		swing=create_tween().set_trans(Tween.TRANS_SINE)
		swing.tween_property(rope,"position",at+Vector3.DOWN*.241,.203)
		swing.parallel().tween_property(bell,"rotation:x",-.403,.203)
		swing.tween_callback(_ring)
		swing.tween_property(rope,"position",at,.36)
		swing.parallel().tween_property(bell,"rotation:x",.299,.397)
		for angle:float in [-.185,.122,-.061,.0]:
			swing.tween_property(bell,"rotation:x",angle,.456)
		return true
	if entry.kind=="seal":
		AUDIO.play_at(entry.body,"select")
		return _note(id,"The royal seal holds fast.")
	if entry.kind=="hoist":return _delivery(id,entry,ui)
	if entry.current:return true
	if not is_instance_valid(ui) or not is_instance_valid(ui.player_body) or not is_instance_valid(ui.camera):return false
	var body:=ui.player_body as CharacterBody3D
	if not body or not ui.camera.global_transform.is_finite():return false
	var next:Vector3=court.landing(entry.wing,entry.destination,body)
	if not next.is_finite():return _note(id,"The landing is occupied.")
	var rider:=RIDER.new()
	rider.setup(body,ui.camera,not ui._desktop)
	if not rider.place(next):return _note(id,"Stand up to use the lift.")
	court.focus(ui.camera.global_position,court.tier,ui)
	AUDIO.play_at(body,"select")
	return true

func _ring()->void:
	if not is_instance_valid(toll) or not toll.is_inside_tree():return
	toll.play()
	preload("res://world/ai/awareness_events/audible.gd").publish(toll,"tower_bell",toll.global_position)

