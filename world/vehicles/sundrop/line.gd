extends Node3D
## Airline service on the existing Sky Harbour hull and passenger seats.
## The transport clock calls tick. The shared rider owns the player's
## local footing and seated exit, including a room-scale tracking offset.
const COURSE:=preload("res://world/vehicles/sundrop/course.gd")
const PIER:=preload("res://world/vehicles/sundrop/pier.gd")
const BELL:=preload("res://world/vehicles/sundrop/signal_post.gd")
const RIDER:=preload("res://world/vehicles/platform_rider.gd")
const CONTACT:=preload("res://world/vehicles/platform_contact.gd")
const TICKET:=preload("res://world/express/seat_ticket.gd")
const KIT:=preload("res://world/express/workshop.gd")
const BOARD:=preload("res://world/express/departures.gd")
const WAIT:=preload("res://world/shutdown_waits.gd")
const COVER:=preload("res://world/ui/sleep_cover.gd")
var line:Node
var rider:=RIDER.new()
var ship:Node3D
var meadow:Node3D
var docks:Array[Node3D]=[]
var berths:Array[Transform3D]=[]
var gates:Array[PIER.Rail]=[]
var rail:PIER.Rail
var bells:Array[BELL]=[]
var course:COURSE
var dock:=1
var running:=false
var time:=.0
var speed:=.0
var ticket:TICKET
var curtain:Node
var _prior_lock:=false
var _locked:=false
var _sign_at:=-1
var _announced:=.0
var _signal_in:=.0
var _step_in:=.0
const CLEAR_X:=5.49
const SAFE_X:=5.30
var _deck:RefCounted
var _fabric:StaticBody3D
var _loose:Array[RigidBody3D]=[]
var _item_tick:=.0
var _local:={}
var _query:PhysicsShapeQueryParameters3D
var _generation:=0
var _resume:=Vector3.INF
var _saved_chair:Node3D


func setup(transport:Node,town:Node3D)->bool:
	if not is_instance_valid(town) or not is_instance_valid(town.get("places")):return false
	var places:Node3D=town.places
	if not places.structures.has("airliner") or not places.structures.has("airship"):return false
	_deck=places.structures.airliner
	ship=_deck.node
	if not is_instance_valid(ship) or not ship.has_node("Fabric") or not ship.has_node("NavigationAnchor"):return false
	line=transport
	name="SundropService"
	rider.setup(line.rider.body,line.rider.camera,line.tracked)
	berths=[Transform3D(Basis.IDENTITY,COURSE.meadow()),ship.global_transform]
	course=COURSE.new(berths[1],berths[0])
	# At the valley the parent is still on the mountain. Keep the carrier
	# in the world frame so altitude and berth precision do not depend on
	# subtracting the capital transform thousands of times.
	ship.top_level=true
	# The pier belongs to static Cantertown (interpolation off). Sundrop
	# moves every physics tick with its passenger. Draw them at the same
	# fraction of the tick. Tracked VR moves both on the render clock.
	ship.physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF if line.tracked else Node.PHYSICS_INTERPOLATION_MODE_ON
	ship.global_transform=berths[1]
	ship.reset_physics_interpolation()
	_fabric=ship.get_node("Fabric")
	# The city map, meeting place and VR teleport always mean the fixed
	# approach. The walking public cannot arrive in space behind the ship.
	var at:Node3D=ship.get_node("NavigationAnchor")
	at.top_level=true
	at.global_transform=berths[1]*Transform3D(Basis.IDENTITY,Vector3(9.464,-.127,.0))
	meadow=Node3D.new()
	meadow.name="MeadowLanding"
	add_child(meadow)
	meadow.global_transform=berths[0]
	PIER.build(meadow)
	var high:=Node3D.new()
	high.name="SkyHarbour"
	add_child(high)
	high.global_transform=berths[1]
	docks=[meadow,high]
	for i in 2:
		var y:=.019 if i==0 else -.026
		gates.append(PIER.gate(docks[i],Vector3(6.644,y,.0)))
		var bell:=BELL.new()
		bell.install(self,docks[i],i,Vector3(12.18,.021,-1.733) if i==0 else Vector3(10.308,-.234,-1.522))
		bells.append(bell)
	rail=PIER.gate(ship,Vector3(5.956,.029,.0))
	var bell:=BELL.new()
	bell.install(self,ship,-1,Vector3(3.632,.03,-1.907))
	bells.append(bell)
	add_to_group("public_transport")
	_refresh()
	return true


