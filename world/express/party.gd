extends RefCounted
## Express seats for nearby companions travelling with the player. A list
## with no members does no work away from a stopped passenger train.
const GUEST:=preload("res://world/express/guest.gd")
const KIT:=preload("res://world/express/workshop.gd")
const WAY:=preload("res://world/express/diagram.gd")
const LIMIT:=4
const RANGE:=14.
var line:Node
var members:Dictionary={}
var returning:Dictionary={}
var which:=-1
var check_in:=.0
var alone:=.0
var _notice_at:=0

func _company()->Node:
	var service:=line.game.get("companions") as Node
	return service if is_instance_valid(service) and service.has_method("allowed") and service.allowed("rail") else null

func _notice(service:Node,id:String,text:String)->void:
	if Time.get_ticks_msec()<_notice_at:return
	_notice_at=Time.get_ticks_msec()+2600
	service.hint.emit(id,text)

func owns(id:String)->bool:
	return members.has(id) or returning.has(id)

func position_for(id:String)->Vector3:
	if members.has(id) and is_instance_valid(members[id].actor):return members[id].actor.global_position
	if returning.has(id) and is_instance_valid(returning[id].place):return returning[id].place.global_position
	return Vector3.INF

func situation()->String:
	if which<0:return ""
	var route:WAY=line.trains[which].road
	var to:=KIT.station(route.up)
	if line.sheet.seconds<.0:return "You are with Anon on the Friendship Express at "+KIT.station(not route.up)+". The next stop is "+to+"."
	if line.sheet.halted(route.up):return "You are with Anon on the Friendship Express, stopped at "+str(line.HALT.TITLE)+". The next stop is "+to+"."
	var state:="stopped along the line to " if line.sheet.brake else "on the way to "
	return "You are riding the Friendship Express with Anon, "+state+to+". You can get off together at the station."

func _reserved(seat:Node3D)->bool:
	if not is_instance_valid(seat) or line.visits.reserved(seat):return true
	if seat.has_meta("occupant") and is_instance_valid(seat.get_meta("occupant")):return true
	for row:Dictionary in returning.values():
		if is_instance_valid(row.place) and row.place==seat:return true
	return false

func _seat(train:Node3D,feet:Vector3)->Dictionary:
	var best:=INF
	var found:Dictionary={}
	for car in [2,3]:
		var places:Array=train.cars[car].room.places
		for index in places.size():
			var seat:Node3D=places[index]
			if _reserved(seat):continue
			var d:=seat.global_position.distance_squared_to(feet)
			if d<.6 or d>=best:continue
			best=d
			found={"place":seat,"car":car,"index":index}
	return found

func _check_in(id:String,actor:Node3D,row:Dictionary,resuming:bool)->void:
	var passenger:=GUEST.new()
	var service:=_company()
	passenger.managed=row.get("managed",false) or (resuming and service!=null and service.paired(id))
	if passenger.managed and service!=null and not resuming:service.adapters.rail.before_board(id)
	passenger.board(line,actor,row.place,row.car,row.index,resuming)
	members[id]=passenger
	line.visits.accompany(id)
	if passenger.managed and service!=null:service.adapters.rail.aboard(id)

## Choose one coach with space for the entire invited party. Keep the
## closest adjacent cushion free for the player. The choices below are
## local to this boarding attempt. No seats are held while awaiting a reply.
func _cluster(train:Node3D,at:Vector3,count:int)->Array:
	var best:=[]
	var score:=INF
	var needs_seat:=not is_instance_valid(line.rider.current_seat())
	for car in [2,3]:
		var options:=[]
		var seats:Array=train.cars[car].room.places
		for i in seats.size():
			var seat:Node3D=seats[i]
			if _reserved(seat) or seat.global_position.distance_squared_to(at)<.6:continue
			options.append({"car":car,"index":i,"place":seat,"managed":true})
		if options.size()<count+int(needs_seat):continue
		for focus:Dictionary in options:
			var anchor:Vector3=focus.place.global_position
			var near:=options.duplicate()
			near.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
				return a.place.global_position.distance_squared_to(anchor)<b.place.global_position.distance_squared_to(anchor))
			var now:float=at.distance_to(anchor)
			for j in count+int(needs_seat):now+=near[j].place.global_position.distance_to(anchor)
			if now>=score:continue
			best=near.slice(int(needs_seat),int(needs_seat)+count)
			score=now
	return best

