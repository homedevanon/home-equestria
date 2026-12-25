extends "res://world/relationships/cuddle/lap.gd"
## Hop up onto a free stretch of the same seat, turn and take the
## player's weight-bearing legs across the barrel. No extra seat, no
## transfer of the player's claim and no hidden helper body.
const CLIPS:=preload("res://world/relationships/cuddle/across_lap.res")
const SETTLED:=140./60.
const SEATED:=&"seated"
const COMMITTED:=28./60.
const LANDED:=70./60.
const FOLDED:=132./60.
var _mount:Animation
var _off:Animation
var _frame:=Transform3D.IDENTITY
var _start:=Transform3D.IDENTITY
var _from:=Transform3D.IDENTITY
var _complete_hop:=false
var _entered:=false
var _leaving:=false
var _reverse:=false
var _elapsed:=0.
var _exit:=0.
var _sample:=0.
var _held:=0.
var _facing:=1.
var _height:=.44
var _size:=1.
var _lift:=0.
var _slope:=0.
var _target_lift:=.0
var _target_slope:=.0
var _until:=0.
var contacts:=Vector2.INF
var _setback:=0.
var _towards:=0.


func _on_bench()->bool:
	return true


func _match(p:CharacterBody3D)->void:
	_facing=_choice.side
	_frame=_choice.frame
	_height=_choice.height
	_size=p.body_scale
	room.bench=true
	room.cheek=true
	room.near=_facing
	_along=.69


func _prepare_contact(p:CharacterBody3D)->bool:
	var prefix:="other_" if _facing<0. else ""
	_mount=CLIPS.get_animation(prefix+"mount")
	_off=CLIPS.get_animation(prefix+"release")
	if _mount==null or _off==null or not _mount.has_meta("path") or not _off.has_meta("path"):return false
	if CLIPS.get_meta("joints")!=movement.LIBRARY.get_meta("joints"):return false
	for bone:String in CLIPS.get_meta("joints"):
		if p.skeleton.find_bone(bone)<0:return false
	room.guest_scale=_size
	_surface=preload("res://world/relationships/cuddle/thigh_surface.gd").new()
	var patch:Dictionary=CLIPS.get_meta("skin_0" if _facing>0. else "skin_1")
	if not _surface.begin(_visual,p.skeleton,CLIPS.get_meta("joints"),patch):
		_surface.finish()
		return false
	return true


func _begin(p:CharacterBody3D)->bool:
	if not APPROACH.landing(p,_body,_frame,_facing,_height,_scale):return false
	if p.motion_paused or p._held or p.has_meta(SEATED):return false
	_start=p.global_transform
	_from=_path(_mount,0.)
	_entered=true
	p.stop()
	p.set_meta(SEATED,true)
	p.motion_paused=true
	return true


func _path(clip:Animation,t:float)->Transform3D:
	var route:Animation=clip.get_meta("path")
	var spin:=Basis(route.rotation_track_interpolate(1,t))
	var pos:=route.position_track_interpolate(0,t)*_size
	# The keys take their height from the floor at take-off and from
	# the plank on landing. Only the airborne transfer spans the step.
	var up:=clip==_mount
	var on_floor:=1.-smoothstep(25.,56.,60.*t) if up else smoothstep(16.,49.,60.*t)
	var on_lap:=smoothstep(99.,140.,60.*t) if up else 1.-smoothstep(.0,20.,60.*t)
	pos.y+=on_floor*(.44*_size-_height)+on_lap*(.154*(_scale-_size)+_lift)
	pos.x+=_facing*(_scale-_size)*(.528 if up else .14)*(1.-on_lap)
	pos.z+=on_lap*.31*(_size-_scale)
	var plane:=Basis(Vector3.BACK,_slope*on_lap)
	var centre:=Vector3(0.,.155*_scale,0.)
	return _frame*Transform3D(plane*spin,centre+plane*(pos-centre))


