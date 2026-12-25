extends RefCounted
## Loose hair yields to a flat support while the owner is on her back.
## Rotate only the six sprung joints, retaining each tail's lengths,
## bend caps and collar. Always return control to the normal springs.

const SWEEP:=[
	Vector3(-.16,.29,.95),Vector3(-.28,.03,.96),Vector3(-.53,-.09,.85),
	Vector3(-.79,-.06,.61),Vector3(-.94,-.03,.32),Vector3(-.99,-.06,-.1)]
var _near:Array[GeometryInstance3D]=[]
var away:=1.
var _linked:=false
var _last:=Vector4.ZERO


func _connect_mesh(mare:Node)->void:
	_linked=true
	for hair:MeshInstance3D in mare.find_children("NearHair*","MeshInstance3D",true,false):
		_near.append(hair)


func _press(value:Vector4)->void:
	if value.is_equal_approx(_last):return
	for target:GeometryInstance3D in _near:
		if is_instance_valid(target):target.set_instance_shader_parameter(&"hair_support",value)
	_last=value


func release()->void:
	_press(Vector4.ZERO)
	_near.clear()
	_linked=false


func pose(mare:Node3D,rig:Skeleton3D,phase:float,seconds:float)->void:
	var t:=minf(phase,2.-phase)
	if t<.27:
		_press(Vector4.ZERO)
		return
	if not _linked:_connect_mesh(mare)
	var p:=mare.global_position
	var size:float=mare.body_scale
	_press(Vector4(p.x,p.y+.002,p.z,size))
	var springs:RefCounted=mare.tail_motion.springs if is_instance_valid(mare.tail_motion) else null
	if springs==null:return
	var amount:=smoothstep(.29,.63,t)
	var stage:=mare.global_basis.orthonormalized()
	for i in mini(SWEEP.size(),springs.bones.size()):
		var b:int=springs.bones[i]
		if b<0 or b>=rig.get_bone_count() or i>=springs._tips.size() or i>=springs.angle_limits.size():continue
		var parent:=rig.get_bone_parent(b)
		if parent<0:continue
		var frame:=rig.global_transform*rig.get_bone_global_pose(parent)
		var axis:=frame.basis.orthonormalized()
		var rest:=rig.get_bone_rest(b).basis.orthonormalized().get_rotation_quaternion()
		var tip:Vector3=springs._tips[i]
		var target:Vector3=SWEEP[i]
		target.x*=away
		var height:float=((frame*rig.get_bone_pose_position(b)).y-p.y)/size
		var reach:float=tip.length()*frame.basis.get_scale().length()/(size*sqrt(3.))
		if reach<.0001:continue
		target.y=clampf((maxf(.036,.074-.008*i)-height)/reach,-.45,.46)
		target.z+=.05*sin(1.47*seconds-i*.44)*i*.2
		var shift:=Quaternion((axis*(rest*tip)).normalized(),stage*target.normalized())
		var local:Quaternion=axis.get_rotation_quaternion().inverse()*shift*axis.get_rotation_quaternion()*rest
		var a:=rest.angle_to(local)
		if a>springs.angle_limits[i]:
			local=rest.slerp(local,float(springs.angle_limits[i])/a)
		var current:=rig.get_bone_pose_rotation(b)
		rig.set_bone_pose_rotation(b,current.slerp(local,amount).normalized())
