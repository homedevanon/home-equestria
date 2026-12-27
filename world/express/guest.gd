extends RefCounted
## One member of a travelling party. Use the ordinary occupant, navigator
## and posture contracts so neither the player nor an NPC can take this
## cushion. Only the seat and the intent to keep following are persisted.
const OWNER:="vehicle:express"
var actor:Node3D
var seat:Node3D
var support:Node3D
var circuit:int
var accompanied:=false
var nav:Node
var previous_owner:String
var follow:Node3D
var was_wandering:=false
var navigating:=false
var paused:Array[Dictionary]=[]
var car:int
var index:int
var retry:=.0
var sitting:=false
var restored:=false
var managed:=false
var bench_back:StaticBody3D

static func executors(game:Node,pony:Node3D)->Array[Node]:
	var pool:Array[Node]=[]
	var director:=game.get("director") as Node
	var actions:=director.get("actions") as Node if is_instance_valid(director) else null
	var service:=game.get("companions") as Node
	if not is_instance_valid(actions) and is_instance_valid(service):actions=service.get("actions") as Node
	if not is_instance_valid(actions):return pool
	for unit:Node in actions.executors.values():
		if is_instance_valid(unit) and unit.actor==pony:pool.append(unit)
	return pool

static func _player(game:Node,goal:Variant)->bool:
	if not is_instance_valid(goal) or not goal is Node:return false
	var rig:=game.get("player") as Node
	return is_instance_valid(rig) and (goal==rig or rig.is_ancestor_of(goal))

static func together(game:Node,pony:Node3D,pilot:Node)->bool:
	# Date navigation can temporarily have a walk goal instead of a follow.
	if _player(game,pilot.get("_follow_target")) or str(pilot.command_owner).begins_with("bond:"):return true
	for unit in executors(game,pony):
		var move:Dictionary=unit.movement
		if move.get("type")=="follow" and move.get("target") is WeakRef and _player(game,move.target.get_ref()):return true
	return false

static func capable(pony:Node3D)->bool:
	if not is_instance_valid(pony) or not pony.is_inside_tree() or pony.is_queued_for_deletion():return false
	if not pony.has_method("reset_motion") or not pony.has_method("set_moving_support"):return false
	if pony.get("_held")==true or pony.get("sleeping")==true or pony.get("motion_paused")==true or pony.has_meta("player_rider"):return false
	for key in ["seating","seated","balloon_pilot","balloon_passenger","express_passenger","cuddle_active","fishing_companion"]:
		if pony.has_meta(key):return false
	if is_instance_valid(pony.get("moving_support")):return false
	for key in ["flight","thrown"]:
		var action:Variant=pony.get(key)
		if is_instance_valid(action) and action.active():return false
	var pilot:=pony.get_node_or_null("Navigator")
	return is_instance_valid(pilot) and str(pilot.get("reserved_by")).is_empty()

## The native crowd batch calls members with physics processing switched
## off. Temporarily return a batched navigator to ordinary ownership.
static func park(pilot:Node)->bool:
	var active:=pilot.is_physics_processing()
	if pilot.get("_crowd_batched")==true and pilot.has_method("_crowd_leave"):
		pilot._crowd_leave()
		pilot.set("_crowd_tried",false)
		active=true
	pilot.set_physics_process(false)
	return active

func board(line:Node,pony:Node3D,place:Node3D,coach:int,slot:int,resuming:bool)->void:
	car=coach
	index=slot
	seat=place
	_claim(line,pony,seat,resuming)
	seat.set_meta("occupant",actor)
	actor.set_meta("seated",true)
	bench_back=seat.get_parent().get_node_or_null("SeatUpper") as StaticBody3D
	if bench_back and actor is PhysicsBody3D:actor.add_collision_exception_with(bench_back)
	actor.reset_motion(Transform3D(seat.global_basis.orthonormalized(),anchor()))
	actor.set_moving_support(seat)
	actor.reset_physics_interpolation()

