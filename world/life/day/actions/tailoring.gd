extends "res://world/life/day/day_action.gd"
## Work belongs to the shop owner. Route to the real room, including
## the shop door or her bedroom stairs. No permanent pin or second clerk.
const FIT:=preload("res://world/buildings/boutique/showcase.gd")
const ID:=FIT.SPOT.TAILOR
const ESSENCE:=preload("res://world/life/essence.gd")
const JOB:="tailoring"
const APPROACH_SECONDS:=3.75
const OPEN:=9.
const CLOSE:=17.
var room:Node3D
var home:Node3D
var at_desk:=false
var mark:=Vector3.INF
var _since:=.0
var _sidesteps:=0
var _tries:=0
var _guest:=0
var _gaze:Node3D


static func assign(desk:Node3D,runner:Node)->void:
	if not is_instance_valid(desk) or not is_instance_valid(runner.population):return
	var now:=Time.get_ticks_msec()
	if now<desk._next_try:return
	var hour:=float(runner.clock.hours)
	if hour<OPEN-.45 or hour>=CLOSE:return
	desk._next_try=now+2800
	if not runner.can_inject(ID,true) or runner._talking(ID):return
	var people:Node=runner.population
	if people.config.assignments.get(ID)!="horseville":return
	var place:Node3D=runner.get_tree().get_first_node_in_group("boutique_workrooms")
	if not is_instance_valid(place):return
	var host:=runner.get_parent()
	var company:Node=host.get("companions")
	if is_instance_valid(company) and (company.paired(ID) or company.runs.has(ID) or company.offers.has(ID)):return
	var story:Node=host.get("encounters")
	if is_instance_valid(story) and story.claimed(ID):return
	var actor:Variant=people.live.get(ID,{}).get("actor")
	if is_instance_valid(actor):
		if actor.is_in_group("boutique_tailors") or actor.has_meta("seating"):return
		var nav:Node=actor.get_node_or_null("Navigator")
		if not is_instance_valid(nav) or not str(nav.get("reserved_by")).is_empty():return
	elif not ESSENCE.unloaded(people,ID):return
	var card:Dictionary=runner.cards.get(ID,{})
	if card.is_empty():return
	var end:=CLOSE
	for i in range(int(card.index),card.steps.size()):
		var step:Dictionary=card.steps[i]
		if not step.get("fixed",false) or float(step.until)<=hour:continue
		end=minf(end,float(step.start)-.3)
	if end-hour<.25:return
	var ask:={"handler":JOB,"action":JOB,"target":"house:carousel_boutique",
		"phrase":"fit shirts, vests and caps at Carousel Boutique","hours":end-hour,
		"minutes":(end-hour)*60.,"posture":"stand"}
	if runner.inject_now(ID,ask):
		var updated:Dictionary=runner.cards[ID]
		updated.steps[updated.index].until=end
		desk._next_try=now+14000


func start(ctx:Dictionary)->bool:
	if ctx.id!=ID or ctx.runner.clock.hours<OPEN-.50 or ctx.runner.clock.hours>=ctx.step.until:return false
	room=ctx.tree.get_first_node_in_group("boutique_workrooms")
	if not is_instance_valid(room):return false
	home=room.get_parent().get_node_or_null("HouseInterior")
	if not is_instance_valid(home):return false
	claim(ctx)
	_walk(ctx)
	return true


func _walk(ctx:Dictionary)->void:
	_since=seconds
	mark=ctx.actor.global_position
	var goal:=room.to_global(FIT.POST)
	ctx.nav.face_point=Vector3.INF
	ctx.nav.command_destination(goal,"trot" if mark.distance_squared_to(goal)>225. else "walk",true)


func _assist(ctx:Dictionary)->void:
	var focus:=room.to_global(FIT.CUSTOMER+Vector3.UP*1.07)
	var host:Node=ctx.runner.get_parent()
	var ui:Node=host.get("inventory")
	var arrival:=0
	if is_instance_valid(ui) and is_instance_valid(ui.camera):
		var at:Vector3=ui.camera.global_position
		var delta:=room.to_local(at)
		if at.is_finite() and delta.y<2.45 and delta.y>.45 and absf(delta.x)<1.95 and delta.z>-.85 and delta.z<2.51:
			focus=at
			arrival=ui.get_instance_id()
	if arrival==0:
		focus=room.to_global(Vector3(sin(seconds*.58)*.71,1.,-.5))
	elif arrival!=_guest and ctx.actor.has_method("set_action_gaze"):
		_gaze=ui.camera
		ctx.actor.set_action_gaze(_gaze)
	ctx.nav.face_point=focus
	if arrival==0 and _guest!=0 and ctx.actor.has_method("set_action_gaze") and is_instance_valid(ui) and ctx.actor.get("action_gaze_target")==ui.camera:
		ctx.actor.set_action_gaze(null)
	_guest=arrival


func tick(ctx:Dictionary,dt:float)->String:
	if not is_instance_valid(room) or not room.is_inside_tree() or not is_instance_valid(home):return "failed"
	var now:=float(ctx.runner.clock.hours)
	if int(ctx.day)!=int(ctx.runner.clock.day) or now>=float(ctx.step.until) or now<OPEN-.5:return "done"
	seconds+=dt
	var local:=room.to_local(ctx.actor.global_position)
	if (local-FIT.POST).length_squared()<.54*.54 and local.z< -1.21:
		if not at_desk:
			ctx.nav.stay()
			ctx.actor.request_posture("stand")
			ctx.actor.add_to_group("boutique_tailors")
			ctx.actor.set_meta("boutique_work",room)
			ctx.actor.set_meta("boutique_id",ctx.id)
			at_desk=true
		_assist(ctx)
		return "running"
	if at_desk:
		_leave(ctx.actor)
		_walk(ctx)
		return "running"
	if mark.distance_squared_to(ctx.actor.global_position)>.45*.45:
		mark=ctx.actor.global_position
		_since=seconds
	var travel:RefCounted=ctx.nav.get("house_travel")
	if is_instance_valid(travel) and travel.active() and travel.phase==travel.Phase.OPEN:
		# The player can stand in the moving leaf. A path repair would
		# forfeit our queue place without removing that obstruction.
		_since=seconds
		return "running"
	# A minimum turning radius can prevent leaving the sloping street
	# beside the shop. Try one checked sideways leg with the same owner
	# before the long walking recovery. Do not reclaim a moving passage.
	if _sidesteps<1 and local.z>6.8 and local.z<14. and absf(local.x)<6. and seconds-_since>APPROACH_SECONDS and ctx.nav.reason=="No safe arc; braking":
		if ctx.nav.avoid_obstruction(home.outside(),0):
			_sidesteps+=1
			_since=seconds
			return "running"
	if ctx.nav.has_method("route_pending") and ctx.nav.route_pending() and seconds-_since<35.:return "running"
	if seconds-_since>8. or (not ctx.nav._has_target and seconds-_since>2.5):
		_tries+=1
		if _tries>3:return "failed"
		_walk(ctx)
	return "running"


func _leave(actor:Node)->void:
	if is_instance_valid(actor) and actor.is_in_group("boutique_tailors"):
		if _guest!=0 and actor.has_method("set_action_gaze") and actor.get("action_gaze_target")==_gaze:actor.set_action_gaze(null)
		_gaze=null
		_guest=0
		actor.remove_from_group("boutique_tailors")
		actor.remove_meta("boutique_work")
		actor.remove_meta("boutique_id")
	at_desk=false


func release(ctx:Dictionary)->void:
	if at_desk:_leave(ctx.actor)
	super.release(ctx)
