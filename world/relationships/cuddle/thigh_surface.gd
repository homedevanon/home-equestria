extends "res://world/relationships/posed_shoulder_surface.gd"
## Two independent pressure patches, one on each actual trouser leg.
## The garment supplies triangles, the landing clip supplies weighted
## vertices of the underside of the coat. Sample after all pose modifiers.
var _guest:Skeleton3D
var _members:=PackedInt32Array()
var _used:=PackedInt32Array()
var _patch:Dictionary
var _frames:Array[Transform3D]=[]
var _last:Array[Transform3D]=[]
var _available:=false
var _due:=false
var driver_usec:=0
var rebuilds:=0
var _vertices:=PackedVector3Array()
var _mesh_dirty:=true


func begin(person:Node3D,rig:Skeleton3D,keys:PackedStringArray,data:Dictionary)->bool:
	if data.is_empty() or not is_instance_valid(rig):return false
	for key:String in keys:
		var index:=rig.find_bone(key)
		if index<0:return false
		_members.append(index)
	_frames.resize(_members.size())
	for j in _members.size():_frames[j]=Transform3D.IDENTITY
	_guest=rig
	_patch=data
	for id:int in data.ids:
		if not _used.has(id):_used.append(id)
	if not bind_cloth(person,["LeftUpperLeg","RightUpperLeg","LeftLowerLeg","RightLowerLeg"]):return false
	rig.skeleton_updated.connect(_coat)
	return true


func _coat()->void:
	if not _due or not is_instance_valid(_guest) or not _guest.is_inside_tree():return
	_due=false
	_available=false
	var frame:=_guest.global_transform
	for j:int in _used:
		var joint:=frame*_guest.get_bone_global_pose(_members[j])
		if not joint.is_finite():return
		_frames[j]=joint
	_available=true


func _cloth_changed()->bool:
	if _last.size()!=_poses.size():return true
	for i in _last.size():
		if _motion_bound(_last[i],_poses[i],_cloth_radius[i])>.00042:return true
	return false


func sample(frame:Transform3D,size:float)->Dictionary:
	_due=true
	if not _ready or not _available or not poll():return {}
	_available=false
	var start:=Time.get_ticks_usec()
	if _cloth_changed():
		_vertices=_skin(_starts,_slots,_points,_weights,_poses)
		_mesh_dirty=true
		_last=_poses.duplicate()
	var coat:=_skin(_patch.offsets,_patch.ids,_patch.points,_patch.weights,_frames)
	var result:=paired(coat,frame,size)
	driver_usec=Time.get_ticks_usec()-start
	return result


func paired(coat:PackedVector3Array,frame:Transform3D,size:float)->Dictionary:
	if native_enabled and _native!=null and _native.has_method("surface_support"):
		return _native.surface_support(coat,_vertices,_triangles,frame,size)
	if _mesh_dirty:
		var faces:=PackedVector3Array()
		faces.resize(_triangles.size())
		for i in _triangles.size():faces[i]=_vertices[_triangles[i]]
		if faces.is_empty() or not _mesh.create_from_faces(faces):return {}
		_mesh_dirty=false
		rebuilds+=1
	var up:=Vector3.UP*(.14*size)
	var floor_y:=frame.origin.y+.047*size
	var local:=frame.affine_inverse()
	var gaps:=[INF,INF]
	var skin:=[Vector3.INF,Vector3.INF]
	var cloth:=[Vector3.INF,Vector3.INF]
	for pt:Vector3 in coat:
		if pt.y<floor_y:continue
		var p:Vector3=local*pt
		if absf(p.x)<.045*size or absf(p.x)>.235*size:continue
		var hit:=_mesh.intersect_segment(pt+up,pt-up)
		if hit.is_empty() or hit.position.y<floor_y:continue
		var j:=0 if p.x<0. else 1
		var signed_height:float=pt.y-hit.position.y
		if signed_height<gaps[j]:
			gaps[j]=signed_height
			skin[j]=pt
			cloth[j]=hit.position
	if not is_finite(gaps[0]) or not is_finite(gaps[1]):return {}
	return {"gaps":Vector2(gaps[0],gaps[1]),"skin":skin,"cloth":cloth}


func finish()->void:
	if is_instance_valid(_guest) and _guest.skeleton_updated.is_connected(_coat):_guest.skeleton_updated.disconnect(_coat)
	_guest=null
	super.finish()
