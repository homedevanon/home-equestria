extends Node3D
## A pair of doors, with the origin on the centre of the sill. Each
## collision panel follows its own leaf throughout the swing or slide.
const SURFACE:=preload("res://world/household/surfaces.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
var data:Dictionary
var panels:Array[StaticBody3D]=[]
var art:Array[Node3D]=[]
var jambs:Array[StaticBody3D]=[]
var width:float
var height:float
var fraction:=.0
var opened:=false
var automatic:=false
var direction:=1.
var hold:=.0
var notice_until:=0
var occupied:=BoxShape3D.new()
var state:Dictionary

func install(parent:Node3D,row:Dictionary,saved:Dictionary)->void:
	data=row
	state=saved
	width=float(row.width)*.5
	height=float(row.height)
	automatic=row.auto
	name="Arch"+str(row.id)
	position=Vector3(row.middle[0],row.middle[1],row.middle[2])
	rotation.y=row.angle
	parent.add_child(self)
	add_to_group("fixed_controls")
	occupied.size=Vector3(width*2.+.04,minf(height,3.2)-.05,.45 if row.slide else width*2.+.39)
	for side:float in [-1.,1.]:
		var door:=SURFACE.body(self,"Leaf"+str(panels.size()),SURFACE.WALL|SURFACE.TOUCH)
		door.set_meta("fixture_id","leaf")
		SURFACE.box(door,Vector3(-side*width*.5,height*.48,0.),Vector3(width+.014,height*.96,row.thickness+.034))
		panels.append(door)
		# A narrow grab on each return lets the player draw a pocket
		# door shut even when its handle has disappeared into the wall.
		if row.slide and not automatic:
			var grip:=SURFACE.body(self,"Edge"+str(jambs.size()),0)
			grip.set_meta("fixture_id","leaf")
			SURFACE.box(grip,Vector3(side*(width-.033),1.19,0.),Vector3(.154,1.486,.613))
			jambs.append(grip)
	restore()

func bind(model:Node3D)->void:
	art.clear()
	for id:String in data.leaves:
		art.append(model.get_node(NodePath(id)))
	_pose()

func _mark()->String:return "portal/"+str(data.id)

func restore()->void:
	# A passage or a partly completed swing belonged to the old scene.
	# The only saved door state is an intentionally opened manual leaf.
	var key:=_mark()
	if automatic:
		state.erase(key)
		state.erase(key+"/sign")
	hold=0.
	notice_until=0
	opened=not automatic and bool(state.get(key,false))
	direction=-1. if int(state.get(key+"/sign",1))<0 else 1.
	fraction=1. if opened else 0.
	set_physics_process(false)
	_pose()


func _pose()->void:
	var t:=smoothstep(.0,1.,fraction)
	for i in 2:
		var side:=float(2*i-1)
		var dx:=width*(1.+.994*t if data.slide else 1.)
		var angle:=.0 if data.slide else -side*t*direction*1.53589
		var pose:=Transform3D(Basis(Vector3.UP,angle),Vector3(side*dx,.0,.0))
		panels[i].transform=pose
		if art.size()>i:
			# The GLB pivot is at each jamb, in the room's coordinate frame.
			art[i].transform=transform*pose*Transform3D(Basis(Vector3.UP,-float(data.angle)),Vector3.ZERO)
		if i<jambs.size():
			jambs[i].collision_layer=SURFACE.TOUCH if opened and t>.82 else 0

func _clear()->bool:
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=occupied
	query.transform=global_transform.translated_local(Vector3.UP*(occupied.size.y*.5+.031))
	# The jamb is concave. Its triangles alone can fill the contact
	# array before Jolt reaches the player. Only query actors here.
	query.collision_mask=(1<<11)|2
	for hit:Dictionary in get_world_3d().direct_space_state.intersect_shape(query,12):
		if hit.collider is CharacterBody3D:return false
	return true

func drive(value:bool,side:=1.,quiet:=false)->bool:
	if opened==value:return true
	if not value and not _clear():
		notice_until=Time.get_ticks_msec()+1040
		return false
	opened=value
	if opened and fraction<.03:direction=1. if side>=.0 else -1.
	if not automatic:
		if value:
			state[_mark()]=true
			if not data.slide:state[_mark()+"/sign"]=int(direction)
		else:
			state.erase(_mark())
			state.erase(_mark()+"/sign")
	if not quiet:AUDIO.play_at(panels[0],"stow")
	if quiet:
		fraction=1. if opened else .0
		_pose()
	set_physics_process(not quiet)
	return true

func _at_door(local:Vector3)->bool:
	return absf(local.z)<3.66 and absf(local.x)<width+.57 and local.y>-.52 and local.y<height+.14


func approach(eye:Vector3,dt:float,guests:Dictionary={})->void:
	var local:=to_local(eye)
	if not guests.is_empty() and not _at_door(local):
		for actor:Variant in guests.values():
			if not is_instance_valid(actor) or not actor.is_inside_tree():continue
			local=to_local(actor.global_position)
			if _at_door(local):break
	if _at_door(local):
		hold=1.61
		drive(true,local.z)
	elif opened:
		hold-=dt
		if hold<=0. and not drive(false):hold=.28

func _physics_process(dt:float)->void:
	if not opened and not _clear():
		drive(true,direction)
		hold=1.5
	var end:=1. if opened else .0
	fraction=move_toward(fraction,end,dt/(.624 if width>1.72 else .417))
	_pose()
	if fraction==end:set_physics_process(false)

func prompt(_id:String,_point:Vector3,_handle:="")->String:
	if automatic:return "" if opened else "Enter"
	if Time.get_ticks_msec()<notice_until:return "The doorway is occupied."
	return "Close doors" if opened else "Open doors"

func outline(_id:String)->Node:
	return art[0] if art.size() else self

func use_control(_id:String,ui:Node,_side:String,point:Vector3,_handle:="")->bool:
	var origin:Vector3=ui.camera.global_position if ui and is_instance_valid(ui.camera) else point
	hold=2.2
	drive(automatic or not opened,to_local(origin).z)
	return true

