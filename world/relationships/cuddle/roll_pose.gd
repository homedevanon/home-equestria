extends RefCounted
## Voluntary movement in the character's own armature. Timed FK tracks
## cover the approach to the right carpus, roll, rebound and a separate
## forward push back onto the feet. Grounding never supplies the turn.
const LAND:=preload("res://world/water/water_contact.gd")
const LIBRARY:=preload("res://world/relationships/cuddle/back_rest.res")
const PATCH:=preload("res://world/relationships/cuddle/belly_patch.gd")
const CONTACT:=preload("res://world/characters/hybrid_mare/coat_contact.gd")
const DURATION:=188./60.
const RISE_TIME:=152./60.
const RADIUS:={"hips":.061,"spine1":.062,"spine2":.098,"spine3":.095,"flank":.059,"femur":.056,"tibia":.044,"legLower":.046,"tarsal":.043,"hoof":.05,"shoulder":.052,"upperArm":.049,"lowerArm":.042,"wrist":.044,"hand":.043,"finger":.05}
var phase:=0.
var seconds:=0.
var pressure:=0.
var returning:=false
var reverse:=false
var rub_side:=""
var rub_point:=Vector3.INF
var stroked:=false
var check_due:=0.
var _hips:=-1
var _active:PackedInt32Array
var _coat:Array=[]
var _brow:=PackedVector3Array()
var _skull:=-1
var _landmarks:Dictionary={}
var loose:=preload("res://world/relationships/cuddle/rest_hair.gd").new()
var _skin:=PATCH.new()
var legs:=preload("res://world/characters/locomotion/hind_leg_limits.gd").new()
var _hold:Animation=LIBRARY.get_animation("touch")
var _down:Animation=LIBRARY.get_animation("turn")
var _rise:Animation=LIBRARY.get_animation("push")
var _inhale:=0.
var _answer:=0.
var _settling:=0.
var _lift:=0.


## Both entries use the same shoulder and footwork, then settle her
## cheek on the side that leaves her face toward the person. Decide
## once so a moving partner never flips her mid-contact.
func face_partner(mare:Node3D,partner:Node3D)->void:
	var at:=partner.global_position
	var camera:Camera3D=preload("res://world/player_view.gd").camera(partner)
	if camera is XRCamera3D:at=camera.global_position
	if mare.to_local(at).x<0.:
		_hold=LIBRARY.get_animation("touch_left")
		_down=LIBRARY.get_animation("turn_left")
		_rise=LIBRARY.get_animation("push_left")
		loose.away=-1.


## The whole sweep must be on level, dry support. A bridge rail, wall,
## another resident, terrain break or a narrow bed denies the roll.
static func space_for(p:CharacterBody3D,body:Node3D)->bool:
	if not p.is_inside_tree() or not is_instance_valid(p.skeleton):return false
	if p.has_meta("seating") or p.has_meta("seated") or p.has_meta("lie_style") or p.has_meta("couch_cuddle") or p.has_meta("express_passenger"):return false
	var space:=p.get_world_3d().direct_space_state
	var size:float=p.body_scale
	var origin:=p.global_transform.orthonormalized()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(1.48,1.07,1.95)*size
	var test:=PhysicsShapeQueryParameters3D.new()
	test.shape=shape
	test.transform=origin*Transform3D(Basis.IDENTITY,Vector3(0.,.59,-.12)*size)
	test.collision_mask=3
	test.exclude=[p.get_rid()]
	if not space.intersect_shape(test,1).is_empty():return false
	var player:=origin.affine_inverse()*body.global_position/size
	if absf(player.x)<.79 and absf(player.z+.12)<1.04:return false
	for x:float in [-.54,.0,.54]:
		for z:float in [-.79,-.3,.15,.62]:
			var at:=origin*Vector3(x*size,0,z*size)
			var q:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*.19,at-Vector3.UP*.26,1,[p.get_rid()])
			var floor:=space.intersect_ray(q)
			if floor.is_empty() or absf(floor.position.y-at.y)>.048*size or floor.normal.y<.98:return false
			if is_finite(LAND.surface_above(space,floor.position+Vector3.UP*.01)):return false
	return true


static func supported(p:Node)->bool:
	if not is_instance_valid(p.skeleton):return false
	for key:String in LIBRARY.get_meta("joints"):
		if p.skeleton.find_bone(key)<0:return false
	return true


