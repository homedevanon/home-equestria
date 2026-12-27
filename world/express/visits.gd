extends RefCounted
## A visitor stays in the ordinary roster. Only the timetable, a cushion and
## the stop at which a return is due survive when the coach streams out.
const GUEST:=preload("res://world/express/guest.gd")
const KIT:=preload("res://world/express/workshop.gd")
const WAY:=preload("res://world/express/diagram.gd")
const CORE:=preload("res://world/life/living_world.gd")
const ROSTER:=preload("res://world/population/pony_population_config.gd")
const CITIES:=["horseville","cantertown"]
const LIMIT:=12
const WALK:=preload("res://world/express/platform_walk.gd")
var walkers:Dictionary={}
var approach_timer:=.0
var line:Node
var book:Dictionary={}
var riders:Dictionary={}
var _home_arrivals:Dictionary={}
var last_call:=-1
var poll:=.0

func _pop()->Node:
	return line.game.get("population") as Node if is_instance_valid(line) and is_instance_valid(line.game) else null

func _life()->RefCounted:
	# Saves are restored after LivingWorld, before the Population node exists.
	if not is_instance_valid(line) or not is_instance_valid(line.game):return null
	var life:=line.game.get("life") as Node
	return life.get("core") as RefCounted if is_instance_valid(life) else null

func aboard(id:String)->bool:
	return book.has(id) and book[id].train>=0

func _seat(row:Dictionary)->Node3D:
	if row.train<0:return null
	var train:Node3D=line.trains[row.train]
	if not train.close:return null
	var seats:Array=train.cars[row.car].room.places
	return seats[row.slot] if row.slot<seats.size() else null

func reserved(place:Node3D)->bool:
	for row:Dictionary in book.values():
		if _seat(row)==place:return true
	return false

func _occupied(place:Node3D)->bool:
	if not place.free_for() or place==line.rider.current_seat() or place==line.checkpoint.saved_seat:return true
	for someone:Dictionary in line.party.returning.values():
		if someone.place==place:return true
	return false

func keep_clear(train:Node3D,player_seat:Node3D=null)->void:
	if not train.close:return
	for id:String in book:
		var row:Dictionary=book[id]
		if row.train!=train.id or riders.has(id):continue
		var old:=_seat(row)
		if old and old!=player_seat and not _occupied(old):continue
		# A newer train may have moved a bench or the player may have sat
		# down before this pony's rig finished loading.
		for place:Node3D in train.cars[row.car].room.places:
			if place==player_seat or _occupied(place) or reserved(place):continue
			row.slot=train.cars[row.car].room.places.find(place)
			break

func position_for(id:String)->Vector3:
	if not aboard(id):return Vector3.INF
	var place:=_seat(book[id])
	if not is_instance_valid(place):return Vector3.INF
	return place.global_position

func welcome(id:String,actor:Node3D)->void:
	if not aboard(id) or riders.has(id) or not GUEST.capable(actor):return
	var row:Dictionary=book[id]
	var train:Node3D=line.trains[row.train]
	keep_clear(train)
	var place:=_seat(row)
	if not is_instance_valid(place) or _occupied(place):return
	var passenger:=GUEST.new()
	passenger.board(line,actor,place,row.car,row.slot,false)
	riders[id]=passenger

func stow(which:int)->void:
	# Called before the benches are dismantled. Detach the real body once.
	var pop:=_pop()
	for id:String in riders.keys():
		if not aboard(id) or book[id].train!=which:continue
		var passenger:GUEST=riders[id]
		riders.erase(id)
		passenger.release()
		if is_instance_valid(pop) and is_instance_valid(passenger.actor):
			pop.stow_traveller(id,passenger.actor)
			_pause(id)