func available()->bool:
	return is_instance_valid(ship) and is_instance_valid(line) and line.booted and not line.halted and not line.cut and not _locked and not line.game.player_sleeping and is_instance_valid(rider.body) and rider.body.get("controls_locked")!=true


func _city(port:int)->String:
	return KIT.station(port==1)


func _refresh()->void:
	if not is_instance_valid(ship):return
	for i in 2:
		gates[i].block(running or i!=dock)
		if not running:bells[i].set_line("Now boarding" if i==dock else "Ring to call")
	rail.block(running)
	if running:
		bells[dock].set_line("En route")
		_signals()
	else:
		bells[2].set_line("To "+_city(1-dock))
	_sign_at=floori(time)


# Only the receiving post and the bell aboard can finish this flight.
# Local movement, a hand-off or switching to flight can revoke that offer
# even while the printed second is unchanged.
func _signals()->void:
	_signal_in=.14
	var end:=1-dock
	var enabled:=available()
	var shore:=enabled and _in_reach(bells[end]) and _can_wait(end)
	var deck:=enabled and _in_reach(bells[2]) and _aboard() and _clear()
	var eta:=_remaining()
	bells[end].set_line("Due "+eta+" · Skip" if shore else "Due in "+eta,shore)
	bells[2].set_line("Arrive · "+eta if deck else eta+" · "+_city(end),deck)


func _in_reach(bell:Node3D)->bool:
	return rider.feet().distance_squared_to(bell.global_position)<=10.24


func _remaining()->String:
	return BOARD.clock_text(ceili(COURSE.DURATION-time))


func transport_markers()->Array[Dictionary]:
	var pins:Array[Dictionary]=[]
	if not is_instance_valid(ship):return pins
	var status:="Moored at "+("Sky Harbour" if dock==1 else "Meadow Landing")
	if running:status="To "+_city(1-dock)+" · "+_remaining()
	pins.append({"id":"sundrop","name":"Sundrop","at":ship.global_position,"tracking":status})
	return pins


func prompt(port:int)->String:
	if port<0:
		if not _aboard():return ""
		if _step_in>.0:return "Boarding"
		if not _clear():return "Deck occupied"
		if not running and line.tracked and absf(ship.to_local(rider.feet()).x)>CLEAR_X:return "Step inside the rail"
		return "Skip to "+_city(1-dock)+" · "+_remaining() if running else "Sail to "+_city(1-dock)
	if running:
		if port==dock:return "Sundrop in flight to "+_city(1-dock)
		return "Skip wait · "+_remaining() if _can_wait(port) else "Due in "+_remaining()
	if port!=dock:return "Call Sundrop from "+_city(dock)
	return "Boarding · Ring for directions"


func ring(port:int,source:Node3D)->bool:
	if not available() or port< -1 or port>1 or not is_instance_valid(source):return false
	if source!=bells[2 if port<0 else port]:return false
	if source.global_position.distance_to(rider.feet())>3.2:return false
	if port<0:
		if running:return _request_skip(COURSE.DURATION)
		if _step_in>.0:return false
		if depart():return true
		# The bell is within reach from the boarding strip. Take a short
		# physical step clear of the closing gate before capturing the rider.
		# A tracked visitor always chooses their own footing.
		if line.tracked or rider.current_seat() or not _aboard() or not _clear():return false
		var foot:=ship.to_local(rider.feet())
		if foot.x<=CLEAR_X or absf(foot.z)>3.6:return false
		_step_in=.5
		bells[2].set_line("Boarding")
		return true
	if port==dock:
		if running:return false
		_announced=5.8
		bells[port].set_line("Ring the deck bell")
		if not line.silenced:line.effect(0,"call")
		return true
	if running:return _request_skip(COURSE.DURATION,port)
	return summon(port)


func _board_step(dt:float)->void:
	var at:=ship.to_local(rider.feet())
	if available() and not running and not rider.current_seat() and _in_reach(bells[2]) and _aboard() and _clear():
		var travel:=clampf(at.x-SAFE_X,.0,3.1*dt)
		var blocked:=false
		if travel>.0:
			var hit:=rider.body.move_and_collide(-ship.global_basis.x.normalized()*travel)
			blocked=hit!=null
		if ship.to_local(rider.feet()).x<=CLEAR_X:
			_step_in=.0
			if depart():return
		elif not blocked and _step_in>dt:
			_step_in-=dt
			return
	_step_in=.0
	_announced=2.
	bells[2].set_line("Step inside the rail")


