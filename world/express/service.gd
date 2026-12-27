extends Node3D
## The two consists, stops and both external approaches share a clock.
## Car frames come first in each locomotion tick. Terrain, sky and room
## streaming keep their normal anchors, including a tracked XR camera.
const TUNNEL := preload("res://world/express/tunnel_cover.gd")
const GRADE := preload("res://world/express/easement.gd")
const DIAGRAM := preload("res://world/express/diagram.gd")
const WORK := preload("res://world/express/timetable.gd")
const TRAIN := preload("res://world/express/train.gd")
const RIDER := preload("res://world/express/rider.gd")
const WAY := preload("res://world/express/permanent_way.gd")
const STOPS := preload("res://world/express/stops.gd")
const CROSS := preload("res://world/express/crossing.gd")
const CLOUD := preload("res://world/express/plume.gd")
const BOARD := preload("res://world/express/departures.gd")
const KIT := preload("res://world/express/workshop.gd")
const VIEW := preload("res://world/player_view.gd")
const SUNDROP := preload("res://world/vehicles/sundrop/line.gd")
var airship:SUNDROP
const ACTIONS := preload("res://world/express/passage.gd")
var game:Node
var tracked:=false
var track:WAY
var works:Node3D
var rider:=RIDER.new()
var sheet:=WORK.new()
var stops:=STOPS.new()
var signals:Array[CROSS]=[]
var trains:Array[TRAIN]=[]
var steam:Array[CLOUD]=[]
var diagrams:Array[DIAGRAM]=[]
var calls:=[.0,.0]
var bells:=[.0,.0]
var silenced:=false
var travel:=ACTIONS.new()
var party:=preload("res://world/express/party.gd").new()
var visits:=preload("res://world/express/visits.gd").new()
var clock: Node
var quality: Node
var ground: Node3D
var district: Node3D
var tier:=3
var halted:=false
var scanning:=.0
var probe:=.0
var initialized:=false
var cut:=false
var booted:=false
var checkpoint:=preload("res://world/express/checkpoint.gd").new()
const TICKET:=preload("res://world/express/seat_ticket.gd")
var seat_ticket:TICKET
const HALT:=preload("res://world/express/halt.gd")
var halt:HALT
const RAIL_SOUND:=preload("res://world/express/acoustics.gd")
var sound:RAIL_SOUND

func setup(owner_game:Node,town:Node,terrain:Node3D) -> void:
	game=owner_game
	ground=terrain
	clock=get_node_or_null("/root/TimeOfDay")
	quality=get_node_or_null("/root/Quality")
	district=ground.get_node_or_null("Cantertown")
	process_physics_priority=-92
	process_priority=-92
	tracked=game.xr_active
	set_physics_process(not tracked)
	set_process(tracked)
	if tracked: physics_interpolation_mode=Node.PHYSICS_INTERPOLATION_MODE_OFF
	var body:CharacterBody3D=game.player.get_node("Body") if tracked else game.player
	var view:Camera3D=game._find_camera(game.player)
	rider.setup(body,view,tracked)
	var valley:=GRADE.valley()
	if valley=="unknown" or not is_instance_valid(view):return
	party.line=self
	visits.line=self
	travel.setup(self,game,rider)
	add_child(travel)
	track=WAY.new(self)
	works=(load(WAY.PATH+"engineering.scn") as PackedScene).instantiate()
	add_child(works)
	add_child((load(WAY.PATH+"headwalls.scn") as PackedScene).instantiate())
	stops.attach(self,town,district)
	for key in ["linden","palisade"]:signals.append(CROSS.new(works,key))
	var kits:=TRAIN.stock()
	for i in 2:
		var road:=DIAGRAM.new(valley,i==0)
		diagrams.append(road)
		var engine:=TRAIN.new()
		trains.append(engine)
		add_child(engine)
		engine.build(self,i,road,kits,{},game.inventory)
		var plume:=CLOUD.new()
		steam.append(plume)
		engine.add_child(plume)
		plume.setup(kits.links)
	sound=RAIL_SOUND.new()
	sound.setup(self)
	_bind_harbour()
	TUNNEL.install(diagrams)
	halt=HALT.new()
	halt.open(self)
	stops.panels.append(halt)
	initialized=true
	add_to_group("express_service")
	add_to_group("public_transport")
	refresh(view.global_position,true,.0)

