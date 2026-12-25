extends RefCounted
## A short visual diversion. It borrows the listener point, never the
## conversation/interaction fields, the navigator, or a crowd tier.
var point:Node3D
var until:=0.
var where:=Vector3.INF
var why:=""
var looking_at:WeakRef
var task:WeakRef
var face_id:=-1
var duration:=0.
var elapsed:=0.
var onset:=0.
var first:=true


static func can_look(actor:Node3D)->bool:
	if actor.sleeping or actor.motion_paused or actor.is_held() or actor.is_hoof_held():return false
	if actor.is_being_petted() or actor.is_speaking():return false
	if actor.get("thrown")!=null and actor.thrown.active():return false
	if actor.get("water_escape")!=null and actor.water_escape.active:return false
	if is_instance_valid(actor.carry) and (actor.carry.active() if actor.carry.has_method("active") else actor.carry.active):return false
	if is_instance_valid(actor.boop_node) and actor.boop_node.get("finger_near")==true:return false
	if actor.has_meta(&"affection_active") or actor.has_meta(&"cuddle_active") or actor.has_meta(&"spa_client"):return false
	if actor.has_meta(&"express_passenger") or actor.has_meta(&"balloon_passenger"):return false
	var action:Node3D=actor.action_gaze_target
	if is_instance_valid(action) and not action.has_meta(&"glance_break"):return false
	return true


func start(actor:Node3D,at:Vector3,style:String,seconds:float)->bool:
	if not can_look(actor) or not at.is_finite() or not is_finite(seconds) or seconds<=0.:return false
	var person:Node3D=actor.conversation_target
	var action:Node3D=actor.action_gaze_target
	var important:=style in ["question","interrupt","disturbance","welcome","danger"]
	if (is_instance_valid(person) or is_instance_valid(action)) and not important:return false
	duration=clampf(seconds,.2,2.55)
	if is_instance_valid(person) or is_instance_valid(action):duration=minf(.79,duration)
	elapsed=0.
	onset=Time.get_ticks_msec()*.001
	until=onset+duration+.3
	why=style
	where=at
	looking_at=weakref(person) if is_instance_valid(person) else null
	task=weakref(action) if is_instance_valid(action) else null
	if not is_instance_valid(point):
		point=Node3D.new()
		point.name="PassingLook"
		actor.add_child(point)
	point.global_position=at
	first=true
	return true


func stop(actor:Node3D)->void:
	if face_id>=0 and is_instance_valid(actor.expressions):actor.expressions.end_notice(face_id)
	face_id=-1
	where=Vector3.INF
	why=""
	looking_at=null
	task=null


func target(actor:Node3D,delta:float)->Node3D:
	if not where.is_finite():return null
	elapsed+=delta
	if elapsed>duration or Time.get_ticks_msec()*.001>until or not can_look(actor) or not is_instance_valid(point):
		stop(actor)
		return null
	if (looking_at!=null and (looking_at.get_ref()==null or actor.conversation_target!=looking_at.get_ref())) or (looking_at==null and is_instance_valid(actor.conversation_target)):
		stop(actor)
		return null
	if (task!=null and (task.get_ref()==null or actor.action_gaze_target!=task.get_ref())) or (task==null and is_instance_valid(actor.action_gaze_target)):
		stop(actor)
		return null
	if first:
		first=false
		if actor.get("idle_twitches")!=null and actor.get("eye_motion")!=null:
			actor.idle_twitches.flick_ears(actor.eye_motion)
		if looking_at==null and task==null and actor.expressions!=null and actor.expressions.has_method("notice"):
			var face:=""
			match why:
				"question":face="confused"
				"welcome","greet":face="happy"
				"apology":face="shy"
				"danger","startle":face="surprised"
			if not face.is_empty():face_id=actor.expressions.notice(face)
	var at:=where
	var span:=minf(4.5,actor.listen_point().distance_to(at))
	var t:=elapsed/duration
	# The welcome dips once after finding the eyes. When surprised she
	# first lifts her chin. Targets still take the ordinary neck limits.
	if why=="welcome" or why=="greet":
		at.y-=span*.20*sin(PI*clampf((t-.27)/.44,0.,1.))
	elif why=="question" or why=="startle":
		at.y+=span*.145*sin(PI*clampf(t/.42,0.,1.))
	elif why=="apology":
		at.y-=span*.19*smoothstep(.14,.54,t)
	point.global_position=at
	return point

