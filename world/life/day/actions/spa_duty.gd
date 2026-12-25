extends "res://world/life/day/day_action.gd"
## Reception and the hoof room are staffed by two real residents. This is
## a day step just like a market shift. No generic customer lease, proximity
## invitation, extra inference, offscreen payout or player input is required.
const POSTS := {"aloe":"reception","lotus_blossom":"hoof_room"}
const TASKS := {"aloe":"welcome clients at the Day Spa counter","lotus_blossom":"tend the hoof baths at the Day Spa"}
const POSTS_LOCAL := {"aloe":Vector3(3.30,.36,-1.12),"lotus_blossom":Vector3(-2.16,.36,-.49)}
const ESSENCE := preload("res://world/life/essence.gd")
var venue: Node3D
var route: Array[Vector3] = []
var state := ""
var target := Vector3.INF
var near := .48
var retries := 0
var mark := Vector3.INF
var since := 0.
var leaving := false
var _welcome := 0.
var _visitor := 0
var _rest := 0.


static func assign(shop: Node3D,runner: Node,next: Dictionary,hour: float)->void:
	if not is_instance_valid(runner.get("clock")) or not is_instance_valid(runner.get("population")): return
	var people: Node=runner.population
	var now:=Time.get_ticks_msec()
	for id: String in POSTS:
		if now<next.get(id,0) or not runner.can_inject(id,true) or runner._talking(id): continue
		if people.config.assignments.get(id)!="horseville": continue
		var resident: Variant=people.live.get(id,{}).get("actor")
		if is_instance_valid(resident):
			if not resident.is_inside_tree() or resident.is_queued_for_deletion() or resident.has_meta("spa_client") or resident.has_meta("seating"): continue
			var nav: Node=resident.get_node_or_null("Navigator")
			if nav==null or not str(nav.get("reserved_by")).is_empty():continue
			var company: Node=shop.game.get("companions")
			if is_instance_valid(company) and (company.paired(id) or company.runs.has(id) or company.offers.has(id)): continue
		elif not ESSENCE.unloaded(people,id): continue
		var card:Dictionary=runner.cards.get(id,{})
		if card.is_empty():continue
		var end:=float(shop.CLOSE_HOUR)
		for i in range(int(card.index),card.steps.size()):
			var step:Dictionary=card.steps[i]
			if step.get("handler")=="spa_duty" and float(step.until)>hour:
				end=hour
				break
			if not step.get("fixed",false) or float(step.until)<=hour: continue
			# End early enough for a prior promise. Don't erase an
			# appointment or interrupt a commitment already in progress.
			end=minf(end,float(step.start)-.35)
		if end-hour<.25:continue
		var work:={"handler":"spa_duty","action":"spa_duty","target":"landmark:spa_01",
			"phrase":TASKS[id],"posture":"stand","hours":end-hour,"minutes":(end-hour)*60.}
		if runner.inject_now(id,work):
			var updated:Dictionary=runner.cards[id]
			updated.steps[updated.index].until=end
			next[id]=now+20000


func start(ctx:Dictionary)->bool:
	if not POSTS.has(ctx.id):return false
	venue=ctx.tree.get_first_node_in_group("spa_venue")
	if not is_instance_valid(venue) or not is_instance_valid(venue.get("customers")):return false
	if ctx.runner.clock.hours<venue.OPEN_HOUR-.5 or ctx.runner.clock.hours>=ctx.step.until:return false
	if not venue.marker("SPA_DOOR_OUT").origin.is_finite():return false
	claim(ctx)
	ctx.actor.set_meta("spa_job","work:spa:"+ctx.id)
	if venue.contains(ctx.actor.global_position):
		_enter_room(ctx)
	elif _near_entry(ctx):
		_enter(ctx)
	else:
		_go(ctx,"street",venue.marker("SPA_DOOR_OUT").origin,1.25)
	return true


func _near_entry(ctx:Dictionary)->bool:
	var at:Vector3=venue.to_local(ctx.actor.global_position)
	return absf(at.x)<1.55 and at.z>=1.5 and at.z<10.85 and at.y>venue.STREET_Y-.6


func _enter(ctx:Dictionary)->void:
	if not venue.business_open:
		ctx.nav.stay()
		state="opening"
		ctx.nav.face_point=venue.marker("SPA_DOOR_IN").origin
		return
	_go(ctx,"door",venue.marker("SPA_DOOR_IN").origin,.67)