## The distant city keeps its real hull. Only a late mount or loss of
## that hull needs new landing controls.
func _bind_harbour()->void:
	if not is_instance_valid(ground):return
	if not is_instance_valid(district) or not district.is_inside_tree():
		district=ground.get_node_or_null("Cantertown")
	stops.attach_capital(self,district)
	if not is_instance_valid(district) or not is_instance_valid(district.get("places")):return
	var places:Node3D=district.places
	var deck:Variant=places.structures.get("airliner")
	if deck==null or not is_instance_valid(deck.node) or not deck.node.is_inside_tree():return
	if not places.structures.has("airship") or not deck.node.has_node("Fabric") or not deck.node.has_node("NavigationAnchor"):return
	var route:Dictionary={}
	if is_instance_valid(airship):
		if is_instance_valid(airship.ship) and airship.ship==deck.node:return
		route={"sundrop":{"dock":airship.dock,"time":airship.time,"flying":airship.running,"version":1}}
		airship.queue_free()
	var next:=SUNDROP.new()
	add_child(next)
	if not next.setup(self,district):
		next.queue_free()
		airship=null
		return
	airship=next
	if not route.is_empty():airship.restore(route,Vector3.INF,false)


func _process(dt:float) -> void:
	if tracked:_tick(dt)

func _physics_process(dt:float) -> void:
	if not tracked:_tick(dt)

func _tick(dt:float) -> void:
	if not initialized:return
	track.collect()
	sound.collect()
	if cut or halted or game.player_sleeping or not is_instance_valid(rider.body):
		sound.suspend()
		return
	if not booted:
		if not is_instance_valid(game.saves) or not game.saves.ready_to_save or game.get_node_or_null("LoadingCover")!=null:return
		booted=true
		checkpoint.settle(self)
	var lens:=VIEW.camera(self)
	var eye:=rider.camera.global_position if not is_instance_valid(lens) else lens.global_position
	if not eye.is_finite():return
	if is_instance_valid(airship):airship.tick(dt,eye)
	var local:=rider.feet()
	var fast:=rider.train>=0
	var blocked:=false
	if fast or trains[0].close or trains[1].close:
		party.decks(dt)
		rider.hitch(trains)
		fast=rider.train>=0
		if sheet.standing!=0 or (sheet.seconds<.0 and sheet.seconds>=WORK.READY-.55):
			for train in trains:blocked=blocked or train.in_door(local)
	var peak:=maxf(trains[0].speed,trains[1].speed)/maxf(.001,sheet.pace)
	var prior:=sheet.seconds
	var stood:=sheet.standing
	var waited:=sheet.waited
	sheet.step(minf(.237,dt),peak,blocked,fast)
	if sheet.standing!=0 and stood==0:effect(halt.unit(sheet.standing>0),"arrive")
	elif stood!=0 and waited<WORK.STAY-2.2 and sheet.waited>=WORK.STAY-2.2:
		ring(halt.unit(stood>0))
		effect(halt.unit(stood>0),"closing")
	if sheet.changed or (prior<WORK.SHUT and sheet.seconds>=WORK.SHUT):
		for i in 2:
			if not sheet.changed: ring(i)
			effect(i,"arrive" if sheet.changed else "closing")
	# The bridge observer and distant track only need a coarse wake-up.
	# In visual range we always advance on the same tick as the visitor.
	scanning-=dt
	if scanning<=0. or fast or sheet.changed or trains[0].active or trains[1].active:
		scanning=.127
		refresh(eye,false,dt)
	if fast:rider.carry()
	party.tick(dt)
	visits.tick(dt)

