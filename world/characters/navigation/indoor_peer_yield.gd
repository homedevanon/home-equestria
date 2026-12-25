extends RefCounted
## A short courtesy move beneath an idle intention, using the existing native motor.
## Never takes command ownership or emits completion for the caller's stay command.
const SUPPORT := preload("res://world/navigation/roster_placement.gd")
var goal := Vector3.INF
var owner := ""
var intent := -1
var expires := 0
var cooldown := 0
var requester_ref:WeakRef
var _short:RefCounted
var _same_floor:=false
var _requested_by:=-1
var _aisle_end:=Vector3.INF
var _moving_seconds:=0.

func clear() -> void:
	goal = Vector3.INF
	requester_ref=null
	_short=null
	_same_floor=false
	_requested_by=-1
	_aisle_end=Vector3.INF
	_moving_seconds=0.

## 2026-11-19 (tools/interiors_nav/test_upstairs_exit.gd --house=library): a pony waiting inside
## for the door's passage ticket stands beside the doorway, often on the ticket holder's own way
## from the stairs to the door. She has a destination, so she could never be asked to step aside,
## and the holder pressed against her until her own trip gave up (Purple Smart and Spike, 20 to 40 s).
## A leaving pony that only waits for the door now steps aside like an idle one; her trip resumes
## where it was. Rollback: DOOR_WAITERS_YIELD = false.
static var DOOR_WAITERS_YIELD := true

static func _door_waiter(nav:Node) -> bool:
	var trip: RefCounted = nav.get("house_travel")
	return DOOR_WAITERS_YIELD and trip != null and trip.active() and bool(trip.waiting_for_ticket) and not bool(trip.entering)

func available(nav:Node) -> bool:
	var pony:CharacterBody3D = nav.pony
	return nav.native_follow and (not nav._has_target or _door_waiter(nav)) and not is_instance_valid(nav._follow_target) \
		and not is_instance_valid(nav._conversation_target) and not nav.face_point.is_finite() \
		and not pony.motion_paused and not pony._held and pony._interaction.is_empty() \
		and pony.get("sleeping") != true and pony.grounded() \
		and (pony.get("hoof_hold") == null or not pony.hoof_hold.active()) \
		and (pony.get("thrown") == null or not pony.thrown.active()) \
		and (pony.get("flight") == null or not pony.flight.active()) \
		and (not pony.has_method("posture_status") or str(pony.posture_status().get("kind", "stand")) == "stand" and str(pony.posture_status().get("requested", "stand")) == "stand")

# A venue may only describe its floor and ordinary waypoints. A short
# courtesy move still requires the real capsule to sweep clear. Never
# cast an employee, occupied seat or wait command as a movable obstacle.
static func _idle(nav:Node)->bool:
	var p:CharacterBody3D=nav.pony
	if not nav.reserved_by.is_empty() or p.has_meta("seated") or p.has_meta("express_passenger"):return false
	if p.get("moving_support")!=null or nav._small_step!=null or nav._detour!=null:return false
	return nav.command_owner=="" and not nav._has_target


static func _ordinary_floor(nav:Node,room:Node3D,other:CharacterBody3D,goal_at:Vector3,margin:float)->Vector3:
	if not _idle(nav) or not room.has_method("local_waypoint"):return Vector3.INF
	var p:CharacterBody3D=nav.pony
	var at:=p.global_position
	var lane:=(goal_at-other.global_position).slide(Vector3.UP)
	if lane.length()<.2:return Vector3.INF
	var side:=lane.normalized().cross(Vector3.UP)
	if (at-other.global_position).dot(side)<0.:side=-side
	var space:=p.get_world_3d().direct_space_state
	# Nearest side first. A single unsupported sample vetoes the step.
	for reach:float in [.84,1.28,1.67]:
		# Beside a counter both sideways directions can be walls.
		# A short step past the requested endpoint can also free the
		# aisle. Never back through the person asking for space.
		for turn:float in [0.,PI,.64,-.64,PI+.64,PI-.64,PI*.5,-PI*.5,1.28,-1.28,PI-1.28,PI+1.28]:
			var to:=at+side.rotated(Vector3.UP,turn)*reach
			if (to-at).dot(lane)<0. and absf((to-at).normalized().dot(lane.normalized()))>.85:continue
			if not room.contains(to):continue
			if to.distance_to(Geometry3D.get_closest_point_to_segment(to,other.global_position,goal_at))<margin:continue
			if not nav.house_travel.controller_clear(p,to):continue
			var spot:=SUPPORT.support(space,to,p.profile,room,[p.get_rid()])
			if not spot.is_finite() or absf(spot.y-at.y)>.12 or not room.contains(spot):continue
			if not nav.house_travel.controller_clear(p,spot):continue
			var supported:=true
			for j in range(1,6):
				var sample:=at.lerp(spot,float(j)/6.)
				var floor_at:Vector3=nav.command_target_floor(sample+Vector3.UP*.24)
				if not floor_at.is_finite() or absf(floor_at.y-at.y)>.12 or not room.contains(floor_at):
					supported=false
					break
			if supported:return spot
	return Vector3.INF


