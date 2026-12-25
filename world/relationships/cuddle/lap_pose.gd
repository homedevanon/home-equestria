extends RefCounted
## A half step, transfer over two planted front feet, fold the hocks,
## then settle the jaw. The off-axis clip weights one shoulder instead.
## Ground support is in the keys. Only the last small neck adjustment
## follows the actual cloth and cheek sample.
const LIBRARY:=preload("res://world/relationships/cuddle/knees.res")
const JOINTS:=preload("res://world/characters/locomotion/hind_leg_limits.gd")
const HOLD:=117./60.
const RISE:=1.47
var selection:="across"
var at:=0.
var age:=0.
var _clip:Animation
var _low:Animation
var brace:=0.
var _bones:=PackedInt32Array()
var _hips:=-1
var _neck:=PackedInt32Array()
var _legs:=JOINTS.new()
var pitch:=0.
var yaw:=0.
var _goal:=0.
var _lift:=0.
var _withdraw:=false
var _lateral:=0.


func advance(dt:float,settling:bool)->bool:
	age+=dt
	_withdraw=not settling
	if settling:
		at=move_toward(at,1.,dt/HOLD)
	else:
		at=move_toward(at,0.,dt/(.91 if at>.7 else RISE))
		_lift=move_toward(_lift,1.,dt/.185)
	pitch=move_toward(pitch,_goal,dt*.91)
	yaw=move_toward(yaw,_lateral,.61*dt)
	return at>0.


func align(sideways:float)->void:
	_lateral=clampf(-sideways*2.85,-.19,.19)


func adjust(vertical:float)->void:
	if _withdraw:return
	# A positive depth means that the skin is inside the cloth.
	# Drive the next correction from the last applied angle, so a
	# moving mouth cannot wind up a persistent offset.
	_goal=clampf(pitch+clampf((vertical-.0015)*2.38,-.071,.071),-.24,.51)


func _bind(p:Node,sk:Skeleton3D)->void:
	_clip=LIBRARY.get_animation(selection)
	if brace>0.:_low=LIBRARY.get_animation("low_"+selection)
	for key:String in LIBRARY.get_meta("joints"):_bones.append(sk.find_bone(key))
	_hips=_bones[0]
	for key:String in ["neck1","neck2","head"]:_neck.append(sk.find_bone("pony_"+key))
	_legs.bind(p.joint_limits)


func pose(p:CharacterBody3D,sk:Skeleton3D)->void:
	if _clip==null:_bind(p,sk)
	if _hips<0 or not is_finite(at):return
	var weight:=smoothstep(.0,.114,at)
	var t:=at*HOLD
	if at==1.:t+=.125*(1.-cos(age*2.21))
	apply_keys(p,sk,_clip,t,weight)
	var lean:=smoothstep(.48,.82,at)
	# The first part of getting up clears the partner's legs and hands
	# before the hind feet straighten or the seated player dismounts.
	var angle:=pitch*smoothstep(.68,.92,at)+.24*_lift*smoothstep(.35,.68,at)
	var aim:=Basis(Vector3.UP,yaw*lean)*Basis(Vector3.RIGHT,angle)
	if at>.37:
		for j in _neck.size():
			var i:=_neck[j]
			var old:=sk.get_bone_global_pose(i).basis
			var base:=sk.get_bone_global_pose(sk.get_bone_parent(i)).basis
			var add:=Basis.IDENTITY.slerp(aim,[.53,.32,.15][j])
			var q:Basis=p.joint_limits.constrain(i,base.inverse()*add*old)
			sk.set_bone_pose_rotation(i,q.orthonormalized().get_rotation_quaternion())


func apply_keys(p:CharacterBody3D,sk:Skeleton3D,clip:Animation,t:float,weight:float)->void:
	if _clip==null:_bind(p,sk)
	var origin:=clip.position_track_interpolate(0,t)
	if _low!=null:origin=origin.lerp(_low.position_track_interpolate(0,t),brace)
	var live:=sk.global_transform
	var native:Transform3D=p.global_transform.scaled_local(Vector3.ONE*p.body_scale)*p.pivot.global_transform.affine_inverse()*live
	var parent:=sk.get_bone_parent(_hips)
	if parent>=0:
		live=live*sk.get_bone_global_pose(parent)
		native=native*sk.get_bone_global_rest(parent)
	var reference:=live.affine_inverse()*native
	sk.set_bone_pose_position(_hips,sk.get_bone_pose_position(_hips).lerp(reference*origin,weight))
	for j in _bones.size():
		var i:=_bones[j]
		if i<0:continue
		var q:=clip.rotation_track_interpolate(j+1,t)
		if _low!=null:q=q.slerp(_low.rotation_track_interpolate(j+1,t),brace)
		if i==_hips:q=reference.basis.orthonormalized().get_rotation_quaternion()*q
		if weight<1.:q=sk.get_bone_pose_rotation(i).slerp(q,weight)
		if p.joint_limits.joints.has(i):q=p.joint_limits.constrain(i,Basis(q)).orthonormalized().get_rotation_quaternion()
		sk.set_bone_pose_rotation(i,q.normalized())
	limit_hind(sk)


func limit_hind(sk:Skeleton3D)->void:
	_legs.apply(sk)