func refresh(eye:Vector3,jump:bool,dt:float) -> void:
	if not initialized:return
	if quality:tier=clampi(int(quality.preset),0,4)
	track.focus(eye,tier)
	var desired:=sheet.door_gap()
	_seat_desk()
	var first:=sheet.swapped
	probe-=dt
	var signs:=probe<=.0 or jump or sheet.changed
	if signs:
		probe=.219
		if not is_instance_valid(airship) or not is_instance_valid(airship.ship) or not is_instance_valid(stops.high):
			_bind_harbour()
		stops.focus(eye,clock.hours if clock else 11.,sheet.seconds)
	for i in 2:
		var train:=trains[i]
		train.assign(diagrams[(i+int(first))%2])
		var gap:=sheet.halt_gap() if sheet.halted(train.road.up) else desired
		train.seek(sheet.seconds,sheet.pace,gap,eye,tier,rider.train==i,jump)
		if not train.active:
			if steam[i].visible:steam[i].clear()
			sound.far(train)
			continue
		if train.close:
			bells[i]=move_toward(bells[i],.0,dt*1.64)
			calls[i]=move_toward(calls[i],.0,dt*.826)
			_update_cab(i,signs)
		if jump:steam[i].clear()
		if dt>0.:_steam(i,dt)
		sound.roll(train,dt,eye,jump)
	if is_instance_valid(seat_ticket):seat_ticket.step(dt)
	for guard in signals:
		var up:=guard.site=="palisade"
		var train:=trains[0 if up==trains[0].road.up else 1]
		if guard.tick(train.road,train.chain,train.speed,dt,jump or sheet.changed) and eye.distance_squared_to(guard.at)<12544.:
			effect(train.id,"crossing",guard.signal_at)

## A timetable exists even outside the train's draw and collision radius.
## Reuse the booking clock. Never stream a coach or expose its seating plan.
func transport_markers()->Array[Dictionary]:
	var fleet:Array[Dictionary]=[]
	if not initialized or not booted:return fleet
	var status:String
	if sheet.blocked:status="Doors held"
	elif sheet.brake:status="Brakes on"
	elif sheet.standing!=0:status="Calling at "+HALT.TITLE
	elif sheet.seconds<0.:
		status="Departs in "+BOARD.clock_text(ceili(-sheet.seconds)) if sheet.open() else ("Doors closing" if sheet.seconds>=WORK.READY else "Doors opening")
	else:
		status="Arrives in ~"+BOARD.clock_text(ceili((DIAGRAM.RUN-sheet.seconds)/(WORK.SLOW if sheet.slow else 1.)))
	for i in trains.size():
		var unit:=trains[i]
		if not is_instance_valid(unit) or unit.road==null:continue
		var pose:=unit.road.vehicle(unit.chain,2)
		fleet.append({"id":"express_"+str(i),"name":"Express → "+KIT.station(unit.road.up),
			"at":pose.origin,"tracking":status,"symbol":"rail"})
	return fleet


func _seat_desk()->void:
	var chosen:=rider.current_seat() if rider.train>=0 and rider.on_chair else null
	if chosen and is_instance_valid(rider.body.get("_couch_rest")):chosen=null
	if is_instance_valid(seat_ticket):
		if seat_ticket.get_parent()==chosen:return
		seat_ticket.release()
		seat_ticket=null
	if chosen and is_instance_valid(rider.mount):
		var index:=trains[rider.train].cars.find(rider.mount)
		if index<1:return
		seat_ticket=TICKET.new()
		seat_ticket.fit(self,chosen,rider.train,index)
		probe=.0

func _steam(i:int,dt:float) -> void:
	var train:=trains[i]
	var car:=train.cars[0]
	var top:=car.to_global(Vector3(0.,4.81,-2.573))
	var tunnel:=train.road.cover(train.chain+car.center+2.573)
	steam[i].tick(top,-car.global_basis.z,train.speed,dt,tunnel,tier<=1,calls[i])

