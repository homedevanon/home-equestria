extends RefCounted
## A handle has its own grip and ray target. It follows the door whether open
## or shut. A cupboard handle below a tap never controls the water.
const SURFACES:=preload("res://world/household/surfaces.gd")
const MOVE:=preload("res://world/household/motion.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const KINDS:=["sink","counter","hob","fridge"]

static func install(room:Node3D,key:String)->void:
	var o:Dictionary=room.rows[key]
	if not o.action in KINDS:return
	var piece:StaticBody3D=room.items[key]
	var boxes:Dictionary={}
	var columns:=0
	for m:Dictionary in room.parts[key]:
		if m.get("action")=="pull" and m.get("rank")==0:columns+=1
	for m:Dictionary in room.parts[key]:
		if not m.get("action") in ["swing","pull","oven","breadbox"]:continue
		var dims:Vector3
		var offset:Vector3
		var label:String
		var w:float=o.width
		var anchor:=SURFACES.at(m.anchor)
		match o.action:
			"sink":
				label="cupboard"
				dims=Vector3(float(m.get("face",w*.5))-.019,.518,.088)
				offset=Vector3(float(m.get("centre",-anchor.x*.5)),.264,.025)
			"hob":
				label="oven"
				dims=Vector3(w-.065,.47,.094)
				offset=Vector3(.0,.244,.024)
			"counter":
				if m.action=="breadbox":
					label="bread box"
					dims=Vector3(m.span,.116,m.depth)
					offset=Vector3(.0,.069,float(m.depth)*.5)
				else:
					label="drawer"
					dims=Vector3(float(m.get("face",w/maxi(columns,1)))-.019,.193,.086)
					offset=Vector3(.0,.0,.033)
			"fridge":
				var top:=anchor.y>1.12
				label="freezer" if top else "icebox"
				dims=Vector3(w-.039,.427 if top else .934,.094)
				offset=Vector3(-anchor.x,.0,.002)
			_:continue
		var id:=str(m.node.name)
		var grip:=SURFACES.body(room,"Pull_"+id,SURFACES.TOUCH,piece.transform*Transform3D(Basis.IDENTITY,anchor))
		grip.set_meta("fixture_id",key)
		grip.set_meta("handle",id)
		SURFACES.box(grip,offset,dims)
		var record:={"grip":grip,"part":m,"origin":anchor,"noun":label,"item":id}
		boxes[id]=record
		if room.state.get("pull/"+id,false):
			_close_corner(room,key,record,false)
			_pose(record,piece,true,false)
	room.drawers[key]=boxes

static func _leaf(info: Dictionary, t: float) -> Transform3D:
	var m: Dictionary = info.part
	var target:=Transform3D(Basis.IDENTITY,info.origin)
	match m.action:
		"pull":target.origin.z+=t*float(m.distance)
		"swing":target.basis=Basis(Vector3.UP,float(m.side)*t*deg_to_rad(82.))
		"oven":target.basis=Basis(Vector3.RIGHT,1.158*t)
		"breadbox":target.basis=Basis(Vector3.RIGHT,-1.11*t)
	return target

static func pose_now(info: Dictionary, piece: StaticBody3D, open: bool) -> void:
	_pose(info, piece, open, false)

static func _pose(info:Dictionary,piece:StaticBody3D,on:bool,live:bool,delay:=.0)->void:
	var m:Dictionary=info.part
	var target:=_leaf(info,1. if on else .0)
	var time:=.348 if live else .0
	var visual:Transform3D=m.rest
	visual.basis=target.basis*visual.basis
	visual.origin+=target.origin-Vector3(info.origin)
	MOVE.play(m.node,visual,time,false,delay)
	MOVE.play(info.grip,piece.transform*target,time,false,delay)

# A drawer travelling out of a return can cross a neighbouring oven or
# cupboard door. Cache the swept bounds lazily, in unrotated room space.
static func _sweep(piece: StaticBody3D, info: Dictionary) -> AABB:
	if info.has("path"):return info.path
	var knob: CollisionShape3D=info.grip.get_child(0)
	var dim: Vector3=knob.shape.size
	var hull:=AABB(-dim*.5,dim)
	var path:=AABB()
	for i in 5:
		var at: Transform3D=piece.transform*_leaf(info,i*.25)*knob.transform
		var step:=at*hull
		path=step if i==0 else path.merge(step)
	info.path=path.grow(-.006)
	return info.path

static func _close_corner(room:Node3D,key:String,info:Dictionary,live:bool)->bool:
	var other_open:=false
	var piece:StaticBody3D=room.items[key]
	for other_key:String in room.drawers:
		if key==other_key:continue
		var neighbour:StaticBody3D=room.items[other_key]
		if absf(neighbour.basis.z.dot(piece.basis.z))>.95:continue
		for other:Dictionary in room.drawers[other_key].values():
			var token:String="pull/"+other.item
			if not room.state.has(token):continue
			if not _sweep(piece,info).intersects(_sweep(neighbour,other)):continue
			room.state.erase(token)
			_pose(other,neighbour,false,live)
			other_open=true
	return other_open

static func find(room:Node3D,key:String,point:Vector3,handle:="")->Dictionary:
	if not room.drawers.has(key):return {}
	var list:Dictionary=room.drawers[key]
	if not handle.is_empty():return list.get(handle,{})
	if list.is_empty():return {}
	var piece:Node3D=room.items[key]
	var q:=piece.to_local(point)
	var kind:String=room.rows[key].action
	if kind in ["sink","hob"] and (q.y>.699 or q.z<float(room.rows[key].depth)*.326):return {}
	var best:=INF
	var chosen:Dictionary={}
	for info:Dictionary in list.values():
		var p:Vector3=info.origin
		var d:=q.distance_squared_to(p)
		if d>=best:continue
		best=d
		chosen=info
	return chosen

static func prompt(room:Node3D,info:Dictionary)->String:
	var open:bool=room.state.get("pull/"+info.item,false)
	return ("Close " if open else "Open ")+str(info.noun)

static func use(room:Node3D,key:String,info:Dictionary)->void:
	var token:String="pull/"+info.item
	var opening:=not bool(room.state.get(token,false))
	var pause:=.0
	if opening:
		if _close_corner(room,key,info,true):pause=.344
		room.state[token]=true
	else:room.state.erase(token)
	_pose(info,room.items[key],opening,true,pause)
	AUDIO.play_at(info.grip,"cover" if opening else "stow")

