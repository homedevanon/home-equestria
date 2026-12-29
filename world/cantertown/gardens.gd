extends RefCounted
## Trees, planting and paired street furniture share the same library
## format. Near firs overlap the pine cards by 10 m so an 8 m landscape
## step cannot open a gap. Street pieces have a separate movement gate.
const LIBRARY := "town_gardens.res"
const BENCHES := preload("res://world/cantertown/benches.gd")
const CELL := 128.
const SECTORS := 8
# Only the four dense non-casting rows justify splitting both bands.
# Keep the lamps together so they need one submission per shadow map.
const SEGMENTED := ["garland", "trellis", "Urn", "Seat"]
const PINE_END := 106.
const PINE_DETAIL := PINE_END+10.
const TREE_MIDDLE_END := 116.
var parent: Node3D
var groups := []
var neighbors: Array[Vector3i] = []
var last := Vector3.INF
var tier := -1

# Paired street meshes share the pose but their pivots can sit metres
# below the visible cloth. Measure to the union of both placed bounds.
# Keep a full movement step in reserve on approach, plus a small return
# band to avoid toggling either boundary when the player rocks in place.
const STREET_STEP := 1.5
const STREET_KEEP := 2.
const STREET_CELL := 64.
var street_groups: Array[StreetGroup] = []
var street_last := Vector3.INF
var street_tier := -1

class StreetCell:
	var poses: Array[Transform3D] = []
	var boxes: Array[AABB] = []
	var ranges := PackedFloat32Array()
	var levels := PackedByteArray()
	var last := Vector3.INF
	var clearance := 0.
	var shown := 0

	func select(p: Vector3, scale: float, limit: float, reset: bool) -> bool:
		# Distance to a box can change by at most the eye displacement.
		# Distant cells sleep until a boundary can actually be crossed.
		if not reset and last.distance_squared_to(p)<clearance*clearance: return false
		last = p
		clearance = INF
		shown = 0
		var changed := false
		for i in poses.size():
			var box := boxes[i]
			var d := p.distance_to(p.clamp(box.position,box.end))
			var old := levels[i]
			var near := maxf(30.,ranges[i]*scale)+STREET_STEP
			var detail := near+(STREET_KEEP if not reset and old==1 else 0.)
			var end := limit+(STREET_KEEP if not reset and old!=0 else 0.)
			var next := 1 if d<detail else 2 if d<end else 0
			if next!=old:
				levels[i] = next
				changed = true
			if next!=0: shown+=1
			# The next test uses the outgoing threshold of the new level.
			var gap := near+STREET_KEEP-d if next==1 else d-limit
			if next==2: gap = minf(d-near,limit+STREET_KEEP-d)
			clearance = minf(clearance,gap)
		return changed

class StreetGroup:
	var cells: Dictionary[Vector3i,StreetCell] = {}
	var batches: Array[MultiMesh] = []
	var views: Array[MultiMeshInstance3D] = []
	var sectors := 1
	var limit := 0.

	func focus(p: Vector3, scale: float, reset: bool) -> void:
		var end := maxf(48.,limit*scale)+STREET_STEP
		var changed := false
		for cell: StreetCell in cells.values():
			if cell.select(p,scale,end,reset): changed = true
		if not changed: return
		# Publish the close and distant slots together. A turn never
		# repacks the buffers. Every camera can cull sectors on its own.
		var counts := PackedInt32Array()
		counts.resize(batches.size())
		var bounds: Array[AABB] = []
		bounds.resize(batches.size())
		for batch: MultiMesh in batches: batch.visible_instance_count = -1
		for cell: StreetCell in cells.values():
			if cell.shown==0: continue
			for i in cell.poses.size():
				var level := cell.levels[i]
				if level==0: continue
				var pose := cell.poses[i]
				var id := (level-1)*sectors
				if sectors>1:
					var offset := pose.origin-p
					id += floori(atan2(offset.z,offset.x)*(sectors/TAU)) & (sectors-1)
				var n := counts[id]
				batches[id].set_instance_transform(n,pose)
				var box := cell.boxes[i]
				bounds[id] = box if n==0 else bounds[id].merge(box)
				counts[id] = n+1
		for i in batches.size():
			if counts[i]>0: batches[i].custom_aabb = bounds[i].grow(.15)
			batches[i].visible_instance_count = counts[i]
			# A zero-count batch still has the bounds of its last street.
			# Publish a refilled sector only after its bounds are current.
			views[i].visible = counts[i]>0

