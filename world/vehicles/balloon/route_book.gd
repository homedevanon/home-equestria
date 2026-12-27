extends Node3D
## Passenger chart for an already accepted ride. This is a steering
## policy inside PonyPilot. It never assigns a pilot or controls a day.
const CHART:=preload("res://world/vehicles/balloon/cruise_chart.gd")
const TICKET:=preload("res://world/express/seat_ticket.gd")
const COVER:=preload("res://world/ui/sleep_cover.gd")
const WAIT:=preload("res://world/shutdown_waits.gd")
var crew:Node
var ship:CharacterBody3D
var ticket:TICKET
var route:="town"
var points:=PackedVector3Array()
var waypoint:=0
var backwards:=false
var waiting:=.0
var reached:=false
var busy:=false
var confirmed:=false
var _aboard_for:=.0
var _cover:Node
var _rider:CharacterBody3D
var _before:=false
var _refresh:=.0
var _best:=INF
var _stuck:=.0
var _serial:=0
var _home:=Vector3.INF
## At the harbour: "hover" over the pad, "down" onto it, "moored", "casting" off. Empty in the air.
var dock:=""
var _place:Dictionary={}
var _dock_for:=.0
var _asked:=false
var _warned:=false
var _moored_for:=.0
## Real seconds she hovers over the pad for the city to load.
const PATIENCE:=45.
## The same for somepony to step off the pad.
const PAD_WAIT:=120.
## Game hours she stays at the harbour at the most.
const LAYOVER:=3.
## Real seconds Anon gets to climb in when she has to leave.
const LAST_CALL:=45.


func prepare(pilot:Node,selection:String)->bool:
	crew=pilot
	ship=crew.ship
	if not selection in CHART.keys(ship):return false
	name="FlightChart"
	ship.add_child(self)
	position=Vector3(.458,1.082,-.939)
	rotation.y=-PI*.5
	scale=Vector3.ONE*1.58
	_home=ship.home.origin
	return _choose(selection)


func _choose(key:String)->bool:
	if key not in CHART.keys(ship):return false
	if key!="town":
		if not fits(key):return false
		_place=CHART.harbour(ship) if key==CHART.HARBOUR else {}
		var stops:=CHART.landing_path(_home,_place) if key==CHART.HARBOUR else CHART.path(key,_home)
		if stops.size()<3:return false
		points=stops
	else:points.clear()
	route=key
	waypoint=0
	return true


func fits(key:String)->bool:
	var clock:=get_node_or_null("/root/TimeOfDay")
	if clock==null or not is_instance_valid(crew):return false
	var hour:=maxf(60.,float(clock.day_length_minutes)*60./24.)
	return crew._card_hours()+CHART.budget(key)/hour<crew.turn_home_at


func flying()->bool:
	return route!="town" and is_instance_valid(crew) and crew.state in ["climb","cruise","return"]


func _here()->bool:
	return is_instance_valid(ship) and is_instance_valid(crew) and is_instance_valid(crew.actor) and not crew.lost and crew.ride and crew._player_aboard() and crew.actor==ship.pilot and crew._pilot_ok()


func status()->String:
	if route=="town" or not is_instance_valid(crew):return ""
	if route==CHART.HARBOUR:return _harbour_status()
	var label:String=CHART.label(route)
	match crew.state:
		"boarding","preflight":return "At the balloon helm for a flight over "+label+" and back to the valley. Wait for Anon to climb in."
		"climb","cruise":
			if reached:return "You are holding the balloon over "+label+" with Anon. It is a return flight, with no landing here."
			return "You are flying the balloon toward "+label+" for a look from the air. You will land at the original pad."
		"return","descend":return "You have turned the balloon for its home pad in the valley."
	return ""