func prepare(train:Node3D,origin:Vector3,landing:Vector3)->Dictionary:
	var service:=_company()
	if service==null:return {"ok":true}
	var ids:Array=service.adapters.rail.wanted(line,train)
	if ids.is_empty():return {"ok":true}
	if not line.sheet.boarding(train.road.up) or not train.close or not returning.is_empty():return {"ok":false}
	var seats:=_cluster(train,landing,ids.size()) if ids.size()+members.size()<=LIMIT else []
	if seats.is_empty():
		_notice(service,ids.front(),"No room together. Wait or change party.")
		return {"ok":false}
	var ready:=true
	for id:String in ids:
		var actor:Node3D=service.actor(id)
		if owns(id) or line.visits.aboard(id) or actor==null or actor.global_position.distance_to(origin)>RANGE or service.interrupted(id,actor):
			_notice(service,id,"I'm not at the train. Wait or cancel.")
			ready=false
		elif actor.has_meta("seating") and service.adapters.places.owns_seat(id):
			service.adapters.places.stand(id,actor)
			_notice(service,id,"Getting up. Board when I'm ready.")
			ready=false
		elif not GUEST.capable(actor):
			_notice(service,id,"I'm not ready to board.")
			ready=false
	return {"ok":ready,"ids":ids,"seats":seats}

func meet(origin:Vector3,plan:Dictionary={})->void:
	check_in=.227
	if line.rider.train<0 or not returning.is_empty() or not line.sheet.boarding(line.trains[line.rider.train].road.up):return
	var residents:=line.game.get("population") as Node
	if not is_instance_valid(residents):return
	var at:Vector3=line.rider.feet()
	var train:Node3D=line.trains[line.rider.train]
	if not train.close or (which>=0 and which!=train.id):return
	var service:=_company()
	if service!=null:
		if plan.is_empty():plan=prepare(train,origin,at)
		if not plan.get("ok",false):return
		var ids:Array=plan.get("ids",[])
		for i in ids.size():
			if not service.adapters.rail.going(ids[i]) or _reserved(plan.seats[i].place):return
		for i in ids.size():
			which=train.id
			_check_in(ids[i],service.actor(ids[i]),plan.seats[i],false)
	for id:String in residents.live:
		if service!=null and service.paired(id):continue
		if members.size()>=LIMIT:break
		var actor:=residents.live[id].get("actor") as Node3D
		if owns(id) or line.visits.aboard(id) or not is_instance_valid(actor) or actor.global_position.distance_squared_to(origin)>RANGE*RANGE:continue
		if not GUEST.capable(actor):continue
		if not GUEST.together(line.game,actor,actor.get_node("Navigator")):continue
		var spot:=_seat(train,at)
		if spot.is_empty():break
		which=train.id
		_check_in(id,actor,spot,false)

func welcome(id:String,actor:Node3D)->void:
	if not returning.has(id) or not GUEST.capable(actor):return
	var row:Dictionary=returning[id]
	returning.erase(id)
	if not is_instance_valid(row.place) or _reserved(row.place):
		var managed:bool=row.get("managed",false)
		row=_seat(line.trains[which],line.rider.feet())
		if not row.is_empty():row.managed=managed
	if not row.is_empty():_check_in(id,actor,row,true)

func tick(dt:float)->void:
	var aboard:int=line.rider.train
	if aboard>=0 and line.sheet.boarding(line.trains[aboard].road.up):
		check_in-=dt
		if check_in<=.0:meet(line.rider.feet())
	else:check_in=.0
	if which<0:return
	if aboard!=which:
		alone+=dt
		if line.sheet.boarding(line.trains[which].road.up) or alone>=.48:
			at_stop()
			return
	else:alone=.0
	for id:String in members:
		var passenger:GUEST=members[id]
		if passenger.lost():
			passenger.release()
			var core:RefCounted=line.visits._life()
			if core:core.pause_resident(id,false)
			members.erase(id)
			break
		passenger.adjust(dt,false)
	if members.is_empty() and returning.is_empty():which=-1

func step_over()->void:
	for passenger:GUEST in members.values():
		if not passenger.lost():passenger.adjust(.0,true)

func _alongside(used:Array[Vector3])->Vector3:
	var train:Node3D=line.trains[which]
	var frame:=Transform3D.IDENTITY
	var platform:Transform3D=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5)
	var halted:bool=line.sheet.halted(train.road.up)
	if halted:platform=train.road.pose(train.chain,12.)
	if (line.sheet.seconds<.0 or halted) and train.close:
		var car:Node3D=train.nearest_door(line.rider.feet())
		frame=Transform3D(car.global_basis,car.platform(3.041))
	else:
		frame=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5).translated_local(Vector3(3.041,.047,-1.47))
	# Each preceding arrival is already in the live population. Skipping
	# her twice can exhaust one end of the platform and overlap the player.
	for i in 56:
		var candidate:=frame*Vector3(.0,.0,(1. if i%2==0 else -1.)*(1.41+floorf(i*.5)*1.341))
		var local:Vector3=platform.affine_inverse()*candidate
		if absf(local.z)>18.4 or candidate.distance_to(line.rider.feet())<1.16:continue
		if used.any(func(p:Vector3)->bool:return p.distance_squared_to(candidate)<1.72):continue
		if line.visits.blocked(candidate):continue
		return line.halt.ground(candidate) if halted else candidate
	return Vector3.INF

