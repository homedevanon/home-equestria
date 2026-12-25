extends RefCounted
## Remember the first point on a fitted coat, in that patch's moving
## frame. The hand collision bodies go to sleep during a carry. Follow
## the same bones without keeping the rest of the fitted hulls awake.
## A missing or replaced skeleton invalidates the grasp.
var _skeleton:WeakRef
var _indices:=PackedInt32Array()
var _names:=PackedStringArray()
var _binds: Array=[]
var _anchors:=PackedVector3Array()
var _weights:=PackedFloat32Array()
var _mix:=0.
var _point:=Vector3.ZERO
var _normal:=Vector3.UP
var region:=""
var side:=""
var first:=Vector3.INF
var _rig:WeakRef
var _key:=""
var _identity: Resource
var _model: Resource


func bind(touch:Node,offer:Dictionary)->bool:
	var actor:Node3D=touch.mare
	if actor!=offer.get("target") or not is_instance_valid(actor) or not actor.is_inside_tree():return false
	first=offer.point
	var n:Vector3=offer.normal
	if not first.is_finite() or not n.is_finite() or n.length_squared()<.0001:return false
	region=offer.region
	_rig=weakref(touch)
	# Opening or folding wings swaps the collision fit, not the
	# skeleton or the coat held by the hand. Keep the original bind.
	_key=touch._installed_key.rsplit("|",true,1)[0]
	_identity=actor.identity
	_model=actor.model_scene
	var skeleton:Skeleton3D
	if offer.has("entry"):
		var entry:Dictionary=offer.entry
		skeleton=touch._rigs[entry.rig] as Skeleton3D
		if not is_instance_valid(skeleton):return false
		_indices=entry.bones
		_binds=entry.fit.binds
		_anchors=entry.fit.anchors
		_weights=entry.fit.weights
		_mix=entry.fit.twist
	else:
		# The snoot also has its own physics shape for booping.
		if region!="head" or not is_instance_valid(actor.boop_node) or offer.get("collider")!=actor.boop_node.snoot:return false
		skeleton=actor.skeleton
		var bone:=skeleton.find_bone("pony_head")
		if bone<0:return false
		_indices=PackedInt32Array([bone])
		_binds=[Transform3D.IDENTITY]
		_anchors=PackedVector3Array([Vector3.ZERO])
		_weights=PackedFloat32Array([1.])
	_skeleton=weakref(skeleton)
	for index in _indices:_names.append(skeleton.get_bone_name(index))
	var frame:=_frame()
	if not frame.origin.is_finite():return false
	_point=frame.affine_inverse()*first
	_normal=frame.basis.inverse()*n.normalized()
	return true


func _frame()->Transform3D:
	var invalid:=Transform3D(Basis.IDENTITY,Vector3.INF)
	if _skeleton==null or _rig==null:return invalid
	var skeleton:Skeleton3D=_skeleton.get_ref()
	var touch:Node=_rig.get_ref()
	if not is_instance_valid(touch) or not is_instance_valid(touch.mare):return invalid
	if touch.mare.identity!=_identity or touch.mare.model_scene!=_model:return invalid
	if touch._installed_key!=_key+"|open" and touch._installed_key!=_key+"|folded":return invalid
	if not skeleton in touch._rigs:return invalid
	if not is_instance_valid(skeleton) or not skeleton.is_inside_tree():return invalid
	var center:=Vector3.ZERO
	var orientation:=Basis.IDENTITY
	var root:=skeleton.global_transform
	for i in _indices.size():
		var index:=_indices[i]
		if index<0 or index>=skeleton.get_bone_count() or skeleton.get_bone_name(index)!=_names[i]:return invalid
		var bone:Transform3D=root*skeleton.get_bone_global_pose(index)*_binds[i]
		if not bone.is_finite() or absf(bone.basis.determinant())<.0000001:return invalid
		center+=(bone*_anchors[i])*_weights[i]
		if i==0:orientation=bone.basis.orthonormalized()
		elif i==1 and _mix>0.:
			orientation=Basis(orientation.get_rotation_quaternion().slerp(bone.basis.get_rotation_quaternion(),_mix))
	return Transform3D(orientation,center)


func point()->Vector3:
	var frame:=_frame()
	return frame*_point if frame.origin.is_finite() else Vector3.INF


func outward()->Vector3:
	var frame:=_frame()
	return frame.basis*_normal if frame.origin.is_finite() else Vector3.ZERO


## A grip may start inside a soft mane or through the disabled layers
## of a pony already supported by the other hand. The convex hull is
## still available there. Approach its nearest point by segments to
## successive support vertices. Every iterate is in the hull. A coarse
## solve can miss by the boundary but can never invent a closer point.
static func _project(vertices:PackedVector3Array,at:Vector3,limit:float)->Vector3:
	if vertices.is_empty():return Vector3.INF
	var spot:=vertices[0]
	for v in vertices:
		if v.distance_squared_to(at)<spot.distance_squared_to(at):spot=v
	for _pass in 18:
		var axis:=at-spot
		if axis.length_squared()<.000004:break
		var far:=spot
		var score:=axis.dot(far)
		for v in vertices:
			var d:=axis.dot(v)
			if d>score:
				far=v
				score=d
		if (at-far).dot(axis)>limit*axis.length():return Vector3.INF
		if far.distance_squared_to(spot)<.00000001:break
		var next:=Geometry3D.get_closest_point_to_segment(at,spot,far)
		if next.distance_squared_to(spot)<.00000004:break
		spot=next
	return spot


static func palm(touch:Node,at:Vector3,radius:float)->Dictionary:
	if not at.is_finite() or radius<=0. or not touch.enabled or not touch.is_inside_tree():return {}
	if touch._entries.is_empty():return {}
	var tick:=Engine.get_physics_frames()
	for rig in touch._rigs.size():
		if is_instance_valid(touch._rigs[rig]) and (touch.mare.is_held() or touch._synced[rig]!=tick):
			touch._unprofiled_sync(rig,true)
	var best:={}
	var gap:=radius
	for e:Dictionary in touch._entries:
		var local:Vector3=e.world.affine_inverse()*at
		var half:Vector3=e.get("extent",Vector3.ZERO)
		if half==Vector3.ZERO:
			for p:Vector3 in e.shape.points:half=half.max(p.abs())
			e.extent=half
		if (local.abs()-half).max(Vector3.ZERO).length_squared()>gap*gap:continue
		var closest:=_project(e.shape.points,local,gap)
		if not closest.is_finite():continue
		var point:Vector3=e.world*closest
		var d:=at.distance_to(point)
		if d>=gap:continue
		var outward:Vector3=at-point
		if d<.002:outward=at-e.world.origin
		if outward.length_squared()<.00001:outward=e.world.basis.y
		outward=outward.normalized()
		gap=d
		best={"target":touch.mare,"entry":e,"region":touch._refine(e,outward),"point":point,
			"normal":outward,"distance":d}
	return best
