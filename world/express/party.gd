extends RefCounted
## Companions take seats together. A resident physically set down in a
## coach rides on that deck without taking a seat or joining the party.
const GUEST:=preload("res://world/express/guest.gd")
const KIT:=preload("res://world/express/workshop.gd")
const WAY:=preload("res://world/express/diagram.gd")
const LIMIT:=4
const RANGE:=14.
var line:Node
var members:Dictionary={}
var returning:Dictionary={}
var standing:Dictionary={}
var _scan:=.0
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
	return members.has(id) or returning.has(id) or standing.has(id)

func position_for(id:String)->Vector3:
	if members.has(id) and is_instance_valid(members[id].actor):return members[id].actor.global_position
	if standing.has(id) and is_instance_valid(standing[id].actor):return standing[id].actor.global_position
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

func _seat(train:Node3D,feet:Vector3,assigned:Dictionary={})->Dictionary:
	var best:=INF
	var found:Dictionary={}
	for car in [2,3]:
		var places:Array=train.cars[car].room.places
		for index in places.size():
			var seat:Node3D=places[index]
			if assigned.has(seat) or _reserved(seat):continue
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
		if members.size()>=LIMIT:break
		var actor:=residents.live[id].get("actor") as Node3D
		if owns(id) or line.visits.aboard(id) or not is_instance_valid(actor) or actor.global_position.distance_squared_to(origin)>RANGE*RANGE:continue
		if not GUEST.capable(actor):continue
		var paired:bool=service!=null and service.paired(id)
		if paired:
			if not service.adapters.rail.following(id) or service.interrupted(id,actor):continue
			# Follow ends at the platform edge. Use the same door-to-seat
			# transfer as an invitation, never a ground path down the tracks.
			var door:Vector3=train.nearest_door(actor.global_position).platform(3.)
			if absf(door.y-actor.global_position.y)>1. or door.distance_squared_to(actor.global_position)>RANGE*RANGE:continue
		elif not GUEST.together(line.game,actor,actor.get_node("Navigator")):continue
		var spot:=_seat(train,at)
		if spot.is_empty():break
		spot.managed=paired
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

## The deck bodies are static colliders on a moving frame. A ray at
## boarding time distinguishes their floor from a platform, hillside
## or the track below. Once aboard, no per-tick ray is needed.
func _contact(train:Node3D,id:String,actor:CharacterBody3D,drop:bool)->void:
	if owns(id) or line.visits.aboard(id) or actor.is_queued_for_deletion() or not actor.is_inside_tree():return
	var at:=actor.global_position
	var frame:Node3D=train.aboard(at)
	if not frame or not GUEST.capable(actor):return
	var y:=frame.to_local(at).y
	if not drop and absf(y-WAY.FLOOR)>.24:return
	var up:=frame.global_basis.y
	var ray:=PhysicsRayQueryParameters3D.create(at+up*.22,at-up*(y-WAY.FLOOR+.31),1,[actor.get_rid()])
	var hit:=actor.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or not is_instance_valid(hit.collider) or not hit.collider.has_meta("express_deck") or not frame.is_ancestor_of(hit.collider):return
	var guest:=GUEST.new()
	var service:=_company()
	var boarding:=false
	if service!=null and service.paired(id):
		if service.actor(id)!=actor or service.interrupted(id,actor):return
		var rail:RefCounted=service.adapters.rail
		# The player can place a ticket holder aboard before entering
		# the door. Consume that ticket once, even with no seat assigned.
		boarding=rail.following(id,true) or id in rail.wanted(line,train)
		guest.managed=boarding or service.members[id].mode=="journey"
		guest.accompanied=guest.managed and line.rider.train==train.id
		if boarding:rail.before_board(id)
	# Release any station walk before parking its navigator.
	line.visits.accompany(id)
	guest.ride(line,actor,frame)
	standing[id]=guest
	if boarding:service.adapters.rail.aboard(id)

func dropped(actor:CharacterBody3D)->void:
	if not line.initialized or not (line.trains[0].close or line.trains[1].close):return
	var pop:=line.game.get("population") as Node
	if not is_instance_valid(pop):return
	for id:String in pop.live:
		if pop.live[id].get("actor")!=actor:continue
		for train:Node3D in line.trains:
			if train.close:_contact(train,id,actor,true)
		# A seated passenger may have been carried onto the platform.
		# Picking up and putting down in the car is still the same leg.
		if not owns(id) and not line.visits.aboard(id):
			var service:=_company()
			if service==null or not service.paired(id) or service.members[id].mode!="journey":return
			for train:Node3D in line.trains:
				if not train.close or not line.sheet.boarding(train.road.up):continue
				var where:=actor.global_position
				if train.nearest_door(where).platform(3.).distance_squared_to(where)<=RANGE*RANGE:
					_alight(id,train,where,null)
					return
		return

func _release(id:String,passenger:GUEST)->void:
	passenger.release()
	var core:RefCounted=line.visits._life()
	if core:core.pause_resident(id,false)

func lifted(actor:Node3D)->void:
	# Both hands can lift and release between two railway ticks.
	for group:Dictionary in [standing,members]:
		for id:String in group.keys():
			if group[id].actor!=actor:continue
			var guest:GUEST=group[id]
			group.erase(id)
			_release(id,guest)
			if members.is_empty() and returning.is_empty():which=-1
			return

