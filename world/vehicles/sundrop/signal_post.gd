extends Node3D
## The two piers can summon an empty ship. The deck bell departs. Its
## current destination and remaining time are printed on the enamel sign.
const KIT:=preload("res://world/express/workshop.gd")
const PIER:=preload("res://world/vehicles/sundrop/pier.gd")
var service:Node3D
var port:=-1
var fixture:Node3D
var title:Label3D
var subline:Label3D
var target:StaticBody3D
var skip_ready:=false
var _gleam:ShaderMaterial


func install(owner_line:Node3D,where:Node3D,station:int,point:Vector3)->void:
	service=owner_line
	port=station
	name="DepartureBell" if station<0 else "PierBell"
	where.add_child(self)
	position=point
	fixture=PIER.mount(self,"signal",132.)
	title=KIT.label(self,"Sundrop",Vector3(-.036,1.716,.0),1.015,.194,"ffe397",true,PI*.5)
	subline=KIT.label(self,"",Vector3(-.036,1.497,.0),1.012,.109,"fff4e8",false,PI*.5)
	target=KIT.target(self,"SundropBell",Vector3(.065,1.25,0.),Vector3(.598,1.383,1.034),true)
	target.set_meta("ai_label","Sundrop bell")
	add_to_group("fixed_controls")


func set_line(text:String,ready:=false)->void:
	KIT.set_copy(subline,text)
	if ready==skip_ready:return
	skip_ready=ready
	if ready and _gleam==null:_gleam=KIT.brass(true)
	KIT.light_bell(fixture,_gleam,ready)
	subline.modulate=Color("ffdc82") if ready else Color("fff4e8")


func _active()->bool:
	if not is_instance_valid(service) or not service.is_inside_tree() or service.is_queued_for_deletion():return false
	var feet:Vector3=service.rider.feet()
	if feet.distance_squared_to(global_position)>10.24:return false
	return service.available()


func prompt(_key:String,_point:Vector3,_handle:="")->String:
	return service.prompt(port) if _active() else ""


func outline(_key:String)->Node:
	return fixture


func use_control(_key:String,inventory:Node,_side:String,_point:Vector3,_handle:="")->bool:
	if not _active() or inventory!=service.line.game.inventory:return false
	return service.ring(port,self)