func _position(clip:Animation,t:float)->Transform3D:
	var goal:=_path(clip,t)
	if clip==_mount and t<.42:
		# Reconcile only the last few mm of approach error. Blending
		# the whole path would also remove the crouch and take-off.
		var w:=1.-smoothstep(.0,.42,t)
		goal.origin+=(_start.origin-_from.origin)*w
		var angle:=_start.basis*_from.basis.inverse()
		goal.basis=Basis.IDENTITY.slerp(angle,w)*goal.basis
	return goal


func _place(p:CharacterBody3D)->void:
	var clip:=_off if _leaving else _mount
	var xf:=_position(clip,_sample)
	if not xf.is_finite():return
	p.global_transform=xf
	var controller:Node=_controller.get_ref()
	if is_instance_valid(controller):controller._origin=xf.origin
	# The motor has yielded to the bench, so a stationary hold still
	# has to request a skeleton pass for breathing and the linked head.
	var rig:Skeleton3D=p.skeleton
	if is_instance_valid(rig):
		rig.set_bone_pose_rotation(0,rig.get_bone_pose_rotation(0))


func _bearing(dt:float)->bool:
	if not left.is_finite() or not right.is_finite():return false
	if left.distance_to(right)>.485*_scale:return false
	_lift=move_toward(_lift,_target_lift,dt*.123*_scale)
	_slope=move_toward(_slope,_target_slope,dt*.51)
	room.height=_lift
	room.incline=_slope
	_until-=dt
	if _until>.0:return true
	_until=.75/10.
	var patch:Dictionary=_surface.sample(_frame,_scale)
	if patch.is_empty():
		_setback+=.075
		return _setback<.85
	contacts=patch.gaps
	var x1:float=(_frame.affine_inverse()*patch.skin[0]).x
	var x2:float=(_frame.affine_inverse()*patch.skin[1]).x
	var arm:=x2-x1
	if arm<.085*_scale:return false
	var correction:=clampf((contacts.x-contacts.y)/arm,-.045,.045)
	var shift:float=-(contacts.x+x1*correction)-.0015*_scale
	_target_lift=clampf(_lift+shift*.77,-.067*_scale,.067*_scale)
	_target_slope=clampf(_slope+correction*.74,-.145,.145)
	miss=maxf(absf(contacts.x),absf(contacts.y))
	var j:=1 if absf(contacts.y)>absf(contacts.x) else 0
	where=patch.skin[j]
	support=patch.cloth[j]
	if miss<.006*_scale:
		measured+=.075
		_setback=0.
	else:
		measured=.0
		_setback+=.075
	return _setback<1.23


func next(session:Node,dt:float)->bool:
	if not seated(_body) or _body.get("seat")!=seat or not is_instance_valid(seat):return false
	if not is_instance_valid(_rig) or not _rig.is_inside_tree():return false
	if seat.global_position.distance_to(_frame.origin)>.035 or seat.global_basis.z.normalized().dot(_frame.basis.z)<.996:return false
	var p:CharacterBody3D=session.mare
	if not _entered and not _begin(p):return false
	if not p.motion_paused or absf(p.body_scale-_size)>.005:return false
	_elapsed+=dt
	_sample=minf(_elapsed,SETTLED)
	room.amount=move_toward(room.amount,1.,dt/.51)
	room.cradle=smoothstep(84.,135.,60.*_sample)
	if _elapsed>=SETTLED:
		var attention:=1. if p.is_speaking() or _body.get_meta("chat_typing",false) else .21
		_towards=move_toward(_towards,attention,dt*1.4)
		_held+=dt
		_sample+=(_mount.length-SETTLED)*.5*(1.-cos(_held*1.93))
		if not _bearing(dt):return false
	elif _elapsed>1.4 and left.is_finite() and right.is_finite():
		# Estimate the height before the first contact. The skin
		# solver then sees both knees, even on a high bench.
		var level:=left.lerp(right,.5).y-_frame.origin.y
		_lift=clampf(level-.151*_scale,-.042,.045)
		_target_lift=_lift
		room.height=_lift
	_place(p)
	return true


