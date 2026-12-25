extends "res://world/life/day/day_action.gd"
## A shared day has one event record, even when one friend is offscreen.
## The shop keeps its real guest limit. The player chair is never allocated.
const CARRY := preload("res://world/life/day/pony_snack.gd")
var town: Node
var key := ""
var target := Vector3.INF
var _phase := ""
var _room: Node3D
var _seat: Node3D
var _basket: Node3D
var _bite: Node3D
var _served := false
var _started := 0.
var _tries := 0
var _last := Vector3.INF
var _wander := false
var _claimed := false
var _attention:Node3D
var _glance_at:=0.
var _glance:=0
var _aisle: Array[Vector3] = []
var _standing_places:Array[Vector3]=[]
const STANCE:=preload("res://world/navigation/interaction_stance.gd")


func start(ctx: Dictionary) -> bool:
	town = ctx.runner.neighbourhood
	key = str(ctx.step.get("occasion",""))
	if not is_instance_valid(town) or not town.current(key,ctx.id):return false
	target = town.approach(key,ctx.id)
	if not target.is_finite() or not ctx.nav.reserved_by.is_empty():return false
	var e: Dictionary = town.occasion(key)
	_room = town.cafe if e.place==town.R.CAFE else null
	if _room!=null and not _room.request_visit(ctx.actor):return false
	if e.kind=="tea":
		var end:Vector3=town.room.to_local(target)
		var here:Vector3=town.room.to_local(ctx.actor.global_position)
		if end.x < -4. and (not _room.contains(ctx.actor.global_position) or here.x>-4.45):
			# The west place is hidden behind the solid table and player
			# chair. Go round the back of that chair on the open floor.
			if here.x>-2.4 or not _room.contains(ctx.actor.global_position):
				_aisle.append(town.room.to_global(Vector3(-1.93,.9,3.26)))
			_aisle.append(town.room.to_global(Vector3(-4.88,.9,3.39)))
	_wander = ctx.nav.wander_enabled
	claim(ctx)
	if ctx.nav.command_owner!="day:"+ctx.id:return false
	_claimed=true
	# Only this action can hand its progress back to a distant essence.
	# Nothing about a story, a vehicle, local touch or a hold changes.
	ctx.actor.set_meta("unloaded_errand",weakref(self))
	_phase="travel"
	_last=ctx.actor.global_position
	if e.kind=="delivery" and town.data().parcel.get("state")=="carried":
		_basket = CARRY.carry_basket(ctx.actor)
	_go(ctx)
	return true


func _go(ctx: Dictionary) -> void:
	var point: Vector3=target if _aisle.is_empty() else _aisle[0]
	var far: bool = ctx.actor.global_position.distance_to(point)>7.
	ctx.nav.face_point=Vector3.INF
	ctx.nav.go_to(point,ctx.nav.Gait.TROT if far else ctx.nav.Gait.WALK)


func _other_approach(ctx:Dictionary,radius:float)->bool:
	# A neighbour can occupy the exact destination. Walk the existing
	# interaction radius around them, without asking them to move.
	if not _aisle.is_empty() or _standing_places.size()>=3 or not is_instance_valid(_room):return false
	if ctx.nav.command_owner!="day:"+str(ctx.id) or ctx.nav._has_target:return false
	if ctx.nav.state!=ctx.nav.State.ARRIVED or not ctx.nav.arrival_alternative:return false
	var edge:=STANCE.open_edge(ctx.actor,ctx.nav,_room,target,radius,_standing_places)
	if not edge.is_finite():return false
	_standing_places.append(edge)
	ctx.nav.go_to(edge,ctx.nav.Gait.WALK,false)
	return true


func _take_seat(ctx: Dictionary,e: Dictionary) -> bool:
	var choices: Array = [2,1,3] if e.kind=="tea" else [7,6,5]
	var ids: Array=e.members.keys()
	ids.sort()
	var first := ids.find(ctx.id)
	for n in choices.size():
		# The table already holds a place for each guest. A delay on the
		# way to the shop shouldn't send her around the opposite chair.
		# Keep alternatives for absent or occupied places.
		var spot: Node3D=town.room.get_node_or_null("PonyFloorSeat"+str(choices[posmod(n+first,choices.size())]))
		if spot==null or not spot.free_for(ctx.actor):continue
		if not town.seating.sit(ctx.actor,4.5,spot,{"owner":"day:"+ctx.id,"front":spot.global_position,"at_table":true}): continue
		_seat=spot
		_phase="seating"
		_started=seconds
		return true
	return false