func _harbour_status()->String:
	var stay:="You stay at the helm."
	if is_instance_valid(crew.actor) and int(crew.actor.get("floor_mask"))&(1<<18)==0:
		stay="Clouds do not hold you, so you stay in the basket the whole time and never step out up there."
	match crew.state:
		"boarding","preflight":return "At the balloon helm for a flight to the harbour of Cloudsdale and later back to the valley. Wait for Anon to climb in. "+stay
		"climb","cruise":
			if dock=="moored":return "The balloon is moored at the harbour of Cloudsdale, about 850 metres up. You wait at the helm to fly Anon home. "+stay
			if dock!="":return "You are bringing the balloon down onto the harbour of Cloudsdale. "+stay
			return "You are flying the balloon to the harbour of Cloudsdale. You land there and wait for Anon. "+stay
		"return","descend":return "You have turned the balloon for its home pad in the valley."
	return ""


func _update_pass(dt:float)->void:
	if not _here() or not crew.state in ["preflight","climb","cruise","return"]:
		if is_instance_valid(ticket):ticket.release()
		ticket=null
		return
	if not is_instance_valid(ticket):
		ticket=TICKET.new()
		ticket.fit(self,self,-1,-1)
		_refresh=.0
	ticket.step(dt)
	_refresh-=dt
	if _refresh>.0:return
	_refresh=.276
	var title:=CHART.label(route)
	if dock!="":
		ticket.display(title,{"hover":"Over the pad","down":"Landing","moored":"Moored","casting":"Casting off"}[dock],"Fly home","At the pad",ship.velocity.length())
	elif crew.state=="preflight":
		ticket.display(title,tr("Harbour stop") if route==CHART.HARBOUR else "Round trip","Change","Take off",.0)
	elif crew.state=="return":
		ticket.display("Homeward","Pad","Home","Skip",ship.velocity.length())
	elif reached:ticket.display(title,"Overlook","Go home","Skip home",ship.velocity.length())
	else:ticket.display(title,tr("To harbour") if route==CHART.HARBOUR else "Sightseeing","Go home","Skip",ship.velocity.length())


func before(dt:float)->bool:
	_update_pass(dt)
	if busy:return true
	if crew.state=="preflight":
		if route==CHART.HARBOUR:ship.set_down_grounded()
		# A passenger arriving late still gets time to read the itinerary.
		_aboard_for=_aboard_for+dt if _here() else .0
		if _aboard_for>.0 and not confirmed and _aboard_for<15.:return true
		if _aboard_for>.0 and route!="town" and not fits(route):
			crew.cut_short("too little daylight for the route")
			return true
	if not flying():return false
	if dock!="":
		_harbour(dt)
		return true
	if not _here() and not backwards:homeward("the ride was interrupted")
	if crew.state=="return" and not backwards:homeward(crew.cut_reason)
	if ship.gate_open or absf(ship._gate_angle)>.01:
		ship.autopilot=Vector3.ZERO
		return true
	if waiting>.0:
		ship.autopilot=Vector3.ZERO
		waiting-=dt
		if waiting<=.0:homeward("")
		return true
	_steer(dt)
	return true


func homeward(reason:String)->void:
	if not is_instance_valid(crew):return
	if crew.state in ["boarding","preflight","landed","leaving","done","descend"]:return
	if not reason.is_empty() and crew.cut_reason.is_empty():crew.cut_reason=reason
	crew.state="return"
	if route=="town" or backwards:return
	waiting=.0
	backwards=true
	# Off the pad straight up first. The last chart point is the one above it.
	if dock=="":waypoint=maxi(0,waypoint-1)
	else:waypoint=points.size()-1
	dock=""
	_best=INF
	_stuck=.0
	_refresh=.0


func _lookout()->void:
	ship.autopilot=Vector3.ZERO
	ship.velocity=Vector3.ZERO
	crew.state="cruise"
	waiting=CHART.HOVER
	reached=true
	var title:=CHART.label(route)+" airspace"
	if title not in crew.visited:crew.visited.append(title)
	_refresh=.0


