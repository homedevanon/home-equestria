extends StaticBody3D
## Public, mechanical controls only. The normal hand provider owns the
## player's ray. Other actors use the station registry and the exact same
## mechanism. A book, telescope, inventory or modal cannot be opted in.
const OPTIONS:=preload("res://world/mechanics/stations/station_choices.gd")
const MOVEMENT:=preload("res://world/household/motion.gd")
const AUDIO:=preload("res://world/audio/interaction_sounds.gd")
const SCORE:=preload("res://world/household/part_score.gd")
const EQUIPMENT:=["orrery","prism","ground_lens","optical","exhibit"]
const COLOURS:=["red","amber","gold","green","blue_green","blue","violet"]
var room:Node3D
var id:=""
var kind:=""
var concert:RefCounted


static func supports(row:Dictionary)->bool:
	return row.action in EQUIPMENT or row.action=="score" and row.get("recital") is Dictionary


func title()->String:
	if is_instance_valid(concert):return "Stop "+concert.title
	var source:Dictionary=SCORE.lookup(room.rows[id].recital)
	return "Play "+str(source.get("name","the score"))


func _exit_tree()->void:
	if is_instance_valid(concert):concert.stop()


func install(owner_room:Node3D,key:String)->void:
	room=owner_room
	id=key
	kind=room.rows[key].action
	add_to_group(OPTIONS.GROUP)
	if kind=="exhibit":_display(false)


func _current()->bool:
	if not is_inside_tree() or not is_instance_valid(room) or room.is_queued_for_deletion() or room.art.is_queued_for_deletion():return false
	if room!=get_parent() or self!=room.items.get(id) or is_queued_for_deletion():return false
	if room.rows.get(id,{}).get("action")!=kind or not room.art.has_meta("venue"):return false
	var unit:Variant=room.art.get_meta("venue")
	return room.doc.get("attrs",{}).get("workroom",{}).get("unit")==unit and room.addr=="cantertown:venue:"+str(unit)


func _option(actor:String)->Dictionary:
	var info:={"type":kind,"available":true}
	var verb:=""
	match kind:
		"score":
			var playing:=is_instance_valid(concert)
			info.state="playing" if playing else "stopped"
			info.available=concert.caller==actor if playing else SCORE.new().prepare(self,room.rows[id].recital)
			verb="deactivate" if playing else "activate"
		"orrery":
			var active:bool=room.active(id)
			info.state="running" if active else "stopped"
			verb="deactivate" if active else "activate"
		"prism","optical":
			info.state=COLOURS[posmod(int(room.state.get("#angle",0)),7)] if room.state.has("#angle") or room.state.get("#polish",0) else "unlit"
			verb="turn"
		"ground_lens":
			info.count=clampi(int(room.state.get("#polish",0)),0,3)
			info.ready=info.count==3
			info.available=not info.ready
			info.state=["cloudy","coarse","fine","clear"][info.count]
			verb="polish"
		"exhibit":
			info.state=room.rows[id].get("subject","display")
			info.count=_position()
			verb="turn"
		_:return {}
	return {"action":verb,"facts":info}


func station_entries(actor:String)->Array:
	if actor.is_empty() or actor=="player" or not _current():return []
	var action:=_option(actor)
	if action.is_empty():return []
	var row:Dictionary=room.rows[id]
	var height:=clampf(float(row.height),.44,1.46)
	var at:=to_global(Vector3(0.,height+.046,.0))
	var front:=to_global(Vector3(.0,.0,float(row.depth)*.5+.663))
	return [{"key":id.to_lower(),"kind":"station","node":self,"point":at,"front":front,
		"facts":action.facts,"choices":[{"action":action.action,"available":action.facts.available,"mode":"local"}]}]


func station_apply(actor:String,part:String,verb:String)->String:
	if actor=="" or actor=="player" or part!=id.to_lower() or not _current():return "target_changed"
	var now:=_option(actor)
	if now.is_empty() or now.action!=verb or not now.facts.available:return "unavailable"
	return "" if move_control(false,actor) else "unavailable"


func move_control(notify:bool,actor:="player")->bool:
	match kind:
		"score":
			if not _current():return false
			if is_instance_valid(concert):
				if actor!="player" and actor!=concert.caller:return false
				concert.stop()
				return true
			var session:=SCORE.new()
			if not session.prepare(self,room.rows[id].recital) or not session.start(actor):
				if notify:room.notice(id,"The instruments need to be free.")
				return false
			if notify:room.notice(id,session.title)
		"orrery":room.switch_orrery(id)
		"prism","ground_lens","optical":room.WORKSHOP.adjust_glass(room,id,notify)
		"exhibit":
			room.state["turn/"+id]=(_position()+1)%4
			_display(true)
			AUDIO.play_at(self,"cover")
			if notify:
				var facts:Variant=room.rows[id].get("caption",[])
				if facts is Array and facts.size()==4:room.notice(id,str(facts[_position()]))
		_:return false
	return true


func _position()->int:
	return posmod(int(room.state.get("turn/"+id,0)),4)


func _display(live:bool)->void:
	for part:Dictionary in room.parts[id]:
		if part.get("action")!="turntable":continue
		var pose:=MOVEMENT.pose(part.rest,Vector3.ZERO,Vector3.UP,PI*.5*_position())
		MOVEMENT.play(part.node,pose,.64 if live else 0.)