func _aboard()->bool:
	if not is_instance_valid(ship) or not is_instance_valid(rider.body):return false
	var feet:=rider.feet()
	if not feet.is_finite():return false
	var seat:=rider.current_seat()
	if seat!=null:
		return ship.is_ancestor_of(seat) and seat.global_position.distance_squared_to(feet)<2.25 and not RIDER.airborne(rider.body)
	var local:=ship.to_local(rider.deck_point(ship,feet))
	if absf(local.x)>6.15 or absf(local.z)>19.1 or local.y<-.15 or local.y>.65:return false
	return CONTACT.supported(ship,rider.body,feet,.25,1,rider)


func _clear()->bool:
	# A deck ticket doesn't cover strangers. Refuse an unattended departure
	# with a visitor on the threshold, on the deck or in a booked seat.
	for chair:Node3D in _deck.chairs:
		for rest:Node in chair.get_children():
			if rest.has_meta("occupant") and is_instance_valid(rest.get_meta("occupant")) and rest.get_meta("occupant")!=rider.body:return false
	for nav:Node in get_tree().get_nodes_in_group("pony_navigators"):
		var pony:=nav.get("pony") as Node3D
		if not is_instance_valid(pony) or pony==rider.body or pony.get_world_3d()!=ship.get_world_3d():continue
		if pony.global_position.distance_squared_to(ship.global_position)>32.*32.:continue
		var p:=ship.to_local(pony.global_position)
		if p.y>=-.35 and p.y<3. and absf(p.x)<6.72 and absf(p.z)<20.:return false
	return true


func depart()->bool:
	if not available() or running or not _aboard() or not _clear():return false
	var local:=ship.to_local(rider.feet())
	if absf(local.x)>CLEAR_X or absf(local.z)>16.:return false
	if not rider.capture(ship,rider.feet(),rider.current_seat()):return false
	_leave()
	return true


func summon(port:int)->bool:
	if not available() or running or port<0 or port>1 or port==dock or _aboard():return false
	var eye:=rider.feet()
	if not eye.is_finite() or eye.distance_squared_to(bells[port].global_position)>10.24 or not _clear():return false
	_leave()
	return true


func _leave()->void:
	_step_in=.0
	time=.0
	speed=.0
	_announced=.0
	running=true
	_generation+=1
	_refresh()
	if not line.silenced:line.effect(0,"call")
	_item_tick=.0


func _tickets(dt:float)->void:
	var chair:=rider.current_seat()
	if not is_instance_valid(chair) or not ship.is_ancestor_of(chair):chair=null
	if is_instance_valid(ticket) and ticket.get_parent()!=chair:
		ticket.release()
		ticket=null
	if not chair:return
	if not is_instance_valid(ticket):
		ticket=TICKET.new()
		ticket.fit(self,chair,-1,-1)
	ticket.step(dt)
	if running:
		var final:=COURSE.next(time,dock)>=COURSE.DURATION
		ticket.display("Sundrop · "+_city(1-dock),_remaining(),"Last view" if final else "Next view","Arrive",speed)
	else:ticket.display("Sundrop · "+_city(1-dock),"Boarding","Depart","Express",.0)


func car_prompt(_which:int,_coach:int,key:String)->String:
	if not available() or not is_instance_valid(ticket) or rider.current_seat()!=ticket.get_parent():return ""
	match key:
		"Next":return "Next view" if running else "Depart for "+_city(1-dock)
		"Arrive":return "Skip to "+_city(1-dock)
	return ""


func car_action(which:int,coach:int,key:String,_point:Vector3)->bool:
	if car_prompt(which,coach,key).is_empty():return false
	if not running:
		if not depart():return false
		if key=="Next":return true
	return _request_skip(COURSE.next(time,dock) if key=="Next" else COURSE.DURATION)


func _can_wait(port:int)->bool:
	if port<0 or port>1 or port==dock or not running or is_instance_valid(rider.mount) or _aboard():return false
	if rider.current_seat() or RIDER.airborne(rider.body) or RIDER.owner_of(rider.body)!=null:return false
	if rider.feet().distance_squared_to(bells[port].global_position)>10.24:return false
	# Someone might have boarded after the signal, or the caller might
	# have left during the fade. Never pull a distant passenger forward.
	return _clear()


func _request_skip(to:float,port:=-1)->bool:
	if not available() or not running or to<=time:return false
	if port<0 and (not _aboard() or not _clear()):return false
	if port>=0 and not _can_wait(port):return false
	if not line.silenced:line.effect(0,"skip",bells[2 if port<0 else port].target)
	_skip_cover(to,_generation,port)
	return true