func _enter_room(ctx:Dictionary)->void:
	var p:Vector3=venue.to_local(ctx.actor.global_position)
	route.clear()
	if ctx.id=="aloe":
		if p.x<1.98 or p.z< -1.56 or p.z>-.68:
			if p.z< -1.56 and p.x>1.78: route.append(Vector3(1.18,.36,-2.21))
			route.append(Vector3(1.26,.36,-1.17))
	else:
		if p.x> -1.39 and p.z<.33:route.append(Vector3(-.46,.36,.83))
		if p.x> -1.39:route.append(Vector3(-1.87,.36,.51))
	route.append(POSTS_LOCAL[ctx.id])
	_next(ctx)


func _next(ctx:Dictionary)->void:
	var p:Vector3=route.pop_front()
	_go(ctx,"post" if route.is_empty() else "aisle",venue.to_global(p),.48 if route.is_empty() else .57)


func _go(ctx:Dictionary,phase:String,point:Vector3,radius:float)->void:
	state=phase
	target=point
	near=radius
	since=seconds
	mark=ctx.actor.global_position
	retries=0
	ctx.nav.face_point=Vector3.INF
	ctx.nav.command_destination(point,"trot" if mark.distance_squared_to(point)>64. else "walk")


func _offer(ctx:Dictionary)->void:
	var next_guest:Node3D
	var desk:bool=ctx.id=="aloe"
	var fallback:Vector3=venue.marker("SPA_LOBBY_WAIT_2" if desk else "SPA_BATH_2").origin
	var near_by:=30.25
	for id:String in venue.customers.clients():
		var phase:String=venue.customers.visit_phase(id)
		if desk and phase not in ["entering","lobby","to_lobby"]:continue
		if not desk and phase not in ["to_soak","soak","to_bath","bath","to_line","line"]: continue
		var guest:Node3D=ctx.population.live.get(id,{}).get("actor")
		if not is_instance_valid(guest) or not venue.contains(guest.global_position):continue
		var distance:float=guest.global_position.distance_squared_to(ctx.actor.global_position)
		if distance<near_by:
			next_guest=guest
			near_by=distance
	if next_guest==null and is_instance_valid(venue.game.get("player")):
		var player:Node3D=venue.game.player
		# A visitor at reception has not entered the treatment room.
		# From the edge of the lobby both workers used to attend her,
		# which also kept Lotus from ever checking the baths.
		var local:Vector3=venue.to_local(player.global_position)
		if (desk or local.x< -1.25) and venue.contains(player.global_position) and player.global_position.distance_squared_to(ctx.actor.global_position)<12.25:
			next_guest=player
	if next_guest==null:
		ctx.nav.face_point=fallback
		_visitor=0
		return
	ctx.nav.face_point=next_guest.global_position
	if _visitor==next_guest.get_instance_id() or seconds<_welcome:return
	_visitor=next_guest.get_instance_id()
	_welcome=seconds+9.
	venue.staff[ctx.id].welcomes+=1
	# Do not take a dialogue gaze, mouth or movement away from the speaker.
	var expression:Variant=ctx.actor.get("expressions")
	if is_instance_valid(expression) and expression.has_method("touch"):expression.touch("spa",.65,.55)
	if desk and ctx.actor.has_method("gesture"):ctx.actor.gesture("hoofraise:left")


func _post(ctx:Dictionary)->void:
	state="working"
	ctx.nav.stay()
	ctx.actor.request_posture("stand")
	if not venue.staff.has(ctx.id) or venue.staff[ctx.id].actor.get_ref()!=ctx.actor:
		venue.staff[ctx.id]={"actor":weakref(ctx.actor),"post":POSTS[ctx.id],"welcomes":0,"rounds":0}
	_rest=seconds+12.
	_offer(ctx)


func _close(ctx:Dictionary)->void:
	leaving=true
	ctx.actor.set_meta("spa_departure",true)
	_sign_out(ctx)
	route.clear()
	if is_instance_valid(venue.departing) and is_instance_valid(venue.departing.get_ref()) and venue.departing.get_ref()!=ctx.actor:
		state="queue"
		ctx.nav.stay()
		return
	venue.departing=weakref(ctx.actor)
	if not is_instance_valid(venue.door.holder):
		venue.door._wake()
		venue.door.target=venue.door.open_limit()
		venue.door._close_delay=12.
	var p:Vector3=venue.to_local(ctx.actor.global_position)
	if p.x>1.86 and p.z<-.65:route.append(Vector3(1.28,.36,-1.15))
	if p.x< -1.28 and p.z<.38:route.append(Vector3(-1.96,.36,.47))
	route.append(venue.to_local(venue.marker("SPA_DOOR_IN").origin))
	_next(ctx)