func situation(pony:Node3D,observer:="")->String:
	for id:String in riders:
		if riders[id].actor!=pony:continue
		var row:Dictionary=book[id]
		var to:=KIT.station(row.to=="cantertown")
		if row.leg<line.sheet.circuit:return "The Friendship Express has just arrived in "+to+"."
		var reason:="returning home to " if row.to==row.home else "on a visit to "
		return "You have a seat on the Friendship Express, "+reason+to+". You can get off at the station."
	# Identity alone is insufficient while a resident streams out. Only the
	# current live observer receives this private part of the itinerary.
	if observer.is_empty() or not is_instance_valid(pony) or (not walkers.has(observer) and not book.has(observer)):return ""
	var pop:=_pop()
	if not is_instance_valid(pop) or pop.live.get(observer,{}).get("actor")!=pony:return ""
	if walkers.has(observer):
		var walk:WALK=walkers[observer]
		var here:=KIT.station(walk.upper_stop)
		if walk.return_trip:
			var goal:=KIT.station(not walk.upper_stop)
			if walk.waiting:return "You are waiting at "+here+" station for the train home to "+goal+"."
			return "You are walking to the station in "+here+" for the train home to "+goal+"."
		return "You arrived by train in "+here+" and are walking from the platform into town."
	var visit:Dictionary=book[observer]
	if visit.train<0:
		return "You came by train to visit "+KIT.station(visit.to=="cantertown")+". Your home is in "+KIT.station(visit.home=="cantertown")+"."
	return ""

func _pause(id:String)->void:
	var core:=_life()
	if core==null or not core.state.residents.has(id):return
	var r:Dictionary=core.state.residents[id]
	if not r.activity.is_empty():core.cancel(r.activity,"Leaving by train")
	r.journey={}
	core.pause_resident(id,true,"Riding the Friendship Express")

func accompany(id:String)->void:
	_finish_walk(id)
	book.erase(id)
	_pause(id)

func alight(id:String,upper:bool,at:Vector3,passenger:GUEST=null,stop:="")->void:
	book.erase(id)
	var core:=_life()
	if core==null or not core.state.residents.has(id):return
	var pop:=_pop()
	var region:String=CITIES[int(upper)]
	var r:Dictionary=core.state.residents[id]
	r.region=region
	r.position=CORE.vector(at)
	r.place=""
	r.journey={}
	core.pause_resident(id,false)
	r.next_review=core.state.elapsed+4.
	r.last_reason="Arrived by train in "+KIT.station(upper) if stop.is_empty() else "Got off the train at "+stop
	if r.home_region!=region and r.home_region in CITIES:
		book[id]={"train":-1,"home":r.home_region,"to":region,"leg":line.sheet.circuit}
	var actor:=pop.live.get(id,{}).get("actor") as Node3D
	if is_instance_valid(actor):
		# Standing riders step onto the platform before the visitor poll.
		# At home they have neither a return ticket nor a station walk, so
		# that same poll would prefer them for the train they just left.
		if passenger and passenger.seat==null and passenger.actor==actor and passenger.circuit!=line.sheet.circuit \
				and region==r.home_region and line.sheet.open() and last_call!=line.sheet.circuit:
			_home_arrivals[id]=line.sheet.circuit
		var old_region:String=actor.get_meta("navigation_region",r.home_region)
		var nav:=actor.get_node_or_null("Navigator")
		if is_instance_valid(nav) and line.game.has_method("_resident_service"):
			nav._service=line.game._resident_service(region,at)
			actor.set_meta("navigation_region",region)
			if old_region!=region:line.game._release_resident_service(old_region)
		if passenger==null:
			actor.reset_motion(Transform3D(actor.global_basis.orthonormalized(),at))
			actor.reset_physics_interpolation()
	if pop.saved.has(id):
		pop.saved[id].position=at
		pop.saved[id].erase("resume")
	pop.retry_at.erase(id)
	pop._timer=.0

func blocked(at:Vector3)->bool:
	if at.distance_to(line.rider.feet())<1.16:return true
	var pop:=_pop()
	if not is_instance_valid(pop):return false
	for id:String in pop.live:
		var actor:=pop.live[id].get("actor") as Node3D
		if is_instance_valid(actor) and not actor.has_meta("express_passenger") and actor.global_position.distance_squared_to(at)<1.84:return true
	return false

func _finish_walk(id:String)->void:
	if not walkers.has(id):return
	walkers[id].release()
	walkers.erase(id)
	var core:=_life()
	if core!=null and core.state.residents.has(id):
		core.pause_resident(id,false)
		core.state.residents[id].next_review=core.state.elapsed+3.