func _prepare(p:Node,rig:Skeleton3D)->void:
	_hips=rig.find_bone("pony_hips")
	for key:String in LIBRARY.get_meta("joints"):
		_active.append(rig.find_bone(key))
	_skin.bind(LIBRARY.get_meta("contact"))
	legs.bind(p.joint_limits)
	for i in rig.get_bone_count():
		var key:=String(rig.get_bone_name(i))
		if not key.begins_with("pony_"):continue
		var part:=key.get_slice("_",1)
		if RADIUS.has(part):_landmarks[i]=.018 if key.ends_with("_end") else RADIUS[part]
	var coat:Node=p.get("touch_body")
	if not is_instance_valid(coat):return
	_skull=rig.find_bone("pony_head")
	var inverse:=Transform3D.IDENTITY
	var head:Skeleton3D
	if is_instance_valid(p.get("boop_node")) and _skull>=0:
		head=p.boop_node.head_skeleton
		if is_instance_valid(head) and head.find_bone("mHead")>=0:
			var index:=head.find_bone("mHead")
			var link:=(rig.global_transform*rig.get_bone_global_rest(_skull)).affine_inverse()*head.global_transform*head.get_bone_global_rest(index)
			inverse=link*(head.global_transform*head.get_bone_global_pose(index)).affine_inverse()
		else:head=null
	for e:Dictionary in coat.entries():
		var surface:Skeleton3D=coat._rigs[e.rig]
		if surface!=rig and surface!=head:continue
		var grip:=CONTACT.new()
		if grip.bind(coat,{"target":p,"point":p.global_position,"normal":Vector3.UP,"entry":e,"region":e.region}):
			if surface==rig:_coat.append([grip,e.shape.points])
			else:
				# The face follows the head bone after the last body
				# modifier. Cache the fitted brow, cheeks, ears and horn
				# relative to that bone, before the first turn.
				var local:=inverse*grip._frame()
				for v:Vector3 in e.shape.points:_brow.append(local*v)


func _ground(p:Node,rig:Skeleton3D,t:float,level:=true)->void:
	# Find the lowest support along the floor normal on this pose. Only
	# fitted body patches count. A loose lock of mane cannot hold her up.
	var y:=INF
	var size:float=p.body_scale
	for patch:Array in _coat:
		var frame:Transform3D=patch[0]._frame()
		if not frame.origin.is_finite():continue
		var up:=frame.basis.transposed().y
		var lowest:=0.
		for v:Vector3 in patch[1]:lowest=minf(lowest,v.dot(up))
		y=minf(y,frame.origin.y+lowest)
	if not is_finite(y):
		for i:int in _landmarks:
			var at:=rig.global_transform*rig.get_bone_global_pose(i)
			y=minf(y,at.origin.y-_landmarks[i]*size)
	if not is_finite(y):return
	if not _brow.is_empty():
		var head:=rig.global_transform*rig.get_bone_global_pose(_skull)
		var up:=head.basis.transposed().y
		var low:=0.
		for v:Vector3 in _brow:low=minf(low,v.dot(up))
		var face:=head.origin.y+low
		# The shoulder takes her weight as the head turns. Pivot the
		# whole folded pose around the rump before settling, so the
		# ear or horn cannot be the only thing touching the floor.
		if level and face<y-.008:
			var angle:=minf(.39,(y-face-.005)/(.52*size))
			var base:=rig.get_bone_parent(_hips)
			var axes:=rig.global_basis
			if base>=0:axes=axes*rig.get_bone_global_pose(base).basis
			var pitch:=Basis(p.global_basis.x.normalized(),angle*smoothstep(.12,.31,t))
			var posed:=axes.inverse()*pitch*axes*rig.get_bone_pose(_hips).basis
			rig.set_bone_pose_rotation(_hips,posed.orthonormalized().get_rotation_quaternion())
			_ground(p,rig,t,false)
			return
		y=minf(y,face)
	var delta:float=(p.global_position.y-y-.002*size)*smoothstep(0.,.059,t)
	var parent:=rig.get_bone_parent(_hips)
	var basis:=rig.global_basis
	if parent>=0:basis=basis*rig.get_bone_global_pose(parent).basis
	rig.set_bone_pose_position(_hips,rig.get_bone_pose_position(_hips)+basis.inverse()*(Vector3.UP*delta))


func let_go()->void:
	if returning:return
	# Before her centre of mass passes the shoulder, she can set her
	# feet back down. After that she finishes the turn before rising.
	reverse=phase<.56
	returning=true
	release(rub_side)


func advance(dt:float,live:bool)->bool:
	dt=minf(dt,.055)
	seconds+=dt
	if not live:let_go()
	var held:=rub_side!=""
	pressure=move_toward(pressure,1. if held else 0.,dt/.18)
	_skin.step(dt,held,pressure)
	if not returning:phase=move_toward(phase,1.,dt/DURATION)
	elif reverse:phase=move_toward(phase,0.,dt/2.52)
	elif phase<1.:phase=move_toward(phase,1.,dt/2.42)
	else:phase=move_toward(phase,2.,dt/RISE_TIME)
	_settling=smoothstep(.83,1.,phase)*(1.-smoothstep(1.,1.14,phase))
	_inhale=_settling*(.5-.5*cos(seconds*2.16+.19*sin(seconds*.86)))
	_answer=_skin.lean*_settling
	_lift=_skin.catch*_settling
	return not returning or (phase>0. and phase<2.)