func request(nav:Node, requester:Node, house:Node3D, final:Vector3) -> bool:
	if goal.is_finite(): return requester_ref!=null and requester_ref.get_ref()==requester
	var now := Time.get_ticks_msec()
	if now < cooldown or not available(nav): return false
	var pony:CharacterBody3D = nav.pony
	var other:CharacterBody3D = requester.pony
	var at := pony.global_position
	if absf(at.y-other.global_position.y) > .2 or not house.contains(at): return false
	# Only the pony actually occupying this near corridor is asked to move.
	var segment_end := other.global_position.move_toward(final, 2.0)
	var near := Geometry3D.get_closest_point_to_segment(at,other.global_position,segment_end)
	var separation:float = pony.profile.radius + other.profile.radius + .1
	if at.distance_to(near) > separation: return false
	# A passing query outside her corridor should not consume the cooldown.
	cooldown = now + 1000
	if not house.has_method("local_waypoint_for") or not house.has_method("_clear"):
		var spot:=_ordinary_floor(nav,house,other,final,separation)
		if not spot.is_finite():return false
		# Right, left, diagonal and reverse short steps retain facing.
		# Keep the ordinary follower when the close step is unavailable.
		var step:=preload("res://world/characters/navigation/short_step.gd").new()
		if step.plan(nav,spot) and house.contains(step.end) and step.end.distance_to(Geometry3D.get_closest_point_to_segment(step.end,other.global_position,final))>=separation:
			_short=step
			spot=step.end
		_same_floor=true
		_requested_by=requester._native_intent
		_aisle_end=final
		goal=spot;owner=nav.command_owner;intent=nav._native_intent;expires=now+8000;requester_ref=weakref(requester)
		return true
	var cramped:bool = not house._clear(at,at,pony)
	var best := Vector3.INF
	var score := INF
	var space := pony.get_world_3d().direct_space_state
	for radius:float in [.75,1.25,1.75,2.25]:
		for step in 16:
			var angle := float(step)*TAU/16.
			var wanted := at + Vector3(cos(angle),0,sin(angle))*radius
			if not house.contains(wanted): continue
			var point := SUPPORT.support(space,wanted,pony.profile,house,[pony.get_rid()])
			if not point.is_finite() or absf(point.y-at.y)>.15: continue
			var corridor := Geometry3D.get_closest_point_to_segment(point,other.global_position,final)
			if point.distance_to(corridor) < separation: continue
			if cramped:
				# Ignore the peer only for planning the departure. Furniture still gets
				# the unchanged full envelope, and the actual sweep includes that peer.
				if not house._clear(at,point,pony,false) or not nav.house_travel.controller_clear(pony,point): continue
			elif not house._clear(at,point,pony): continue
			var cost := at.distance_to(point)
			if cost < score: best=point;score=cost
	if not best.is_finite(): return false
	goal=best;owner=nav.command_owner;intent=nav._native_intent;expires=now+8000;requester_ref=weakref(requester)
	return true

func tick(nav:Node) -> bool:
	if not goal.is_finite(): return false
	if nav.command_owner != owner or nav._native_intent != intent:
		clear();return false
	if _same_floor:
		var other:Node=requester_ref.get_ref() if requester_ref!=null else null
		if not is_instance_valid(other) or not is_instance_valid(other.pony) or other._native_intent!=_requested_by or not _idle(nav):
			clear();nav.path.clear();nav._halt();return false
	if not available(nav):
		clear();nav.path.clear();nav._halt();return false
	# A courtesy step opens an aisle. The native motor can finish safely
	# past the chosen spot. Never keep the requester waiting for a turn
	# back into a clear aisle. Test the horizontal sweep of both bodies.
	var clear_lane:=false
	if _same_floor and _short==null and _aisle_end.is_finite():
		var caller: Node=requester_ref.get_ref()
		var start:Vector3=caller.pony.global_position
		var here:Vector3=nav.pony.global_position
		var near:=Geometry3D.get_closest_point_to_segment(here.slide(Vector3.UP),start.slide(Vector3.UP),_aisle_end.slide(Vector3.UP))
		var gap:float=nav.pony.profile.radius+caller.pony.profile.radius+.1
		clear_lane=here.slide(Vector3.UP).distance_squared_to(near)>=gap*gap
		_moving_seconds+=nav.house_travel.tick_time(nav)
	if clear_lane or _moving_seconds>=8. or Time.get_ticks_msec()>=expires or nav.pony.global_position.distance_to(goal)<.12:
		clear();nav.path.clear();nav._halt();nav.state=nav.State.IDLE;nav.reason="Staying here";return true
	if _short!=null:
		var status:String=_short.advance_motion(nav,nav.tick_step)
		if status!="":
			clear();nav.path.clear();nav._halt();nav.state=nav.State.IDLE;nav.reason="Staying here"
		return true
	# The validated straight courtesy leg still uses the ordinary collision-aware motor.
	nav.house_travel.native_walk(nav,goal)
	nav.reason="Stepping aside inside the room"
	return true