func _walk(id:String,upper:bool,inbound:=false)->void:
	if walkers.has(id):return
	var walk:=WALK.new()
	if not walk.begin(line,upper,inbound):return
	walkers[id]=walk
	_life().pause_resident(id,true,"Walking to the station" if inbound else "Walking into town")

func _street(dt:float)->void:
	var pop:=_pop()
	var core:=_life()
	if not is_instance_valid(pop) or core==null:return
	for id:String in walkers.keys():
		var r:Dictionary=core.state.residents.get(id,{})
		var hold:bool=walkers[id].return_trip and (line.sheet.seconds>=WAY.RUN-132. or (line.sheet.seconds<line.WORK.SHUT and not line.sheet.open()))
		if r.is_empty() or not walkers[id].step(pop,id,r,dt,hold):_finish_walk(id)
	approach_timer-=dt
	if approach_timer>0.:return
	approach_timer=2.1
	if line.sheet.seconds<WAY.RUN-132. or line.sheet.seconds>=WAY.RUN-4.:return
	for id:String in book:
		var row:Dictionary=book[id]
		if row.train>=0 or walkers.has(id) or row.get("called",-1)==line.sheet.circuit:continue
		if not pop.live.has(id):continue
		var actor:=pop.live[id].get("actor") as Node3D
		var r:Dictionary=core.state.residents.get(id,{})
		if r.is_empty() or r.paused or not r.activity.is_empty() or not GUEST.capable(actor) or pop.pinned(actor):continue
		var approach:=WALK.route(line,row.to=="cantertown")
		if approach.is_empty():continue
		var distance:=actor.global_position.distance_to(approach[-1])
		if distance<=3.:
			row.called=line.sheet.circuit
			_walk(id,row.to=="cantertown",true)
		elif distance<135.:
			var nav:=actor.get_node("Navigator")
			if not nav.get("_has_target") and nav.has_method("command_destination"):
				nav.command_destination(approach[-1],"walk")

func _arrive(id:String,n:int)->void:
	var row:Dictionary=book[id]
	var train:Node3D=line.trains[row.train]
	var platform:Transform3D=train.road.at_platform(true)
	var at:=platform*Vector3(3.23,.055,-10.1+1.82*n)
	if train.close:
		var car:Node3D=train.cars[row.car]
		at=car.platform(3.29)
		var local:Vector3=platform.affine_inverse()*at
		for i in 12:
			var along:=local.z+(1. if i%2==0 else -1.)*(3.32+1.71*floorf(i*.5))
			if absf(along)>18.4:continue
			var spot:=platform*Vector3(local.x,local.y,along)
			if blocked(spot):continue
			at=spot
			break
	var guest:GUEST=riders.get(id)
	if guest:guest.release(at)
	riders.erase(id)
	alight(id,row.to=="cantertown",at,guest)
	_walk(id,row.to=="cantertown")

func _free(id:String,pop:Node,r:Dictionary,train:Node3D)->bool:
	if id==pop.get("_spawning") or pop.visiting.has(id) or pop.is_overnight_visitor(id):return false
	if line.party.owns(id) or aboard(id) or not pop.available.has(id) or pop.resuming(id):return false
	var company:=line.game.get("companions") as Node
	if is_instance_valid(company) and (company.paired(id) or company.occupied(id) or company.runs.has(id)):return false
	if r.get("paused",false) or r.get("day_busy",false) or r.get("asleep",false) or not r.activity.is_empty():return false
	if r.region!=CITIES[int(not train.road.up)] or r.home_region!=pop.config.assignments.get(id):return false
	var balloon:=line.game.get("balloon") as Node
	if is_instance_valid(balloon) and balloon.owns(id):return false
	if not pop.live.has(id):return true
	var actor:=pop.live[id].get("actor") as Node3D
	if not GUEST.capable(actor) or pop.pinned(actor) or GUEST.together(line.game,actor,actor.get_node("Navigator")):return false
	# Never take a visible actor out of a shop or conversation across town.
	if not train.close:return false
	var door:Node3D=train.nearest_door(actor.global_position)
	return door.platform(3.).distance_squared_to(actor.global_position)<36.