func tick(ctx: Dictionary,delta: float) -> String:
	if not is_instance_valid(town) or not town.current(key,ctx.id) or ctx.runner.clock.day!=ctx.day:return "failed"
	if ctx.population.live.get(ctx.id,{}).get("actor")!=ctx.actor:return "failed"
	var e: Dictionary = town.occasion(key)
	if e.place==town.R.CAFE and (not is_instance_valid(_room) or not _room.request_visit(ctx.actor)):return "failed"
	seconds+=delta
	var pos: Vector3=ctx.actor.global_position
	if _phase=="travel":
		if pos.distance_squared_to(_last)>.25:
			_started=seconds
			_last=pos
			_tries=0
		var meeting: bool = e.kind in ["tea","lunch"]
		var radius:=2. if _room==null else 1.7 if meeting else 1.0
		if e.kind in ["shift","prepare"]:radius=.52
		var near:=arrived(ctx,target,radius)
		if _room!=null:near = near and _room.contains(pos) and not ctx.nav.house_travel.active()
		if not _aisle.is_empty():
			near=false
			if _room.contains(pos) and not ctx.nav.house_travel.active() and arrived(ctx,_aisle[0],.46):
				_aisle.pop_front()
				_tries=0
				_started=seconds
				_go(ctx)
				return "running"
		# Once inside, a diner walks to her own reserved place, without
		# stopping at a standing marker that can be occupied. The seating
		# service still requires arrival, facing and a settled posture.
		if meeting and _aisle.is_empty() and is_instance_valid(_room) and _room.contains(pos) and not ctx.nav.house_travel.active() and arrived(ctx,target,3.5):
			if _take_seat(ctx,e):return "running"
			return "failed"
		if not near:
			if ctx.nav.has_method("route_pending") and ctx.nav.route_pending() and seconds-_started<35.:return "running"
			if seconds-_started>12. or (not ctx.nav._has_target and seconds-_started>2.):
				_tries+=1
				if _tries>3:return "failed"
				_started=seconds
				if not _other_approach(ctx,radius):_go(ctx)
			return "running"
		ctx.nav.stay()
		if e.kind in ["lunch","tea"]:
			if not _take_seat(ctx,e):return "failed"
			return "running"
		if _room!=null:
			var look:=Vector3(-.7,1.9,-.85)
			if town.room.to_local(target).z<0.:
				look=Vector3(4.12,2.12,1.3) if e.kind=="shift" else Vector3(2.33,1.95,-.55)
			ctx.nav.face_point=town.room.to_global(look)
		if e.kind=="prepare":ctx.actor.gesture("hoofraise:right")
		_phase="stay"
	if _phase=="seating":
		if not is_instance_valid(_seat) or not _seat.has_meta("occupant") or _seat.get_meta("occupant")!=ctx.actor:return "failed"
		var phase: String=town.seating.phase(ctx.actor)
		if phase=="seated" and ctx.actor.posture_status().get("settled",false):
			_phase="stay"
		elif phase.is_empty() or seconds-_started>22.:return "failed"
		else:return "running"
	if _phase=="stay":
		if is_instance_valid(_seat) and town.seating.phase(ctx.actor)!="seated":return "failed"
		if is_instance_valid(_seat):_at_table(ctx,e)
		var outcome: String=town.attend(key,ctx.id,delta,pos,ctx.actor)
		if not _served and e.kind=="lunch" and e.food.has(ctx.id) and e.members[ctx.id].elapsed>=5.:
			_served=true
			_bite=CARRY.serve(ctx.actor,e.food[ctx.id].id)
		return outcome
	return "failed"


## Leave dialogue, touch, blinking and the native head limits alone.
## A free moment can be spent looking at a friend or at the table.
## A passer-by should not turn the entire party towards them.
func _at_table(ctx:Dictionary,e:Dictionary)->void:
	var actor:Node3D=ctx.actor
	if seconds<_glance_at or not "attention_target" in actor:return
	_glance_at=seconds+2.5+.5*(absi(hash(ctx.id+str(_glance)))%6)
	if is_instance_valid(actor.attention_target) and actor.attention_target!=_attention:return
	if not is_instance_valid(_attention):
		_attention=Node3D.new()
		_attention.name="TableAttention"
		town.room.add_child(_attention)
	actor.attention_target=_attention
	var top: Vector3 = Vector3(-3.8,1.70,1.6) if e.kind=="tea" else town.lunch_top()+Vector3.UP*.07
	var options:Array[Vector3]=[town.room.to_global(top)]
	for other:String in e.members:
		if other==ctx.id or not e.members[other].present:continue
		var peer:Node3D=town.service.actor(other)
		if peer!=null and peer.has_method("listen_point"):options.append(peer.listen_point()+Vector3.UP*.055)
	if e.kind=="tea" and town.data().player_seen and is_instance_valid(town.service.player()):
		var eye:Vector3=town.service.player().global_position
		if eye.distance_to(options[0])<2.4:options.append(eye)
	_attention.global_position=options[(_glance+absi(hash(ctx.id)))%options.size()]
	_glance+=1


func release(ctx: Dictionary) -> void:
	if is_instance_valid(_basket):_basket.queue_free()
	if is_instance_valid(_bite):_bite.queue_free()
	var body: Variant=ctx.get("actor")
	if is_instance_valid(_attention):
		if is_instance_valid(body) and body.get("attention_target")==_attention:body.attention_target=null
		_attention.queue_free()
	if is_instance_valid(body):
		var ref:Variant=body.get_meta("unloaded_errand") if body.has_meta("unloaded_errand") else null
		if ref is WeakRef and ref.get_ref()==self:body.remove_meta("unloaded_errand")
		if is_instance_valid(_room):_room.release_visit(body)
		if is_instance_valid(_seat) and _seat.has_meta("occupant") and _seat.get_meta("occupant")==body:
			body.request_posture("stand")
	if _claimed and is_instance_valid(ctx.get("nav")) and ctx.nav.command_owner=="day:"+ctx.id:
		super.release(ctx)
		ctx.nav.wander_enabled=_wander
