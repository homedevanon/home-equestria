extends RefCounted
## A seat's forward is -Z. Pick a real patch of floor beside the
## player, including the stride up to it. Only a whole-body visit
## needs spare planks, room to turn and a safe landing in front.
const WATER:=preload("res://world/water/water_contact.gd")
const ARRIVE:=.015
const CAP:=.59
var target:=Vector3.INF
var direction:=Vector3.ZERO
var nav:Node
var _intent:=-1
var _cap:=INF
var _tolerance:=.25
var _seconds:=0.
var _turn:=false
var _rate:=INF
const TURN_PACE:=1.54
var _lateral:=false
var _finish:=Vector3.INF
var _stepping:=false
var _first:=true
var _waypoint:=false


static func floor_clear(p:CharacterBody3D,point:Vector3)->bool:
	var space:=p.get_world_3d().direct_space_state
	var q:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*.17,point-Vector3.UP*.20,1,[p.get_rid()])
	var hit:=space.intersect_ray(q)
	if hit.is_empty() or absf(hit.position.y-point.y)>.048 or hit.normal.y<.974:return false
	return not is_finite(WATER.surface_above(space,hit.position+Vector3.UP*.012))


static func open(p:CharacterBody3D,body:Node3D,frame:Transform3D,at:Vector3,size:Vector3)->bool:
	var q:=PhysicsShapeQueryParameters3D.new()
	var box:=BoxShape3D.new()
	box.size=size
	q.shape=box
	q.transform=frame*Transform3D(Basis.IDENTITY,at)
	q.exclude=[p.get_rid()]
	if body is CollisionObject3D:q.exclude=[p.get_rid(),body.get_rid()]
	q.collision_mask=1|2|2048
	return p.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()


static func landing(p:CharacterBody3D,body:Node3D,xf:Transform3D,side:float,height:float,scale:float)->bool:
	# Check open air above the spare half of the seat and across
	# the player's knees. A table, arm rest or second sitter blocks it.
	var size:float=p.body_scale
	var space:=body.get_world_3d().direct_space_state
	var mid:=.52*side*scale
	for across:float in [-.151,.148]:
		for z:float in [-.132,.046]:
			var a:=xf*Vector3(mid+across*size,0.,z*size)
			var ray:=PhysicsRayQueryParameters3D.create(a+Vector3.UP*.205,a-Vector3.UP*.07,1,[p.get_rid()])
			var hit:=space.intersect_ray(ray)
			if hit.is_empty() or absf(hit.position.y-a.y)>.025 or hit.normal.y<.96:return false
			var plank:Node=hit.collider
			if not body.seat.get_parent().is_ancestor_of(plank) and plank!=body.seat.get_parent():return false
	if not open(p,body,xf,Vector3(mid,.623*size,-.141),Vector3(.466*size,1.165*size,.454)):return false
	if not open(p,body,xf,Vector3(.0,.46*size,-.591*scale),Vector3(1.11*size,.843*size,.788*scale)):return false
	if not open(p,body,xf,Vector3(.14*side*scale,.53*size-height,-1.13*size),Vector3(.84*size,1.*size,.866*size)):return false
	for x:float in [-.15,.14,.416]:
		for z:float in [-.945,-1.41]:
			if not floor_clear(p,xf*Vector3(x*size*side,-height,z*size)):return false
	for seat:Node3D in body.get_tree().get_nodes_in_group("pony_seats"):
		if seat==body.seat or not seat.has_method("free_for"):continue
		var pt:=xf.affine_inverse()*seat.global_position
		if absf(pt.y)<.205 and absf(pt.z)<.35 and absf(pt.x-mid)<.376*size and not seat.free_for(p):return false
	return true


static func plan(p:CharacterBody3D,body:Node3D,seat:Node3D,scale:float,bench:bool)->Dictionary:
	if not is_instance_valid(p) or not is_instance_valid(seat):return {}
	var guide:=p.get_node_or_null("Navigator")
	if guide==null or not guide.has_method("command_contact_approach") or guide.house_travel.active():return {}
	var xf:=seat.global_transform.orthonormalized()
	if xf.basis.y.dot(Vector3.UP)<.998:return {}
	var start:=xf.affine_inverse()*p.global_position
	var height:float=-start.y
	var size:float=p.body_scale
	if not start.is_finite() or height<.323*scale or height>.565*scale:return {}
	if start.z>-.36*scale or absf(start.x)>1.57*scale:return {}
	if bench and (size/scale<.84 or size/scale>1.16 or height/size<.32 or height/size>.566):return {}
	var first:=1. if start.x>=0. else -1.
	for side:float in [first,-first]:
		var cheek:=absf(start.x)>.064*scale
		var gap:=.399*size+.129*scale if cheek else .408*size
		var depth:=.397*scale+.171*size
		var dest:=Vector3(side*gap,-height,-depth)
		var yaw:=deg_to_rad(111.)*side
		if bench:
			if not landing(p,body,xf,side,height,scale):continue
			dest=Vector3(.528*side*scale,-height,-.72*size)
			yaw=PI
		elif not open(p,body,xf,Vector3(side*(gap+.125*size),.506*size-height,-depth),Vector3(.821*size,.966*size,.382*size)):continue
		var foot:=xf*dest
		if foot.distance_to(p.global_position)>1.82*size:continue
		if not guide.house_travel.controller_clear(p,foot):continue
		var clear:=true
		var steps:=maxi(1,ceili(foot.distance_to(p.global_position)/.15))
		for i in range(1,steps+1):
			if not floor_clear(p,p.global_position.lerp(foot,float(i)/steps)):
				clear=false
				break
		if not clear:continue
		var axis:=xf.basis*Basis(Vector3.UP,yaw)
		return {"at":foot,"face":-axis.z,"side":side,"cheek":cheek,"height":height,"frame":xf}
	return {}