func hold()->bool:
	return phase==1. and not returning


func center(solver:Node)->Vector3:
	if _skin.center.is_finite():return _skin.center
	return solver.point("belly")


func offer(solver:Node,from:Vector3,dir:Vector3,reach:float)->Dictionary:
	if not hold() or not from.is_finite() or not dir.is_finite():return {}
	var where:=center(solver)
	var along:float=clampf((where-from).dot(dir),0.,reach)
	var sample:=from+dir*along
	var size:float=solver.session.mare.body_scale
	if reach<.10 and where.distance_to(from)>.084*size:return {}
	if where.distance_to(sample)>.117*size or from.y<where.y-.06*size:return {}
	if not solver.session.visible(from,where):return {}
	return {"id":"belly","solver":solver,"point":where,"distance":along}


func touch(solver:Node,hand:String,at:Vector3)->bool:
	if not hold() or rub_side not in ["",hand] or not at.is_finite():return false
	var mare:CharacterBody3D=solver.session.mare
	if center(solver).distance_to(at)>.19*mare.body_scale:return false
	if solver.session._input_owner._xr and at.distance_to(center(solver))>.107*mare.body_scale:return false
	_skin.guide(solver.session.partner,mare,at)
	if not stroked and _skin.distance>.063:
		stroked=true
		var coat:Node=mare.get("touch_body")
		if is_instance_valid(coat) and coat.has_method("note_stroke"):coat.note_stroke("belly")
	rub_point=_skin.point
	rub_side=hand
	return true


func release(hand:String)->void:
	if hand!=rub_side:return
	rub_side=""
	rub_point=Vector3.INF
	_skin.clear()


func _rotation(q:Quaternion,i:int)->Quaternion:
	# The hold's alternatives are samples, not a looping rub animation.
	var result:=q.slerp(_hold.track_get_key_value(i,1),_inhale)
	if _answer>.001:
		var pos:Quaternion=_hold.track_get_key_value(i,3)
		var neg:Quaternion=_hold.track_get_key_value(i,4)
		pos=pos.slerp(_hold.track_get_key_value(i,5),_skin.along)
		neg=neg.slerp(_hold.track_get_key_value(i,6),_skin.along)
		result=result.slerp(neg.slerp(pos,_skin.direction),_answer)
	if _lift>.001:result=result.slerp(_hold.track_get_key_value(i,2),_lift)
	return result


func pose(p:Node,rig:Skeleton3D)->void:
	if phase<=0. or phase>=2.:return
	if _hips<0:_prepare(p,rig)
	var t:=minf(phase,2.-phase)
	var clip:=_down if phase<=1. else _rise
	var playhead:=clip.length*(phase if phase<=1. else phase-1.)
	var weight:=smoothstep(0.,.089,t)
	var origin:=clip.position_track_interpolate(0,playhead)
	if _settling>0.:
		var near:Vector3=_hold.track_get_key_value(0,3)
		var far:Vector3=_hold.track_get_key_value(0,4)
		origin=origin.lerp(_hold.track_get_key_value(0,1),_inhale)
		origin=origin.lerp(far.lerp(near,_skin.direction),_answer)
		origin=origin.lerp(_hold.track_get_key_value(0,2),_lift)
	# Standing balance and idle sway belong to the underlying motor.
	# Evaluate the support-relative keys in her neutral model frame so
	# that the ready stance cannot move her along the floor, or carry
	# the coat past a stationary hand.
	var live:=rig.global_transform
	var neutral:Transform3D=p.global_transform.scaled_local(Vector3.ONE*p.body_scale)*p.pivot.global_transform.affine_inverse()*live
	var parent:=rig.get_bone_parent(_hips)
	if parent>=0:
		live=live*rig.get_bone_global_pose(parent)
		neutral=neutral*rig.get_bone_global_rest(parent)
	var align:=live.affine_inverse()*neutral
	origin=align*origin
	rig.set_bone_pose_position(_hips,rig.get_bone_pose_position(_hips).lerp(origin,weight))
	for j in _active.size():
		var i:=_active[j]
		var q:=clip.rotation_track_interpolate(j+1,playhead)
		if _settling>0.:q=_rotation(q,j+1)
		if i==_hips:q=align.basis.orthonormalized().get_rotation_quaternion()*q
		if weight<1.:q=rig.get_bone_pose_rotation(i).slerp(q,weight)
		if p.joint_limits.joints.has(i):
			q=p.joint_limits.constrain(i,Basis(q)).orthonormalized().get_rotation_quaternion()
		rig.set_bone_pose_rotation(i,q.normalized())
	legs.apply(rig)
	_ground(p,rig,t)
	if hold():
		_skin.update(rig,_active)
		if rub_side!="":rub_point=_skin.point
