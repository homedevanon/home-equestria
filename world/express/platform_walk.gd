extends RefCounted
## Walk the same stairs and bridge that the player uses. The station
## spans several layers of rock, rail and water in the same grid cells.
## Keep public movement physics in charge of hoof placement and collisions.
const GUEST:=preload("res://world/express/guest.gd")
const CORE:=preload("res://world/life/living_world.gd")
const OWNER:="vehicle:platform"
var path:=PackedVector3Array()
var at:=0
var actor:Node3D
var pilot:Node
var old_owner:=""
var active:=false
var wander:=false
var loss:=.0
var best:=INF
var return_trip:=false
var waiting:=false
var elapsed:=.0
var upper_stop:=false
var platform_axis:=Vector3.RIGHT

static func route(line:Node,upper:bool)->PackedVector3Array:
	var result:=PackedVector3Array()
	var stop:Node3D=line.stops.high if upper else line.stops.low
	if not is_instance_valid(stop):return result
	if upper:
		var link:Dictionary=line.district.places.structures.station.info.extras.swan_bridge
		for p in [Vector3(19.11,.69,8.18),Vector3(19.62,.69,6.67)]:
			result.append(stop.to_global(p))
		for p:Array in link.stairs:result.append(stop.to_global(Vector3(p[0],p[1],p[2])))
		result.append(stop.to_global(Vector3(link.corner[0],link.corner[1],link.corner[2])))
		for j in range(0,link.path.size(),8):
			var p:Array=link.path[j]
			result.append(stop.to_global(Vector3(p[0],p[1],p[2])))
		result.append(stop.to_global(Vector3(24.009,-.692,53.307)))
	else:
		for p in [Vector3(-9.624,1.12,-6.115),Vector3(-9.624,1.12,-1.92),Vector3(-9.624,-.27,2.52),Vector3(-10.357,-.16,3.72)]:
			result.append(stop.to_global(p))
	return result

func begin(line:Node,upper:bool,inbound:=false)->bool:
	upper_stop=upper
	path=route(line,upper)
	return_trip=inbound
	if path.is_empty():return false
	var stop:Node3D=line.stops.high if upper else line.stops.low
	platform_axis=stop.global_basis.x.normalized()
	if inbound:
		path.reverse()
		# The stock travelling *to* this platform becomes its next departure.
		var incoming:Node3D=line.trains[0 if line.trains[0].road.up==upper else 1]
		var frame:Transform3D=incoming.road.at_platform(false)
		var car:Node3D=incoming.cars[3]
		var door:=frame*Vector3(3.21,.023,-car.center+car.door_at+1.71)
		path.append(door)
	return true

# Restore a path index against the live station. No saved coordinate
# becomes a new waypoint. Old checkpoints only carried the walk reason.
func resume_from(origin:Vector3,index:int)->bool:
	if not origin.is_finite() or path.is_empty():return false
	var best_distance:=INF
	var target:=-1
	for i in path.size():
		if index>=0 and i!=index:continue
		var nearest:=path[i]
		if i>0:
			nearest=Geometry3D.get_closest_point_to_segment(origin,path[i-1],path[i])
		elif not return_trip:
			# The first stretch runs the full length of the platform.
			var along:=platform_axis
			nearest=Geometry3D.get_closest_point_to_segment(origin,path[0]-along*43.,path[0]+along*43.)
		var dist:=origin.distance_to(nearest)
		if dist<best_distance and absf(origin.y-nearest.y)<1.28:
			best_distance=dist
			target=i
	if target<0 or best_distance>2.9:return false
	at=target
	return true

func bind(body:Node3D)->bool:
	if not GUEST.capable(body):return false
	var nav:=body.get_node("Navigator")
	if not str(nav.command_owner).is_empty() and not str(nav.command_owner).begins_with("life:"):return false
	if is_instance_valid(nav.get("_follow_target")):return false
	actor=body
	pilot=nav
	old_owner=nav.command_owner
	wander=nav.wander_enabled
	active=GUEST.park(pilot)
	pilot.stay()
	pilot.command_owner=OWNER
	body.request_posture("stand")
	return true

func release()->void:
	if is_instance_valid(pilot):
		if pilot.command_owner==OWNER:
			pilot.command_owner=old_owner
			pilot.wander_enabled=wander
			if is_instance_valid(actor):actor.stop()
		pilot.set_physics_process(active)
	actor=null
	pilot=null

## Returns false at the street, on interruption, or if physically blocked.
## Conversation, carrying and ordinary player commands always take priority.
func step(pop:Node,id:String,r:Dictionary,dt:float,hold_gate:=false)->bool:
	if at>=path.size():return false
	var body:=pop.live.get(id,{}).get("actor") as Node3D
	if body!=null:
		if not is_instance_valid(actor) and not bind(body):return false
		if actor!=body or not is_instance_valid(pilot) or pilot.command_owner!=OWNER:return false
		if actor.get("_held")==true or actor.get("sleeping")==true or not pilot.reserved_by.is_empty() or actor.has_meta("seated"):return false
		if is_instance_valid(actor.get("flight")) and actor.flight.active():return false
		if pop.host._population_busy(actor) or is_instance_valid(pilot.get("_follow_target")):return false
	elif is_instance_valid(pilot):release()
	elif pop.get("_spawning")==id:return true
	elapsed+=dt
	if elapsed>164.:return false
	var here:=body.global_position if body!=null else CORE.point(r.position)
	var offset:=path[at]-here
	var height:=offset.y
	offset.y=.0
	var gap:=offset.length()
	if gap<.43 and absf(height)<.84:
		# The incoming train can still be a minute away. Remain on the
		# last verified point until its door opens. Every tick above still
		# honours conversation, carrying, flight and other interruptions.
		if return_trip and hold_gate and at==path.size()-1:
			if body!=null:body.stop()
			waiting=true
			return true
		at+=1
		best=INF
		loss=.0
		return at<path.size()
	if waiting:return false
	if gap+.09<best:
		best=gap
		loss=.0
	loss+=dt
	if loss>4.3 or absf(height)>8.:return false
	if body==null:
		var next:=here.move_toward(path[at],dt*1.62)
		r.position=CORE.vector(next)
		if pop.saved.has(id):pop.saved[id].position=next
	else:
		var speed:=minf(1.87,.67+gap*1.6)
		body.set_desired_velocity(offset.normalized()*speed)
	return true
