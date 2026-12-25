extends RefCounted
## A scheduled social call can become a wait on the doorstep. A plan
## to see someone never tells the visitor who else is in their room.
const POLICY:=preload("res://world/ai/awareness_events/thresholds.gd")
const WAIT:=12.
const RECHECK:=.45
var policy:RefCounted
var watch:RefCounted
var room:Node3D
var area:=""
var outside:=Vector3.INF
var entry:=false
var waiting:=false
var stayed:=0.
var time:=0.
var _again:=0.
var _knocked:=false
var _adjusted:=false
var _refused:=false
var met:=false
var seeking:=false
var approached:=false
var across:=Vector3.INF
var _meeting_area:=Vector3.INF
# A social call can follow someone around a room, not to another
# destination. Once they have actually met, ordinary company takes over.
const CALL_RADIUS:=10.


static func otherwise_engaged(host:Node3D)->bool:
	if not is_instance_valid(host):return false
	if host.has_meta("event_placed") or host.has_meta("express_passenger") or host.has_meta("balloon_passenger") or host.has_meta("player_rider") or host.get("_held")==true:return true
	var driver:=host.get_node_or_null("Navigator")
	if not is_instance_valid(driver):return false
	if not str(driver.get("reserved_by") if "reserved_by" in driver else "").is_empty():return true
	if driver.get("_has_target")!=true:return false
	var owner:=str(driver.get("command_owner") if "command_owner" in driver else "")
	return not (owner.is_empty() or owner.begins_with("life:") or owner.begins_with("social:"))


func _lost_host(ctx:Dictionary,host:Node3D)->bool:
	if met or POLICY.urgent(ctx.actor):return false
	if otherwise_engaged(host):return true
	return _meeting_area.is_finite() and _meeting_area.distance_squared_to(host.global_position)>CALL_RADIUS*CALL_RADIUS


func bind(ctx:Dictionary)->void:
	var tree:SceneTree=ctx.get("tree")
	var company:Node=tree.get_first_node_in_group(&"pony_companions") if tree!=null else null
	if is_instance_valid(company) and company.get("neighbours")!=null:
		watch=company.neighbours
		policy=watch.access


func _room_for(actor:Node3D)->Node3D:
	return policy.at(actor,actor.global_position) if policy!=null and policy.enabled else null


func _blocked(id:String,actor:Node3D,home:Node3D,part:String)->bool:
	if not is_instance_valid(home):return false
	if POLICY.urgent(actor):return false
	return not policy.may_enter(id,home,part)


func _threshold(home:Node3D)->Vector3:
	if not home.has_method("outside"):return Vector3.INF
	if area not in ["floor","stairs"] and policy.mode(home,"floor")=="public" and home.has_method("inside"):
		# Ask on the public floor. Do not knock at an open shop.
		entry=true
		return home.inside()
	entry=false
	return home.outside()


func _look_up(ctx:Dictionary,host:Node3D)->bool:
	_again=time+RECHECK
	var home:=_room_for(host)
	var part:=POLICY.level(home,host.global_position)
	if part=="stairs" and is_instance_valid(home):part="upper"
	var refused:=_blocked(ctx.id,ctx.actor,home,part)
	if room==home and area==part and refused==waiting:return false
	if room==home and refused and waiting:
		# A resident crossing an unseen interior boundary does not
		# present a second front door or reset the caller's wait.
		var lobby:bool=part not in ["floor","stairs"] and policy.mode(home,"floor")=="public" and home.has_method("inside")
		if entry==lobby:return false
	seeking=false
	met=false
	room=home
	area=part
	waiting=refused
	if room==null or not waiting:
		outside=Vector3.INF
		return true
	outside=_threshold(room)
	if not outside.is_finite():
		_refused=true
		return true
	_knocked=false
	_adjusted=false
	stayed=0.
	watch._record(ctx.id,"call","wait_in_public" if entry else "call_at_door",str(ctx.step.target))
	return true


