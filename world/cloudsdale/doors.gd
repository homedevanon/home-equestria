extends Node
## The doors of Cloudsdale: 28 front doors and the three gates of the Weather Factory, each on the
## hinge the art gave it, and the cupboards and drawers of the parents' house. A leaf that stood
## still in the scene moves to a real door of the game (leaf.gd), with its own mesh and its own box.
## homes.gd and hall.gd ask here for the door of their room.
const LEAF:=preload("res://world/cloudsdale/leaf.gd")
const GLOW:=preload("res://world/cloudsdale/glow.gd")
const CUPBOARDS:=preload("res://world/cloudsdale/cupboards.gd")
const GATES:=["weather-gate-0","weather-gate-1","weather-gate-11"]
var city:Node3D
## Home id of places.json -> its front door.
var leaves:Dictionary={}
## Gate name -> [left leaf, right leaf], left and right as seen from the portico.
var gates:Dictionary={}
var cupboards:Node3D
var problems:Array[String]=[]

func open(owner_:Node3D,_body:Node3D)->void:
	city=owner_
	var scene:Node3D=city.art()
	var homes:Dictionary=city.places().get("homes",{})
	for id:String in homes:
		var site:=scene.get_node_or_null(str(homes[id].get("node",""))) as Node3D
		if site==null:
			problems.append(id)
			continue
		for node:Node in site.get_children():
			if not node is AnimatableBody3D or not node.has_meta("kind"):continue
			match str(node.get_meta("kind")):
				"door":
					var leaf:=_hang(node,_vector(node.get_meta("handle",[])),float(node.get_meta("swing",90.)),false)
					if leaf!=null and not leaves.has(id):leaves[id]=leaf
				"cabinet","drawer":
					if cupboards==null:
						cupboards=CUPBOARDS.new()
						cupboards.name="Cupboards"
						site.add_child(cupboards)
					cupboards.add(node)
		if not leaves.has(id):problems.append(id)
	_open_gates(scene)
	if not problems.is_empty():push_warning("[cloudsdale] no door at: "+", ".join(problems))

func close()->void:
	leaves.clear()
	gates.clear()
	cupboards=null

## The front door of a home of places.json, or null.
func front(id:String)->Node3D:
	var leaf:Variant=leaves.get(id)
	return leaf if is_instance_valid(leaf) else null

func gate(key:String)->Array:
	return gates.get(key,[])

static func _vector(raw:Variant)->Vector3:
	if raw is Vector3:return raw
	return Vector3(raw[0],raw[1],raw[2]) if raw is Array and raw.size()==3 else Vector3.INF

## The art's hinge becomes the frame of the door: shut is its own zero. `turned`: the leaf hangs to
## the left of its hinge. Seen from the other side it hangs to the right, as the game's doors do.
func _hang(hinge:Node3D,grip:Vector3,swing:float,turned:bool)->Node3D:
	var mesh:=hinge.get_node_or_null("Leaf") as MeshInstance3D
	var solid:=hinge.get_node_or_null("Slab") as CollisionShape3D
	for child:Node in hinge.get_children():
		if mesh==null and child is MeshInstance3D:mesh=child
		if solid==null and child is CollisionShape3D:solid=child
	if mesh==null or not grip.is_finite():return null
	var box:=mesh.transform*mesh.get_aabb()
	if solid==null or not solid.shape is BoxShape3D:
		solid=CollisionShape3D.new()
		solid.shape=BoxShape3D.new()
		(solid.shape as BoxShape3D).size=box.size
		solid.position=box.get_center()
	else:
		var size:=(solid.shape as BoxShape3D).size
		box=solid.transform*AABB(-size*.5,size)
	var about:=Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO) if turned else Transform3D.IDENTITY
	var frame:=Node3D.new()
	frame.name="Frame_"+str(hinge.name).trim_prefix("Hinge_")
	frame.transform=(hinge.get_meta("rest",hinge.transform) as Transform3D)*about
	var leaf:=LEAF.new()
	leaf.name="FrontDoor" if hinge.has_meta("kind") else str(hinge.name).trim_prefix("Hinge_")
	for part:Node3D in [mesh,solid]:
		var pose:=about*part.transform
		if part.get_parent()!=null:part.get_parent().remove_child(part)
		part.owner=null
		part.transform=pose
		leaf.add_child(part)
	solid.name="LeafCollision"
	leaf.art=mesh
	leaf.pull=GLOW.piece("handles",str(city.art().get_path_to(hinge))) as Mesh
	leaf.handle=about*grip
	leaf.max_open=minf(deg_to_rad(absf(swing)),PI*.5)
	# A leaf that hangs to the right swings in with a positive turn. A turned one the other way round.
	leaf.swing_direction=signf(swing)
	box=about*box
	leaf.navigation_box=AABB(Vector3(-.1,-.1,-box.end.x),Vector3(box.end.x+.2,box.end.y+.2,box.end.x*2.))
	if hinge.get_child_count()==0:hinge.queue_free()
	else:hinge.process_mode=Node.PROCESS_MODE_DISABLED
	hinge.get_parent().add_child(frame)
	frame.add_child(leaf)
	return leaf

func _open_gates(scene:Node3D)->void:
	var art:=scene.get_node_or_null("WeatherArt") as Node3D
	if art==null:
		problems.append("WeatherArt")
		return
	var rows:Dictionary={}
	for raw:Variant in art.get_meta("fittings",[]):
		if raw is Dictionary and raw.get("type")=="door":rows[str(raw.get("id",""))]=raw
	for key:String in GATES:
		var pair:Array=[]
		for side:String in ["left","right"]:
			var hinge:=art.get_node_or_null("Hinge_%s-%s"%[key,side]) as Node3D
			if hinge==null:break
			var row:Dictionary=rows.get("%s-%s"%[key,side],{})
			var swing:=float(row.get("open",hinge.get_meta("swing",-90. if side=="left" else 90.)))
			var leaf:=_hang(hinge,_vector(row.get("handle",_middle(hinge))),swing,side=="right")
			if leaf!=null:pair.append(leaf)
		if pair.size()!=2:
			problems.append(key)
			continue
		pair[0].partner=pair[1]
		pair[1].partner=pair[0]
		gates[key]=pair

## Without a listed handle: at the free edge, a metre and a bit up.
static func _middle(hinge:Node3D)->Array:
	for child:Node in hinge.get_children():
		if not child is MeshInstance3D:continue
		var box:AABB=(child as Node3D).transform*(child as MeshInstance3D).get_aabb()
		var x:=box.end.x if box.get_center().x>0. else box.position.x
		return [x*.88,minf(1.16,box.end.y*.5),box.end.z+.02]
	return []
