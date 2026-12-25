extends RefCounted
## One hand remembers its first contact on a real moving patch.
## The motor still supports the entire body. Solve a translation to
## put that patch in the hand and check it against the world first.
const CONTACT:=preload("res://world/characters/hybrid_mare/coat_contact.gd")
# Both player capsules are on bit 11. Eyes and tracked palms start
# inside that body. Only the motion sweep must collide with it.
const WORLD:=1 | (1<<18)
const SOLID:=WORLD | 2048
const OCCLUSION:=WORLD | 8 | (1<<17)
var patch:RefCounted
var side:=""
var _actor:WeakRef
var _shape:SphereShape3D
var _sweep:PhysicsShapeQueryParameters3D
var _blocked:=0.
var _previous:=Vector3.INF
var _last_step:=Vector3.ZERO
var elapsed:=0.
var start:=Vector3.INF
var release:=false


static func available(pony:Node)->bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree():return false
	if pony.has_meta("cuddle_active") and pony.get_meta("cuddle_active"):return false
	if pony.has_meta("spa_client") and pony.get_meta("spa_care",false):return false
	return pony.get("hoof_hold")==null or pony.hoof_hold.leg_index<0


static func clear(pony:Node3D,from:Vector3,to:Vector3)->bool:
	if not from.is_finite() or not to.is_finite() or not is_instance_valid(pony):return false
	if from.is_equal_approx(to):return true
	var ray:=PhysicsRayQueryParameters3D.create(from,to,OCCLUSION)
	if pony is CollisionObject3D:ray.exclude=[pony.get_rid()]
	ray.hit_from_inside=true
	return pony.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func take(offer:Dictionary,hand:String)->bool:
	if offer.is_empty() or not available(offer.get("target")):return false
	var pony:Node3D=offer.target
	var touch:Node=pony.get("touch_body")
	if not is_instance_valid(touch) or not "mare" in touch:return false
	patch=CONTACT.new()
	if not patch.bind(touch,offer):return false
	_actor=weakref(pony)
	side=hand
	start=pony.get_grip_transform("chest").origin
	return start.is_finite()


func current(pony:Node3D)->Vector3:
	if _actor==null or not is_instance_valid(pony) or _actor.get_ref()!=pony:return Vector3.INF
	return patch.point()


func _fraction(pony:Node3D,at:Vector3,motion:Vector3,radius:float)->float:
	if not at.is_finite():return 0.
	if _sweep==null:
		_sweep=PhysicsShapeQueryParameters3D.new()
		_sweep.collision_mask=SOLID
		if pony is CollisionObject3D:_sweep.exclude=[pony.get_rid()]
		_shape=SphereShape3D.new()
		_sweep.shape=_shape
		_sweep.margin=.01
	if not is_equal_approx(_shape.radius,radius):_shape.radius=radius
	_sweep.transform=Transform3D(Basis.IDENTITY,at)
	var space:=pony.get_world_3d().direct_space_state
	# Jolt ignores a shape the sweep starts inside. Breathing, sway
	# and turning can put a shoulder a few mm into a door frame.
	# Always allow backing away and sliding along the contact.
	_sweep.motion=Vector3.ZERO
	# The supporting player's capsule can start in contact when she
	# settles into the arms. Her head guard handles that boundary.
	_sweep.collision_mask=WORLD
	var start_hit:=space.get_rest_info(_sweep)
	_sweep.collision_mask=SOLID
	if not start_hit.is_empty() and motion.dot(start_hit.normal)<-.0006:return 0.
	_sweep.motion=motion
	var parts:=space.cast_motion(_sweep)
	if parts.size()!=2:return 0.
	return clampf(parts[0],0.,1.)


## Do not pull her through a building if the player backs into a wall
## or suddenly turns at a door. Release a persistent impossible grasp.
func safe(pony:Node3D,desired:Vector3,dt:float)->Vector3:
	elapsed+=dt
	if not desired.is_finite() or not current(pony).is_finite() or not pony.is_inside_tree():
		release=true
		return Vector3.ZERO
	var length:=desired.length()
	if length<.001:
		_blocked=0.
		_previous=Vector3.INF
		_last_step=Vector3.ZERO
		return desired
	var size:=clampf(float(pony.body_scale),.25,4.)
	var step:=desired.limit_length(maxf(.04,dt*8.5)*maxf(1.,size))
	var chest:Vector3=pony.get_grip_transform("chest").origin
	var fraction:=_fraction(pony,chest,step,.205*size)
	if fraction>.001:
		var at:Vector3=pony.boop_node.skull_world()
		fraction=minf(fraction,_fraction(pony,at,step,.19*size))
	if fraction>.001:
		var bone:=int(pony.skeleton.find_bone("pony_hips"))
		if bone>=0:
			var rump:Vector3=pony.skeleton.global_transform*pony.skeleton.get_bone_global_pose(bone).origin
			fraction=minf(fraction,_fraction(pony,rump,step,.18*size))
	# The live controller can be stopped by the chest capsule or head
	# guard slightly earlier than the three spheres. Compare the last
	# requested movement with the movement actually made along it.
	var stalled:=false
	if _previous.is_finite() and _last_step.length_squared()>.0001 and step.dot(_last_step)>0.:
		stalled=(chest-_previous).dot(_last_step)<.23*_last_step.length_squared()
	_previous=chest
	_last_step=step
	if length>.14*size and (fraction<.94 or (elapsed>.32 and stalled)):_blocked+=dt
	else:_blocked=maxf(0.,_blocked-2.*dt)
	if _blocked>.28 or (elapsed>.5 and length>maxf(1.5,1.45*size)):
		release=true
		return Vector3.ZERO
	return step*fraction


## Keep a little height under the arm and keep her out of the lens
## when the player looks down at a leg. Aim still steers the lift.
func assisted(pony:Node3D,view:Node3D,chest:Vector3,desired:Vector3,cradle:float,dt:float)->Vector3:
	var mark:=current(pony)
	if not mark.is_finite():
		release=true
		return chest
	var target:=desired
	var scale:=clampf(float(pony.body_scale),.25,4.)
	if cradle<1.:
		var basis:=Basis(Vector3.UP,view.global_basis.get_euler().y)
		var local:=basis.inverse()*(desired-view.global_position)
		local.y=maxf(local.y,-.73*scale)
		local.z=minf(local.z,-.60*scale)
		var center:=view.global_position+basis*local
		var palm:=view.global_position+basis*Vector3((.22 if side=="right" else -.22)*scale,-.40*scale,-.64*scale)
		# Favor the actual contact. Extreme tips cannot pull her body
		# into the camera or leave the supporting arm behind.
		var shift:Vector3=(palm-mark+chest-center).limit_length(.29*scale)
		var adjusted:=basis.inverse()*(center+shift-view.global_position)
		# Grabbing a high bit of mane used to drag the whole chest
		# back down. Keep the lift in the player's arms even head-on.
		adjusted.y = maxf(adjusted.y, -.64*scale)
		adjusted.z=minf(adjusted.z,-.59*scale)
		target=(view.global_position+basis*adjusted).lerp(desired,cradle)
	var weight:=smoothstep(0.,.32,elapsed+dt)
	var moved:=start.lerp(target,weight)-chest
	return chest+safe(pony,moved,dt)
