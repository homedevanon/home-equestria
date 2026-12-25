extends RefCounted
## An action may need several real footfalls before the wings can open.
## Driven only by the existing owner, at its command cadence. No teleport,
## timer, scene scan, background work, alternate destination or new ticket.
const WALK:=preload("res://world/characters/navigation/navigator_commands.gd")
const RADII:=[.9,1.58,2.8,4.2,5.6]
const BEARINGS:=[0,1,-1,2,-2,3,-3,4]
const PER_TICK:=6
const MAX_WALKS:=3
const BUDGET:=14.
var origin:=Vector3.INF
var heading:=Vector3.ZERO
var goal:=Vector3.INF
var next:=0
var walks:=0
var elapsed:=0.
var progress:=0.
var best:=INF
var lift:=0.
var command:=""
var arrived:=false


static func _open(pony:CharacterBody3D,at:Vector3,height:float,start:bool)->Vector3:
	var flight:RefCounted=pony.flight
	var foot:Vector3=flight.landing_surface(at,start)
	if not foot.is_finite() or absf(foot.y-at.y)>.32*pony.body_scale or pony._indoors(foot):return Vector3.INF
	if not flight.clear_segment(foot,foot+Vector3.UP*height,.12 if not start else 0.):return Vector3.INF
	return foot


## Require the same stretch of accessible ground as the character.
## A high roof, a gap or a private interior cannot become a shortcut.
func _connected(pony:CharacterBody3D,nav:Node,point:Vector3)->bool:
	var start:=pony.global_position
	var vector:=point-start
	var reach:=vector.length()
	if reach<.47 or reach>6.1 or absf(vector.y)>.35:return false
	# The foot ray ends at floor height. Including the millimetre
	# of motor clearance would sweep the capsule into its own floor.
	if not WALK.walkable_segment(nav,pony,vector.slide(Vector3.UP)):return false
	var steps:=ceili(reach/.45)
	var previous:=start
	for i in range(1,steps+1):
		var here:=start.lerp(point,float(i)/steps)
		var floor_at:Vector3=nav.command_target_floor(here+Vector3.UP*.4)
		if not floor_at.is_finite() or absf(floor_at.y-previous.y)>.17 or absf(floor_at.y-here.y)>.22 or pony._indoors(floor_at):return false
		previous=floor_at
	return true


func _walk(pony:CharacterBody3D,nav:Node,point:Vector3)->bool:
	if not _connected(pony,nav,point):return false
	goal=point
	walks+=1
	best=pony.global_position.distance_to(point)
	progress=elapsed
	arrived=false
	if best<=1.7 and nav.has_method("command_short_step") and nav.command_short_step(point):return true
	# The ordinary navigator correctly stops within its arrival radius.
	# If there is room for that braking distance, aim past the first
	# clear point so the hooves, too, finish clear of the overhang.
	if "arrival_distance" in nav:
		var beyond:=point+(point-pony.global_position).normalized()*minf(nav.arrival_distance,.35)
		var stop:=_open(pony,beyond,lift,false)
		if stop.is_finite() and _connected(pony,nav,stop):goal=stop
	best=pony.global_position.distance_to(goal)
	if nav.command_destination(goal,"trot" if best>2. and not pony.has_meta("soft_steps") else "walk",false):return true
	goal=Vector3.INF
	return false


func failed_leg()->void:
	goal=Vector3.INF
	arrived=false


## Empty result transfers control to the ordinary flight operation on
## this very tick. Revalidate at the real feet, including after a walk.
func step(pony:CharacterBody3D,nav:Node,key:String,height:float,dt:float)->String:
	if not is_instance_valid(nav) or key=="" or nav.command_owner!=key:return "superseded"
	if origin.is_finite() and key!=command:return "superseded"
	if pony._indoors(pony.global_position):return "takeoff_indoors"
	pony._ensure_flight()
	var flight:RefCounted=pony.flight
	if flight.active() or not flight.rider_rids.is_empty():return "busy"
	if not origin.is_finite():
		lift=maxf(height,2.)
		if _open(pony,pony.global_position,lift,true).is_finite():return ""
		origin=pony.global_position
		heading=(-pony.global_basis.z).slide(Vector3.UP).normalized()
		if heading.is_zero_approx():heading=Vector3.FORWARD
		command=key
	elapsed+=dt
	if not pony.grounded() or is_instance_valid(pony.moving_support):return "no_safe_footing"
	if elapsed>BUDGET or origin.distance_to(pony.global_position)>6.5:return "no_launch_space"
	if goal.is_finite():
		var gap:=pony.global_position.distance_to(goal)
		if gap<best-.055:
			progress=elapsed
			best=gap
		# Keep the same owner until the last ground step is cancelled or
		# finished. A snapped grid destination is never proof of clearance.
		if gap<.045 or arrived or elapsed-progress>2.5 or not nav._has_target:
			nav.stay()
			failed_leg()
			if _open(pony,pony.global_position,lift,false).is_finite():return ""
		else:return "walking"
	if walks>=MAX_WALKS:return "no_launch_space"
	for probe in PER_TICK:
		if next>=RADII.size()*BEARINGS.size():return "no_launch_space"
		var radius:float=RADII[next/BEARINGS.size()]
		var bearing:float=BEARINGS[next%BEARINGS.size()]
		next+=1
		var candidate:=origin+heading.rotated(Vector3.UP,bearing*PI/4.)*radius
		var point:=_open(pony,candidate,lift,false)
		if point.is_finite() and _walk(pony,nav,point):return "walking"
	return "searching"
