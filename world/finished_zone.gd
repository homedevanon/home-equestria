extends RefCounted
## A streamed scene whose art is final, like world/cloudsdale. Nothing in it is converted, grounded
## or baked, so zone_manager.gd hands it here whole. A worker builds the nodes and takes them apart.
## The main thread then puts the pieces into the world, a slice per frame: first what is seen, then
## the bodies. A body with a heavy mesh goes in empty and gets its shapes one by one, and one great
## trimesh is dealt out in tiles, because the physics cooks a shape in a single go.
##
## The node names, the bodies and every surface stay as the art has them.
const COOK:=2400      # triangles in one shape, and new ones per frame
const CONVEX:=30      # what a box or a hull counts as
const HOLDER:=8       # a plain node with more children than this is taken apart too
var content:Node
var pieces:Array=[]   # [parent, node, triangles]
var next:=0
var bodies:=0
var _packed:PackedScene
var _task:=-1
var _gone:=false

func begin(packed:PackedScene)->void:
	_packed=packed
	_task=WorkerThreadPool.add_task(_build,false,"finished zone")

# ---- on the worker, outside the tree ----

func _build()->void:
	content=_packed.instantiate()
	_packed=null
	if content==null:return
	var solid:Array=[]
	for body:Node in content.find_children("*","StaticBody3D",true,false):
		solid.append([body.get_parent(),body])
	for pair:Array in solid:_take(pair[0],pair[1])
	_open(content)
	for pair:Array in solid:_body(pair[0],pair[1])
	bodies=solid.size()

func _take(parent:Node,node:Node)->void:
	parent.remove_child(node)
	node.owner=null

func _open(holder:Node)->void:
	for node:Node in holder.get_children():
		if node.get_class()=="Node3D" and node.get_child_count()>HOLDER:
			_open(node)
			continue
		_take(holder,node)
		pieces.append([holder,node,0])

func _body(parent:Node,body:Node)->void:
	var shapes:Array=[]
	var total:=0
	for col:Node in body.get_children():
		var shape:Shape3D=(col as CollisionShape3D).shape if col is CollisionShape3D else null
		if shape==null:continue
		var weight:=CONVEX
		var trimesh:=shape as ConcavePolygonShape3D
		if trimesh!=null:weight=trimesh.get_faces().size()/3
		total+=weight
		shapes.append([col,weight])
	pieces.append([parent,body,0 if total>COOK else total])
	if total<=COOK:return
	for pair:Array in shapes:
		var col:CollisionShape3D=pair[0]
		_take(body,col)
		if pair[1]<=COOK*1.5:
			pieces.append([body,col,pair[1]])
			continue
		var whole:=col.shape as ConcavePolygonShape3D
		var parts:Array[PackedVector3Array]=[]
		_tile(whole.get_faces(),parts,0)
		for i:int in parts.size():
			var part:=col if i==0 else CollisionShape3D.new()
			var shape:=ConcavePolygonShape3D.new()
			shape.backface_collision=whole.backface_collision
			shape.set_faces(parts[i])
			if i>0:
				part.name="%s %d"%[col.name,i]
				part.transform=col.transform
				part.disabled=col.disabled
			part.shape=shape
			pieces.append([body,part,parts[i].size()/3])

## Neighbouring triangles together, by the square of the ground or wall they stand in.
static func _tile(faces:PackedVector3Array,out:Array[PackedVector3Array],depth:int)->void:
	var n:=faces.size()/3
	if n<=COOK*1.5 or depth>4:
		out.append(faces)
		return
	var box:=AABB(faces[0],Vector3.ZERO)
	for i:int in range(0,faces.size(),3):box=box.expand(faces[i])
	var size:=box.size
	var across:=size.x*size.z+size.y*maxf(size.x,size.z)*.25
	var cell:=maxf(sqrt(across*COOK*.8/n),.5)
	# Everything in one cell would come back unchanged.
	cell=minf(cell,maxf(size.x,maxf(size.y,size.z))*.5)
	var tiles:Dictionary={}
	for i:int in range(0,faces.size(),3):
		var middle:=(faces[i]+faces[i+1]+faces[i+2])/3.-box.position
		var key:=Vector3i(int(middle.x/cell),int(middle.y/cell),int(middle.z/cell))
		if not tiles.has(key):tiles[key]=[]
		tiles[key].append(i)
	for key:Vector3i in tiles:
		var mine:=PackedVector3Array()
		mine.resize(tiles[key].size()*3)
		var at:=0
		for i:int in tiles[key]:
			mine[at]=faces[i]
			mine[at+1]=faces[i+1]
			mine[at+2]=faces[i+2]
			at+=3
		_tile(mine,out,depth+1)

# ---- on the main thread ----

## True when everything stands in the world.
func advance(root:Node3D,budget_ms:float)->bool:
	if _task!=-1:
		if not WorkerThreadPool.is_task_completed(_task):return false
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
		if content!=null:root.add_child(content)
		return content==null
	var start:=Time.get_ticks_usec()
	var cooked:=0
	while next<pieces.size():
		var piece:Array=pieces[next]
		if cooked>0 and cooked+int(piece[2])>COOK:return false
		cooked+=int(piece[2])
		next+=1
		if is_instance_valid(piece[0]):
			(piece[0] as Node).add_child(piece[1])
			# find_children() passes over a node that nobody owns.
			(piece[1] as Node).owner=content
		else:(piece[1] as Node).free()
		if float(Time.get_ticks_usec()-start)/1000.>=budget_ms:break
	if next<pieces.size():return false
	pieces.clear()
	return true

## Left before it was finished. True when nothing of it is held outside the world any more. With
## `now` it waits for the worker, for a world that is being torn down.
func drop(now:=false)->bool:
	if _task!=-1:
		if not now and not WorkerThreadPool.is_task_completed(_task):return false
		WorkerThreadPool.wait_for_task_completion(_task)
		_task=-1
	if _gone:return true
	_gone=true
	for i:int in range(next,pieces.size()):
		var node:Variant=pieces[i][1]
		if is_instance_valid(node) and (node as Node).get_parent()==null:(node as Node).free()
	pieces.clear()
	if is_instance_valid(content) and not content.is_inside_tree() and content.get_parent()==null:content.free()
	return true
