extends RefCounted
## A short, one-sided squeeze and release on the loaded cheek bone.
## The existing head follows speech and gaze. Hold no pose on the
## other side and keep the expressive drawing beneath the touch.
const WINDOW:=1.05
const LET_GO:=.19
const IN_TIME:=.145
const REFRESH:=.16
var where:=""
var source:=""
var local:=Vector3.ZERO
var amount:=0.
var age:=0.
var ttl:=0.
var _head:Node
var _press:Pull
var _driver:Node
var _normal:=Vector3.ZERO
var _offset:=Vector3.ZERO


class Pull extends SkeletonModifier3D:
	var bone:=-1
	var delta_pose:=Vector3.ZERO

	func _process_modification()->void:
		var rig:=get_skeleton()
		if rig==null or bone<0 or bone>=rig.get_bone_count() or not delta_pose.is_finite():return
		var parent:=rig.get_bone_parent(bone)
		if parent<0:return
		var basis:=rig.get_bone_global_pose(parent).basis
		if not basis.is_finite() or absf(basis.determinant())<.000001:return
		rig.set_bone_pose_position(bone,rig.get_bone_pose_position(bone)+basis.inverse()*delta_pose)


static func _frame(driver:Node)->Transform3D:
	var rig:Skeleton3D=driver.head_skeleton
	return rig.global_transform*rig.get_bone_global_pose(driver._head_bone)


static func allowed(driver:Node)->bool:
	if not is_instance_valid(driver) or not is_instance_valid(driver.mare) or not driver.mare.is_inside_tree():return false
	var actor:Node3D=driver.mare
	if actor.get("sleeping")==true or actor.is_held() or actor.has_meta("spa_client") or actor.has_meta("affection_active"):return false
	if actor.get("flight")!=null and actor.flight.active():return false
	if not is_instance_valid(actor.head) or not actor.head.has_method("cheek_reaction") or not is_instance_valid(driver.head_skeleton) or driver._head_bone<0:return false
	# Honor the same non-romantic close contact boundary as a hug.
	if actor.has_meta("relationship_runtime"):
		var runtime:Node=actor.get_meta("relationship_runtime")
		if is_instance_valid(runtime) and runtime.get("bonds")!=null and runtime.bonds.has_method("stance"):
			if runtime.bonds.stance(str(actor.get_meta("relationship_id","")),"hug")!="yes":return false
	return true


static func patch(driver:Node,point:Vector3)->String:
	if not point.is_finite() or not allowed(driver):return ""
	var rig:Skeleton3D=driver.head_skeleton
	var head:=_frame(driver)
	if not head.is_finite() or absf(head.basis.determinant())<.000001:return ""
	var at:=head.affine_inverse()*point
	var key:="left" if at.x>0. else "right"
	var index:=rig.find_bone(driver.CHEEK_BONES[key])
	if index<0:return ""
	var center:=head.affine_inverse()*(rig.global_transform*rig.get_bone_global_pose(index)).origin
	var delta:=at-center
	# Only the pad under the eye. A finger on the muzzle, eye,
	# forehead, ear or mane cannot take the action.
	if absf(at.x)<absf(center.x)*.62 or absf(delta.x)>.062 or delta.y<-.032 or delta.y>.062 or absf(delta.z)>.064:return ""
	if point.distance_to(driver.nose_world())<.079*driver.mare.body_scale:return ""
	return key


func begin(driver:Node,point:Vector3,key:String,by:String)->bool:
	if not source.is_empty() or amount>.001 or key.is_empty() or patch(driver,point)!=key:return false
	var rig:Skeleton3D=driver.head_skeleton
	var bone:=rig.find_bone(driver.CHEEK_BONES[key])
	if bone<0:return false
	if not is_instance_valid(_press) or _press.get_parent()!=rig:
		_press=Pull.new()
		_press.name="CheekContact"
		_press.active=false
		rig.add_child(_press)
	_driver=driver
	_head=driver.mare.head
	_press.bone=bone
	where=key
	source=by
	age=0.
	ttl=REFRESH
	local=_frame(driver).affine_inverse()*point
	_normal=Vector3(.91 if where=="left" else -.91,.12,.33).normalized()
	driver.wake_tick()
	driver.mare.begin_touch(Vector3.ZERO,.24)
	# Use the existing quiet contact path. One reaction per deliberate
	# gesture. No extra model request or romantic cue on every frame.
	var skin:Node=driver.mare.get("touch_body")
	if is_instance_valid(skin) and skin.has_method("note_cheek_contact"):skin.note_cheek_contact()
	return true


func current()->Vector3:
	if source.is_empty() or not is_instance_valid(_driver) or not is_instance_valid(_driver.head_skeleton):return Vector3.INF
	return _frame(_driver)*(local+_offset)


func refresh(by:String)->bool:
	if source!=by or age>=WINDOW:return false
	ttl=REFRESH
	return true


func end(by:String)->void:
	if source==by:ttl=0.


func _clear()->void:
	if is_instance_valid(_press):
		_press.active=false
		_press.delta_pose=Vector3.ZERO
	if is_instance_valid(_head):_head.cheek_reaction("",0.)
	source=""
	where=""
	_driver=null
	_head=null
	_offset=Vector3.ZERO
	amount=0.


func step(dt:float,away:bool)->void:
	if source.is_empty():return
	if away or not is_instance_valid(_driver) or not is_instance_valid(_press) or not is_instance_valid(_head) or _driver.mare.head!=_head:
		_clear()
		return
	age+=dt
	ttl-=dt
	var pressed:=age<WINDOW and ttl>0. and allowed(_driver)
	if not pressed:ttl=0.
	amount=move_toward(amount,1. if pressed else 0.,dt/(IN_TIME if pressed else LET_GO))
	if amount<=0.:
		_clear()
		return
	var eased:=smoothstep(0.,1.,amount)
	# Compress first, then ease the lower cheek out and a little
	# down. Pushing the upper skin into the lash cuts its ink in two.
	var pull:=smoothstep(.06,.21,age)
	var extension:=lerpf(-.009,.009,pull)
	_offset=(_normal*extension+Vector3(0.,-.004,-.016)*pull)*eased
	var rig:Skeleton3D=_driver.head_skeleton
	_press.delta_pose=rig.get_bone_global_pose(_driver._head_bone).basis*_offset
	_press.active=true
	_head.cheek_reaction(where,eased)
	if pressed and age<.44:_driver.mare.begin_touch(Vector3.ZERO,.18)