func _update_cab(i:int,signs:bool) -> void:
	var unit:=trains[i]
	if not signs:
		unit.cars[0].room.cab(unit.speed,sheet.pace,sheet.slow,sheet.brake,bells[i],calls[i],sheet.elapsed)
		return
	var left:=BOARD.clock_text(ceili((DIAGRAM.RUN-maxf(.0,sheet.seconds))/(WORK.SLOW if sheet.slow else 1.)))
	var status:="In "+left
	var primary:="Next view"
	var secondary:="Arrive"
	if sheet.seconds<.0:
		status="Leaving in "+BOARD.clock_text(ceili(-sheet.seconds))
		primary="Depart"
		secondary="Step off"
		if sheet.blocked:status="Doors held"
		elif not sheet.open():
			status="Opening doors" if sheet.seconds< -4. else "Closing doors"
			primary="Hold doors"
	elif sheet.halted(unit.road.up):
		status=HALT.TITLE+", "+BOARD.clock_text(ceili(sheet.leaving()))
		primary="Depart" if sheet.boarding(unit.road.up) else "Hold doors"
		secondary="Step off"
	elif sheet.standing!=0:status="Waiting for the line"
	elif sheet.brake:
		status="Brakes on"
		primary="Resume"
	elif sheet.called(unit.road.up):
		status=HALT.TITLE+" in "+BOARD.clock_text(ceili(halt.lead(unit.road.up)))
	elif unit.road.next_view(sheet.seconds).id=="dock":
		primary="Approach"
	unit.dashboard(sheet.pace,sheet.slow,sheet.brake,bells[i],calls[i],sheet.elapsed,status,primary,secondary)
	if is_instance_valid(seat_ticket) and seat_ticket.vehicle==i:
		seat_ticket.display(KIT.station(unit.road.up),status,primary,secondary,unit.speed)

func ring(i:int) -> void:
	bells[i]=1.
	effect(i,"bell")

func blow(i:int) -> void:
	calls[i]=1.
	effect(i,"whistle")

func effect(which:int,what:String,source:Node3D=null) -> void:
	if sound and not silenced:sound.play(which,what,source)

func board_prompt(upper:bool,board:Node3D=null) -> String:
	return travel.board_prompt(upper,board)

func at_booking(upper:bool,board:Node3D=null) -> bool:
	return travel.book(upper,board)

func car_prompt(id:int,index:int,action:String) -> String:
	return travel.hint(id,index,action)

func car_action(id:int,index:int,action:String,point:Vector3) -> bool:
	return travel.interact(id,index,action,point)

func owns(id:String)->bool:
	return party.owns(id) or visits.aboard(id)

func on_trip(id:String)->bool:
	return party.owns(id) or visits.book.has(id) or visits.walkers.has(id)

func position_for(id:String)->Vector3:
	if party.owns(id):return party.position_for(id)
	return visits.position_for(id)

func welcome(id:String,actor:Node3D)->void:
	if party.owns(id):party.welcome(id,actor)
	else:visits.welcome(id,actor)

func situation(pony:Node3D,id:="")->String:
	for guest in party.members.values():
		if guest.actor==pony:return party.situation()
	for guest in party.standing.values():
		if guest.actor==pony:return "You are aboard the Friendship Express."
	return visits.situation(pony,id)

func _exit_tree() -> void:
	party.reset()
	visits.reset()
	rider.let_go()
	if initialized:
		TUNNEL.release(diagrams[0])
		track.close()
		stops.detach()

## Only for an explicit change of view on the ticket or a berth. The
## unaltered rider offset keeps the same seat, even around a hairpin.
func advance_to(moment:float) -> void:
	var id:=rider.train
	if id<0 or moment<=sheet.seconds:return
	rider.hitch(trains)
	if rider.train!=id:return
	var estimate:=trains[id].road.point(trains[id].road.distance(moment))
	sheet.regulate(false,false)
	sheet.pace=1.
	sheet.standing=0
	if moment>=DIAGRAM.RUN:
		sheet.arrive()
	else:sheet.seconds=moment
	refresh(estimate,true,.0)
	rider.carry(true)
	party.step_over()
	visits.tick(.0,true)
	var at:=rider.feet()
	ground.focus(at)
	if is_instance_valid(district):district.focus(at)
	track.focus(at,tier)
	if moment>=DIAGRAM.RUN:effect(id,"arrive")