## The end of the chart: a look from the air, or the harbour below.
func _reach_end()->void:
	if route==CHART.HARBOUR:
		ship.autopilot=Vector3.ZERO
		crew.state="cruise"
		_moor("hover")
	else:_lookout()


func _moor(stage:String)->void:
	dock=stage
	_dock_for=.0
	_refresh=.0
	_warned=false


## The pad with the basket, the ramp and the boarding room over it.
func _pad_taken()->bool:
	var q:=PhysicsShapeQueryParameters3D.new()
	var room:=CylinderShape3D.new()
	room.radius=1.9
	room.height=2.2
	q.shape=room
	q.transform.origin=_place.pad+Vector3.UP*1.5
	q.collision_mask=2|2048
	var aboard:Array[RID]=[ship.get_rid()]
	for one:Variant in [ship.get("_player"),crew.actor]+ship.passengers.map(func(row:Dictionary)->Variant:return row.actor):
		if is_instance_valid(one) and one is CollisionObject3D:aboard.append((one as CollisionObject3D).get_rid())
	q.exclude=aboard
	return not ship.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()


func _say(words:String)->void:
	var game:Node=ship.get("game")
	var service:Variant=game.get("companions") if is_instance_valid(game) else null
	if is_instance_valid(service) and service.has_signal("hint"):service.hint.emit("",words)


## Game hours until she has to cast off to be home before her bedtime.
func layover()->float:
	var clock:=get_node_or_null("/root/TimeOfDay")
	if clock==null:return .0
	var hour:=maxf(60.,float(clock.day_length_minutes)*60./24.)
	return crew.turn_home_at-crew._card_hours()-(_duration(true)+100.)/hour


func _harbour(dt:float)->void:
	ship.autopilot=Vector3.ZERO
	_dock_for+=dt
	var city:Variant=_place.get("city")
	var known:bool=is_instance_valid(city) and not city.is_queued_for_deletion()
	# Only her hooves were taken off the helm. She comes back to it when Anon lets go.
	var held:bool=is_instance_valid(crew.actor) and crew.actor.get("_held")==true
	match dock:
		"hover":
			if crew.state=="return" or crew.lost or not known or _dock_for>(PAD_WAIT if city.settled() else PATIENCE):
				homeward("the harbour was not free to land on" if crew.cut_reason.is_empty() else crew.cut_reason)
			elif city.settled():
				var now:=CHART.harbour(ship)
				if now.is_empty() or now.pad.distance_to(_place.pad)>.6:homeward("the harbour was not free to land on")
				elif not _pad_taken() and not held:
					_place=now
					_moor("down")
		"down":
			if crew.state=="return" or crew.lost or not known or not city.settled() or _dock_for>PAD_WAIT:
				homeward("the harbour was not free to land on" if crew.cut_reason.is_empty() else crew.cut_reason)
				return
			var pad:Vector3=_place.pad
			var off:=Vector3(pad.x-ship.global_position.x,.0,pad.z-ship.global_position.z)
			var gap:=ship.global_position.y-pad.y
			if gap<.6 and not ship._support().is_empty():
				ship.velocity=Vector3.ZERO
				if not ship.can_open_gate():return
				ship._set_gate(true)
				reached=true
				var title:=CHART.label(route)
				if title not in crew.visited:crew.visited.append(title)
				_moor("moored")
				_say("Moored at the harbour. The balloon waits here for you.")
				return
			if _pad_taken():return
			var speed:float=crew.SINK_RATE if gap>4. else crew.TOUCHDOWN_RATE
			if off.length()>.5 and gap<6.:speed=.0
			ship.autopilot=(off*.5).limit_length(.8)+Vector3.DOWN*speed
		"moored":
			if held:return
			var aboard:=_here()
			var hours:=_moored_hours(dt)
			var due:bool=crew.state=="return" or layover()<=.0 or hours>LAYOVER
			if not known or not city.settled() or crew.lost or _asked or due and (aboard or _warned and _dock_for>LAST_CALL):
				_moor("casting")
			elif due and not _warned:
				_warned=true
				_dock_for=.0
				_say("The balloon leaves the harbour now. Climb in, or ring the harbour bell for another way home.")
		"casting":
			# Nobody is shut in the gateway, and nobody is left halfway up the ramp.
			if ship.gate_open:
				if held or _dock_for<30. and (crew._player_in_gateway() or not ship._boarding.is_empty()):return
				ship._set_gate(false)
			if absf(ship._gate_angle)>.01:return
			_asked=false
			crew.state="return"
			backwards=true
			waypoint=points.size()-1
			_best=INF
			_stuck=.0
			dock=""


