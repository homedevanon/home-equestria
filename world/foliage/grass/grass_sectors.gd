extends RefCounted
## A ring moves as one node. Its child batches keep fixed, local cell offsets,
## so the renderer can cull them separately without rewriting any GPU buffer.
const THIN := [0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5]
const FLOWER_PERIOD := 10
# Ordinary patches and the Everfree glade top out at .30. On spring days
# the full palette multiplier of 1.8 can take that to .54.
const BASE_FLOWERS := 30
const MAX_FLOWERS := 54
const FLOWER_SHARE := MAX_FLOWERS / 100.
const NEVER := Vector2i(2147483647,0)
const BAND := 6.
const BANDS := {3.75: 1.40, 8.0: 2.0, 15.0: 3.0}
static var _detail := {}

## The authored flat clumps contain independent indexed triangles, one per
## blade. Keep a prefix of their original indices, UVs, seed colours and normals.
## That way every retained blade has the very same position across a handoff.
static func mesh(lod: Dictionary, lite: bool) -> ArrayMesh:
	var path: String = lod.lite if lite and lod.has("lite") else lod.mesh
	var count := int(lod.get("blades",0))
	if count==0: return load(path)
	var key := path+"#"+str(count)
	if _detail.has(key): return _detail[key]
	var whole: ArrayMesh = load(path)
	var arrays := whole.surface_get_arrays(0)
	var n := count * 3
	assert(whole.get_surface_count()==1 and whole.surface_get_primitive_type(0)==Mesh.PRIMITIVE_TRIANGLES)
	assert(n<=whole.surface_get_array_index_len(0))
	for i in n: assert(arrays[Mesh.ARRAY_INDEX][i]==i)
	for channel in Mesh.ARRAY_MAX:
		if arrays[channel]!=null:
			var stride := 4 if channel == Mesh.ARRAY_TANGENT else 1
			assert(arrays[channel].size()==stride*whole.surface_get_array_len(0))
			arrays[channel]=arrays[channel].slice(0,n*stride)
	var reduced := ArrayMesh.new()
	reduced.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	reduced.custom_aabb = whole.custom_aabb
	_detail[key] = reduced
	return reduced

static func _flower_order() -> PackedInt32Array:
	# The same lattice addresses are always in the same probability band.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7741
	var n := FLOWER_PERIOD * FLOWER_PERIOD
	var order := PackedInt32Array(range(n))
	for k in range(n-1,0,-1):
		var swap := rng.randi_range(0,k)
		var prev := order[k]
		order[k] = order[swap]
		order[swap] = prev
	return order

