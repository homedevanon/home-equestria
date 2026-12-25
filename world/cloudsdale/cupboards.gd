extends Node3D
## The cupboards, drawers and windows the art hung in one house. They answer to the same hand as every
## cupboard of the game (world/household/hands.gd): point and press E, or grip in VR. Each leaf keeps
## its own mesh and hinge. It has no body for walkers: a door that swings into a room pushes nopony.
const SURFACES:=preload("res://world/household/surfaces.gd")
const MOTION:=preload("res://world/household/motion.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const SECONDS:=.348
const NOUNS:={"drawer":"drawer","press":"cupboard","oval":"window"}
var kind:="cupboard"
## Name of the hinge -> {node, leaf, box, rest, swing, slides, noun, open, path}
var parts:Dictionary={}

func add(hinge:AnimatableBody3D)->void:
	var solid:CollisionShape3D
	var leaf:MeshInstance3D
	for child:Node in hinge.get_children():
		if solid==null and child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:solid=child
		if leaf==null and child is MeshInstance3D:leaf=child
	if solid==null or leaf==null:return
	var id:=str(hinge.name)
	var slides:=str(hinge.get_meta("kind"))=="drawer"
	var noun:="drawer" if slides else "cupboard"
	for word:String in NOUNS:
		if word in id:noun=NOUNS[word]
	var swing:=float(hinge.get_meta("swing",0.))
	hinge.sync_to_physics=false
	hinge.collision_layer=SURFACES.TOUCH
	hinge.collision_mask=0
	hinge.set_meta("fixture_id",id)
	hinge.set_meta("cottage_control",self)
	parts[id]={"node":hinge,"leaf":leaf,"box":solid,"rest":hinge.get_meta("rest",hinge.transform),
		"swing":swing if slides else deg_to_rad(swing),"slides":slides,"noun":noun,"open":false}
	if not is_in_group("fixed_controls"):add_to_group("fixed_controls")

func _at(part:Dictionary,share:float)->Transform3D:
	var pose:Transform3D=part.rest
	if part.slides:return pose*Transform3D(Basis.IDENTITY,Vector3(0,0,part.swing*share))
	return pose*Transform3D(Basis(Vector3.UP,part.swing*share),Vector3.ZERO)

## Everything the leaf passes through on its way, in the frame of its own front.
func _path(part:Dictionary)->Array[Transform3D]:
	var way:Array[Transform3D]=[]
	for i:int in 5:way.append(_at(part,i*.25)*(part.box as CollisionShape3D).transform)
	return way

func _meet(a:Dictionary,b:Dictionary)->bool:
	var one:Vector3=((a.box as CollisionShape3D).shape as BoxShape3D).size
	var two:Vector3=((b.box as CollisionShape3D).shape as BoxShape3D).size
	var still:=_at(b,1.)*(b.box as CollisionShape3D).transform
	# The two boxes lie flat on the same floor, so their outlines and their heights decide.
	var foot:=_foot(still,two-Vector3.ONE*.012)
	for pose:Transform3D in _path(a):
		if absf(pose.origin.y-still.origin.y)>(one.y+two.y)*.5-.006:continue
		if not Geometry2D.intersect_polygons(_foot(pose,one-Vector3.ONE*.012),foot).is_empty():return true
	return false

static func _foot(pose:Transform3D,size:Vector3)->PackedVector2Array:
	var line:=PackedVector2Array()
	for corner:Vector2 in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
		var p:=pose*Vector3(corner.x*size.x,0,corner.y*size.z)
		line.append(Vector2(p.x,p.z))
	return line

# ---- what the hand asks ----

func identify(item:Node,_point:Vector3)->String:
	return str(item.name) if parts.has(str(item.name)) else ""

func outline(_key:String,handle:="")->Node3D:
	return parts[handle].leaf if parts.has(handle) else null

func prompt(_key:String,_point:Vector3,handle:="")->String:
	if not parts.has(handle):return ""
	return ("Close " if parts[handle].open else "Open ")+str(parts[handle].noun)

func use_control(_key:String,_inventory:Node,_side:String,_point:Vector3,handle:="")->bool:
	if not parts.has(handle):return false
	var part:Dictionary=parts[handle]
	var opening:=not bool(part.open)
	var pause:=.0
	if opening:
		# A drawer cannot pass a door that stands open in front of it. That one shuts first.
		for other:Dictionary in parts.values():
			if is_same(other,part) or not other.open or not _meet(part,other):continue
			other.open=false
			MOTION.play(other.node,_at(other,0.),SECONDS)
			pause=SECONDS
	part.open=opening
	MOTION.play(part.node,_at(part,1. if opening else 0.),SECONDS,false,pause)
	AUDIO.play_at(part.node,"cover" if opening else "stow")
	return true