func pose(p:CharacterBody3D,sk:Skeleton3D)->void:
	if not _entered:return
	var weight:=1.-smoothstep(_off.length-.235,_off.length,_sample) if _leaving else smoothstep(.0,.184,_sample)
	movement.apply_keys(p,sk,_off if _leaving else _mount,_sample,weight)
	if _towards<=.0:return
	# Share a glance between the skull and neck. Keep the withers
	# steady and carry most of the turn above the shoulders.
	var attention:=smoothstep(.0,1.,_towards)
	var yaw:=Basis(Vector3.UP,1.216*_facing*attention)
	var tilt:=Basis(Vector3.RIGHT,.35*attention)
	for j in movement._neck.size():
		var b:=int(movement._neck[j])
		var bone:=sk.get_bone_global_pose(b).basis.orthonormalized()
		var parent:=sk.get_bone_global_pose(sk.get_bone_parent(b)).basis.orthonormalized()
		var delta:=Basis.IDENTITY.slerp(yaw*tilt,[.073,.399,.528][j])
		var q:Basis=p.joint_limits.constrain(b,parent.inverse()*delta*bone)
		sk.set_bone_pose_rotation(b,q.orthonormalized().get_rotation_quaternion())


func clear_exit(point:Vector3,radius:float)->bool:
	if not _entered:return super.clear_exit(point,radius)
	# Leave him on the far side of both the take-off spot and the
	# landing arc. The moving controller may be well above the floor.
	var path:=_frame.affine_inverse()*point
	var side:=path.x*_facing
	if _reverse or (_elapsed<FOLDED and not _leaving):return side<-.52*_size
	return absf(side-.116*_size)>radius+.414*_size


func request_up(forced:bool)->bool:
	var active:Node=_controller.get_ref() if _controller!=null else null
	if not is_instance_valid(active):return false
	if active.enabled:active.end()
	_stand=not forced and _entered and (_exit<.29 if _leaving else _elapsed>1.71)
	return _stand


func _land(p:CharacterBody3D)->void:
	if not _entered:return
	_entered=false
	if not is_instance_valid(p):return
	if p.has_meta(SEATED):p.remove_meta(SEATED)
	p.motion_paused=false
	if p.is_inside_tree() and not p.is_held():
		var finish:=_position(_off,_off.length) if _leaving else _start
		if APPROACH.floor_clear(p,finish.origin):p.reset_motion(finish)
		elif APPROACH.floor_clear(p,_start.origin):p.reset_motion(_start)


func rise(dt:float)->bool:
	if not _entered:return false
	var p:=visitor()
	if not is_instance_valid(p) or not p.is_inside_tree() or p.is_held():
		_land(p)
		return false
	_towards=move_toward(_towards,.0,dt*2.48)
	if not _leaving and not _reverse:
		if _elapsed<FOLDED:
			_reverse=true
			_complete_hop=_elapsed>COMMITTED and _elapsed<LANDED
		else:
			_leaving=true
			_exit=0.
	if _reverse:
		# A stop while airborne releases permission this frame. Allow
		# the arc to land on the empty plank before pushing back off.
		if _complete_hop:
			_sample=move_toward(_sample,LANDED,dt)
			if _sample>=LANDED:_complete_hop=false
		else:
			_sample=move_toward(_sample,0.,dt*1.23)
		room.cradle=smoothstep(84.,135.,_sample*60.)
		room.amount=smoothstep(.0,.6,_sample)
	else:
		_exit+=dt
		_sample=minf(_off.length,_exit)
		room.cradle=1.-smoothstep(.0,.35,_exit)
		room.amount=1.-smoothstep(.23,.87,_exit)
	_place(p)
	if _stand and ((_reverse and _sample<=1.71) or _exit>=.29):
		_stand=false
		if seated(_body) and _body.get("seat")==seat:_body.stand_up()
	var done:=_sample<=.0 if _reverse else _sample>=_off.length
	if done:_land(p)
	return not done


func release()->void:
	_land(visitor())
	super.release()
