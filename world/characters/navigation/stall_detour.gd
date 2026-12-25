extends RefCounted
## One short leg underneath a live route. The motor owns every step.
## Arrival and failure still belong to the original command.
const SUPPORT:=preload("res://world/navigation/roster_placement.gd")
var point:=Vector3.INF
var owner:=""
var generation:=-1
var budget:=5.5
var origin:=Vector3.INF
var reverse:=false
var retreat:=Vector3.ZERO
var terrain_leg:=false
var easing_out:=false
const EDGE:=.074
const EXIT_LENGTH:=.87



static func free_to_move(nav:Node)->bool:
	var trip:RefCounted=nav.house_travel
	if trip.waiting_for_ticket or (trip.active() and trip.phase!=trip.Phase.APPROACH):return false
	if not nav.native_follow or not nav._has_target or nav._holds_for_conversation():return false
	if nav._small_step!=null or nav._contact_approach.is_finite() or nav._day_bridge_task>=0:return false
	if not nav.reserved_by.is_empty() or nav.indoor_yield.goal.is_finite() or nav.peer_passage.active():return false
	var p:CharacterBody3D=nav.pony
	return p.grounded() and p._interaction.is_empty() and not p._held and not p.motion_paused \
		and not p.hoof_hold.active() and not is_instance_valid(p.moving_support)


static func _continuous(nav:Node,from:Vector3,to:Vector3,mapped:=false)->bool:
	# A floor at the far end alone could be the other bank.
	for step in range(1,6):
		var sample:=from.lerp(to,step/6.)
		var floor_at:Vector3=nav.command_target_floor(sample+Vector3.UP*.26)
		if not floor_at.is_finite() and mapped and is_instance_valid(WorldTerrain.instance):
			floor_at=sample
			floor_at.y=WorldTerrain.instance.height_at(sample)
		if not floor_at.is_finite() or absf(floor_at.y-sample.y)>.11:return false
		if is_finite(SUPPORT.WATER.surface_above(nav.pony.get_world_3d().direct_space_state,floor_at+Vector3.UP*.005)):return false
	return true


## An actor on the edge of a house can already overlap it by a few
## centimetres. A sweep starting there rejects even an outward step.
## Sweep the whole distance backwards from clear ground. Only the
## final contact with that one static wall can be within EDGE.
static func _outward(p:CharacterBody3D,end:Vector3,along:Vector3)->bool:
	var holder:=p.get("_collision") as CollisionShape3D
	if not is_instance_valid(holder) or not holder.shape is CapsuleShape3D:return false
	var q:=PhysicsShapeQueryParameters3D.new()
	q.transform=holder.global_transform
	q.transform.origin+=Vector3.UP*.03
	q.shape=holder.shape
	q.margin=.001
	q.collision_mask=p.collision_mask|3
	q.exclude=[p.get_rid()]
	var space:=p.get_world_3d().direct_space_state
	var touch:=space.intersect_shape(q,8)
	var wall:Node
	if not touch.is_empty():
		if touch.size()>=8 or not touch[0].collider is StaticBody3D:return false
		wall=touch[0].collider
		if wall is AnimatableBody3D:return false
		for hit:Dictionary in touch:
			if hit.collider!=wall:return false
		var pairs:=space.collide_shape(q,12)
		if pairs.is_empty() or pairs.size()>=24:return false
		for i in range(0,pairs.size()-1,2):
			var away:Vector3=pairs[i+1]-pairs[i]
			if away.length()>EDGE or (away.length()>.002 and away.normalized().dot(along)<.9):return false
		var rest:=space.get_rest_info(q)
		if rest.is_empty() or rest.rid!=wall.get_rid() or rest.normal.dot(along)<.92:return false
		if (q.transform.origin-Vector3(rest.point)).dot(along)<holder.shape.radius-EDGE:return false
	var travel:=end-p.global_position
	if travel.dot(along)<.04 or absf(travel.y)>.06:return false
	q.transform.origin+=travel
	if not space.intersect_shape(q,1).is_empty():return false
	q.motion=-travel
	var sweep:=space.cast_motion(q)
	if sweep.size()!=2:return false
	if sweep[0]>=.9999:return true
	if wall==null or (1.-sweep[0])*travel.length()>EDGE:return false
	# A second object cannot share that last bit of the sweep.
	q.exclude=[p.get_rid(),wall.get_rid()]
	sweep=space.cast_motion(q)
	return sweep.size()==2 and sweep[0]>=.9999


func _at_wall(nav:Node,space:PhysicsDirectSpaceState3D)->bool:
	var p:CharacterBody3D=nav.pony
	if p.actual_speed>.09 or p.sim_tier==p.SimTier.HERO:return false
	var shape:=p.get("_collision") as CollisionShape3D
	if shape==null or not shape.shape is CapsuleShape3D:return false
	var q:=PhysicsShapeQueryParameters3D.new()
	q.transform=shape.global_transform
	q.transform.origin+=Vector3.UP*.03
	q.shape=shape.shape
	q.margin=.001
	q.collision_mask=p.collision_mask|3
	q.exclude=[p.get_rid()]
	var info:=space.get_rest_info(q)
	if info.is_empty() or absf(info.normal.y)>.11:return false
	var normal:Vector3=info.normal.slide(Vector3.UP).normalized()
	for turn:float in [0.,.15,-.15,.31,-.31]:
		var out:=normal.rotated(Vector3.UP,turn)
		var at:=SUPPORT.support(space,origin+out*EXIT_LENGTH,p.profile,null,[p.get_rid()],false)
		if not at.is_finite() or not _outward(p,at,out):continue
		if not _continuous(nav,origin,at):continue
		retreat=out
		easing_out=true
		point=at
		return true
	return false


