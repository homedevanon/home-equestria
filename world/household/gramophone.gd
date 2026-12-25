extends Node3D
## One placed, hand-wound cabinet. Inputs go through the ordinary station
## router. The record never plays on a shelf or in a save being restored.
const ID:="goods:gramophone"
const EVENTS:=preload("res://world/ai/awareness_events/audible.gd")
const SFX:=preload("res://world/audio/interaction_sounds.gd")
const HOUSE:=preload("res://world/buildings/house_interior.gd")
const LIBRARY:=preload("res://world/household/records.gd")
var records:Array[Dictionary]=[]
const BELL:=Vector3(-.22,1.207,.033)
const SPEED:=TAU*78./60.
const LEAD_IN:=-.46889
const RUN_OUT:=-.78871
var model:Node3D
var disc:Node3D
var winder:Node3D
var needle:Node3D
var speaker:AudioStreamPlayer3D
var side:=0
var state:="ready"
var _motion:Tween
var _angle:=0.
var _height:=0.
var _spin:=0.
var _last:=0.

static func configure(item:RigidBody3D,placed:bool)->void:
	var unit:=item.get_node_or_null("RecordPlayer")
	if not placed:
		if is_instance_valid(unit):
			item.remove_child(unit)
			unit.queue_free()
		return
	if is_instance_valid(unit):return
	var wheel:=item.find_child("Winder",true,false) as Node3D
	if wheel==null:return
	var shell:=wheel.get_parent() as Node3D
	if not shell.has_node("Record") or not shell.has_node("Needle"):return
	var device:Node3D=load("res://world/household/gramophone.gd").new()
	device.name="RecordPlayer"
	device.model=shell
	device.winder=wheel
	device.needle=shell.get_node("Needle")
	device.disc=shell.get_node("Record")
	item.add_child(device)
	device.global_transform=shell.global_transform
	device.add_to_group("mechanics_station_nodes")
	device.add_to_group("record_players")


func _ready()->void:
	records=LIBRARY.catalogue()
	speaker=AudioStreamPlayer3D.new()
	speaker.name="Horn"
	speaker.position=BELL
	speaker.max_distance=13.
	speaker.unit_size=1.95
	speaker.volume_db=-9.
	speaker.attenuation_filter_cutoff_hz=7600.
	speaker.bus="SFX" if AudioServer.get_bus_index("SFX")>=0 else "Master"
	add_child(speaker)
	speaker.finished.connect(_finish)


func _connected()->bool:
	return is_inside_tree() and is_visible_in_tree() and is_instance_valid(model) and model.is_inside_tree() and not is_queued_for_deletion() and get_parent().freeze and not get_parent().is_queued_for_deletion() and not get_parent().get_meta("for_sale",false)


func _exit_tree()->void:
	if is_instance_valid(speaker):speaker.stop()
	if _motion!=null and _motion.is_valid():_motion.kill()
	if is_instance_valid(needle):needle.basis=Basis.IDENTITY
	if is_instance_valid(disc):disc.basis=Basis.IDENTITY
	if is_instance_valid(winder):winder.basis=Basis.IDENTITY


func _pose(angle:float,lift:float)->void:
	_angle=angle
	_height=lift
	needle.basis=Basis(Vector3.UP,angle)*Basis(Vector3.RIGHT,-lift)
	disc.basis=Basis(Vector3.UP,_spin)


func _wind(t:float)->void:
	var wind:=smoothstep(0.,.72,t)
	winder.rotation.x=-TAU*wind
	_spin=-SPEED*.5*pow(maxf(t-.25,0.),2.) if t<1.25 else -SPEED*(t-.75)
	_pose(LEAD_IN*smoothstep(.36,1.13,t),.24*smoothstep(.16,.38,t)*(1.-smoothstep(1.13,1.47,t)))


func _start_audio()->void:
	state="playing"
	speaker.play()
	_last=0.
	_lap()
	EVENTS.publish(self,"music",to_global(BELL))


func _lap()->void:
	var length:=speaker.stream.get_length()
	_motion=create_tween()
	_motion.tween_method(_play,0.,length,length)
	_motion.tween_interval(.4)
	_motion.tween_callback(_finish)


