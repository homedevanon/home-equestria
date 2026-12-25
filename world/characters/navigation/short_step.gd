extends RefCounted
## Close, level changes of position. Leave slopes, doorways and longer
## routes to the normal planner. Never write a transform or remove a body.
const WALK:=preload("res://world/characters/navigation/navigator_commands.gd")
var owner:=""
var end:=Vector3.INF
var axis:=Vector3.ZERO
var side:=0.
var depth:=0.
var speed:=.25
var delay:=0.
var best:=INF
var arrival:=.035


func plan(nav:Node,goal:Vector3,last_step:=false)->bool:
	var p:CharacterBody3D=nav.pony
	if not is_instance_valid(p) or not p.has_method("side_step") or p.sim_tier!=0:return false
	if not goal.is_finite() or not p.is_on_floor() or absf(goal.y-p.global_position.y)>.065:return false
	if p.actual_speed>.35 or p._held or p.hoof_hold.active() or is_instance_valid(p.moving_support):return false
	if nav.house_travel.active() or p.get_floor_normal().y<.985:return false
	var gap:=goal-p.global_position
	gap.y=0.
	if gap.length()<=.001 or gap.length()>1.72:return false
	var frame:=p.global_basis.orthonormalized()
	var direction:=frame.inverse()*gap.normalized()
	# Preserve yaw on close steps in all eight directions. A diagonal
	# travels the requested distance, not two full-length axis steps.
	side=signf(direction.x) if absf(direction.x)>.38268 else 0.
	depth=signf(direction.z) if absf(direction.z)>.38268 else 0.
	axis=frame*Vector3(side,0.,depth).normalized()
	if axis.dot(gap.normalized())<=.965:return false
	if side==0. and depth<0. and last_step:return false
	best=gap.dot(axis)
	if last_step:arrival=.013
	end=p.global_position+axis*best
	if best<(.045 if last_step else .33) or end.distance_to(goal)>(.04 if last_step else .195):return false
	# Her own controller must fit through the entire direct step and
	# the axis must stay over floor. A moved object gets checked again.
	if not WALK.walkable_segment(nav,p,axis*best):return false
	# A cold room grid or a cell on the opposite side of a wall
	# cannot prove support. Check both sides of her stance in the
	# same physical space as the capsule for this short move.
	var intervals:=ceili(best/.155)
	var edge:Vector3=axis.cross(Vector3.UP)*(.16*p.body_scale)
	for i in range(1,intervals+1):
		var point:=p.global_position.lerp(end,float(i)/intervals)
		if not _supported(nav,point) or not _supported(nav,point+edge) or not _supported(nav,point-edge):return false
	var who:String=p.identity.id if p.get("identity")!=null else str(p.name)
	var ease:=float(absi(hash(who+" walk"))%100)/100.
	speed=clampf(lerpf(.283,.348,ease)*p.body_scale,.18,.36)
	if side==0.:speed=minf(.35,speed*1.22) if depth>0. else minf(.7,speed*2.)
	elif depth!=0.:speed=minf(.41,speed*1.17)
	owner=nav.command_owner
	return true


func _supported(nav:Node, p:Vector3)->bool:
	var floor_at:Vector3=nav.command_target_floor(p+Vector3.UP*.31)
	return floor_at.is_finite() and absf(floor_at.y-p.y)<.065


func advance(nav:Node,dt:float)->void:
	var result:=advance_motion(nav,dt)
	if result=="done":
		nav.stay()
		nav.state=nav.State.ARRIVED
		nav.reason="Made space"
		nav.arrived.emit()
	elif result!="":nav._fail(result)


## Yielding to a neighbour borrows the same physical step without
## completing, replacing or failing the underlying player's command.
func advance_motion(nav:Node,dt:float)->String:
	var p:CharacterBody3D=nav.pony
	var offset:=end-p.global_position
	var left:=offset.dot(axis)
	if left<=arrival and offset.length()<.14:return "done"
	if p.sim_tier!=0 or not p.is_on_floor() or (offset-axis*left).length()>.18:
		return "The floor or facing changed"
	delay+=dt
	if left<best-.02:
		best=left
		delay=0.
	if delay>2.4:
		return "No room to finish that step"
	var ahead:=axis*clampf(left,.02,.135)
	if not WALK.walkable_segment(nav,p,ahead) or not _supported(nav,p.global_position+ahead):
		nav._halt()
		nav.reason="Waiting for room to step"
		return ""
	var request:=minf(speed,maxf(.06,left*2.2))
	if side==0. and depth>0.:
		p.back_up(request)
		nav.reason="Backing up"
	elif side==0.:
		p.set_desired_velocity(axis*request)
		nav.reason="Walking forward"
	elif p.side_step(side*request,depth):
		nav.reason="Stepping aside" if depth==0. else "Stepping diagonally"
	else:
		return "Cannot sidestep here"
	nav.state=nav.State.MOVING
	return ""