# Detail distance per metre of span, floor, ceiling and final reach.
# Keep the dense woven rows short. Carts, striped cloth and high spans
# lose whole parts of their silhouette in their distant meshes.
static func _street_profile(key: String, end: float) -> Vector4:
	if key.begins_with("Seat"): return Vector4(0.,43.,43.,end)
	if key.begins_with("awn") or key in ["fruitstand","flowercart","cart","parasol"]:
		return Vector4(20.,47.,61.,maxf(114.,end))
	if key.begins_with("tent") or key in ["goldarch","ribbongate","bunting","pennants","banner"]:
		return Vector4(0.,68.,68.,maxf(126.,end))
	match key:
		"Lamp": return Vector4(0.,51.,51.,end)
		"Urn": return Vector4(0.,40.,40.,end)
		"garland","trellis","flowerbox","wallbasket","postbasket":
			return Vector4(0.,33.,33.,maxf(68.,end))
		"rosebarrel","balloons","wave","booksign":
			return Vector4(0.,47.,47.,maxf(92.,end))
	return Vector4(15.,34.,48.,maxf(74.,end))

func _street_batches(group: StreetGroup, key: String, mesh: Mesh, count: int, shadows: bool) -> void:
	for i in group.sectors:
		var name := key if i==0 else key+"_"+str(i)
		group.batches.append(_group(name,mesh,count,shadows,group))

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
	var shade: PackedStringArray = library.get_meta("shadows",PackedStringArray())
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
	# Drawn benches stand where the solid ones do.
	var seat := -1
	for key: String in banks:
		if key != "Seat" and not (key.begins_with("Seat") and key.trim_prefix("Seat").is_valid_int()): continue
		for row: Dictionary in banks[key]:
			seat = int(row.first) if seat<0 else mini(seat,int(row.first))
	if seat>=0: poses = BENCHES.fitted(poses,seat)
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
		var street: StreetGroup
		var reach := Vector4.ZERO
		var span := Vector3.ZERO
		var box := AABB()
		if not tree and not proxy.is_empty():
			street = StreetGroup.new()
			reach = _street_profile(key,limit)
			street.limit = reach.w
			if key in SEGMENTED: street.sectors = SECTORS
			box = models[key].get_aabb()
			span = box.size
			box = box.merge(models[proxy].get_aabb())
		for row: Dictionary in banks[key]:
			count += int(row.count)
			for index in range(row.first,row.first+row.count):
				var n := index*7
				var p := Vector3(poses[n],poses[n+1],poses[n+2])
				var size := Vector3(poses[n+4],poses[n+5],poses[n+6])
				var basis := Basis(Vector3.UP,poses[n+3]).scaled_local(size)
				if street:
					var at := Vector3i((p/STREET_CELL).floor())
					if not street.cells.has(at): street.cells[at] = StreetCell.new()
					var chunk: StreetCell = street.cells[at]
					var pose := Transform3D(basis,p)
					var dimensions := span*size.abs()
					chunk.poses.append(pose)
					chunk.boxes.append(pose*box)
					chunk.ranges.append(clampf(dimensions[dimensions.max_axis_index()]*reach.x,reach.y,reach.z))
					chunk.levels.append(0)
					continue
				var cell := Vector3i((p/CELL).floor())
				if not cells.has(cell):
					cells[cell] = []
					if not fir: ranges[cell] = []
				cells[cell].append(Transform3D(basis,p))
				if fir: continue
				var detail := clampf(size[size.max_axis_index()]*profile.x,profile.y,profile.z)
				ranges[cell].append(detail*detail)
				limit = maxf(limit,detail)
		if street:
			_street_batches(street,key,models[key],count,key=="Lamp" or key in shade)
			_street_batches(street,proxy,models[proxy],count,false)
			street_groups.append(street)
			continue
		# A pine radius smaller than CELL touches at most three cells per axis.
		# Allocate once. Growing a MultiMesh discards previously written poses.
		var capacity := count
		if fir:
			var largest := 0
			for cell: Vector3i in cells: largest = maxi(largest,cells[cell].size())
			capacity = mini(count,neighbors.size()*largest)
		var near := _group(key,models[key],capacity,fir or tree or key=="Lamp" or key in shade)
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
		"RoseBush","Heather","Clump","Holly": return Vector3(38.,48.,78.)
		"Daisy","Iris","Poppy","Grass": return Vector3(46.,32.,original)
	return Vector3(0.,original,original)

func _group(key: String, mesh: Mesh, capacity: int, shadows: bool, street: StreetGroup = null) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = capacity
	batch.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.name = key
	if street:
		node.set_meta(&"street_batch",true)
		node.visible = false
		street.views.append(node)
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if not shadows: node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return batch

func focus(eye: Vector3, quality: int) -> void:
	var p := parent.to_local(eye)
	var scale := .48 if quality==0 else .70 if quality==1 else .86 if quality==2 else 1.
	if street_tier!=quality or p.distance_squared_to(street_last)>=STREET_STEP*STREET_STEP:
		for group: StreetGroup in street_groups:
			group.focus(p,scale,street_tier!=quality)
		street_last = p
		street_tier = quality
	if tier==quality and p.distance_squared_to(last)<64.: return
	tier = quality
	last = p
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