func _depart(id:String,train:Node3D,home:String,car:int)->void:
	var pop:=_pop()
	_finish_walk(id)
	book[id]={"train":int(train.id),"home":home,"to":CITIES[int(train.road.up)],
		"car":car,"slot":0,"leg":int(line.sheet.circuit)}
	_pause(id)
	keep_clear(train)
	pop.retry_at.erase(id)
	pop._timer=.0
	var actor:=pop.live.get(id,{}).get("actor") as Node3D
	if is_instance_valid(actor):welcome(id,actor)

func _call(train:Node3D,core:RefCounted,pop:Node)->void:
	var return_car:=3
	for id:String in book.keys():
		var row:Dictionary=book[id]
		if row.train>=0 or row.leg>=line.sheet.circuit or row.to!=CITIES[int(not train.road.up)]:continue
		var r:Dictionary=core.state.residents.get(id,{})
		if r.is_empty() or r.home_region!=row.home:
			book.erase(id)
			continue
		if _free(id,pop,r,train):
			_depart(id,train,row.home,return_car)
			break
	# One new day visitor in each direction. The other saloon is for
	# returning visitors. Prefer residents already at the platform.
	if book.size()>=LIMIT or (is_instance_valid(line.clock) and (line.clock.hours<7.2 or line.clock.hours>18.5)):return
	var pick:=""
	var best:=INF
	for id:String in pop.config.assignments:
		if id in ROSTER.PRINCESSES or id in ROSTER.SIX or id in ROSTER.FILLIES or id=="spike":continue
		if _home_arrivals.get(id)==line.sheet.circuit:continue
		if book.has(id) or not core.state.residents.has(id):continue
		var r:Dictionary=core.state.residents[id]
		if r.home_region!=r.region or not _free(id,pop,r,train):continue
		if is_instance_valid(line.clock) and preload("res://world/cantertown/city_day.gd").rostered(id,int(line.clock.day),float(line.clock.hours)):continue
		var score:=float(absi(("%s/%d/%s"%[id,line.sheet.circuit,core.state.seed]).hash()))
		if pop.live.has(id):score-=4300000000.
		if score<best:
			best=score
			pick=id
	if not pick.is_empty():_depart(pick,train,core.state.residents[pick].home_region,2)

func tick(dt:float,jump:=false)->void:
	for id:String in riders.keys():
		var guest:GUEST=riders[id]
		if guest.lost():
			guest.release()
			riders.erase(id)
		else:guest.adjust(dt,jump)
	if not walkers.is_empty() or (not book.is_empty() and line.sheet.seconds>=WAY.RUN-132.):_street(dt)
	poll-=dt
	if poll>0. and not jump:return
	poll=.289
	var pop:=_pop()
	var core:=_life()
	if core==null or not is_instance_valid(pop):return
	var n:=0
	for id:String in book.keys():
		var row:Dictionary=book[id]
		if row.train<0:continue
		if row.leg<line.sheet.circuit:
			if line.sheet.open() or line.sheet.seconds>=-3.:
				_arrive(id,n)
				n+=1
		elif not riders.has(id) and pop.live.has(id):
			welcome(id,pop.live[id].actor)
	if not line.sheet.open() or last_call==line.sheet.circuit or core.state.residents.is_empty():return
	last_call=line.sheet.circuit
	for train:Node3D in line.trains:_call(train,core,pop)
	_home_arrivals.clear()

func reset()->void:
	for id:String in walkers:
		walkers[id].release()
	walkers.clear()
	approach_timer=.0
	for passenger:GUEST in riders.values():passenger.release()
	riders.clear()
	book.clear()
	_home_arrivals.clear()
	last_call=-1
	poll=.0

func fallback(doc:Dictionary,id:String,position:Array)->void:
	var record:Dictionary=doc.get("life",{}).get("residents",{}).get(id,{})
	if not record.is_empty():
		record.position=position.duplicate()
		record.paused=false
		record.journey={}
	if doc.get("residents",{}).has(id):
		doc.residents[id].position=position.duplicate()
		doc.residents[id].state={}

