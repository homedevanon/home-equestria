extends RefCounted
## The city's cloud as plain triangles, read from the same volumes and collision faces that the art
## ships for vapour.gd and for the feet. For views without volumetric clouds. Pure functions of
## their arguments: sky.gd calls them on a worker, tools/cloudsdale/bake_far.gd for the distant view.
const TILE:=80.
const CORNERS:=[Vector3i(0,0,0),Vector3i(1,0,0),Vector3i(0,1,0),Vector3i(1,1,0),Vector3i(0,0,1),Vector3i(1,0,1),Vector3i(0,1,1),Vector3i(1,1,1)]
const EDGES:=[0,1,2,3,4,5,6,7, 0,2,1,3,4,6,5,7, 0,4,1,5,2,6,3,7]

class Tile:
	var at:={}
	var points:=PackedVector3Array()
	var keys:Array[Vector3i]=[]
	var index:=PackedInt32Array()

## Where a sample of a cloud stands, in metres from its origin. Beyond its core the samples of the big town lie further apart.
static func spot_of(payload:Dictionary,at:Vector3)->Vector3:
	var step:=float(payload.step)
	if not payload.has("core"):return at*step
	var a:Array=payload.core[0]
	var b:Array=payload.core[1]
	var m:=at.clamp(Vector3(a[0],a[1],a[2]),Vector3(b[0],b[1],b[2]))
	return m*step+(at-m)*float(payload.wide)

## A single builder reads this signal. Keep it set between skin() and meshes().
static func _stopped(cancel:Semaphore)->bool:
	if cancel==null or not cancel.try_wait():return false
	cancel.post()
	return true

## The skin of one volume, `depth` metres under its surface, read at every `stride`th sample.
## Triangles in the space of the node that carries the payload, wound to face outwards.
static func skin(payload:Dictionary,stride:int,depth:float,cancel:Semaphore=null)->PackedVector3Array:
	var out:=PackedVector3Array()
	if _stopped(cancel):return out
	var s:Array=payload.shape
	var sx:=int(s[0])
	var sy:=int(s[1])
	var sz:=int(s[2])
	var raw:=(payload.data as PackedByteArray).decompress(sx*sy*sz,FileAccess.COMPRESSION_DEFLATE)
	if raw.size()!=sx*sy*sz:return out
	var level:=float(payload.bias)+depth*float(payload.per_metre)
	var w:=(sx-1)/stride+1
	var h:=(sy-1)/stride+1
	var d:=(sz-1)/stride+1
	var value:=PackedFloat32Array()
	value.resize(w*h*d)
	var solid:=PackedByteArray()
	solid.resize(w*h*d)
	var i:=0
	for z:int in d:
		if _stopped(cancel):return out
		for y:int in h:
			var row:=(z*sy+y)*stride*sx
			for x:int in w:
				var v:=float(raw[row+x*stride])-level
				value[i]=v
				if v>0.:solid[i]=1
				i+=1
	raw.clear()
	var o:=Vector3(payload.origin[0],payload.origin[1],payload.origin[2])
	var jump:=PackedInt32Array()
	for c:Vector3i in CORNERS:jump.append(c.x+c.y*w+c.z*w*h)
	# One point per cell that the surface crosses, in the middle of its crossings.
	var spot:={}
	for z:int in d-1:
		for y:int in h-1:
			if y%8==0 and _stopped(cancel):return out
			i=(z*h+y)*w
			for x:int in w-1:
				var n:=solid[i]+solid[i+1]+solid[i+jump[2]]+solid[i+jump[3]]+solid[i+jump[4]]+solid[i+jump[5]]+solid[i+jump[6]]+solid[i+jump[7]]
				if n!=0 and n!=8:
					var sum:=Vector3.ZERO
					var hits:=0
					for e:int in range(0,24,2):
						var a:int=i+jump[EDGES[e]]
						var b:int=i+jump[EDGES[e+1]]
						if solid[a]==solid[b]:continue
						sum+=Vector3(CORNERS[EDGES[e]]).lerp(Vector3(CORNERS[EDGES[e+1]]),value[a]/(value[a]-value[b]))
						hits+=1
					spot[i]=o+spot_of(payload,(Vector3(x,y,z)+sum/hits)*stride)
				i+=1
	# Four cells meet at every grid line that enters or leaves the cloud.
	var along:=PackedInt32Array([1,w,w*h])
	i=0
	for cell:int in spot:
		i+=1
		if i%512==0 and _stopped(cancel):return PackedVector3Array()
		for axis:int in 3:
			var u:=along[(axis+1)%3]
			var v:=along[(axis+2)%3]
			if solid[cell]==solid[cell+along[axis]]:continue
			if not (spot.has(cell-u) and spot.has(cell-v) and spot.has(cell-u-v)):continue
			var a:Vector3=spot[cell]
			var b:Vector3=spot[cell-u]
			var c:Vector3=spot[cell-u-v]
			var e:Vector3=spot[cell-v]
			# Godot's front is clockwise: seen from outside, along the axis when the inside lies before it.
			if solid[cell]==1:out.append_array(PackedVector3Array([a,e,c,a,c,b]))
			else:out.append_array(PackedVector3Array([a,b,c,a,c,e]))
	return out

## Triangles as smooth meshes, one per square of ground, so that what is behind the eye is left out.
## Rows are [faces, sheet]: a sheet is walked on and faces up whichever way it was wound.
static func meshes(rows:Array,square:=TILE,cancel:Semaphore=null)->Array[ArrayMesh]:
	var slope:={}
	var tiles:={}
	for row:Array in rows:
		var faces:PackedVector3Array=row[0]
		for i:int in range(0,faces.size()-2,3):
			if i%768==0 and _stopped(cancel):return []
			var a:=faces[i]
			var b:=faces[i+1]
			var c:=faces[i+2]
			var out:=(a-c).cross(a-b)
			if row[1] and out.y<0.:
				var swap:=b
				b=c
				c=swap
				out=-out
			var key:=Vector2i(floori((a.x+b.x+c.x)/3./square),floori((a.z+b.z+c.z)/3./square))
			var tile:Tile=tiles.get(key)
			if tile==null:
				tile=Tile.new()
				tiles[key]=tile
			for p:Vector3 in [a,b,c]:
				var spot:=Vector3i((p*64.).round())
				slope[spot]=slope.get(spot,Vector3.ZERO)+out
				if not tile.at.has(spot):
					tile.at[spot]=tile.points.size()
					tile.points.append(p)
					tile.keys.append(spot)
				tile.index.append(tile.at[spot])
	var made:Array[ArrayMesh]=[]
	for tile:Tile in tiles.values():
		if _stopped(cancel):return []
		var normals:=PackedVector3Array()
		normals.resize(tile.points.size())
		for i:int in tile.keys.size():
			var n:Vector3=slope[tile.keys[i]]
			normals[i]=n.normalized() if n.length_squared()>0. else Vector3.UP
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=tile.points
		arrays[Mesh.ARRAY_NORMAL]=normals
		arrays[Mesh.ARRAY_INDEX]=tile.index
		var mesh:=ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		made.append(mesh)
	return made