func _moored_hours(dt:float)->float:
	_moored_for+=dt
	var clock:=get_node_or_null("/root/TimeOfDay")
	return INF if clock==null else _moored_for/maxf(60.,float(clock.day_length_minutes)*60./24.)


## At the harbour the basket is the only floor the pilot has. Picked up and set down
## anywhere up here, she is back at the helm at once. False once she really is gone.
func keep_pilot()->bool:
	if dock=="" or not is_instance_valid(crew.actor) or not crew.actor.is_inside_tree() or crew.actor.is_queued_for_deletion():return false
	var pony:Node3D=crew.actor
	if pony.get("_held")==true:return true
	pony.motion_paused=false
	pony.reset_motion(Transform3D(Basis.looking_at(ship.global_basis.z,Vector3.UP),ship.to_global(crew.PILOT_SPOT)+Vector3.UP*.02))
	pony.set_moving_support(ship)
	return true


func _steer(dt:float)->void:
	var at:=ship.global_position
	var diff:=points[waypoint]-at
	var gap:=diff.length()
	if gap<1.7:
		_best=INF
		_stuck=.0
		if backwards:
			if waypoint==0:
				ship.autopilot=Vector3.ZERO
				crew.state="descend"
				crew._clock=.0
				return
			waypoint-=1
		elif waypoint>=points.size()-1:
			_reach_end()
			return
		else:
			waypoint+=1
			crew.state="cruise"
		diff=points[waypoint]-at
	elif gap+.28<_best:
		_best=gap
		_stuck=.0
	else:
		_stuck+=dt
		if _stuck>6. and not backwards:
			homeward("the route was obstructed")
			ship.autopilot=Vector3.ZERO
			return
	ship.autopilot=CHART.approach(diff)


func car_prompt(_unit:int,_seat:int,key:String)->String:
	if not _here() or busy or not is_instance_valid(ticket) or not ticket.ready_for_touch or not key in ["Next","Arrive"]:return ""
	if ship._player.get("controls_locked")==true or ship.game.player_sleeping or not ship.hands.held.is_empty():return ""
	if crew.state=="preflight":
		if confirmed:return ""
		if key=="Next":return "Change balloon route"
		return tr("Take off for the harbour") if route==CHART.HARBOUR else "Start round trip"
	if not crew.state in ["climb","cruise","return"]:return ""
	if dock!="":return "Fly home now" if key=="Next" and dock!="casting" else ""
	if key=="Next":return "" if backwards or crew.state=="return" else "Turn for home"
	if reached or crew.state=="return" or route=="town":return "Skip to the pad approach"
	return "Skip to the harbour" if route==CHART.HARBOUR else "Skip to the lookout"


func car_action(unit:int,seat:int,key:String,_where:Vector3)->bool:
	if car_prompt(unit,seat,key).is_empty():return false
	if crew.state=="preflight":
		if key=="Next":
			var charts:=CHART.keys(ship)
			var current:=charts.find(route)
			for n in range(1,charts.size()):
				if _choose(charts[(current+n)%charts.size()]):
					_refresh=.0
					_aboard_for=.0
					return true
			return false
		if not crew.fair_weather(get_tree()) or not fits(route) or crew._player_in_gateway():return false
		confirmed=true
		crew._clock=maxf(crew._clock,crew.PREFLIGHT)
		return true
	if key=="Next":
		if dock=="moored":_asked=true
		else:homeward("the passenger wanted to turn back")
		return true
	if ship.gate_open or absf(ship._gate_angle)>.01:return false
	_shorten()
	return true