func _skip_cover(to:float,generation:int,port:int)->void:
	_locked=true
	_signals()
	_prior_lock=rider.body.get("controls_locked")==true
	rider.body.controls_locked=true
	curtain=COVER.new()
	add_child(curtain)
	curtain.setup(line.game)
	await curtain._fade(1.,.29)
	if not _same(generation):
		_unlock()
		return
	var delta:=to-time
	var advanced:=false
	if port<0:advanced=_advance_to(to)
	elif _can_wait(port):
		_move(to,true)
		advanced=true
	if advanced:
		# Only actual travel time belongs to the clock. A cancelled or
		# rejected shortcut never advances hunger or the day.
		line.travel._elapsed_time(delta)
		if not await WAIT.physics_frame(self):
			_unlock()
			return
		var loader:=get_node_or_null("/root/ZoneManager")
		var until:=Time.get_ticks_msec()+5000
		while is_instance_valid(loader) and loader.is_busy() and _same(generation) and Time.get_ticks_msec()<until:
			if not await WAIT.frame(self):break
	if _same(generation):await curtain._fade(.0,.42)
	_unlock()


func _same(generation:int)->bool:
	return generation==_generation and is_instance_valid(curtain) and is_instance_valid(rider.body) and curtain.same_world() and is_inside_tree() and not is_queued_for_deletion()


func _unlock()->void:
	if _locked and is_instance_valid(rider.body):rider.body.controls_locked=_prior_lock
	if is_instance_valid(curtain):curtain.finish()
	curtain=null
	_locked=false
	_signal_in=.0


func shorten(fraction:float)->bool:
	return _advance_to(fraction*COURSE.DURATION)


func _advance_to(goal:float)->bool:
	if not running or not is_finite(goal) or goal>COURSE.DURATION or goal<=time or not _aboard():return false
	if not _clear() or not rider.capture(ship,rider.feet(),rider.current_seat()):return false
	_move(goal,true)
	return true


func _resting_items()->Array[RigidBody3D]:
	var result:Array[RigidBody3D]=[]
	if _item_tick<=.0:
		_item_tick=.38
		_loose.clear()
		var live:={}
		if not _query:
			_query=PhysicsShapeQueryParameters3D.new()
			var box:=BoxShape3D.new()
			box.size=Vector3(13.,2.2,38.)
			_query.shape=box
			_query.collision_mask=1<<17
		_query.transform=ship.global_transform.translated(Vector3.UP*.686)
		for hit:Dictionary in ship.get_world_3d().direct_space_state.intersect_shape(_query,48):
			var item:=hit.collider as RigidBody3D
			if not is_instance_valid(item) or live.has(item.get_rid()):continue
			live[item.get_rid()]=true
			_loose.append(item)
		for rid:RID in _local.keys():
			if not live.has(rid):_local.erase(rid)
	if not _loose.is_empty():
		var held:Variant=line.game.inventory.get("held") if is_instance_valid(line.game.inventory) else null
		for item:RigidBody3D in _loose:
			if not is_instance_valid(item) or not item.is_inside_tree() or item.is_queued_for_deletion():continue
			if held is Dictionary and held.values().has(item):continue
			if CONTACT.supported(ship,item,item.global_position,.49):result.append(item)
	return result


func _move(goal:float,cut:bool)->void:
	var before:=ship.global_transform
	var then:=time
	time=minf(goal,COURSE.DURATION)
	var after:=course.pose(time,dock)
	var cargo:=_resting_items()
	speed=.0 if cut or time<=then else before.origin.distance_to(after.origin)/(time-then)
	ship.global_transform=after
	_fabric.force_update_transform()
	if rider.mount==ship:rider.carry(cut)
	for item:RigidBody3D in cargo:CONTACT.transfer_prop(item,before,after,_local)
	if cut:
		ship.reset_physics_interpolation()
		if is_instance_valid(line.district):line.district.places.last=Vector3.INF
	if time>=COURSE.DURATION:
		dock=1-dock
		running=false
		time=.0
		speed=.0
		rider.let_go()
		_loose.clear()
		_local.clear()
		_deck.seating(after.origin.distance_squared_to(rider.feet())<7618.)
		if is_instance_valid(line.district):line.district.places.last=Vector3.INF
		_refresh()
	elif _sign_at!=floori(time):_refresh()