func _play(t:float)->void:
	_spin=fposmod(_spin-SPEED*(t-_last),TAU)
	_last=t
	_pose(lerpf(LEAD_IN,RUN_OUT,clampf(t/speaker.stream.get_length(),0.,1.)),0.)


func _finish()->void:
	if state not in ["playing","winding"]:return
	state="returning"
	if _motion!=null and _motion.is_valid():_motion.kill()
	speaker.stop()
	var start:=_angle
	var lift:=_height
	var offset:=_spin
	var turn:=winder.rotation.x
	_motion=create_tween()
	_motion.tween_method(func(t:float)->void:
		_spin=offset-SPEED*(t-.5*t*t)
		winder.rotation.x=lerp_angle(turn,0.,smoothstep(.0,.28,t))
		_pose(lerpf(start,0.,smoothstep(.21,.76,t)),lerpf(lift,.24,smoothstep(0.,.19,t))*(1.-smoothstep(.78,1.,t)))
	,0.,1.,1.)
	_motion.tween_callback(func()->void:
		state="ready"
		speaker.stream=null)
## The property owner can request one operation on one nearby cabinet.
## No persistent routine or ambient listener acquires these controls.
static func permission(words:String)->String:
	var line:=" ".join(words.to_lower().strip_edges().split(" ",false))
	if line.length()>128 or "\n" in words:return ""
	var match_line:=RegEx.create_from_string(r"^(?:(?:can|could|would|will) you |please )*(?:(?:for me|for us) )?(play|put on|put|start|wind|turn on|switch on|turn off|switch off|stop|change|flip)(?: up)? (?:some |a |the |this |that |my )?(music|record|gramophone|record player|song|disc)( on)?(?: for (?:me|us))?(?:,? please)?[?!.]*$").search(line)
	if match_line==null or (match_line.get_string(1)=="put")!=(match_line.get_string(3)!=""):return ""
	match match_line.get_string(1):
		"stop","turn off","switch off":return "stop_record"
		"change","flip":return "change_record"
	return "play_record"


func _permit(id:String,action:String,consume:=false)->bool:
	if id=="player":return true
	var service:=get_tree().get_first_node_in_group("pony_companions")
	if not is_instance_valid(service) or not service.allowed("music") or not service.allowed("stations"):return false
	var run:RefCounted=service.runs.get(id)
	if run==null or run.origin!="request" or run.music_control!=action or run.spoken_turn<0 or run.retries>0 or run.spoken_group or run.asked_aloud or not run.matches():return false
	var person:Node3D=service.player()
	var pony:Node3D=run.actor
	if not is_instance_valid(pony) or not is_instance_valid(person) or service.interrupted(id,pony) or not service.awake():return false
	if global_position.distance_squared_to(person.global_position)>36. or global_position.distance_squared_to(pony.global_position)>5.76:return false
	var room:=HOUSE.at(get_tree(),global_position)
	if HOUSE.at(get_tree(),pony.global_position)!=room or HOUSE.at(get_tree(),person.global_position)!=room:return false
	if consume:run.music_control=""
	return true


func _free()->bool:
	for unit in get_tree().get_nodes_in_group("record_players"):
		if unit!=self and is_instance_valid(unit) and unit.state!="ready" and unit.global_position.distance_squared_to(global_position)<144. and HOUSE.at(get_tree(),unit.global_position)==HOUSE.at(get_tree(),global_position):return false
	return true


func station_entries(id:String)->Array:
	if not _connected():return []
	var choices:=[]
	var verbs:=["play_record","change_record"] if state=="ready" else ["stop_record"] if state in ["playing","winding"] else []
	for verb:String in verbs:
		if verb=="change_record" and records.size()<2:continue
		choices.append({"action":verb,"mode":"local" if _permit(id,verb) else "player","available":not records.is_empty() and (verb!="play_record" or _free())})
	return [{"key":"turntable","kind":"station","point":to_global(Vector3(.084,.78,.319)),
		"front":to_global(Vector3(0.,0.,1.09)),"choices":choices,
		"facts":{"type":"gramophone","item":"record_%d"%(side+1) if not records.is_empty() else "none","state":state if not records.is_empty() else "empty","owner":"player","count":records.size(),"ready":state=="ready" and not records.is_empty()}}]