func start(p:CharacterBody3D,choice:Dictionary)->bool:
	target=choice.at
	direction=choice.face
	nav=p.get_node("Navigator")
	_cap=nav.command_speed_limit
	_tolerance=nav.arrival_distance
	_intent=nav._native_intent
	return _advance_to(p)


func _advance_to(p:CharacterBody3D)->bool:
	var error:=target-p.global_position
	error.y=0.
	var dist:=error.length()
	if dist<.034:
		_turn=true
		return true
	# Prefer the planted sidestep/backstep where she already faces
	# correctly. Otherwise let the normal controller lead the turn.
	var to:=error/dist
	_lateral=false
	var across:=p.global_basis.x.normalized()*error.dot(p.global_basis.x.normalized())
	# Moving sideways before stepping in leaves the knees clear,
	# and avoids a 150 degree turn back towards the sitter.
	if _first and across.length()>.085 and (error-across).length()>.032 and (error-across).length()<.88:
		var mid:=p.global_position+across
		if nav.house_travel.controller_clear(p,mid):_lateral=nav.command_short_step(mid,true)
	_first=false
	# The short-step planner checks eight directions, reach, support
	# and the entire controller sweep. A second yaw cutoff here could
	# reject a valid 14 cm backstep and send her into a full turn.
	if not _lateral:_lateral=nav.command_short_step(target,true)
	if _lateral:
		_finish=nav._small_step.end
	else:
		# Use bounded steps. The native interior motor starts braking
		# 5 cm from its goal, so sweep the stopping distance too.
		_finish=p.global_position+to*minf(.426,dist)
		var stop:=_finish
		if nav.native_follow:stop+=to*.052
		if not nav.command_contact_approach(stop):return false
	_waypoint=_finish.distance_to(target)>.036
	nav.arrival_distance=ARRIVE
	nav.command_speed_limit=minf(CAP,_cap)
	_intent=nav._native_intent
	_stepping=true
	return true


func _brake()->void:
	if _stepping and nav._native_intent==_intent and (nav._contact_approach.is_finite() or (_lateral and nav._small_step!=null)):
		nav.stay()
	_stepping=false
	_intent=nav._native_intent


func close_walk()->void:
	if not is_instance_valid(nav):return
	if is_equal_approx(nav.arrival_distance,ARRIVE):nav.arrival_distance=_tolerance
	if is_equal_approx(nav.command_speed_limit,minf(CAP,_cap)):nav.command_speed_limit=_cap
	if is_finite(_rate) and is_instance_valid(nav.pony) and is_equal_approx(nav.pony.face_turn_rate,TURN_PACE):
		nav.pony.face_turn_rate=_rate
	_brake()
	nav=null


## -1 interrupted, 0 in progress, 1 planted and facing the seat.
func tick(session:Node,dt:float)->int:
	_seconds+=dt
	if _seconds>8. or not is_instance_valid(nav) or nav.command_owner!=session._token:return -1
	var p:CharacterBody3D=session.mare
	if _turn:
		if nav._native_intent!=_intent or nav._has_target:return -1
		if p.actual_speed>.041:return 0
		if not is_finite(_rate):
			_rate=p.face_turn_rate
			if _rate<TURN_PACE:p.face_turn_rate=TURN_PACE
		p.face_direction(direction)
		return 1 if (-p.global_basis.z).dot(direction)>cos(deg_to_rad(3.03)) and p._blend<.027 else 0
	var remaining:=(_finish-p.global_position).slide(Vector3.UP).length()
	if nav._native_intent!=_intent and (nav._has_target or remaining>.031):return -1
	# Hand off intermediate sections before the controller brakes.
	# Only the last section requires a planted stop.
	var braking:=.067 if _waypoint and not _lateral else .026
	if _lateral and nav._small_step!=null:braking=nav._small_step.arrival+.001
	if remaining>braking:
		var walking:bool=nav._small_step!=null if _lateral else nav._contact_approach.is_finite()
		if not walking or not nav.house_travel.controller_clear(p,target):return -1
		return 0
	_brake()
	if p.global_position.distance_to(target)<.034:
		_turn=true
		return 0
	return 0 if _advance_to(p) else -1