## Sample walk-ons only around mounted trains. Run before seek(), while
## the previous step's feet and the carriage are still in the same frame.
func decks(dt:float)->void:
	if not standing.is_empty():
		for id:String in standing.keys():
			var guest:GUEST=standing[id]
			if guest.lost():
				standing.erase(id)
				_release(id,guest)
				continue
			var train:=guest.support.get_parent() as Node3D
			var frame:Node3D=train.aboard(guest.actor.global_position)
			if not frame:
				standing.erase(id)
				_release(id,guest)
				if line.sheet.boarding(train.road.up):_alight(id,train,guest.actor.global_position,guest)
				continue
			if frame!=guest.support:
				guest.support=frame
				guest.actor.set_moving_support(frame)
			if guest.managed:
				var service:=_company()
				if service==null or not service.paired(id):guest.managed=false
				elif line.rider.train==train.id:
					guest.accompanied=true
					continue
			# Wait for the player when travelling together. A separate
			# rider disembarks only after a full leg, never at departure.
			if (guest.circuit!=line.sheet.circuit or (guest.managed and guest.accompanied)) and line.sheet.boarding(train.road.up):
				_land(id,train,false)
	_scan-=dt
	if _scan>.0:return
	_scan=.22
	var residents:=line.game.get("population") as Node
	if not is_instance_valid(residents):return
	for train:Node3D in line.trains:
		if not train.close:continue
		var centre:Vector3=train.cars[2].global_position
		for id:String in residents.live:
			var actor:=residents.live[id].get("actor") as CharacterBody3D
			if not is_instance_valid(actor) or not actor.is_inside_tree() or actor.global_position.distance_squared_to(centre)>40.*40.:continue
			_contact(train,id,actor,false)

func _land(id:String,train:Node3D,stowing:bool)->void:
	var guest:GUEST=standing[id]
	var where:=_alongside([],train)
	if not where.is_finite():
		if not stowing:return
		where=train.road.at_platform(line.sheet.seconds<WAY.RUN*.5)*Vector3(3.04,.055,1.41)
	standing.erase(id)
	guest.release(where)
	_alight(id,train,where,guest)

func _alight(id:String,train:Node3D,where:Vector3,guest:GUEST)->void:
	var halted:bool=line.sheet.halted(train.road.up)
	var upper:bool=not halted and train.road.up==(line.sheet.seconds>=WAY.RUN*.5)
	line.visits.alight(id,upper,where,guest,str(line.HALT.TITLE) if halted else "")
	var service:=_company()
	if service!=null:service.adapters.rail.alighted(id)

func stow(train:Node3D)->void:
	if which==train.id:at_stop()
	for id:String in standing.keys():
		var guest:GUEST=standing[id]
		if guest.lost():
			_release(id,guest)
			standing.erase(id)
		elif guest.support.get_parent()==train:_land(id,train,true)

func save_standing(doc:Dictionary)->void:
	# No seat was claimed. Supply distinct station positions in the same
	# region as the life record, even when the player stayed behind.
	var count:=0
	for id:String in standing:
		var guest:GUEST=standing[id]
		if guest.lost():continue
		var train:=guest.support.get_parent() as Node3D
		var upper:bool=doc.get("life",{}).get("residents",{}).get(id,{}).get("region")=="cantertown"
		var offset:=(1. if count%2==0 else -1.)*(4.+floorf((count%20)*.5)*1.48)
		var point:Vector3=train.road.at_platform(upper!=train.road.up)*Vector3(3.04,.055,offset)
		line.visits.fallback(doc,id,[point.x,point.y,point.z])
		count+=1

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
			_release(id,passenger)
			members.erase(id)
			break
		passenger.adjust(dt,false)
	if members.is_empty() and returning.is_empty():which=-1

func step_over()->void:
	for passenger:GUEST in members.values():
		if not passenger.lost():passenger.adjust(.0,true)
	for guest:GUEST in standing.values():
		if not guest.lost():guest.adjust(.0,true)

func _alongside(used:Array[Vector3],train:Node3D)->Vector3:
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
			_release(id,passenger)
			members.erase(id)
			continue
		var where:=_alongside(used,line.trains[which])
		if not where.is_finite():continue
		used.append(where)
		# The meadow belongs to the valley. A guest from the city keeps her way home.
		if passenger:passenger.release(where)
		_alight(id,line.trains[which],where,passenger)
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
	for guest:GUEST in standing.values():guest.release()
	standing.clear()
	_clear()


func save(data:Dictionary,doc:Dictionary)->void:
	if not doc.get("residents") is Dictionary:return
	var unit:int=int(data.passenger.train)
	var travelling:Dictionary={}
	var count:=0
	var seated:Array=members.keys()+returning.keys() if which==unit else []
	for id:String in seated:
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
	# A paired passenger lifted onto the deck can have a journey but no
	# cushion. Resume together in a free seat, using the ordinary manifest.
	# Keep the station fallback for other riders and leave live claims alone.
	if not standing.is_empty():_save_companions(line.trains[unit],doc.residents,travelling)
	if not travelling.is_empty():data.party=travelling

func _save_companions(train:Node3D,residents:Dictionary,travelling:Dictionary)->void:
	var service:=_company()
	if service==null:return
	var assigned:={}
	var player_seat:Node3D=line.rider.current_seat()
	if is_instance_valid(player_seat):assigned[player_seat]=true
	for id:String in standing:
		if travelling.size()>=LIMIT:break
		var guest:GUEST=standing[id]
		if not guest.managed or guest.lost() or guest.support.get_parent()!=train:continue
		if not residents.has(id) or not service.paired(id) or service.actor(id)!=guest.actor or service.members[id].mode!="journey":continue
		var spot:=_seat(train,line.rider.feet(),assigned)
		if spot.is_empty():break
		assigned[spot.place]=true
		travelling[id]=[spot.car,spot.index,true]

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


