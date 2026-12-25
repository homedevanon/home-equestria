extends "res://world/express/departures.gd"
## A request stop on the running line. The surveyed track is nearly level here
## and the meadow meets it on both sides, so riders step down onto real ground.
## The cabinet is the one used at both stations. Its bell stops the next train.
const EVENT:="meadows"
const TITLE:="The Meadows"
const SIDE:=6.4
const MASK:=1
var frame:Transform3D

func open(service:Node)->void:
	# Both directions share this stretch of rail. Face the track, on the lake side.
	var road:DIAGRAM=service.diagrams[0]
	frame=road.pose(road.events[EVENT][0],12.)
	frame.basis=Basis(Vector3.UP,atan2(frame.basis.z.x,frame.basis.z.z))
	service.sheet.halts={true:road.events[EVENT][1],false:service.diagrams[1].events[EVENT][1]}
	install(service,service,true,RACK,frame*Transform3D(Basis(Vector3.UP,-PI*.5),Vector3(SIDE,-.085,.0)))
	name="MeadowsHalt"
	KIT.set_copy(nameplate,TITLE)
	set_meta("ai_id","meadows_halt")
	set_meta("ai_label","Meadows train stop")
	var landing:=Marker3D.new()
	landing.name="NavigationAnchor"
	landing.position=Vector3(.0,.115,1.7)
	add_child(landing)
	add_to_group("public_berths")

func _rename(_key:String)->void:
	KIT.set_copy(nameplate,TITLE)
	last_eta=-10000

## Real support beside the coach. A graded bed carries the track, so its own
## level is the answer when a distant or headless scene has no collision.
func ground(at:Vector3)->Vector3:
	var hit:=get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(at+Vector3.UP*.4,at+Vector3.DOWN*4.,MASK))
	if not hit.is_empty() and not hit.collider.has_meta("express_deck"):return hit.position+Vector3.UP*.04
	return Vector3(at.x,frame.origin.y+.04,at.z)

## Clock seconds until a train in this direction can stop, across the terminus if needed.
func lead(up:bool)->float:
	var sheet:SCHEDULE=host.sheet
	var left:float=sheet.halts[up]-sheet.seconds
	if left<=0. or (not up in sheet.booked and left<sheet.stopping()):left+=DIAGRAM.PERIOD
	return left

func next_up()->bool:
	var sheet:SCHEDULE=host.sheet
	if sheet.standing!=0:return sheet.standing>0
	if sheet.booked.size()==1:return sheet.booked[0]
	return lead(true)<lead(false)

func unit(up:bool)->int:
	return 0 if host.trains[0].road.up==up else 1

## The door of a moving coach asks for the stop while there is room to brake.
func askable(up:bool)->bool:
	var sheet:SCHEDULE=host.sheet
	return sheet.seconds>=.0 and sheet.halts[up]-sheet.seconds>sheet.stopping()+1.

func ask(up:bool)->void:
	var sheet:SCHEDULE=host.sheet
	if up in sheet.booked:sheet.booked.erase(up)
	else:sheet.booked.append(up)

## The station bell may bring a train forward to one minute. Follow the same
## rule here, unless a train is in view and would visibly jump.
func _may_call()->bool:
	return host.rider.train<0 and not host.trains[0].active and not host.trains[1].active

func arrival(up:bool)->float:
	var left:=lead(up)
	if not _may_call() or left<=SCHEDULE.SUMMON:return left
	if host.sheet.halts[up]>host.sheet.seconds:return SCHEDULE.SUMMON
	var turn:float=DIAGRAM.LAYOVER+host.sheet.halts[up]
	return minf(left,SCHEDULE.SUMMON+turn)

func flag(up:bool)->void:
	var sheet:SCHEDULE=host.sheet
	var wait:=arrival(up)
	sheet.booked.assign([up])
	if wait<lead(up)-.5:
		if sheet.halts[up]>sheet.seconds:sheet.seconds=sheet.halts[up]-SCHEDULE.SUMMON
		else:sheet.seconds=DIAGRAM.RUN-SCHEDULE.SUMMON
		sheet.pace=1.
		host.refresh(host.rider.feet(),true,.0)
	host.effect(unit(up),"call")

func _late(up:bool)->bool:
	return host.sheet.halts[up]>host.sheet.seconds and not askable(up)

func prompt(_key:String,_point:Vector3,_handle:="")->String:
	if not is_instance_valid(host) or not host.travel._available():return ""
	var sheet:SCHEDULE=host.sheet
	var up:=next_up()
	if sheet.standing!=0:
		return "Board for "+KIT.station(up) if sheet.boarding(up) else "Hold the doors"
	if sheet.booked.is_empty():return "Flag the next train · "+KIT.station(up)+" "+clock_text(ceili(arrival(up)))
	if _late(up):return "Train arriving · "+clock_text(ceili(lead(up)))
	return "Flag the "+KIT.station(not up)+" train instead · "+clock_text(ceili(arrival(not up)))

func use_control(_key:String,_inventory:Node,_side:String,_point:Vector3,_handle:="")->bool:
	if not is_instance_valid(host) or not host.travel._available():return false
	var sheet:SCHEDULE=host.sheet
	var up:=next_up()
	if sheet.standing!=0:
		if not sheet.boarding(up):
			sheet.hold(12.)
			host.ring(unit(up))
		elif not host.travel.board(unit(up),2):return false
	elif sheet.booked.is_empty():flag(up)
	elif _late(up):return false
	else:flag(not up)
	last_eta=-10000
	if bell:
		var press:=bell.create_tween()
		press.tween_property(bell,"position:y",-.061,.071)
		press.tween_property(bell,"position:y",.0,.121)
	return true

func update(hours:float,_seconds:float)->void:
	var minute:=floori(hours*60.)
	if short and minute!=last_minute:
		last_minute=minute
		long_hand.rotation.z=-TAU*(minute%60)/60.
		short.rotation.z=-TAU*(minute%720)/720.
	if not is_instance_valid(host) or host.sheet.halts.is_empty():return
	var sheet:SCHEDULE=host.sheet
	var up:=next_up()
	var left:=ceili(sheet.leaving() if sheet.standing!=0 else lead(up))
	var state:=left*8+sheet.booked.size()*4+int(up)*2+int(sheet.standing!=0)
	if state==last_eta:return
	last_eta=state
	if sheet.standing!=0:
		KIT.set_copy(due,KIT.station(up)+" train, "+clock_text(left))
		KIT.set_copy(call,"Ring to board")
	elif sheet.booked.is_empty():
		KIT.set_copy(due,KIT.station(up)+" in "+clock_text(left))
		KIT.set_copy(call,"Ring to stop the train")
	else:
		KIT.set_copy(due,KIT.station(up)+" in "+clock_text(left))
		KIT.set_copy(call,"This train will stop")