func tick(ctx:Dictionary,delta:float)->String:
	if not is_instance_valid(venue) or not venue.is_inside_tree():return "failed"
	if ctx.population.live.get(ctx.id,{}).get("actor")!=ctx.actor:return "failed"
	seconds+=delta
	var hour:=float(ctx.runner.clock.hours)
	if not leaving and (hour>=float(ctx.step.until) or ctx.runner.clock.day!=ctx.day or hour<venue.OPEN_HOUR-.5):
		if not venue.contains(ctx.actor.global_position):return "done"
		_close(ctx)
	if leaving and state=="queue":
		if not is_instance_valid(venue.departing) or not is_instance_valid(venue.departing.get_ref()):_close(ctx)
		return "running"
	if leaving and venue.contains(ctx.actor.global_position):
		venue.offer_passage(ctx.actor)
	if state=="opening":
		if venue.business_open:_enter(ctx)
		return "running"
	if state=="working":
		if not venue.contains(ctx.actor.global_position):return "failed"
		if ctx.actor.global_position.distance_squared_to(venue.to_global(POSTS_LOCAL[ctx.id]))>1.3:
			_enter_room(ctx)
			return "running"
		_offer(ctx)
		if ctx.id=="lotus_blossom" and seconds>_rest and venue.customers.clients().is_empty() and _visitor==0:
			# Check the trays only during a lull, always leaving the player
			# filing positions, massage line and customers' stools free.
			_go(ctx,"check",venue.to_global(Vector3(-4.21,.36,-.73)),.52)
		return "running"
	if state=="checking":
		if seconds>=_rest or not venue.customers.clients().is_empty():_enter_room(ctx)
		return "running"
	if state=="check" and not venue.customers.clients().is_empty():
		_enter_room(ctx)
		return "running"
	var position:Vector3=ctx.actor.global_position
	if position.distance_squared_to(target)<near*near:
		if leaving:
			if not route.is_empty():_next(ctx)
			elif state=="outside":return "done"
			elif state=="landing":
				venue.door.release_passage(ctx.actor)
				_go(ctx,"outside",venue.marker("SPA_DOOR_OUT").origin,1.35)
			elif venue.door.request_passage(ctx.actor):
				_go(ctx,"landing",venue.to_global(Vector3(-.14,.36,4.39)),.65)
			elif seconds-since>26.:return "failed"
		elif state=="street":_enter(ctx)
		elif state=="door":_enter_room(ctx)
		elif state=="check":
			ctx.nav.stay()
			state="checking"
			_rest=seconds+3.5
			ctx.nav.face_point=venue.marker("SPA_BATH_2").origin
			venue.staff[ctx.id].rounds+=1
		elif route.is_empty():_post(ctx)
		else:_next(ctx)
		return "running"
	if position.distance_squared_to(mark)>.3:
		mark=position
		since=seconds
		retries=0
	if ctx.nav.has_method("route_pending") and ctx.nav.route_pending() and seconds-since<35.:return "running"
	if seconds-since>8. or (not ctx.nav._has_target and seconds-since>2.):
		retries+=1
		if retries>3:return "failed"
		since=seconds
		ctx.nav.command_destination(target,"walk",true)
	return "running"


func _sign_out(ctx:Dictionary)->void:
	if is_instance_valid(venue) and venue.staff.has(ctx.id):
		var other:Variant=venue.staff[ctx.id].actor.get_ref()
		if other==null or other==ctx.get("actor"):venue.staff.erase(ctx.id)
	var actor:Variant=ctx.get("actor")
	if is_instance_valid(actor) and actor.get_meta("spa_job","")=="work:spa:"+ctx.id: actor.remove_meta("spa_job")


func release(ctx:Dictionary)->void:
	if is_instance_valid(venue):
		if is_instance_valid(venue.departing) and venue.departing.get_ref()==ctx.get("actor"):venue.departing=null
		if leaving and is_instance_valid(venue.door) and is_instance_valid(ctx.get("actor")):venue.door.release_passage(ctx.actor)
	if is_instance_valid(ctx.get("actor")) and ctx.actor.has_meta("spa_departure"):ctx.actor.remove_meta("spa_departure")
	_sign_out(ctx)
	super.release(ctx)
