extends Node3D
## One physical folding ticket for the occupied seat. The hinge, paper,
## buttons and live lettering stay in the coach even in room-scale VR.
const KIT:=preload("res://world/express/workshop.gd")
var line:Node
var vehicle:int
var coach:int
var card:Node3D
var lettering:Array[Label3D]=[]
var spots:Array[StaticBody3D]=[]
var caps:Dictionary={}
var last_text:=""
var angle:=.0
var opened:=.0
var closed:=false
var ready_for_touch:=false

func fit(service:Node,seat:Node3D,train_id:int,car:int,instant:=false)->void:
	name="WindowTicket"
	line=service
	vehicle=train_id
	coach=car
	var kit:=KIT.new("pass",.62)
	seat.add_child(self)
	kit.mount(self,"Gimbal",2.8,false)
	card=Node3D.new()
	card.name="HingedDesk"
	add_child(card)
	card.position=KIT.FURNITURE.at(kit.spec.offset)
	angle=kit.spec.pitch
	for tag:String in kit.parts:
		if tag=="Gimbal":continue
		var m:=kit.mount(card,tag,3.7,false)
		caps[tag]=m
	for info:Dictionary in kit.spec.controls:
		var target:=KIT.target(self,info.id,KIT.FURNITURE.at(info.at),KIT.FURNITURE.size(info.size))
		target.set_meta("home_base",target.position)
		spots.append(target)
	lettering.append(KIT.label(card,"",Vector3(.0,.22,.009),.222,.049,"732844",true))
	lettering.append(KIT.label(card,"",Vector3(.0,.169,.009),.29,.023,"6a4938"))
	lettering.append(KIT.label(card,"",Vector3(-.081,.079,.019),.132,.0245,"58302b"))
	lettering.append(KIT.label(card,"",Vector3(.081,.079,.019),.132,.0245,"143b3d"))
	opened=1. if instant else .0
	_pose()

func step(dt:float)->void:
	if opened<1.:
		opened=move_toward(opened,1.,dt/.305)
		_pose()
	for spot in spots:spot.force_update_transform()

func _pose()->void:
	var shift:=smoothstep(.0,1.,opened)
	# Fold forward, away from the knees. The card never swings toward the face.
	card.rotation.x=lerpf(-1.558,angle,shift)
	for target in spots:
		var local:Vector3=target.get_meta("home_base")
		target.transform=card.transform*Transform3D(Basis.IDENTITY,local)
		target.collision_layer=KIT.REACH if opened>.804 else 0
	ready_for_touch=opened>.804
	if ready_for_touch and not is_in_group("fixed_controls"):add_to_group("fixed_controls")

func release()->void:
	closed=true
	if is_in_group("fixed_controls"):remove_from_group("fixed_controls")
	for point in spots:point.collision_layer=0
	hide()
	queue_free()

func display(headline:String,status:String,primary:String,secondary:String,speed:float)->void:
	var copy:=[headline,status+"   ·   "+str(roundi(speed*3.6))+" km/h",primary,secondary]
	var key:="|".join(copy)
	if last_text==key:return
	last_text=key
	for i in lettering.size():
		KIT.set_copy(lettering[i],copy[i])

func outline(key:String)->Node:
	return caps.get(key)

func prompt(key:String,_where:Vector3,_handle:="")->String:
	if closed or not ready_for_touch or not is_instance_valid(line):return ""
	return line.car_prompt(vehicle,coach,key)

func use_control(key:String,_inventory:Node,_side:String,where:Vector3,_handle:="")->bool:
	if prompt(key,where).is_empty():return false
	return line.car_action(vehicle,coach,key,where)

