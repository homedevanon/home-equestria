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
	passenger.board(line,actor,row.place,row.car,row.index,resuming)
	members[id]=passenger
	line.visits.accompany(id)

func meet(origin:Vector3)->void:
	check_in=.227
	if not line.sheet.open() or line.rider.train<0 or not returning.is_empty():return
	var residents:=line.game.get("population") as Node
	if not is_instance_valid(residents):return
	var at:Vector3=line.rider.feet()
	var train:Node3D=line.trains[line.rider.train]
	if not train.close or (which>=0 and which!=train.id):return
	for id:String in residents.live:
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
		row=_seat(line.trains[which],line.rider.feet())
	if not row.is_empty():_check_in(id,actor,row,true)

func tick(dt:float)->void:
	var aboard:int=line.rider.train
	if aboard>=0 and line.sheet.open():
		check_in-=dt
		if check_in<=.0:meet(line.rider.feet())
	else:check_in=.0
	if which<0:return
	if aboard!=which:
		alone+=dt
		if line.sheet.open() or alone>=.48:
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

func _alongside(n:int)->Vector3:
	var train:Node3D=line.trains[which]
	var frame:=Transform3D.IDENTITY
	var platform:Transform3D=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5)
	if line.sheet.seconds<.0 and train.close:
		var car:Node3D=train.nearest_door(line.rider.feet())
		frame=Transform3D(car.global_basis,car.platform(3.041))
	else:
		frame=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5).translated_local(Vector3(3.041,.047,-1.47))
	for i in 10:
		var candidate:=frame*Vector3(.0,.0,(1. if i%2==0 else -1.)*(1.41+floorf(i*.5)*1.341))
		var local:Vector3=platform.affine_inverse()*candidate
		if absf(local.z)>18.4 or candidate.distance_to(line.rider.feet())<1.09:continue
		if line.visits.blocked(candidate):continue
		if n<=0:return candidate
		n-=1
	return frame.origin

func at_stop()->void:
	var n:=0
	if which<0:return
	for id:String in members.keys()+returning.keys():
		var passenger:GUEST=members.get(id)
		if passenger and passenger.lost():
			passenger.release()
			continue
		var where:=_alongside(n)
		var upper:bool=line.trains[which].road.up==(line.sheet.seconds>=WAY.RUN*.5)
		if passenger:passenger.release(where)
		line.visits.alight(id,upper,where,passenger)
		if passenger and passenger.restored and is_instance_valid(line.game.get("population")):
			if is_instance_valid(passenger.nav) and str(passenger.nav.command_owner).begins_with("life:"):
				passenger.nav.command_owner="resume_follow:"+id
			line.game.population._resume(id,passenger.actor,{"follow":{}})
		n+=1
	_clear()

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
		else:travelling[id]=[returning[id].car,returning[id].index]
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
		if not saved is Array or saved.size()!=2:continue
		if not typeof(saved[0]) in [TYPE_INT,TYPE_FLOAT] or (saved[0]!=2 and saved[0]!=3):continue
		if not typeof(saved[1]) in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(saved[1])):continue
		var places:Array=train.cars[int(saved[0])].room.places
		if saved[1]<0 or saved[1]>=places.size() or floorf(saved[1])!=saved[1]:continue
		var seat:Node3D=places[int(saved[1])]
		if seat==player_place or _reserved(seat):continue
		var balloon:=line.game.get("balloon") as Node
		if is_instance_valid(balloon) and balloon.owns(id):continue
		returning[id]={"place":seat,"car":int(saved[0]),"index":int(saved[1])}
	if returning.is_empty():return
	which=train.id