func start(ctx:Dictionary,host:Node3D,ordinary:Vector3)->Vector3:
	bind(ctx)
	_meeting_area=host.global_position
	if _lost_host(ctx,host):return Vector3.INF
	if policy==null:return ordinary
	_look_up(ctx,host)
	if _refused:return Vector3.INF
	return outside if waiting else ordinary


func visit_point(ctx:Dictionary,host:Node3D,ordinary:Vector3)->Vector3:
	if policy==null or not policy.enabled:return ordinary
	var nav:Node=ctx.nav
	var target:Node3D=nav.house_travel.house_of(ctx.tree,ordinary) if nav.get("house_travel")!=null else null
	# An approach from the other side of the wall must not grant access
	# to someone's neighbouring house.
	if target!=room and target!=null and _blocked(ctx.id,ctx.actor,target,POLICY.level(target,ordinary)):
		return Vector3.INF
	if room!=null and (target!=room or POLICY.level(room,ordinary)!=area):
		if room.has_method("slots"):
			var nearest:=Vector3.INF
			var distance:=INF
			for spot:Vector3 in room.slots():
				if not room.contains(spot) or POLICY.level(room,spot)!=area:continue
				var gap:=spot.distance_to(host.global_position)
				if gap>.92 and gap<distance:
					nearest=spot
					distance=gap
			if nearest.is_finite():return nearest
		return host.global_position
	return ordinary


func contact(ctx:Dictionary,host:Node3D)->bool:
	if policy==null:return true
	if waiting or not is_instance_valid(host) or host.get("sleeping")==true:return false
	var home:=_room_for(host)
	if home!=_room_for(ctx.actor):return false
	if home!=null:
		var what:=POLICY.level(home,host.global_position)
		if what!=POLICY.level(home,ctx.actor.global_position) or _blocked(ctx.id,ctx.actor,home,what):return false
	return true


## An approach directly behind somebody may fail even after an audible
## step. Walk around to the visible side once, on supported open ground.
## The listener stays in charge of their own plans and gaze.
func to_one_side(ctx:Dictionary,host:Node3D)->bool:
	if policy==null or not policy.enabled or is_instance_valid(room) or approached or waiting:return false
	var nav:Node=ctx.nav
	if not nav.has_method("command_target_floor") or not nav.has_method("command_target_visible"):return false
	if not nav.command_target_visible(host) or watch._talking(host) or watch.service.interrupted(ctx.step.target,host):return false
	if host is CharacterBody3D and host.velocity.length_squared()>.58:return false
	var front:Vector3=-host.global_basis.z
	front.y=0.
	front=front.normalized()
	var from:Vector3=ctx.actor.global_position-host.global_position
	if front.dot(from.normalized())>-.18:return false
	var side:=front.cross(Vector3.UP)
	if side.dot(from)<0.:side=-side
	approached=true
	for sign_dir:float in [1.,-1.]:
		var goal:=host.global_position+side*1.58*sign_dir+front*.64
		var on_floor:Vector3=nav.command_target_floor(goal+Vector3.UP*.83)
		if not on_floor.is_finite() or absf(on_floor.y-goal.y)>.67:continue
		if policy.at(ctx.actor,on_floor)!=null:continue
		if not watch.senses.clear_path(host,on_floor+Vector3.UP*.54):continue
		seeking=false
		across=on_floor
		nav.face_point=Vector3.INF
		nav.go_to(on_floor,nav.Gait.WALK)
		watch._record(ctx.id,"approach","into_view",ctx.step.target)
		return true
	return false


func introduce(ctx:Dictionary,host:Node3D)->bool:
	if policy==null or not policy.enabled:return true
	if not contact(ctx,host) or host.global_position.distance_squared_to(ctx.actor.global_position)>7.84:
		seeking=false
		return false
	if met:return true
	seeking=true
	watch.request_meeting(str(ctx.step.target),str(ctx.id),self)
	return false