func choose(nav:Node,destination:Vector3,attempt:int)->bool:
	var p:CharacterBody3D=nav.pony
	var room:Node3D=nav.house_travel.here(p)
	var space:=p.get_world_3d().direct_space_state
	origin=p.global_position
	var ahead:=destination-origin
	ahead.y=0.
	if ahead.length_squared()<.01:ahead=-p.global_basis.z
	ahead=ahead.normalized()
	var side:=1. if (absi(hash(str(p.name)))+attempt)%2==0 else -1.
	var reach:=.94 if attempt==0 else .78
	var grid:Node=nav._service
	var land:=room==null and is_instance_valid(grid) and is_instance_valid(WorldTerrain.instance)
	if land and _at_wall(nav,space):
		owner=nav.command_owner
		generation=nav._native_intent
		_replan(nav)
		return true
	# Facing a fence with no room to swing her nose through an arc,
	# take a straight step back first. Only outside, only when stuck.
	retreat=p.global_basis.z.slide(Vector3.UP).normalized()
	var can_back:bool=land and attempt==0 and p.actual_speed<.18 and p.has_method("back_up") and not nav.house_travel.controller_clear(p,origin-retreat*.6)
	for degrees:float in [0.,75.,-75.,106.,-106.,133.,-133.,45.,-45.,180.]:
		if degrees==0. and not can_back:continue
		var going:=retreat if degrees==0. else ahead.rotated(Vector3.UP,side*deg_to_rad(degrees))
		var wanted:=origin+going*reach
		if room!=null and not room.contains(wanted):continue
		var mapped:bool=land and not nav.command_target_floor(wanted+Vector3.UP*.25).is_finite()
		if mapped:
			wanted.y=WorldTerrain.instance.height_at(wanted)
			if not wanted.is_finite() or absf(wanted.y-origin.y)>.135:continue
			if not grid.steering_segment_clear(origin,wanted,p.profile):continue
		if not nav.house_travel.controller_clear(p,wanted):continue
		var at:Vector3=SUPPORT.support(space,wanted,p.profile,room,[p.get_rid()],mapped)
		if not at.is_finite() or absf(at.y-origin.y)>.105:continue
		if not _continuous(nav,origin,at,mapped) or not nav.house_travel.controller_clear(p,at):continue
		point=at
		terrain_leg=mapped
		reverse=degrees==0.
		break
	owner=nav.command_owner
	generation=nav._native_intent
	# Retire only this corridor, never a door ticket, seat, chosen
	# destination or a bridge beyond this leg.
	_replan(nav)
	return point.is_finite()


static func _replan(nav:Node)->void:
	nav._halt()
	if nav._request>=0:
		if is_instance_valid(nav._service):nav._service.cancel_request(nav._request)
		nav._request=-1
	nav.path.clear()
	nav._native_authored=false
	nav._needs_path=nav._has_target
	nav._stuck_time=0.
	nav._reset_lookahead()


func tick(nav:Node,dt:float)->void:
	if owner!=nav.command_owner or generation!=nav._native_intent:
		nav._detour=null
		return
	budget-=dt
	var p:CharacterBody3D=nav.pony
	if not free_to_move(nav) or budget<=0. or p.global_position.distance_to(point)<.16:
		nav._detour=null
		_replan(nav)
		return
	if easing_out:
		var to:Vector3=(point-p.global_position).slide(Vector3.UP)
		var heading:=to.normalized()
		if heading.dot(retreat)<.94 or not _outward(p,point,heading) or not _continuous(nav,p.global_position,point):
			nav._detour=null
			_replan(nav)
			return
		if heading.dot(-p.global_basis.z)<.998:
			p.face_direction(heading)
		else:
			p.set_desired_velocity(heading*minf(.4,to.length()*1.7))
		nav.state=nav.State.MOVING
		nav.reason="Stepping clear of a wall"
		return
	if terrain_leg or reverse:
		# Her clip-tier capsule is outside Jolt. Recheck the remaining
		# passage, including late traffic, before committing a step.
		if not nav.house_travel.controller_clear(p,point) or (reverse and retreat.dot(p.global_basis.z)<.99):
			nav._detour=null
			_replan(nav)
			return
		if reverse:
			var left:float=(point-p.global_position).dot(retreat)
			if left<.09:
				nav._detour=null
				_replan(nav)
				return
			p.back_up(minf(.35,left*1.6))
			nav.reason="Backing away from the obstruction"
			nav.state=nav.State.MOVING
			return
	nav.house_travel.native_walk(nav,point)
	nav.reason="Going around the obstruction"
