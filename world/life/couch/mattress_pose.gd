extends RefCounted
## Desktop bedding. The mattress carries the elbows, hips and heels.
## Targets are in the player's lane, +X to his left and +Z to his feet.
## Sharing a rest still allows him to look and to reach with either hand.
var _frame:=Transform3D.IDENTITY
var _scale:=1.
var _amount:=0.
var _side:=0.
var _ik:SkeletonModifier3D
var _elbow:=PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var _owned:=false
var _head_y:=.225
var _heels:=Vector2(.035,.035)
var _eye_over:=.38
var _measured:=Vector3.INF


func fit(surface:Node3D,eye:Vector3,size:float)->Vector3:
	var start:=eye
	var pad:float=surface._surface(eye+surface._frame.basis.z*.589*size)
	# The human's eyes sit above the face when he is lying on his back.
	# Pin the body to the mattress, even over a low cover or tall pillow.
	_measure(surface,eye,pad,size)
	_eye_over=_head_y+.166
	start.y=pad+_eye_over*size
	return start


func _measure(surface:Node3D,eye:Vector3,pad:float,size:float)->void:
	var f:Basis=surface._frame.basis
	var pillow:float=surface._surface(eye-f.z*.076*size)
	_head_y=clampf((pillow-pad)/size+.068,.113,.239)
	for i in 2:
		var point:=eye+f*Vector3(.134 if i==0 else -.134,0.,1.426)*size
		var foot:float=surface._surface(point)
		_heels[i]=clampf((foot-pad)/size+.055,.003,.107)
	_measured=eye


func advance(rest:Node)->void:
	var surface:Node3D=rest.couch
	var an:Node3D=rest.avatar
	_scale=clampf(an.model_scale,.35,3.)
	_amount=smoothstep(.09,.98,rest.amount)
	var basis:Basis=surface._frame.basis
	var head:Vector3=rest.camera.global_position
	_frame=Transform3D(basis,head-Vector3.UP*(_eye_over*_scale))
	if rest.amount>.99 and (head-_measured).slide(Vector3.UP).length_squared()>.0081:
		_measure(surface,head,_frame.origin.y,_scale)
	var guest:Node3D=surface.partner(rest.seat)
	var near:=0.
	if is_instance_valid(guest) and guest.has_meta("couch_cuddle"):
		near=signf((guest.global_position-head).dot(basis.x))
	_side=move_toward(_side,near,rest.get_physics_process_delta_time()*1.08)
	_arm(rest._left,0,1.)
	_arm(rest._right,1,-1.)


func _point(v:Vector3)->Vector3:
	return _frame*(v*_scale)


func _arm(node:Node3D,slot:int,side:float)->void:
	var palm:=Vector3(side*.151,.284-.005*side+.008*side*_side,.527)
	var brace:=Vector3(side*.345,.035,.331)
	var reach:=Vector3(-.64*side,.33,.68).normalized()
	var down:=Vector3(0.,-1.,0.)
	var x:=down.slide(reach).normalized().rotated(reach,-side*.47)*side
	var z:=-reach
	var end:=Transform3D(_frame.basis*Basis(x,z.cross(x),z),_point(palm))
	_elbow[slot]=_point(brace)
	node.global_transform=node.global_transform.orthonormalized().interpolate_with(end,_amount)


func support(an:Node3D)->void:
	if _amount<=0.:return
	if not is_instance_valid(_ik):_ik=an.find_child("BodyIK",true,false) as SkeletonModifier3D
	var frame:=_frame.basis
	var tilt:=Basis(Vector3.RIGHT,-1.439)
	var body:=Basis(Vector3.UP,-.085*_side)
	var position:=Vector3(.021*_side,.138,.604)
	var hip:=Transform3D(frame*tilt*body,_point(position))
	var face:=Transform3D(frame*Basis(Vector3.BACK,-.04*_side)*Basis(Vector3.RIGHT,-1.18)*Basis(Vector3.UP,.38*_side),_point(Vector3(.0,_head_y,-.035)))
	an._hip_target.global_transform=an._hip_target.global_transform.orthonormalized().interpolate_with(hip,_amount)
	an._head_target.global_transform=an._head_target.global_transform.orthonormalized().interpolate_with(face,_amount)
	var hints:Dictionary={}
	for slot in 2:
		var foot:Node3D=an._left_foot if slot==0 else an._right_foot
		var sign_x:=1. if slot==0 else -1.
		var name:="left" if slot==0 else "right"
		var place:=Vector3(.134*sign_x,_heels[slot],1.435)
		var end:=Transform3D(frame*Basis(Vector3.BACK,-sign_x*.294)*Basis(Vector3.RIGHT,-1.30),_point(place))
		foot.global_transform=foot.global_transform.orthonormalized().interpolate_with(end,_amount)
		hints[name]=_point(Vector3(.127*sign_x,.184,1.023))
		hints[name+"_elbow"]=_elbow[slot]
	if _amount>=.35 and is_instance_valid(_ik) and "knee_hints" in _ik:
		_ik.knee_hints=hints
		_ik.leg_stretch=false
		_owned=true
	elif _owned:_clear()


func _clear()->void:
	if is_instance_valid(_ik):
		_ik.knee_hints={}
		_ik.leg_stretch=true
	_owned=false


func release(avatar:Node3D)->void:
	if avatar.bed_pose!=self:return
	if _owned:_clear()
	avatar.bed_pose=null
