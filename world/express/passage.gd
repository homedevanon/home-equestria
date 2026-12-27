extends Node
## A physical bell calls the trains. A brass ticket in each coach can
## shorten the trip. Under a scene change the tracked view fades before
## any movement, and the same spot on the same coach returns in view.
const WAY := preload("res://world/express/diagram.gd")
const KIT := preload("res://world/express/workshop.gd")
const CLOCK := preload("res://world/express/timetable.gd")
const SUPPORT := preload("res://world/express/rider.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const COVER := preload("res://world/ui/sleep_cover.gd")
const AUDIO := preload("res://world/audio/interaction_sounds.gd")
var line:Node
var game:Node
var rider:SUPPORT
var sheet:CLOCK
var curtain:Node
var locked_before:=false
var resting:=false

func setup(service:Node,host:Node,support:SUPPORT) -> void:
	name="Tickets"
	line=service
	game=host
	rider=support
	sheet=service.sheet

func _available() -> bool:
	return is_instance_valid(rider.body) and not line.cut and not line.halted \
		and not game.player_sleeping and rider.body.get("controls_locked")!=true

func _beside(upper:bool,board:Node3D)->bool:
	if not is_instance_valid(board) or not board.is_inside_tree() or board.is_queued_for_deletion():return false
	if board==line.halt or board.host!=line or board.high!=upper or not line.stops.panels.has(board):return false
	if not is_instance_valid(board.target) or not rider.feet().is_finite():return false
	return board.target.global_position.distance_squared_to(rider.feet())<=4.*4.


func _platform_clear(upper:bool,board:Node3D)->bool:
	if not _beside(upper,board) or rider.train>=0 or rider.current_seat():return false
	if SUPPORT.airborne(rider.body) or SUPPORT.owner_of(rider.body)!=null:return false
	# Both trains share a clock. A requested stop always gets served.
	if sheet.standing!=0 or sheet.called(true) or sheet.called(false):return false
	return not sheet.blocked and not sheet.brake and not line.halted and not game.player_sleeping


func can_skip(upper:bool,board:Node3D)->bool:
	return _available() and sheet.seconds>=WAY.RUN-CLOCK.SUMMON and sheet.seconds<WAY.RUN \
		and _platform_clear(upper,board)


func board_prompt(upper:bool,board:Node3D=null) -> String:
	if not _available():return ""
	if sheet.open():return "Board for "+KIT.station(not upper)
	if sheet.seconds<.0:return "Hold the doors"
	if sheet.seconds<WAY.RUN-CLOCK.SUMMON:
		if board!=null and not _platform_clear(upper,board):return ""
		return "Call the next train · 1:00"
	var eta:=preload("res://world/express/departures.gd").clock_text(ceili(WAY.RUN-sheet.seconds))
	return ("Skip wait · " if can_skip(upper,board) else "Train arriving · ")+eta

func _docked(upper:bool) -> int:
	return int(sheet.swapped!=upper)

func book(upper:bool,board:Node3D=null) -> bool:
	if not _available() or (board!=null and not _beside(upper,board)):return false
	var id:=_docked(upper)
	if sheet.seconds>=.0:
		if rider.train>=0 or sheet.standing!=0 or sheet.called(true) or sheet.called(false):return false
		if board!=null and not _platform_clear(upper,board):return false
		if can_skip(upper,board):
			_wait_at_station(upper,board)
			return true
		if sheet.summon():
			line.refresh(rider.feet(),true,.0)
			line.effect(1-id,"call")
			line.blow(1-id)
			return true
		return false
	if not sheet.open():
		# A last-minute passenger gets time to step aboard. The timetable
		# can only extend a station stop before either train moves.
		sheet.seconds=-11.
		line.refresh(rider.feet(),true,.0)
		line.ring(id)
		return true
	return board(id,2)

# Use the train's real arrival and manifest transition under cover. The
# visitor stays on the platform and never inherits a seat or passenger pin.
func _wait_at_station(upper:bool,board:Node3D)->void:
	var circuit:=sheet.circuit
	var before:=sheet.seconds
	line.cut=true
	locked_before=rider.body.controls_locked
	rider.body.controls_locked=true
	line.effect(1-_docked(upper),"skip",board.target)
	curtain=COVER.new()
	add_child(curtain)
	curtain.setup(game)
	await curtain._fade(1.,.29)
	if not _alive() or not curtain.same_world():
		_finish()
		return
	if sheet.circuit==circuit and sheet.seconds==before and _platform_clear(upper,board):
		var id:=1-_docked(upper)
		sheet.arrive()
		line.refresh(rider.feet(),true,.0)
		line.party.step_over()
		line.visits.tick(.0,true)
		_elapsed_time(WAY.RUN-before)
		line.effect(id,"arrive")
		if not await SHUTDOWN.physics_frame(self):
			_finish()
			return
	if _alive() and curtain.same_world():await curtain.open_eyes(.426)
	_finish()


func board(id:int,coach:int) -> bool:
	var train:Node3D=line.trains[id]
	if not sheet.boarding(train.road.up) or not _available():return false
	if not train.close or rider.body.get("flying")==true:return false
	var car:Node3D=train.cars[coach]
	var landing:Vector3=car.free_spot()
	if rider.feet().distance_to(landing)>67.:return false
	var origin:=rider.feet()
	var party:Dictionary=line.party.prepare(train,origin,landing)
	if not party.get("ok",false):return false
	if not rider.place(landing,-car.global_basis.z):return false
	rider.board(id,car,rider.feet())
	line.party.meet(origin,party)
	line.effect(id,"ticket",car)
	sheet.hold(12.)
	line.probe=.0
	return true

func step_off(id:int,coach:int=-1) -> bool:
	var train:Node3D=line.trains[id]
	if not sheet.boarding(train.road.up) or not _available():return false
	var car:Node3D=train.cars[coach] if coach>=2 else train.nearest_door(rider.feet())
	var step:Vector3=car.platform(2.969)
	if sheet.halted(train.road.up):step=line.halt.ground(step)
	if not rider.place(step,car.global_basis.x):return false
	if line.party.which==id:line.party.at_stop()
	line.effect(id,"ticket",car)
	return true

func hint(id:int,coach:int,kind:String) -> String:
	if not _available():return ""
	var aboard:=rider.train==id
	var road:WAY=line.trains[id].road
	var ready:=sheet.boarding(road.up)
	var halted:=sheet.halted(road.up)
	var here:=line.HALT.TITLE as String if halted else KIT.station(not road.up)
	if kind=="Door" and ready:
		if not aboard:return "Board for "+KIT.station(road.up)
		return "Step down at "+here if halted else "Step onto the platform"
	if not aboard:return ""
	var destination:=KIT.station(road.up)
	if (sheet.seconds<.0 or halted) and not ready:
		if kind in ["Arrive","Door"]:return "Step off at "+here
		if kind in ["Next","Route","Regulator"]:return "Hold the doors"
	if kind=="Door" and line.halt.askable(road.up):
		return ("Stay on past " if sheet.called(road.up) else "Ask to get off at ")+str(line.HALT.TITLE)
	# A requested stop is the next destination for a skip or a nap as well.
	if sheet.called(road.up):
		destination=line.HALT.TITLE
		if kind in ["Arrive","Door","Berth","Next","Route"] and not sheet.brake and sheet.until(road.up,WAY.RUN)<=sheet.seconds:return ""
	match kind:
		"Whistle":return "Sound the whistle"
		"Bell":return "Ring bell and depart" if ready else "Ring the bell"
		"Regulator":
			if ready:return "Depart for "+destination
			return "Resume cruising speed" if sheet.brake or sheet.slow else "Take it slowly"
		"Brake":return "Release brake" if sheet.brake else "Apply brake"
		"Berth":return "Sleep until "+destination
		"Arrive","Door":
			if ready:return "Step off at "+here
			return "Ride through to "+destination
		"Route","Next":
			if ready:return "Signal departure"
			if sheet.brake:return "Release brake"
			var stop:=road.next_view(sheet.seconds)
			return "Approach "+destination if stop.id=="dock" else "Skip to "+str(stop.title)
	return ""

func interact(id:int,coach:int,kind:String,at:Vector3) -> bool:
	if not _available() or id<0 or id>1 or coach<0 or coach>=WAY.UNITS or not at.is_finite():return false
	rider.hitch(line.trains)
	if hint(id,coach,kind).is_empty():return false
	var up:bool=line.trains[id].road.up
	var ready:=sheet.boarding(up)
	if kind=="Door" and ready and rider.train<0:return board(id,coach)
	if rider.train!=id:return false
	if (sheet.seconds<.0 or sheet.halted(up)) and not ready and kind in ["Arrive","Door","Next","Route","Regulator"]:
		sheet.hold(12.)
		line.refresh(rider.feet(),true,.0)
		line.ring(id)
		if kind in ["Arrive","Door"]:return step_off(id,coach)
		return true
	match kind:
		"Whistle":line.blow(id)
		"Bell":
			if ready:sheet.leave()
			line.ring(id)
		"Regulator":
			if ready:sheet.leave()
			elif sheet.brake:sheet.regulate(false,false)
			else:sheet.regulate(not sheet.slow,false)
			line.effect(id,"lever")
		"Brake":
			sheet.brake=not sheet.brake
			line.effect(id,"brake" if sheet.brake else "lever")
		"Arrive","Door":
			if ready:return step_off(id,coach)
			if kind=="Door" and line.halt.askable(up):
				line.halt.ask(up)
				line.effect(id,"ticket",line.trains[id].cars[coach])
			else:change_view(id,sheet.until(up,WAY.RUN),false)
		"Berth":change_view(id,sheet.until(up,WAY.RUN),true)
		"Next","Route":
			if ready:
				if sheet.leave():line.ring(id)
			elif sheet.brake:
				sheet.regulate(false,false)
				line.effect(id,"lever")
			else:
				var road:WAY=line.trains[id].road
				var next:=road.next_view(sheet.seconds)
				change_view(id,sheet.until(up,WAY.RUN-8. if next.id=="dock" and sheet.seconds<WAY.RUN-9. else next.time),false)
		_: return false
	line.probe=.0
	return true

func _elapsed_time(seconds:float) -> void:
	var day:Node=line.clock
	if not day or day.paused:return
	var before:float=day.day*24.+day.hours
	day.advance(seconds)
	var gap:float=day.day*24.+day.hours-before
	if gap>1. and is_instance_valid(game.needs):game.needs.pass_time(gap)

func change_view(id:int,target:float,nap:bool) -> void:
	if line.cut or rider.train!=id or target<=sheet.seconds:return
	var destination:=KIT.station(line.trains[id].road.up)
	line.cut=true
	locked_before=rider.body.controls_locked
	rider.body.controls_locked=true
	resting=nap
	if nap:
		game.player_sleeping=true
		AUDIO.play_at(rider.body,"prop_blanket")
	curtain=COVER.new()
	curtain.name="RailwayFade"
	add_child(curtain)
	curtain.setup(game)
	if nap:curtain.show_text("Wake me in "+(destination if target>=WAY.RUN else str(line.HALT.TITLE)))
	await curtain._fade(1.,1.063 if nap else .29)
	if not _alive():_finish();return
	rider.hitch(line.trains)
	if rider.train!=id:_finish();return
	var elapsed:=target-sheet.seconds
	if nap:_elapsed_time(elapsed)
	line.advance_to(target)
	if not await SHUTDOWN.physics_frame(self):_finish();return
	var loader:=get_node_or_null("/root/ZoneManager")
	if loader:await loader.wait_until_idle()
	if not _alive():_finish();return
	# Wait until the nearer sections carry their sleepers and clips.
	var until:=Time.get_ticks_msec()+3080
	while not line.track.pending.is_empty() and Time.get_ticks_msec()<until:
		line.track.collect()
		if not await SHUTDOWN.frame(self):_finish();return
	if nap:
		if not await SHUTDOWN.seconds(self,.586):_finish();return
	await curtain.open_eyes(.847 if nap else .426)
	_finish()

func _alive() -> bool:
	return not SHUTDOWN.active and is_inside_tree() and not is_queued_for_deletion() \
		and is_instance_valid(line) and is_instance_valid(rider.body) and is_instance_valid(curtain)

func _finish() -> void:
	if is_instance_valid(curtain):curtain.queue_free()
	curtain=null
	if is_instance_valid(line):line.cut=false
	if resting and is_instance_valid(game):game.player_sleeping=false
	if is_instance_valid(rider.body):rider.body.controls_locked=locked_before
	resting=false

func _exit_tree() -> void:
	if is_instance_valid(curtain):_finish()