static func build(host: Node3D, ring: Dictionary, level: int) -> void:
	var lod: Dictionary = ring.lod
	var flowers := lod.has("shader")
	var enabled := bool(ring.enabled) and level>0
	var key := [ring.mesh,ring.inner,ring.outer,enabled,16 if flowers else level]
	if ring.get("layout",[])==key: return
	ring.layout = key
	if ring.has("anchor"):
		var old: Node3D = ring.anchor
		old.visible = false
		old.queue_free()
		ring.erase("anchor")
	ring.sectors = []
	ring.snap = NEVER
	ring.heights_at = Vector2.INF
	if not enabled: return
	var anchor := Node3D.new()
	anchor.name = "Wildflowers" if flowers else "Blades%d" % roundi(float(ring.outer)*10.)
	anchor.top_level = true
	anchor.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	anchor.visible = false
	host.add_child(anchor)
	ring.anchor = anchor
	var spacing := float(lod.spacing)
	var steps := FLOWER_PERIOD if flowers else (1 if level==16 else 4)
	ring.snap_cells = steps
	# Max movement from the snapped centre + max jitter inside a cell.
	var slack := spacing*.707107*(steps+1) + float(lod.tuft) + .01
	var inner := float(ring.inner)
	var low := maxf(0.,inner-BANDS.get(float(lod.inner),BAND)*.5-slack)
	var high := float(ring.outer)+slack
	if not flowers: high += BANDS.get(float(lod.outer),BAND)*.5
	ring.reach = high
	# Near the eye all four corners usually draw together. On the coarser
	# four-cell snap, the eye can leave a corner behind. Keep those tiles.
	var near_eye := float(lod.outer) <= 8.0
	var one_batch := near_eye and level == 16
	var chunk := float(lod.tile)
	# Outside that patch use three strips per axis centred on the snap
	# interval. The middle strip spans 1/5 of the diameter. This keeps
	# the corner boxes off the eye and avoids tiny outer-edge batches.
	var core := high * .2
	var n := ceili(high/spacing)+steps
	var centre := Vector2.ONE*spacing*.5*steps
	var buckets := {}
	var spring := {}
	var order := _flower_order() if flowers else PackedInt32Array()
	for i in range(-n,n+1):
		for j in range(-n,n+1):
			var later := false
			if flowers:
				var rank := order[posmod(i,steps)*steps+posmod(j,steps)]
				if rank>=MAX_FLOWERS: continue
				later = rank>=BASE_FLOWERS
			elif level<16 and THIN[posmod(i,4)*4+posmod(j,4)]>=level: continue
			var cell := Vector2(i+.5,j+.5)*spacing
			var d2 := cell.distance_squared_to(centre)
			if d2<low*low or d2>high*high: continue
			var sector := Vector2i.ZERO
			if not near_eye:
				var delta := cell - centre
				sector.x = int(delta.x > core) - int(delta.x < -core)
				sector.y = int(delta.y > core) - int(delta.y < -core)
			elif not one_batch:
				sector = Vector2i((cell/chunk).floor())
			if not buckets.has(sector): buckets[sector]=[]
			if later:
				if not spring.has(sector): spring[sector]=[]
				spring[sector].append(cell)
			else: buckets[sector].append(cell)
	for sector in buckets:
		var cells: Array = buckets[sector]
		var ordinary := cells.size()
		if spring.has(sector): cells.append_array(spring[sector])
		var stride := 16 if flowers else 12
		var buffer := PackedFloat32Array()
		buffer.resize(cells.size()*stride)
		var lo := Vector2.INF
		var hi := -Vector2.INF
		for k in cells.size():
			var at: Vector2 = cells[k]
			var o := k*stride
			buffer[o]=1.; buffer[o+5]=1.; buffer[o+10]=1.
			buffer[o+3]=at.x; buffer[o+11]=at.y
			if flowers:
				# Half-open roll interval. The two disjoint groups together
				# give the original probability without reshuffling in spring.
				buffer[o+12]=0. if k<ordinary else BASE_FLOWERS*.01
				buffer[o+13]=(BASE_FLOWERS if k<ordinary else MAX_FLOWERS-BASE_FLOWERS)*.01
			lo=lo.min(at); hi=hi.max(at)
		var mm := MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.use_custom_data=flowers
		mm.mesh=ring.mesh
		mm.instance_count=cells.size()
		mm.buffer=buffer
		var node := MultiMeshInstance3D.new()
		node.multimesh=mm
		node.material_override=ring.material
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.gi_mode=GeometryInstance3D.GI_MODE_DISABLED
		var margin := Vector2.ONE*(.5*spacing+float(lod.tuft)+.95)
		if flowers: node.set_meta("ordinary",ordinary)
		node.set_meta("xz",Rect2(lo-margin,hi-lo+2.*margin))
		anchor.add_child(node)
		ring.sectors.append(node)

static func flowers(ring: Dictionary, bloom: bool) -> void:
	for node: MultiMeshInstance3D in ring.sectors:
		var count := -1 if bloom else int(node.get_meta("ordinary"))
		if node.multimesh.visible_instance_count!=count:
			node.multimesh.visible_instance_count=count

static func move(ring: Dictionary, eye: Vector3, terrain: Node) -> void:
	if not ring.has("anchor"): return
	var step := float(ring.lod.spacing)*int(ring.snap_cells)
	var snap := Vector2i(floori(eye.x/step),floori(eye.z/step))
	if snap==ring.snap: return
	ring.snap=snap
	var at := Vector2(snap)*step
	var anchor: Node3D = ring.anchor
	anchor.position=Vector3(at.x,0.,at.y)
	if at.distance_squared_to(ring.heights_at)<=64.: return
	ring.heights_at=at
	# Keep the box on the surveyed ground even if the camera flies away.
	var reach := float(ring.reach)
	var low := INF
	var high := -INF
	for i in 5:
		for j in 5:
			var h:float = terrain.height_at(Vector3(at.x+(i-2)*reach*.5,0.,at.y+(j-2)*reach*.5))
			if not is_finite(h) or h < -100000.: continue
			low=minf(low,h); high=maxf(high,h)
	if low==INF:
		low=eye.y-50.; high=eye.y+50.
	var pad := maxf(10.,reach*.26)
	ring.floor_min=low
	ring.floor_max=high
	for node:MultiMeshInstance3D in ring.sectors:
		var xz:Rect2=node.get_meta("xz")
		node.custom_aabb=AABB(Vector3(xz.position.x,low-pad,xz.position.y),Vector3(xz.size.x,high-low+pad*2.,xz.size.y))
	anchor.visible=true