func tick(dt:float,eye:Vector3)->void:
	if _locked or not is_instance_valid(ship) or not is_instance_valid(rider.body):return
	if not is_finite(dt) or dt<.0:return
	if _step_in>.0 and dt>.0:_board_step(minf(dt,.05))
	if running:
		_signal_in-=dt
		if _signal_in<=.0:_signals()
	if _announced>.0:
		_announced-=dt
		if _announced<=.0:_refresh()
	if _resume.is_finite():_settle()
	if is_instance_valid(ticket) or eye.distance_squared_to(ship.global_position)<1024.:_tickets(dt)
	if not running or dt<=.0:return
	if _aboard():
		if not rider.capture(ship,rider.feet(),rider.current_seat()):rider.let_go()
	elif is_instance_valid(rider.mount):rider.let_go()
	_item_tick-=dt
	_move(time+minf(dt,.237),false)


func _seats()->Array[Node3D]:
	var all:Array[Node3D]=[]
	for chair:Node3D in _deck.chairs:
		for seat:Node in chair.get_children():
			if seat.is_in_group("player_seats"):all.append(seat)
	return all


func save(data:Dictionary,doc:Dictionary)->void:
	if not is_instance_valid(ship):return
	var row:={"dock":dock,"flying":running,"time":time,"version":1}
	data.sundrop=row
	if data.has("passenger") or not _aboard():return
	var at:=ship.to_local(rider.feet())
	row.local=[at.x,at.y,at.z]
	row.seat=_seats().find(rider.current_seat())
	var safe:Vector3=berths[dock]*(Vector3(9.46,-.104,.0) if dock==1 else Vector3(12.,.091,.0))
	doc.position=[safe.x,safe.y,safe.z]


static func _number(value:Variant)->bool:
	return typeof(value) in [TYPE_INT,TYPE_FLOAT] and is_finite(float(value))


func reset()->void:
	_generation+=1
	_unlock()
	_resume=Vector3.INF
	_saved_chair=null
	rider.let_go()
	if is_instance_valid(ticket):ticket.release()
	ticket=null
	_loose.clear()
	_local.clear()
	time=.0
	speed=.0
	running=false
	dock=1
	_step_in=.0
	_announced=.0
	if not is_instance_valid(ship):return
	ship.global_transform=berths[1]
	ship.reset_physics_interpolation()
	_refresh()


func restore(data:Dictionary,fallback:Vector3,allow_rider:bool)->Vector3:
	reset()
	var row:Variant=data.get("sundrop")
	if not row is Dictionary or not _number(row.get("version")) or row.version!=1 or not row.get("flying") is bool:return fallback
	if not _number(row.get("dock")) or (row.dock!=0 and row.dock!=1) or not _number(row.get("time")):return fallback
	if row.time<.0 or row.time>=COURSE.DURATION or (not row.flying and row.time!=.0):return fallback
	time=float(row.time)
	dock=int(row.dock)
	running=row.flying
	ship.global_transform=course.pose(time,dock)
	_fabric.force_update_transform()
	ship.reset_physics_interpolation()
	_refresh()
	# Only the recorded route can position the hull. Never return a raw
	# point from the save, inherit a hold or occupy a new passenger's seat.
	if not allow_rider or not row.has("local") or not row.local is Array or row.local.size()!=3:return fallback
	for n:Variant in row.local:
		if not _number(n):return fallback
	var p:=Vector3(row.local[0],row.local[1],row.local[2])
	if not p.is_finite() or absf(p.x)>6.21 or absf(p.z)>19.2 or p.y<-.2 or p.y>.94:return fallback
	var slot:Variant=row.get("seat",-1)
	if not _number(slot) or floorf(slot)!=slot or slot< -1:return fallback
	_deck.seating(true)
	var seats:=_seats()
	if slot>=seats.size():return fallback
	if slot>=0 and slot<seats.size():
		var chair:Node3D=seats[int(slot)]
		if chair.free_for() and ship.to_local(chair.global_position).distance_to(p)<1.11:_saved_chair=chair
	# Only the two unobstructed side aisles. The inboard half contains
	# the cabin, the ends carry statues, benches and the bow rail.
	var x:=clampf(absf(p.x),4.704,5.102)*(-1. if p.x<0. else 1.)
	_resume=ship.to_global(Vector3(x,.073,clampf(p.z,-7.299,7.299)))
	return _resume


func _settle()->void:
	if rider.feet().distance_to(_resume)<.71:
		if is_instance_valid(_saved_chair) and _saved_chair.free_for() and rider.body.has_method("sit_on"):
			rider.body.sit_on(_saved_chair)
		if running and _aboard():rider.capture(ship,rider.feet(),rider.current_seat())
	_resume=Vector3.INF
	_saved_chair=null


func _exit_tree()->void:
	_generation+=1
	_unlock()
	rider.let_go()