func _shorten()->void:
	var home:bool=crew.state=="return" or reached or route=="town"
	var actor:Node3D=crew.actor
	_rider=ship._player
	_before=_rider.controls_locked
	_serial+=1
	var serial:=_serial
	busy=true
	ship.autopilot=Vector3.ZERO
	_rider.controls_locked=true
	_cover=COVER.new()
	add_child(_cover)
	_cover.setup(ship.game)
	await _cover._fade(1.,.31)
	if not _live(serial,actor,home):
		_unlock()
		return
	var target:=_home+Vector3.UP*6.34 if home else points[-1]
	if _clear(target) and ship._latch(_rider):
		var elapsed:=_duration(home)
		# Invalidate the old terrain cell before any landing decision.
		ship.landed=false
		ship._ground_height=NAN
		ship.global_position=target
		ship.velocity=Vector3.ZERO
		ship.autopilot=Vector3.ZERO
		ship._anchor.carry(true)
		ship._carry_hooves(true)
		ship.reset_physics_interpolation()
		crew.player_rode=true
		crew._clock=.0
		if home:
			crew.state="descend"
			backwards=true
			waiting=.0
		else:
			waypoint=points.size()-1
			_reach_end()
		var transit:Node=ship.game.get("express")
		if is_instance_valid(transit) and transit.initialized:transit.travel._elapsed_time(elapsed)
		if not await WAIT.physics_frame(self):
			_unlock()
			return
		var loader:=get_node_or_null("/root/ZoneManager")
		if loader:await loader.wait_until_idle()
	if serial==_serial and is_instance_valid(_cover) and _cover.same_world():await _cover._fade(.0,.39)
	_unlock()


func _duration(home:bool)->float:
	var here:=ship.global_position
	if route=="town":return here.distance_to(_home)/4.
	var elapsed:=.0
	if not home:
		for n in range(waypoint,points.size()):
			elapsed+=CHART.leg_seconds(here,points[n])
			here=points[n]
	else:
		for n in range(waypoint,-1,-1):
			elapsed+=CHART.leg_seconds(here,points[n])
			here=points[n]
		elapsed+=maxf(.0,(here.y-_home.y-6.34)/crew.SINK_RATE)
	return elapsed


func _clear(to:Vector3)->bool:
	if not to.is_finite():return false
	var q:=PhysicsShapeQueryParameters3D.new()
	var hull:=BoxShape3D.new()
	hull.size=Vector3(6.65,9.6,6.65)
	q.shape=hull
	q.collision_mask=ship.collision_mask
	q.exclude=[ship.get_rid(),ship.get_node("Gate").get_rid(),ship.get_node("Ramp").get_rid()]
	q.transform=Transform3D(Basis.IDENTITY,to+Vector3.UP*4.58)
	return ship.get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()


func _live(serial:int,actor:Node3D,home:bool)->bool:
	if serial!=_serial or not is_instance_valid(_cover) or not _cover.same_world() or not _here():return false
	if not is_instance_valid(actor) or actor!=crew.actor or _rider!=ship._player or ship.game.player_sleeping:return false
	if not home and (crew.state=="return" or backwards or not crew.fair_weather(get_tree())):return false
	return not ship.gate_open and crew.state in ["climb","cruise","return"] and ship.home.origin==_home


func _unlock()->void:
	if busy and is_instance_valid(_rider):_rider.controls_locked=_before
	_rider=null
	if is_instance_valid(_cover):_cover.finish()
	_cover=null
	busy=false


func end()->void:
	_serial+=1
	_unlock()
	if is_instance_valid(ticket):ticket.release()
	ticket=null
	queue_free()


func _exit_tree()->void:
	_serial+=1
	_unlock()