func station_apply(id:String,key:String,verb:String)->String:
	if not _connected() or key!="turntable":return "removed"
	if not _permit(id,verb):return "ask_first"
	if verb=="stop_record":
		if state not in ["playing","winding"]:return "already_still"
		_permit(id,verb,true)
		_finish()
		return ""
	if state!="ready":return "busy"
	if records.is_empty():return "empty"
	if verb=="change_record":
		if records.size()<2:return "no_other_record"
		_permit(id,verb,true)
		_change()
		return ""
	if verb!="play_record" or not _free():return "unavailable"
	var song:=LIBRARY.open_record(records[side])
	if song==null or song.get_length()<=0.:return "unavailable"
	if not _permit(id,verb,true):return "ask_first"
	state="winding"
	speaker.stream=song
	SFX.play_at(self,"prop_lamp")
	_motion=create_tween()
	_motion.tween_method(_wind,0.,1.48,1.48)
	_motion.tween_callback(_start_audio)
	return ""


func _change()->void:
	side=(side+1)%records.size()
	state="changing"
	SFX.play_at(self,"cover")
	var label:Color=[Color.WHITE,Color("ffb1a8"),Color("b9eeff"),Color("ffdaa1")][side%4]
	var dye:=disc.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	dye.albedo_color=label
	disc.set_surface_override_material(0,dye)
	_motion=create_tween()
	_motion.tween_interval(.35)
	_motion.tween_callback(func()->void:state="ready")


func _pick(ui:Node,hand:String)->Dictionary:
	if not _connected() or ui.hand_busy(hand):return {}
	var eye:=Vector3.INF
	var control:=Vector3(.054,.816,.264)
	var library:=Vector3(.0,.369,.193)
	var shelf:=false
	if hand=="desktop":
		var cam:=ui.camera as Camera3D
		if not is_instance_valid(cam):return {}
		eye=cam.global_position
		var from:=to_local(eye)
		var direct:=to_local(eye-cam.global_basis.z)-from
		if from.z<.262 or direct.z>=-.05:return {}
		var pos:=from+direct*((control.z-from.z)/direct.z)
		if pos.y<.605:
			pos=from+direct*((library.z-from.z)/direct.z)
			if absf(pos.x)>.195 or pos.y<.195 or pos.y>.517:return {}
			shelf=true
		elif pos.y>1.058 or pos.x<-.271 or pos.x>.448:return {}
	else:
		var sample:Dictionary=ui.hand_sample(hand)
		if not sample.get("active",false):return {}
		eye=sample.get("grip_position",sample.get("pose",Transform3D.IDENTITY).origin)
		if not eye.is_finite():return {}
		var pos:=to_local(eye)
		shelf=pos.y<.56
		if shelf:
			if absf(pos.x)>.21 or pos.y<.2 or absf(pos.z-.19)>.145:return {}
		elif absf(pos.y-.785)>.169 or absf(pos.z)>.332 or pos.x<-.271 or pos.x>.51:return {}
	var at:=to_global(library if shelf else control)
	if eye.distance_squared_to(at)>6.25:return {}
	var ray:=PhysicsRayQueryParameters3D.create(eye,at,1)
	var hit:=get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty() and hit.collider!=get_parent():return {}
	var choice:="play_record" if state=="ready" else "stop_record"
	if records.is_empty():return {"target":self,"point":at,"outline":disc,"action":"","text":"Add OGG or MP3 files to Music / Home Equestria / Records"}
	if shelf and state=="ready" and records.size()>1:choice="change_record"
	var title:String="Play "+records[side].label
	if choice=="change_record":title="Change to "+records[(side+1)%records.size()].label
	elif choice=="stop_record":title="Stop "+records[side].label
	if state=="changing":title="Changing record"
	elif state=="returning":title="Lifting the needle"
	elif choice=="play_record" and not _free():title="Another record is playing"
	return {"target":self,"point":at,"outline":disc,"action":choice,"text":("Click" if hand=="desktop" else "Grip")+" · "+title}


func station_hint(ui:Node,hand:String)->Dictionary:return _pick(ui,hand)


func station_use(ui:Node,hand:String,down:bool)->bool:
	if not down:return true
	var picked:=_pick(ui,hand)
	if picked.is_empty():return false
	if picked.action=="":return false
	station_apply("player","turntable",picked.action)
	return true