func ride(line:Node,pony:Node3D,frame:Node3D)->void:
	circuit=line.sheet.circuit
	_claim(line,pony,frame,false)
	# Keep the released body above the same spot while gravity settles it.
	# Carriage velocity is already supplied by the support transform.
	if pony is CharacterBody3D:pony.velocity=Vector3(.0,minf(.0,pony.velocity.y),.0)
	actor.set_moving_support(frame)

func _claim(line:Node,pony:Node3D,frame:Node3D,resuming:bool)->void:
	actor=pony
	support=frame
	nav=actor.get_node("Navigator")
	previous_owner=nav.command_owner
	was_wandering=nav.wander_enabled
	navigating=park(nav)
	follow=nav.get("_follow_target")
	restored=resuming
	if resuming:follow=line.rider.body
	if managed:
		# Ground control is reacquired only after alighting, if the same
		# agreement still exists. Leaving on the train cancels it locally.
		previous_owner=""
		follow=null
	for unit in executors(line.game,actor):
		paused.append({"node":unit,"on":unit.is_physics_processing()})
		unit.set_physics_process(false)
	nav.stay()
	nav.command_owner=OWNER
	nav.reserve(OWNER,[OWNER])
	actor.set_meta("express_passenger",line)

func anchor()->Vector3:
	return seat.to_global(Vector3(.0,.022,-.041))

func lost()->bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.is_queued_for_deletion():return true
	if not is_instance_valid(support) or not support.is_inside_tree() or support.is_queued_for_deletion():return true
	if not is_instance_valid(nav) or nav.reserved_by!=OWNER:return true
	if actor.get("_held")==true or actor.get("moving_support")!=support:return true
	var thrown:Variant=actor.get("thrown")
	var flight:Variant=actor.get("flight")
	return (is_instance_valid(thrown) and thrown.active()) or (is_instance_valid(flight) and flight.active())

func adjust(dt:float,jump:bool)->void:
	if jump and actor.has_method("_follow_moving_support"):
		actor._follow_moving_support()
		actor.reset_physics_interpolation()
	if not is_instance_valid(seat) or sitting or not actor.has_method("request_posture"):return
	retry-=dt
	if retry>.0:return
	retry=.37
	sitting=actor.request_posture("sit")

func release(where:Vector3=Vector3.INF)->void:
	if is_instance_valid(seat) and seat.has_meta("occupant") and is_same(seat.get_meta("occupant"),actor):seat.remove_meta("occupant")
	if is_instance_valid(actor):
		if is_instance_valid(bench_back) and actor is PhysicsBody3D:actor.remove_collision_exception_with(bench_back)
		if seat!=null and actor.has_meta("seated"):actor.remove_meta("seated")
		if actor.has_meta("express_passenger"):actor.remove_meta("express_passenger")
		if is_instance_valid(support) and actor.get("moving_support")==support:actor.set_moving_support(null)
		if seat!=null and actor.has_method("request_posture"):actor.request_posture("stand")
		if where.is_finite():
			var face:=actor.global_basis.orthonormalized()
			if is_instance_valid(follow):
				var direction:Vector3=follow.global_position-where
				direction.y=.0
				if direction.length_squared()>.01:face=Basis.looking_at(direction,Vector3.UP)
			actor.reset_motion(Transform3D(face,where))
			actor.reset_physics_interpolation()
	if is_instance_valid(nav) and nav.reserved_by in ["",OWNER]:
		nav.release_reservation(OWNER)
		nav.set_physics_process(navigating)
		if nav.command_owner==OWNER:
			nav.command_owner=previous_owner
			nav.wander_enabled=was_wandering
			if where.is_finite() and is_instance_valid(follow):nav.follow(follow)
	for entry in paused:
		if is_instance_valid(entry.node):entry.node.set_physics_process(entry.on)
	paused.clear()