func at_stop()->void:
	var used:Array[Vector3]=[]
	if which<0:return
	for id:String in members.keys()+returning.keys():
		var passenger:GUEST=members.get(id)
		if passenger and passenger.lost():
			passenger.release()
			members.erase(id)
			var core:RefCounted=line.visits._life()
			if core:core.pause_resident(id,false)
			continue
		var where:=_alongside(used)
		if not where.is_finite():continue
		used.append(where)
		# The meadow belongs to the valley. A guest from the city keeps her way home.
		var halted:bool=line.sheet.halted(line.trains[which].road.up)
		var upper:bool=not halted and line.trains[which].road.up==(line.sheet.seconds>=WAY.RUN*.5)
		if passenger:passenger.release(where)
		line.visits.alight(id,upper,where,passenger,str(line.HALT.TITLE) if halted else "")
		var service:=_company()
		if service!=null:service.adapters.rail.alighted(id)
		if passenger and passenger.restored and not passenger.managed and is_instance_valid(line.game.get("population")):
			if is_instance_valid(passenger.nav) and str(passenger.nav.command_owner).begins_with("life:"):
				passenger.nav.command_owner="resume_follow:"+id
			line.game.population._resume(id,passenger.actor,{"follow":{}})
		members.erase(id)
		returning.erase(id)
	if members.is_empty() and returning.is_empty():_clear()

func _clear()->void:
	returning.clear()
	members.clear()
	alone=.0
	check_in=.0
	which=-1

func reset()->void:
	for passenger:GUEST in members.values():passenger.release()
	_clear()


func save(data:Dictionary,doc:Dictionary)->void:
	if which<0 or which!=int(data.passenger.train) or not doc.get("residents") is Dictionary:return
	var travelling:Dictionary={}
	var count:=0
	for id:String in members.keys()+returning.keys():
		if not doc.residents.has(id):continue
		if members.has(id):
			var person:GUEST=members[id]
			if person.lost():continue
			travelling[id]=[person.car,person.index]
			if person.managed:travelling[id].append(true)
		else:
			travelling[id]=[returning[id].car,returning[id].index]
			if returning[id].get("managed",false):travelling[id].append(true)
		# A reader without this service sees a companion at the same station
		# instead of an unsupported position partway up the mountain.
		var pos:Array=doc.position.duplicate()
		var place:Vector3=line.trains[which].road.at_platform(line.sheet.seconds<WAY.RUN*.5).basis.z
		place*=(1. if count%2==0 else -1.)*(1.4+floorf(count*.5)*1.36)
		for j in 3:pos[j]+=place[j]
		line.visits.fallback(doc,id,pos)
		doc.residents[id].position=pos
		doc.residents[id].live=true
		doc.residents[id].state={}
		count+=1
	if not travelling.is_empty():data.party=travelling

func restore(train:Node3D,player_place:Node3D,raw:Variant,residents:Dictionary)->void:
	if not raw is Dictionary or raw.size()>LIMIT:return
	var core:RefCounted=line.visits._life()
	for id:Variant in raw:
		if not id is String or not residents.has(id) or not residents[id] is Dictionary or not residents[id].get("live") is bool or not residents[id].live:continue
		if not preload("res://world/ai/world_context.gd").valid_id(id) or line.visits.aboard(id):continue
		if core and not core.state.residents.has(id):continue
		var saved:Variant=raw[id]
		if not saved is Array or saved.size() not in [2,3]:continue
		if saved.size()==3 and (not saved[2] is bool or not saved[2]):continue
		if not typeof(saved[0]) in [TYPE_INT,TYPE_FLOAT] or (saved[0]!=2 and saved[0]!=3):continue
		if not typeof(saved[1]) in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(saved[1])):continue
		var places:Array=train.cars[int(saved[0])].room.places
		if saved[1]<0 or saved[1]>=places.size() or floorf(saved[1])!=saved[1]:continue
		var seat:Node3D=places[int(saved[1])]
		if seat==player_place or _reserved(seat):continue
		var balloon:=line.game.get("balloon") as Node
		if is_instance_valid(balloon) and balloon.owns(id):continue
		returning[id]={"place":seat,"car":int(saved[0]),"index":int(saved[1]),"managed":saved.size()==3}
	if returning.is_empty():return
	which=train.id