func save(data:Dictionary,doc:Dictionary)->void:
	data.last_call=last_call
	if not walkers.is_empty():
		var walking:={}
		for id:String in walkers:
			var walk:WALK=walkers[id]
			walking[id]={"upper":walk.upper_stop,"inbound":walk.return_trip,"next":walk.at}
		data.walking=walking
	if book.is_empty():return
	data.visits=book.duplicate(true)
	for id:String in book:
		var row:Dictionary=book[id]
		if row.train<0:continue
		var train:Node3D=line.trains[row.train]
		var frame:Transform3D=train.road.at_platform(row.leg<line.sheet.circuit or line.sheet.seconds<WAY.RUN*.5)
		fallback(doc,id,CORE.vector(frame*Vector3(3.06,.06,4.91 if row.car==2 else 7.62)))

func restore(raw:Dictionary)->void:
	var core:=_life()
	if core==null:return
	if typeof(raw.get("last_call")) in [TYPE_FLOAT,TYPE_INT] and raw.last_call==line.sheet.circuit:last_call=line.sheet.circuit
	var rows:Variant=raw.get("visits",{})
	if not rows is Dictionary or rows.size()>LIMIT+4:return
	var used:Dictionary={}
	for id:Variant in rows:
		if not id is String or not core.state.residents.has(id) or not rows[id] is Dictionary:continue
		var balloon:=line.game.get("balloon") as Node
		if is_instance_valid(balloon) and balloon.owns(id):continue
		var r:Dictionary=core.state.residents[id]
		var row:Dictionary=rows[id]
		if not row.get("home") in CITIES or row.home!=r.home_region or not row.get("to") in CITIES:continue
		var valid:=true
		for key in ["train","leg"]:
			var v:Variant=row.get(key)
			if not (v is float or v is int) or not is_finite(v) or floorf(v)!=v:valid=false
		if not valid or row.train< -1 or row.train>1 or row.leg<0 or row.leg>line.sheet.circuit:continue
		var item:={"home":row.home,"to":row.to,"train":int(row.train),"leg":int(row.leg)}
		if item.train>=0:
			if r.get("asleep",false) or not r.activity.is_empty() or item.leg<line.sheet.circuit-1:continue
			if item.leg<line.sheet.circuit and line.sheet.seconds>=0.:continue
			var up:bool=line.sheet.forward(item.train)==(item.leg==line.sheet.circuit)
			if item.to!=CITIES[int(up)] or r.region!=CITIES[int(not up)]:continue
			if not typeof(row.get("car")) in [TYPE_FLOAT,TYPE_INT] or (row.car!=2 and row.car!=3):continue
			var slot:Variant=row.get("slot")
			if not (slot is int or slot is float) or not is_finite(slot) or slot<0 or slot>=64 or floorf(slot)!=slot:continue
			var place:=Vector2i(item.train,int(row.car))
			if used.has(place):continue
			used[place]=true
			item["car"]=int(row.car)
			item["slot"]=int(slot)
			_pause(id)
		elif item.home==item.to or r.region!=item.to:continue
		book[id]=item
	_restore_walks(raw,core)

func _restore_walks(raw:Dictionary,core:RefCounted)->void:
	var rows:Variant=raw.get("walking",{})
	if not rows is Dictionary or rows.size()>LIMIT+4:return
	if not raw.has("walking"):
		for id:String in book:
			if aboard(id):continue
			var r:Dictionary=core.state.residents[id]
			if r.last_reason not in ["Walking into town","Walking to the station"]:continue
			rows[id]={"upper":r.region==CITIES[1],"inbound":r.last_reason=="Walking to the station","next":-1}
	for id:Variant in rows:
		if not id is String or not core.state.residents.has(id) or aboard(id):continue
		var w:Variant=rows[id]
		if not w is Dictionary or not w.get("upper") is bool or not w.get("inbound") is bool:continue
		var next:Variant=w.get("next")
		if typeof(next) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(next) or floorf(next)!=next or next< -1 or next>128:continue
		var r:Dictionary=core.state.residents[id]
		if not r.activity.is_empty() or r.get("asleep",false) or r.region!=CITIES[int(w.upper)]:continue
		if not book.has(id) and (w.inbound or r.region!=r.home_region):continue
		if book.has(id) and book[id].to!=r.region:continue
		var walk:=WALK.new()
		if not walk.begin(line,w.upper,w.inbound) or not walk.resume_from(CORE.point(r.position),int(next)):continue
		walkers[id]=walk
		core.pause_resident(id,true,"Walking to the station" if w.inbound else "Walking into town")