## A house's outside marker is a safe arrival point, sometimes a
## whole step short of the handle. Sample once at the actual porch.
## Keep the same side of the leaf and the ordinary door reach checks.
func _last_step(ctx:Dictionary)->bool:
	_adjusted=true
	if entry or policy.hour<7. or policy.hour>=21. or not room.has_method("door") or not ctx.nav.has_method("command_target_floor"):return false
	var door:Node=room.door()
	if not is_instance_valid(door) or not door.has_method("handle_world") or not door.has_method("knock_from_pony"):return false
	if door.has_method("opening_angle") and door.opening_angle()>.08:return false
	var handle:Variant=door.handle_world()
	if not handle is Vector3 or not handle.is_finite():return false
	var p:Node3D=ctx.actor
	if room.contains(p.global_position):return false
	if p.global_position.distance_to(handle)<2.25:return false
	var outward:Vector3=outside-handle
	outward.y=0.
	if outward.length_squared()<.25 or outward.length_squared()>16.:return false
	outward=outward.normalized()
	for gap:float in [1.08,1.28,.87]:
		var aim:Vector3=handle+outward*gap+Vector3.UP*.28
		var spot:Vector3=ctx.nav.command_target_floor(aim)
		if not spot.is_finite() or absf(spot.y-p.global_position.y)>.56 or spot.distance_to(handle)>2.15:continue
		if spot.distance_to(outside)>2. or room.contains(spot) or policy.at(p,spot)!=null:continue
		if not watch.senses.clear_path(p,handle,door):continue
		outside=spot
		ctx.nav.face_point=handle
		ctx.nav.go_to(spot,ctx.nav.Gait.WALK)
		return true
	return false


func tick(ctx:Dictionary,host:Node3D,delta:float)->String:
	if not is_instance_valid(host) or not host.is_inside_tree() or _lost_host(ctx,host):return "failed"
	if policy==null or not policy.enabled:return ""
	time+=delta
	if time>=_again and _look_up(ctx,host):
		if _refused:return "failed"
		if not waiting:return "resume"
		ctx.nav.go_to(outside,ctx.nav.Gait.WALK)
	if not waiting:return ""
	var p:Node3D=ctx.actor
	if not is_instance_valid(room) or time>300.:return "failed"
	if not _knocked:
		if ctx.nav.state in [ctx.nav.State.UNREACHABLE,ctx.nav.State.BLOCKED] and time>16.:return "failed"
		if p.global_position.distance_to(outside)>1.05 or (entry and not room.contains(p.global_position)):return "running"
		if not _adjusted and _last_step(ctx):return "running"
		if _adjusted and ctx.nav.state==ctx.nav.State.MOVING and p.global_position.distance_to(outside)>.51:return "running"
		if not entry and room.contains(p.global_position):return "failed"
		ctx.nav.stay()
		_knocked=true
		if room.has_method("door"):
			# Some buildings return an entry controller with no 3D
			# transform. Wait at the threshold even without a real leaf.
			var door:Node=room.door()
			if is_instance_valid(door) and door.has_method("handle_world"):
				var handle:Variant=door.handle_world()
				if not handle is Vector3 or not handle.is_finite():
					watch._record(ctx.id,"call","waiting")
					return "running"
				if not entry:ctx.nav.face_point=handle
				var from:Vector3=p.listen_point() if p.has_method("listen_point") else p.global_position+Vector3.UP
				if not entry and policy.hour>=7. and policy.hour<21. and from.distance_to(handle)<2.25 and door.has_method("knock_from_pony") and watch.senses.clear_path(p,handle,door):
					if door.knock_from_pony(p):watch._record(ctx.id,"call","knocked")
		watch._record(ctx.id,"call","waiting")
	stayed+=delta
	if stayed<WAIT:return "running"
	watch._record(ctx.id,"call","left_unanswered")
	return "failed"

