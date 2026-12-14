extends RefCounted
## One batch per model, independent of view direction. Near firs overlap
## the pine cards by 10 m so an 8 m camera step cannot open a gap.
const LIBRARY := "town_gardens.res"
const CELL := 128.
const PINE_END := 106.
const PINE_DETAIL := PINE_END+10.
const TREE_MIDDLE_END := 116.
var parent: Node3D
var groups := []
var neighbors: Array[Vector3i] = []
var last := Vector3.INF
var tier := -1

func _init(anchor: Node3D, library: MeshLibrary) -> void:
	parent = Node3D.new()
	parent.name = "Gardens"
	parent.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	anchor.add_child(parent)
	for x in range(-1,2):
		for y in range(-1,2):
			for z in range(-1,2):
				neighbors.append(Vector3i(x,y,z))
	var poses: PackedFloat32Array = library.get_meta("poses")
	var distances: Dictionary = library.get_meta("ranges")
	var models := {}
	var local := {}
	for i in library.get_item_list():
		var name := library.get_item_name(i)
		models[name] = library.get_item_mesh(i)
		local[name] = library.get_item_mesh_transform(i)
	# Both source banks use the same three near fir meshes.
	var banks := {}
	for row: Dictionary in library.get_meta("placements"):
		var key := str(row.id)
		if key.begins_with("Spire"): key = "Fir"+key.right(1)
		if not banks.has(key): banks[key] = []
		banks[key].append(row)
	for key: String in banks:
		var fir := key.begins_with("Fir")
		var tree := models.has(key+"Mid")
		var range_info: Array = distances[key]
		var proxy := "" if fir else str(range_info[1])
		var cells := {}
		var ranges := {}
		var count := 0
		var profile := Vector3(8.5,43.,70.) if tree else _profile(key,range_info[0])
		var limit := float(range_info[2]) if not proxy.is_empty() else 0.
		for row: Dictionary in banks[key]:
			count += int(row.count)
			for index in range(row.first,row.first+row.count):
				var n := index*7
				var p := Vector3(poses[n],poses[n+1],poses[n+2])
				var size := Vector3(poses[n+4],poses[n+5],poses[n+6])
				var basis := Basis(Vector3.UP,poses[n+3]).scaled_local(size)
				var cell := Vector3i((p/CELL).floor())
				if not cells.has(cell):
					cells[cell] = []
					if not fir: ranges[cell] = []
				cells[cell].append(Transform3D(basis,p))
				if fir: continue
				var detail := clampf(size[size.max_axis_index()]*profile.x,profile.y,profile.z)
				ranges[cell].append(detail*detail)
				limit = maxf(limit,detail)
		# A pine radius smaller than CELL touches at most three cells per axis.
		# Allocate once. Growing a MultiMesh discards previously written poses.
		var capacity := count
		if fir:
			var largest := 0
			for cell: Vector3i in cells: largest = maxi(largest,cells[cell].size())
			capacity = mini(count,neighbors.size()*largest)
		var near := _group(key,models[key],capacity,fir or tree or key=="Lamp")
		var middle := _group(key+"Mid",models[key+"Mid"],count,false) if tree else null
		var far := _group(proxy,models[proxy],count,false) if not proxy.is_empty() else null
		groups.append({"near":near,"middle":middle,"far":far,"pine":fir,"limit":limit,
			"cells":cells,"ranges":ranges,"detail_pose":local[key],
			"middle_pose":local[key+"Mid"] if tree else Transform3D.IDENTITY,
			"root_pose":local[proxy] if tree else Transform3D.IDENTITY})

## Metres per unit of placement scale, minimum and maximum. Keep larger
## specimens for longer without changing the distant tree or furniture limits.
func _profile(key: String, original: float) -> Vector3:
	if key.begins_with("Cobble") or key.begins_with("Ledge"): return Vector3(78.,106.,original)
	if key.begins_with("Boxwood"): return Vector3(0.,58.,58.)
	match key:
		"Lamp": return Vector3(0.,30.,30.)
		"Seat","Urn": return Vector3(0.,22.,22.)
		"RoseBush","Heather","Clump","Holly": return Vector3(38.,48.,78.)
		"Daisy","Iris","Poppy","Grass": return Vector3(46.,32.,original)
	return Vector3(0.,original,original)

func _group(key: String, mesh: Mesh, capacity: int, shadows: bool) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.name = key
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if not shadows: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return batch

func focus(eye: Vector3, quality: int) -> void:
	var p := parent.to_local(eye)
	if tier==quality and p.distance_squared_to(last)<64.: return
	tier = quality
	last = p
	var scale := .48 if tier==0 else .70 if tier==1 else .86 if tier==2 else 1.
	var scale_squared := scale*scale
	var middle_limit := TREE_MIDDLE_END*TREE_MIDDLE_END*scale_squared
	var center := Vector3i((p/CELL).floor())
	for group: Dictionary in groups:
		var near: MultiMesh = group.near
		var far: MultiMesh = group.far
		var cells: Dictionary = group.cells
		# A buffer may have been culled completely on the previous frame.
		near.visible_instance_count = -1
		var count := 0
		if group.pine:
			for offset in neighbors:
				var cell := center+offset
				if not cells.has(cell): continue
				for pose: Transform3D in cells[cell]:
					if p.distance_squared_to(pose.origin)>=PINE_DETAIL*PINE_DETAIL: continue
					near.set_instance_transform(count,pose)
					count+=1
			near.visible_instance_count = count
			continue
		var end := float(group.limit)*scale
		var reach := (end+CELL*.867)*(end+CELL*.867)
		var middle: MultiMesh = group.middle
		# Test distance at the planted point before each model's ground offset.
		var detail_pose: Transform3D = group.detail_pose
		var middle_pose: Transform3D = group.middle_pose
		var root_pose: Transform3D = group.root_pose
		var mid_count := 0
		var proxy := 0
		var ranges: Dictionary = group.ranges
		if middle: middle.visible_instance_count = -1
		if far: far.visible_instance_count = -1
		for key: Vector3i in cells:
			if p.distance_squared_to((Vector3(key)+Vector3(.5,.5,.5))*CELL)>reach: continue
			var detail_squared: Array = ranges[key]
			var i := 0
			for pose: Transform3D in cells[key]:
				var d := p.distance_squared_to(pose.origin)
				# Even on Very Low retain at least 8 m beyond the update step.
				var detail := maxf(256.,float(detail_squared[i])*scale_squared)
				i+=1
				if d<detail:
					near.set_instance_transform(count,pose*detail_pose if middle else pose)
					count+=1
					continue
				if not far or d>=end*end: continue
				# Keep the 3D crown under a flying player. Upright cards
				# become edge-on when the eye looks directly down on them.
				if middle:
					var dy := p.y-pose.origin.y
					if d<minf(4.*detail,middle_limit) or dy*dy>d*.5:
						middle.set_instance_transform(mid_count,pose*middle_pose)
						mid_count+=1
						continue
					pose = pose*root_pose
				far.set_instance_transform(proxy,pose)
				proxy+=1
		near.visible_instance_count = count
		if middle: middle.visible_instance_count = mid_count
		if far: far.visible_instance_count = proxy
