extends RefCounted
## A short four-beat side pass. Prepare the clip once at rest for this
## skeleton. While moving only the rotation tracks are sampled. No live
## terrain solve, bone translation or changes to the leg budget.
const IK := preload("res://world/characters/locomotion/limb_solver.gd")
const SWING := .36
const KEYS := 8
const STRIDE := .155
# A side pass needs a wider base than the forward walk. Leave
# space to put the trailing hoof down before the next lift.
const HALF_WIDTH := .115
const LIFT := .034
# In the foreleg, the knee folds farther than the rest of the
# chain, as in the walk clip. All keys also obey the rig limits.
const MAX_ANGLE := deg_to_rad(22.)
const FRONT_CURL := deg_to_rad(42.)
var blend:=0.
var phase:=0.
var _channels:=[]
var _offsets:=PackedFloat64Array()
var _direction:=Vector2.ZERO
var _clips:={}
var builds:=0
var _length:=0.
var _bind:=0


func prepare(actor:CharacterBody3D, direction:Vector2)->bool:
	var rig:Resource=actor.profile
	if rig==null or rig.legs.size()!=4 or actor.joint_limits==null or not direction.is_finite() or absf(direction.x)<.5:return false
	var scale:float=actor.body_scale
	if scale<=0. or not is_finite(scale):return false
	# The six fixed diagonals and sides use the same bounded pose
	# tracks. Solve the keys only once for each rig, scale and direction.
	if _bind!=rig.get_instance_id() or not is_equal_approx(_length,STRIDE*scale):
		_clips.clear()
		_direction=Vector2.ZERO
		_length=STRIDE*scale
		_bind=rig.get_instance_id()
	if direction==_direction:return true
	_direction=direction
	phase=0.
	if _clips.has(direction):
		_channels=_clips[direction].tracks
		_offsets=_clips[direction].phase
		return true
	builds+=1
	var frame:Transform3D=actor._model_frame
	var fk:=IK.forward_kinematics(rig.parents,rig.standing,frame)
	_channels=[]
	_offsets=PackedFloat64Array()
	for i in 4:
		var leg:Dictionary=rig.legs[i]
		var sole:Vector3=frame*leg.standing_sole
		var bones:=[leg.root,leg.proximal,leg.middle,leg.leaf]
		var keys:Array[Quaternion]=[]
		var along:Vector3=(fk[leg.leaf].origin-fk[leg.root].origin).normalized()
		var bend:Vector3=fk[leg.middle].origin-fk[leg.root].origin
		bend-=along*bend.dot(along)
		if bend.length_squared()<.0004:bend=frame.basis*Vector3(leg.pole)
		var axes:Basis=fk[leg.leaf].basis.orthonormalized()
		# The leading forehoof moves first. The opposite hind starts
		# a fraction later. At least two hooves always carry weight.
		var leading:bool=sole.x*direction.x>0.
		var opening:=signf(sole.x)*clampf(HALF_WIDTH-absf(sole.x),0.,.04)
		_offsets.append((0. if leading else .5) if i<2 else (.61 if leading else .11))
		for k in KEYS+1:
			var t:=float(k)/KEYS
			var reach:float=(smoothstep(0.,1.,t)-t*SWING-(1.-SWING)*.5)*STRIDE
			var raise_hoof:float=LIFT*pow(sin(PI*t),2.)
			var target:=sole+Vector3(direction.x*reach+opening,raise_hoof,direction.y*reach)
			var pose:Array[Transform3D]=rig.standing.duplicate()
			IK.solve(rig.parents,pose,frame,leg,target,axes,bend)
			for bone:int in bones:
				var base:Basis=rig.standing[bone].basis
				var q:=pose[bone].basis.orthonormalized().get_rotation_quaternion()
				var q0:=base.orthonormalized().get_rotation_quaternion()
				var angle:=q0.angle_to(q)
				var budget:=FRONT_CURL if i<2 and bone==leg.middle else MAX_ANGLE
				if angle>budget:q=q0.slerp(q,budget/angle)
				var limited:Basis=actor.joint_limits.constrain(bone,Basis(q).scaled_local(base.get_scale()))
				pose[bone].basis=limited
			# The distal joint may lose part of the planted stride to
			# its own rig limits. Resolve the two contact keys once, at
			# clip creation. Never shorten a limb or solve at playback.
			if k==0 or k==KEYS:
				IK.refine_constrained(rig.parents,pose,rig.standing,frame,leg,target,axes,actor.joint_limits,MAX_ANGLE)
			for bone:int in bones:
				keys.append(pose[bone].basis.orthonormalized().get_rotation_quaternion())
		_channels.append({"bones":bones,"keys":keys})
	_clips[direction]={"tracks":_channels,"phase":_offsets}
	return true


func planted(i:int)->bool:
	return fposmod(phase-_offsets[i],1.)>=SWING


func sample(pose:Array[Transform3D],delta:float,metres:float,active:bool)->void:
	blend=move_toward(blend,1. if active else 0.,delta/.19)
	if blend<=0.:return
	if active:phase=fposmod(phase+metres/_length,1.)
	for i in 4:
		var track:Dictionary=_channels[i]
		var p:=fposmod(phase-_offsets[i],1.)
		var a:=KEYS
		var b:=0
		var t:=(p-SWING)/(1.-SWING)
		if p<SWING:
			var f:=p/SWING*KEYS
			a=mini(KEYS-1,int(f))
			b=a+1
			t=f-a
		for j in 4:
			var bone:int=track.bones[j]
			var q:Quaternion=track.keys[a*4+j].slerp(track.keys[b*4+j],t)
			var src:Basis=pose[bone].basis
			if blend<1.:q=src.orthonormalized().get_rotation_quaternion().slerp(q,blend)
			pose[bone].basis=Basis(q.normalized()).scaled_local(src.get_scale())
