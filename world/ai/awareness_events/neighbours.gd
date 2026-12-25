extends RefCounted
## Cheap occupancy deltas feed the existing senses. No proximity dialogue,
## LOD pins, request to a model, mesh scan or full observer sample here.
const POLICY:=preload("res://world/ai/awareness_events/thresholds.gd")
const LOG:=preload("res://world/ai/awareness_events/witness_log.gd")
const CELL:=10.
const RANGE2:=CELL*CELL
const PER_BEAT:=16
const PER_RAY:=9
const MAX_WAIT:=48
const MAX_OBSERVERS:=6
const MAX_TRACKS:=256
const VISIT_GAP:=8.
const ACTIONS:={"garden":"repairing","read":"reading","cook":"cooking","wash":"washing","hold_open":"holding_door",
	"bathe":"bathing","play":"playing_music","play_music":"playing_music","drink":"drinking","eat":"eating"}
var feet:=preload("res://world/ai/awareness_events/footfalls.gd").new()
var service:Node
var senses:RefCounted
var access:=POLICY.new()
var book:=LOG.new()
var enabled:=true
var trace:Callable
var counts:={}
var _slots:={}
var _grid:={}
var _jobs:=[]
var _pending:={}
var _active:={}
var _repeat:={}
var _crowd:={}
var _cursor:=0
var _last:=-INF
var _purge:=0.
var _rays:=0
var _serial:int=0
var _directions:={}
var _approaching:={}
var _retreat:={}


func bind(owner:Node,vision:RefCounted)->void:
	service=owner
	senses=vision
	access.bind(owner)
	book.service=owner
	senses.nearby=weakref(self)
	metrics()


func metrics()->void:
	counts={"ticks":0,"slots":0,"rays":0,"checks":0,"peak_rays":0,"transitions":0,
		"heard":0,"witnessed":0,"observed":0,"acknowledged":0,"suppressed":0,"departures":0,
		"repeat":0,"late":0,"interruptions":0,"resumes":0,"knocks":0,"wake":0,
		"queue_peak":0,"evicted":0,"cost_us":0,"worst_us":0,"budget":0,"withdrawals":0}


func _record(id:String,kind:String,detail:String,other:="",extra:Variant=null)->void:
	if trace.is_valid():trace.call({"time":snappedf(service.now,.001),"id":id,"event":kind,"why":detail,"other":other,"extra":extra})


func _object(id:String)->Node3D:
	if id=="player":return service.game.get("player") as Node3D
	return service.actor(id)


func _target(id:String)->Node3D:
	if id=="player":return service.player()
	return service.actor(id)


func _cell(at:Vector3)->Vector2i:return Vector2i(floori(at.x/CELL),floori(at.z/CELL))


func _move(id:String,old:Dictionary,cell:Vector2i)->void:
	if old.has("cell"):
		if old.cell==cell:return
		_remove(id,old.cell)
	if not _grid.has(cell):_grid[cell]={}
	_grid[cell][id]=true


func _remove(id:String,cell:Vector2i)->void:
	if _grid.has(cell):
		_grid[cell].erase(id)
		if _grid[cell].is_empty():_grid.erase(cell)


func _forget(id:String)->void:
	feet.forget(id)
	if _slots.has(id):_remove(id,_slots[id].cell)
	if _active.has(id):_end(id,"unloaded")
	if _retreat.has(id):_release(id,"unloaded")
	_slots.erase(id)
	_pending.erase(id)
	_directions.erase(id)
	_approaching.erase(id)
	_retreat.erase(id)
	book.forget(id)


func clear()->void:
	for id:String in _active.keys():_end(id,"reset")
	for id:String in _retreat.keys():_release(id,"reset")
	for pool:Dictionary in [_slots,_grid,_pending,_repeat,_crowd,_directions,_approaching,access.permissions]:
		pool.clear()
	_jobs.clear()
	book.clear()
	feet.clear()
	_crown=Vector3.INF
	_head_ref=null
	_next_head=0.
	_last=-INF
	_cursor=0
	_purge=0.


func _able(node:Node3D)->bool:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion():return false
	if node.get("sleeping")==true or node.has_meta("express_passenger") or node.has_meta("balloon_passenger"):return false
	return true


func _visible(who:Node3D,other:Node3D)->bool:
	if not _able(who) or not is_instance_valid(other) or not other.is_inside_tree() or other.is_queued_for_deletion():return false
	if who.global_position.distance_squared_to(other.global_position)>RANGE2:return false
	if _rays>=PER_RAY:return false
	counts.checks+=1
	var before:int=senses.last_ray_count
	var yes:bool=senses.sees_peer(who,other)
	_rays+=senses.last_ray_count-before
	return yes


func _activity(id:String,node:Node3D,home:Node3D)->String:
	if node.get("sleeping")==true:return ""
	if POLICY.urgent(node):return "in_danger"
	if node.has_meta("awareness_activity"):
		var action:Variant=node.get_meta("awareness_activity")
		if action in ["repairing","playing_music","reading","cooking","hammering","in_danger","signing_the_register"]:return action
	var run:RefCounted=service.runs.get(id)
	if run!=null and not run.op.is_empty():
		var key:String=run.op.get("tool","")
		if ACTIONS.has(key):
			if key=="garden" and not run.op.has("working"):return ""
			if key=="cook" and not run.op.has("ready"):return ""
			if key=="garden" and run.op.args.get("job")=="water":return "watering"
			return ACTIONS[key]
	if node.has_meta(&"cuddle_active") or node.has_meta(&"affection_active"):return ""
	if is_instance_valid(home) and node is CharacterBody3D:
		if Vector2(node.velocity.x,node.velocity.z).length_squared()>12.25:return "running_inside"
		if node.get("flight")!=null and node.flight.active():return "flying_inside"
	if node.is_in_group(&"sim_ponies") and node.has_method("is_held") and node.is_held():return "being_carried"
	return ""


func _scan(id:String)->void:
	var p:=_object(id)
	if not is_instance_valid(p) or not p.is_inside_tree() or p.is_queued_for_deletion() or p.has_meta(&"balloon_passenger") or p.has_meta(&"express_passenger"):
		if _slots.has(id):_forget(id)
		return
	var point:=p.global_position
	if not point.is_finite():return
	counts.slots+=1
	var slot:Dictionary=_slots.get(id,{})
	var cell:=_cell(point)
	var first:=slot.is_empty()
	if not first and (slot.ref.get_ref()!=p or point.distance_squared_to(slot.at)>12.25 or service.now-slot.seen>2.4 or (slot.key!="street" and not is_instance_valid(slot.home))):
		# An unloaded/recreated resident or a sudden relocation establishes
		# occupancy silently. It is never a departure or a first encounter.
		_forget(id)
		slot={}
		first=true
	if first and _slots.size()>=MAX_TRACKS:return
	_move(id,slot,cell)
	var home:Node3D
	var area:String
	if not first and point.distance_squared_to(slot.sample)<.0004 and service.now-slot.checked<1.8:
		# The room can be gone with its zone (a home in the sky city).
		home=slot.current if is_instance_valid(slot.current) else null
		area=slot.part
	else:
		home=access.at(p,point)
		area=POLICY.level(home,point)
		slot.sample=point
		slot.checked=service.now
		slot.current=home
		slot.part=area
	var key:=POLICY.room_key(home,area)
	var action:=_activity(id,p,home)
	if first:
		if id!="player":feet.watch(id,p)
		slot.ref=weakref(p)
		slot.key=key
		slot.home=home
		slot.area=area
		slot.entered=service.now
		slot.action=action
		slot.next_activity=service.now+.5
		slot.next_pass=service.now+.5
		slot.from=point
	else:
		if key==slot.key:
			slot.erase("pending")
		elif key!=slot.get("pending",""):
			slot.pending=key
			slot.since=service.now
			slot.from=slot.at
		elif service.now-slot.since>=.1:
			var from:=str(slot.key)
			var to:=key
			var leaving:Node3D=slot.home if is_instance_valid(slot.home) else null
			var last_area:=str(slot.area)
			slot.key=key
			slot.home=home
			slot.area=area
			slot.entered=slot.since
			slot.erase("chat")
			slot.erase("pending")
			counts.transitions+=1
			if leaving!=null and last_area!="stairs":
				_change(id,p,leaving,last_area,from,true,slot.since,point,slot.from)
			if home!=null and area!="stairs":
				_change(id,p,home,area,to,false,slot.since,point,slot.from)
		if slot.action!=action:
			slot.action=action
			slot.next_activity=service.now
	slot.cell=cell
	slot.at=point
	slot.seen=service.now
	_slots[id]=slot
	if not action.is_empty() and service.now>=slot.next_activity:
		slot.next_activity=service.now+1.27
		_near_action(id,p,slot,action)
	elif not first and home==null and id!="player" and service.now>=slot.next_pass:
		slot.next_pass=service.now+1.02
		if p is CharacterBody3D and p.velocity.length_squared()>.035:_passing(id,p,point)


## Constant-size local grid. Never scan a town for each observer, or
## enumerate every pair when a restaurant fills.
func _near(point:Vector3,except:String,key:String,limit:int,only_friends:=false)->Array:
	var c:=_cell(point)
	var out:=[]
	var inspected:=0
	for offset:Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(-1,-1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(1,1)]:
		var cell:Vector2i=c+offset
		if not _grid.has(cell):continue
		for other:String in _grid[cell]:
			if other==except or other=="player":continue
			var slot:Dictionary=_slots[other]
			if key!="" and key!=slot.key:continue
			var d:=point.distance_squared_to(slot.at)
			if d>RANGE2:continue
			inspected+=1
			if not only_friends or (d<16. and access.friend_of(other,except)):
				var rank:=d
				if key!="" and is_instance_valid(slot.home) and access.resident(other,slot.home):rank-=120.
				var index:=out.size()
				while index>0 and out[index-1][0]>rank:index-=1
				if index<limit:
					out.insert(index,[rank,other])
					if out.size()>limit:out.pop_back()
			if inspected>=20:break
		if inspected>=20:break
	return out


func _enqueue(row:Dictionary)->void:
	if _jobs.size()>=MAX_WAIT:
		counts.evicted+=1
		if not row.get("urgent",false):return
		_jobs.pop_back()
	if row.get("urgent",false):_jobs.push_front(row)
	else:_jobs.append(row)
	counts.queue_peak=maxi(counts.queue_peak,_jobs.size())


func _change(id:String,p:Node3D,home:Node3D,area:String,key:String,leaving:bool,when:float,point:Vector3,from:Vector3)->void:
	var event:="departure" if leaving else "arrival"
	var mode:=access.mode(home,area)
	var seen:=_near(point,id,key,MAX_OBSERVERS)
	_record(id,"boundary",event,"",{"area":area,"mode":mode,"at":str(point),"observers":seen.size()})
	for pair:Array in seen:
		var host:String=pair[1]
		var resident:=access.resident(host,home)
		if not resident and pair[0]>38.44:continue
		_enqueue({"id":host,"other":id,"actor":weakref(p),"ref":_slots[host].ref,"event":event,
			"key":key,"area":area,"place":weakref(home),"at":point,"from":from,"when":when,"next":0.,
			"until":when+(.88 if leaving else 7.),"urgent":resident and mode!="public"})


func _near_action(id:String,p:Node3D,slot:Dictionary,action:String)->void:
	var uncommon:=action in ["running_inside","flying_inside","being_carried","in_danger"]
	for pair:Array in _near(slot.at,id,slot.key,3):
		var host:String=pair[1]
		if _slots[host].at.distance_squared_to(slot.at)>36.:continue
		var key:=host+"|"+id+"|"+action
		if _repeat.get(key,-1.)>service.now:continue
		_enqueue({"id":host,"other":id,"actor":weakref(p),"ref":_slots[host].ref,"event":"unusual" if uncommon else "activity",
			"key":slot.key,"activity":action,"when":service.now,"next":0.,"until":service.now+1.15,"urgent":uncommon})


func _passing(id:String,p:Node3D,at:Vector3)->void:
	var possible:=_near(at,id,"street",1,true)
	if possible.is_empty():return
	var host:String=possible[0][1]
	if _repeat.get(host+"|"+id+"|passing",-1.)>service.now:return
	_enqueue({"id":host,"other":id,"actor":weakref(p),"ref":_slots[host].ref,"event":"greeting",
		"key":"street","activity":"passing","when":service.now,"next":0.,"until":service.now+.7})



func _talking(actor:Node3D)->bool:
	return is_instance_valid(actor.get("conversation_target")) or (actor.has_method("is_speaking") and actor.is_speaking())


func _queue_look(id:String,other:String,row:Dictionary,style:String,priority:int,at:Vector3,wait:=.0)->void:
	if not _slots.has(id) or not at.is_finite():return
	var p:=_object(id)
	if not _able(p) or not p.has_method("notice_point"):
		_suppress(id,"no_current_body",other)
		return
	if _talking(p) and priority<3:
		_suppress(id,"busy",other)
		return
	# A single look per busy room beat. Major intrusions and personal
	# expectations outrank background customers and never face a crowd.
	var key:String=_slots[id].key
	if priority<3 and (_slots[id].get("cool",.0)>service.now or _active.has(id) or (key!="street" and _crowd.get(key,.0)>service.now)):
		_suppress(id,"selective",other)
		return
	if _pending.has(id) and _pending[id].priority>=priority:
		_suppress(id,"already_looking",other)
		return
	if priority<3 and key!="street":_crowd[key]=service.now+1.7
	var lag:=wait+.09+.14*_jitter(id,other)
	var duration:=.58+.21*_jitter(other,id)
	match style:
		"attend":duration=1.21
		"question","danger":duration=2.17
		"welcome":duration=1.71
		"interrupt":duration=.66
		"disturbance","greet","apology","startle":duration=1.18
	_pending[id]={"priority":priority,"row":row,"until":service.now+lag+.74,"due":service.now+lag,
		"other":other,"time":duration,"at":at,"style":style,"key":key,"ref":weakref(p)}
	_record(id,"pending",style,other,row.serial)


func _suppress(id:String,reason:String,other:="")->void:
	counts.suppressed+=1
	_record(id,"suppressed",reason,other)


func _jitter(a:String,b:String)->float:
	return float(absi(hash([a,b,access.today,_serial]))%1000)/1000.


func _observed(id:String,p:Node3D,kind:String,source:String,state:String,room:String,activity:String,other:String,target:Node3D,witnessed:bool)->Dictionary:
	var row:=book.add(id,p,kind,source,state,room,activity,other,target,witnessed)
	counts.observed+=1
	if witnessed:counts.witnessed+=1
	_record(id,kind,state,other,{"source":source,"area":room,"activity":activity,"witnessed":witnessed})
	if kind in ["arrival","knock","disturbance","sound"] and service.get("brain")!=null:
		service.brain.observed(id,p,row)
	return row


## A scheduled call is a reason to try for someone's attention. Both
## still need a real sightline. This job shares the normal per-beat
## ray allowance. No repeated ray polling in the day-plan handler.
func request_meeting(id:String,other:String,waiter:RefCounted)->void:
	if not enabled or id==other or not _slots.has(id) or not _slots.has(other):return
	if _slots[id].key!=_slots[other].key:return
	_enqueue({"id":id,"other":other,"ref":_slots[id].ref,"actor":_slots[other].ref,
		"event":"meeting","key":_slots[id].key,"waiter":weakref(waiter),
		"when":service.now,"until":service.now+.48,"next":0.})


func _heard_step(id:String,other:String,p:Node3D,body:Node3D)->void:
	if _rays>=PER_RAY or _active.has(id) or _pending.has(id) or _talking(p):return
	if p.global_position.distance_squared_to(body.global_position)>10.24:return
	var slot:Dictionary=_slots[id]
	if slot.get("listened",.0)>service.now or not _still_here(id,slot) or not _still_here(other,slot):return
	var at:=feet.source(other,body)
	if not at.is_finite():return
	var before:int=senses.last_ray_count
	var clear:bool=senses.clear_path(p,at,body)
	_rays+=senses.last_ray_count-before
	if not clear:return
	slot.listened=service.now+6.
	var row:=_observed(id,p,"sound","hearing","unknown",access.mode(slot.home,slot.area),"hoofsteps","",null,false)
	counts.heard+=1
	_queue_look(id,"",row,"disturbance",3,at)


func _meeting(job:Dictionary,p:Node3D,guest:Node3D)->bool:
	var waiter:RefCounted=job.waiter.get_ref()
	if waiter==null or waiter.met or not waiter.seeking or waiter.waiting:return true
	if _rays+2>PER_RAY:return false
	var id:String=job.id
	var other:String=job.other
	var slot:Dictionary=_slots[id]
	if p.global_position.distance_squared_to(guest.global_position)>7.84:return true
	if not _able(guest) or not _still_here(id,slot) or not _still_here(other,slot):return true
	if not access.may_enter(other,slot.home,slot.area) or _talking(p) or _talking(guest):return true
	if service.interrupted(id,p) or service.paired(id) or service.runs.has(id):return true
	if not _visible(p,guest):
		_heard_step(id,other,p,guest)
		return true
	if not _visible(guest,p):return true
	if p is CharacterBody3D and p.velocity.length_squared()>.58:return true
	waiter.met=true
	_record(id,"meeting","mutual_sight",other)
	# Avoid greeting somebody twice on the same arrival. Ordinary
	# passers-by may already have exchanged a glance on the way over.
	var mode:=access.mode(slot.home,slot.area)
	for actor:String in [id,other]:
		var target:=guest if actor==id else p
		var peer:=other if actor==id else id
		var observer:=p if actor==id else guest
		_repeat[actor+"|"+peer+"|passing"]=service.now+14.
		if _active.get(actor,{}).get("other")==peer or _pending.get(actor,{}).get("other")==peer:continue
		var already:=false
		for event:Dictionary in book.recent(actor,observer):
			if event.other==peer and event.when + 5.0 > service.now and event.state in ["expected","visiting"]:
				already=true
				break
		if already:continue
		var row:=_observed(actor,observer,"greeting","sight","meeting",mode,"",peer,target,true)
		_queue_look(actor,peer,row,"greet",3,senses.point(target),.22 if actor==other else 0.)
	return true


func _perceive(job:Dictionary)->bool:
	if job.event=="ambient_sound":return _sound_job(job)
	var id:String=job.id
	var other:String=job.other
	var p:=_object(id)
	var body:=_object(other)
	if not _able(p) or p!=job.ref.get_ref() or not is_instance_valid(body) or body!=job.actor.get_ref():return true
	if not _slots.has(id) or _slots[id].key!=job.key or not _slots.has(other):return true
	var guest:Dictionary=_slots[other]
	var exit:bool=job.event=="departure"
	if (guest.key==job.key)==exit:return true
	if not _still_here(id,_slots[id]) or (_still_here(other,_slots[id])==exit):
		_suppress(id,"crossing_changed",other)
		return true
	if job.event=="meeting":return _meeting(job,p,body)
	var at:=_target(other)
	if not is_instance_valid(at):return true
	var act:String=job.get("activity","")
	if act!="" and act!="passing" and guest.action!=act:return true
	var key:String=id+"|"+other+"|"+(act if not act.is_empty() else str(job.event)+job.key)
	if _repeat.get(key,.0)>service.now:
		counts.repeat+=1
		_suppress(id,"threshold_pacing",other)
		return true
	if not _visible(p,at):
		# No second attempt at having seen somebody leave. A later
		# sighting in the room is real, but is only 'noticed'.
		job.missed=true
		if job.event=="arrival" and other!="player" and access.mode(_slots[id].home,_slots[id].area)!="public":
			_heard_step(id,other,p,body)
		if exit or service.now+.24>=job.until:
			_suppress(id,"not_witnessed",other)
			return true
		job.next=service.now+.35
		return false
	var room:Node3D=_slots[id].home
	var mode:=access.mode(room,_slots[id].area)
	var target:Vector3=senses.point(at)
	if not act.is_empty():
		var kind:String=job.event
		_repeat[key]=service.now+14.
		if kind=="greeting" and _talking(p):return true
		var active:=_observed(id,p,kind,"sight","passing" if act=="passing" else "observed",mode,act,other,body,true)
		_queue_look(id,other,active,"startle" if kind=="unusual" else "glance",3 if kind=="unusual" else 1,target)
		return true
	if not is_instance_valid(room) or room!=job.place.get_ref():return true
	var recent:bool=not job.get("missed",false) and service.now-job.when<=.7 and body.global_position.distance_to(job.at)<=1.22
	if exit:
		if not recent:
			_suppress(id,"lost_sight_is_not_departure",other)
			return true
		_repeat[key]=service.now+VISIT_GAP
		counts.departures+=1
		var left:=_observed(id,p,"departure","sight","leaving",mode,"",other,body,true)
		_queue_look(id,other,left,"glance",1,target)
		return true
	var verdict:=access.reason(id,other,room,job.area)
	var urgent:bool=POLICY.urgent(body)
	if urgent:verdict="urgent"
	var personal:=verdict in ["expected","unexpected","after_hours","urgent"]
	var intrusion:=verdict in ["unexpected","after_hours"]
	var chat:=_talking(p)
	var kind:="interruption" if chat and personal else ("arrival" if recent else "noticed")
	if not recent:counts.late+=1
	_repeat[key]=service.now+VISIT_GAP
	var row:=_observed(id,p,kind,"sight",verdict,mode,guest.action,other,body,recent)
	# Notice a distant crossing right away. Reserve the social answer
	# until the caller actually comes within speaking distance. If they
	# pass by or turn back the room only saw a short look.
	var approaching:=personal and not chat and not urgent and other!="player" and p.global_position.distance_squared_to(body.global_position)>7.29
	if approaching and not _approaching.has(other) and _approaching.size()<MAX_OBSERVERS:
		_approaching[other]={"host":id,"key":job.key,"area":job.area,"host_body":weakref(p),"guest_body":weakref(body),
			"when":service.now,"row":row,"urgent":intrusion}
	else:approaching=false
	if personal:
		var style:="danger" if urgent else ("question" if intrusion else "welcome")
		_queue_look(id,other,row,"attend" if approaching else ("interrupt" if chat else style),4,target)
		if intrusion and other!="player" and not _directions.has(other):
			_directions[other]={"id":id,"key":job.key,"ref":weakref(body),"owner":weakref(p),"room":weakref(room),"area":job.area,
				"at":job.from,"due":service.now+1.25,"until":service.now+18.}
	else:
		_queue_look(id,other,row,"glance",2 if access.resident(id,room) else 1,target)
	# The caller makes her own observation. No private assessment is
	# sent over to her and nothing ever recruits a speaker.
	if other!="player" and _able(body) and _rays<PER_RAY and _visible(body,p):
		var response:="visiting" if verdict=="expected" else "present"
		if intrusion:response="uninvited"
		var met:=_observed(other,body,"visitor","sight",response,mode,"",id,p,false)
		if approaching:_approaching[other].visitor=met
		if personal or access.resident(id,room):
			var style:="attend" if approaching else ("apology" if intrusion else ("greet" if verdict=="expected" else "glance"))
			_queue_look(other,id,met,style,3 if personal else 1,senses.point(p),.27)
	return true


func _jobs_step()->void:
	var budget:=14
	for index:int in _jobs.size():
		if budget==0 or _rays>=PER_RAY:break
		var job:Dictionary=_jobs.pop_front()
		if service.now>job.until:
			_suppress(job.id,"expired",job.other)
			continue
		if service.now<job.next:
			_jobs.append(job)
			continue
		budget-=1
		if not _perceive(job):_jobs.append(job)
	if _rays>=PER_RAY:counts.budget+=1


## Her room as last seen, or null when it went with its zone since then. A freed node may not even be
## handed on as an argument.
static func _room(slot:Dictionary)->Node3D:
	return slot.home if is_instance_valid(slot.home) else null


func _still_here(id:String,slot:Dictionary)->bool:
	var body:=_object(id)
	if not is_instance_valid(body):return false
	var home:=_room(slot)
	if home==null:return slot.key=="street" and access.at(body,body.global_position)==null
	return POLICY.inside(home,body.global_position) and POLICY.level(home,body.global_position)==slot.area


func _deliver(id:String,item:Dictionary)->void:
	var other:String=item.other
	var p:=_object(id)
	var row:Dictionary=item.row
	if not _able(p) or item.ref.get_ref()!=p or not _slots.has(id) or _slots[id].key!=item.key or not _still_here(id,_slots[id]):
		_suppress(id,"observer_changed",other)
		return
	if row.source=="sight":
		var body:=_object(other)
		var target:=_target(other)
		var gone:bool=row.kind=="departure"
		if body==null or not row.has("body") or body!=row.body.get_ref() or not _slots.has(other) or not is_instance_valid(target):
			_suppress(id,"gone",other)
			return
		# An open doorway can separate a witness from the person she
		# just warned. Never follow a target that has left the hazard.
		var risk:bool=row.state=="headroom"
		if (risk and item.at.distance_squared_to(target.global_position)>1.44) or (not risk and gone==_still_here(other,_slots[id])) or not _visible(p,target):
			_suppress(id,"left_before_reply",other)
			return
		if row.state in ["expected","unexpected","after_hours","customer"] and row.state!=access.reason(id,other,_slots[id].home,_slots[id].area):
			_suppress(id,"permission_changed",other)
			return
		if row.kind=="visitor" and row.state in ["visiting","uninvited"]:
			var owner_verdict:=access.reason(other,id,_slots[id].home,_slots[id].area)
			if (row.state=="visiting" and owner_verdict!="expected") or (row.state=="uninvited" and owner_verdict not in ["unexpected","after_hours"]):
				_suppress(id,"permission_changed",other)
				return
		if row.state=="urgent" and not POLICY.urgent(body):
			_suppress(id,"out_of_danger",other)
			return
		if not risk and row.kind in ["activity","unusual"] and _activity(other,body,_slots[id].home)!=row.activity:
			_suppress(id,"activity_ended",other)
			return
		item.at=senses.point(target)
	if _active.has(id):
		if _active[id].priority>=item.priority:
			_suppress(id,"attention_in_use",other)
			return
		_end(id,"more_important")
	if not p.notice_point(item.at,item.style,item.time):
		_suppress(id,"physical_commitment",other)
		return
	_slots[id].cool=service.now+3.6+_jitter(id,other)
	var lasting:float=p.social_look.duration
	item.until=service.now+lasting
	item.track=service.now+.19
	item.pause=_talking(p)
	_active[id]=item
	if item.pause:counts.interruptions+=1
	elif item.style in ["attend","welcome","question","danger","greet","apology","disturbance"]:
		_turn_if_free(id,p,item)
	counts.acknowledged+=1
	_record(id,"look",item.style,other,{"latency":snappedf(service.now-row.when,.01),"length":lasting,"interruption":item.pause})


## A stationary observer can make a short turn toward a personal
## visitor. Never turn somebody steering, sitting, reading or already
## facing a chosen point. The navigator and its stepping clip own yaw.
func _turn_if_free(id:String,actor:Node3D,item:Dictionary)->void:
	if service.interrupted(id,actor) or service.paired(id) or service.runs.has(id):return
	if not actor is CharacterBody3D or actor.velocity.length_squared()>.025 or actor.has_meta("seated") or actor.has_meta("seating"):return
	if actor.get("posture")!=null and actor.posture.active():return
	if is_instance_valid(actor.get("action_gaze_target")) or is_instance_valid(actor.get("conversation_target")):return
	var nav:=actor.get_node_or_null("Navigator")
	if nav==null or nav.get("_has_target")!=false or not "face_point" in nav or nav.face_point.is_finite():return
	if is_instance_valid(nav.get("_follow_target")) or str(nav.get("reserved_by"))!="":return
	var offset:Vector3=item.at-actor.global_position
	offset.y=0.
	if offset.length_squared()<.35:return
	var ahead:Vector3=-actor.global_basis.z.normalized()
	var angle:=ahead.signed_angle_to(offset.normalized(),Vector3.UP)
	if absf(angle)<.33 or (absf(angle)>2.15 and item.style!="disturbance"):return
	var arc:=1.42 if item.style=="disturbance" else .87
	item.turn=actor.global_position+ahead.rotated(Vector3.UP,clampf(angle*.64,-arc,arc))*2.
	item.nav=weakref(nav)
	nav.face_point=item.turn


func _end(id:String,reason:String)->void:
	var item:Dictionary=_active[id]
	var p:Node3D=item.ref.get_ref()
	if item.has("nav"):
		var nav:Node=item.nav.get_ref()
		if is_instance_valid(nav) and nav.face_point==item.turn:nav.face_point=Vector3.INF
	if is_instance_valid(p) and p.get("social_look")!=null:p.social_look.stop(p)
	_active.erase(id)
	counts.resumes+=1
	_record(id,"resume",reason,item.other,{"conversation":_talking(p) if is_instance_valid(p) else false})


func _eyes()->void:
	for id:String in _active.keys():
		var item:Dictionary=_active[id]
		var p:=_object(id)
		if not _able(p) or p!=item.ref.get_ref() or p.get("social_look")==null or not p.social_look.where.is_finite() or service.now>=item.until:
			_end(id,"released")
			continue
		if item.has("nav") and (p.get("action_gaze_target")!=null or p.get("conversation_target")!=null or service.interrupted(id,p)):
			_end(id,"commitment")
			continue
		if item.row.source!="sight" or service.now<item.track:continue
		var target:=_target(item.other)
		if not is_instance_valid(target) or not is_instance_valid(item.row.body.get_ref()) or _object(item.other)!=item.row.body.get_ref():
			_end(id,"gone")
			continue
		if _rays>=PER_RAY:continue
		item.track=service.now+.2
		if not _visible(p,target):
			_end(id,"lost_sight")
			continue
		p.social_look.where=senses.point(target)
	for id:String in _pending.keys():
		var item:Dictionary=_pending[id]
		if item.until<=service.now:
			_pending.erase(id)
			_suppress(id,"missed_moment",item.other)
			continue
		if service.now<item.due or _rays>=PER_RAY:continue
		_pending.erase(id)
		_deliver(id,item)



## The door is the sound source. A closed door muffles sound but never
## supplies a caller ID, even if its visitor has a pending invitation.
## A visitor actually trying the handle can ask for room. No claim
## about a stranger beyond a closed door or the content of her errand.
func blocked_door(pony:Node3D,door:Node3D,other:Node)->void:
	if not enabled or not is_instance_valid(service) or not is_instance_valid(service.game):return
	if not is_instance_valid(other) or other!=service.game.get("player"):return
	if not is_instance_valid(door) or not _able(pony) or _talking(pony):return
	if pony.global_position.distance_squared_to(door.global_position)>36.:return
	var eye:Node3D=service.player()
	if not is_instance_valid(eye) or eye.global_position.distance_squared_to(door.global_position)>20.:return
	if service.now<float(_repeat.get("door:player",-INF)):return
	var identity:Variant=pony.get("identity")
	if identity==null:return
	var id:=str(identity.get("id"))
	if id.is_empty() or service.actor(id)!=pony:return
	# They share the leaf. A wall between either actor and its handle
	# prevents a call across the wall. The visitor needn't see a face.
	var handle:Vector3=door.handle_world()
	if not senses.clear_path(eye,handle,door) or not senses.clear_path(pony,handle,door):return
	_repeat["door:player"]=service.now+25.
	_record(id,"request_space","blocked_leaf","player")
	service.hint.emit(id,"Could you make a little room for the door?")

func knock(door:Node3D)->void:
	if not enabled or not is_instance_valid(door) or not door.is_inside_tree():return
	var home:Node3D
	for candidate:Node3D in door.get_tree().get_nodes_in_group("house_interiors"):
		if candidate.has_method("door") and candidate.door()==door:
			home=candidate
			break
	if home==null:return
	var at:Vector3=door.handle_world() if door.has_method("handle_world") else door.global_position+Vector3.UP
	counts.knocks+=1
	noise(home,at,"knocking",true)


## Only a played instrument or an actual ring calls this path. Charge
## the visibility test to the same beat as arrival and departure checks.
func sound_at(emitter:Node3D,what:String,at:Vector3,reach:float)->void:
	if not enabled or _slots.is_empty() or not is_instance_valid(service.game) or _jobs.size()>=MAX_WAIT:return
	var stamp:="emitter|"+what+str(emitter.get_instance_id())
	if _repeat.get(stamp,.0)>service.now:return
	_repeat[stamp]=service.now+(7. if what=="music" else 2.5)
	var near:=_near(at,"","",MAX_OBSERVERS)
	if near.is_empty():return
	var room:Node3D=access.at(emitter,at)
	var key:=POLICY.room_key(room,POLICY.level(room,at))
	for pair:Array in near:
		var id:String=pair[1]
		var slot:Dictionary=_slots[id]
		if slot.key!=key or slot.at.distance_squared_to(at)>reach*reach:continue
		if not _able(_object(id)):continue
		_enqueue({"event":"ambient_sound","id":id,"other":"","key":key,"ref":slot.ref,
			"source":weakref(emitter),"activity":what,"point":at,"reach":reach,"next":.0,"until":service.now+.43})


func _sound_job(job:Dictionary)->bool:
	var id:String=job.id
	var p:=_object(id)
	if not _able(p) or p!=job.ref.get_ref() or not p.is_visible_in_tree() or not _slots.has(id):return true
	var slot:Dictionary=_slots[id]
	var source:Node3D=job.source.get_ref()
	if not is_instance_valid(source) or not source.is_inside_tree() or source.is_queued_for_deletion() or not source.is_visible_in_tree():return true
	if slot.key!=job.key or p.get_world_3d()!=source.get_world_3d() or source.global_position.distance_squared_to(job.point)>12.25:return true
	var stamp:String="heard|"+job.activity+"|"+id
	if _repeat.get(stamp,.0)>service.now:return true
	if p.global_position.distance_to(job.point)>job.reach or not _still_here(id,slot):return true
	_rays+=1
	if not senses.clear_path(p,job.point,source):return true
	_repeat[stamp]=service.now+3.5
	var row:=_observed(id,p,"sound","hearing","unknown",access.mode(slot.home,slot.area),job.activity,"",null,false)
	counts.heard+=1
	_queue_look(id,"",row,"glance",1,job.point,.12)
	return true


func noise(home:Node3D,at:Vector3,what:String,loud:=false)->void:
	if not enabled or not is_instance_valid(home) or not at.is_finite() or what not in ["knocking","hammering","music","crash"]:return
	var key:="sound"+str(home.get_instance_id())+what
	if _repeat.get(key,.0)>service.now:return
	_repeat[key]=service.now+2.2
	for pair:Array in _near(at,"","",MAX_OBSERVERS):
		var id:String=pair[1]
		var slot:Dictionary=_slots[id]
		var p:=_object(id)
		if slot.home!=home or not is_instance_valid(p) or not POLICY.inside(home,p.global_position):continue
		var distance:=p.global_position.distance_to(at)
		if distance>(10.0 if loud else 6.0):continue
		if slot.area not in ["floor","stairs"] and distance>5.75:continue
		if what!="knocking" and not senses.clear_path(p,at):continue
		var slept:bool=p.get("sleeping")==true
		if slept:
			if not loud or distance>5.65 or not access.resident(id,home):continue
			var night:Node=service.game.get_node_or_null("NightRest")
			if not is_instance_valid(night) or not night.has_method("wake_up") or not night.wake_up(id):continue
			counts.wake+=1
		var kind:="disturbance" if slept and what=="knocking" else ("knock" if what=="knocking" else "sound")
		var row:=_observed(id,p,kind,"hearing","unknown",access.mode(home,slot.area),what,"",null,false)
		counts.heard+=1
		if _able(p):_queue_look(id,"",row,"disturbance" if loud else "glance",3 if loud else 1,at,.1 if not slept else .38)


func _release(id:String,reason:String)->void:
	var row:Dictionary=_retreat[id]
	var driver:Node=row.nav.get_ref()
	if is_instance_valid(driver) and driver.command_owner==row.key:
		driver.stay()
		driver.command_owner=""
		driver.wander_enabled=row.wander
	_retreat.erase(id)
	_record(id,"withdraw_end",reason)


func _withdraw(id:String,info:Dictionary)->bool:
	var guest:=_object(id)
	var host:=_object(info.id)
	var home:Node3D=info.room.get_ref()
	if guest==null or host==null or guest!=info.ref.get_ref() or host!=info.owner.get_ref() or not is_instance_valid(home):return true
	if service.now>info.until or not _slots.has(id) or _slots[id].key!=info.key or not POLICY.inside(home,guest.global_position):return true
	if not access.resident(info.id,home) or access.may_enter(id,home,info.area):return true
	# A change of plan, a conversation or an urgent situation owns the
	# visitor. An incidental look may never steal movement from another job.
	if POLICY.urgent(guest) or _talking(guest) or service.paired(id) or service.runs.has(id):return true
	if service.interrupted(id,guest) or guest.get("motion_paused")==true:return true
	var nav:=guest.get_node_or_null("Navigator")
	if nav==null or not nav.has_method("go_to") or nav.get("_follow_target")!=null:return true
	var owner:=str(nav.command_owner)
	if not owner.is_empty() and not owner.begins_with("life:"):return false
	if nav.state not in [nav.State.IDLE,nav.State.ARRIVED,nav.State.BLOCKED,nav.State.UNREACHABLE] and not owner.begins_with("life:"):return false
	var dest:=Vector3.INF
	if info.area!="floor" and access.may_enter(id,home,"floor") and home.has_method("inside"):dest=home.inside()
	elif home.has_method("outside"):dest=home.outside()
	if not dest.is_finite():return true
	var key:="privacy:"+id
	nav.command_owner=key
	if nav.command_owner!=key:return true
	_retreat[id]={"nav":weakref(nav),"key":key,"until":service.now+46.,"room":info.room,"area":info.area,"wander":nav.wander_enabled}
	nav.wander_enabled=false
	nav.go_to(dest,nav.Gait.WALK,false)
	counts.withdrawals+=1
	_record(id,"withdraw","private_threshold",info.id)
	return true


func _receive(other:String,entry:Dictionary)->bool:
	var id:String=entry.host
	var p:=_object(id)
	var guest:=_object(other)
	if service.now-entry.when>15. or not _able(p) or not _able(guest) or not _slots.has(id) or not _slots.has(other):return true
	if entry.host_body.get_ref()!=p or entry.guest_body.get_ref()!=guest or _talking(p):return true
	var slot:Dictionary=_slots[id]
	if slot.key!=entry.key or _slots[other].key!=entry.key:return true
	if p.global_position.distance_squared_to(guest.global_position)>6.76 or _rays+2>PER_RAY:return false
	var consistent:bool=access.reason(id,other,_room(slot),entry.area)==entry.row.state
	if not consistent or not _still_here(other,slot) or not _still_here(id,slot):return true
	if not _visible(p,guest):return false
	_queue_look(id,other,entry.row,"question" if entry.urgent else "welcome",4,senses.point(guest))
	if _visible(guest,p):
		var note:Dictionary=entry.get("visitor",{})
		if note.is_empty():
			note=_observed(other,guest,"visitor","sight","uninvited" if entry.urgent else "visiting",access.mode(slot.home,entry.area),"",id,p,false)
		_queue_look(other,id,note,"apology" if entry.urgent else "greet",3,senses.point(p),.24)
	return true


func _movement()->void:
	for visitor:String in _approaching.keys():
		if _receive(visitor,_approaching[visitor]):_approaching.erase(visitor)
	for id:String in _directions.keys():
		var info:Dictionary=_directions[id]
		if info.due<=service.now and _withdraw(id,info):_directions.erase(id)
	for id:String in _retreat.keys():
		var info:Dictionary=_retreat[id]
		var nav:Node=info.nav.get_ref()
		if not is_instance_valid(nav) or nav.command_owner!=info.key:
			_release(id,"superseded")
		elif service.now>=info.until or not is_instance_valid(info.room.get_ref()) or access.may_enter(id,info.room.get_ref(),info.area):
			_release(id,"changed")
		elif nav.state in [nav.State.ARRIVED,nav.State.UNREACHABLE,nav.State.BLOCKED]:
			_release(id,"left" if nav.state==nav.State.ARRIVED else "blocked")


func _tidy()->void:
	_purge=service.now+1.8
	access.expire()
	for id:String in _slots.keys():
		if not is_instance_valid(_object(id)) or _slots[id].seen+3.6<service.now:_forget(id)
		elif book.records.has(id):book.recent(id,_object(id))
	for limits:Dictionary in [_crowd,_repeat]:
		for key:String in limits.keys():
			if limits[key]<service.now:limits.erase(key)


## Sample actual eye movement, so a turn of the camera while standing still
## cannot start a warning. Use this world's grid and the remaining ray budget.
const HEADROOM:=preload("res://world/ai/awareness_events/mind_your_head.gd")
var _crown:=Vector3.INF
var _head_ref:WeakRef
var _next_head:=0.

func _low_beam()->void:
	if service.now<_next_head:return
	_next_head=service.now+.14
	var eye:Node3D=service.player()
	if not is_instance_valid(eye) or not eye.is_inside_tree() or not eye.is_visible_in_tree():return
	var body:=_object("player")
	if not is_instance_valid(body) or not _able(body) or body.get("sleeping")==true:return
	var at:=eye.global_position
	if not at.is_finite():return
	var from:=_crown
	_crown=at
	if _head_ref==null or _head_ref.get_ref()!=eye:
		_head_ref=weakref(eye)
		return
	if not from.is_finite() or from.distance_squared_to(at)>2.25:return
	var movement:=at-from
	movement.y=0.
	if movement.length_squared()<.0016 or _rays>PER_RAY-4 or service.now<float(_repeat.get("low:player",-INF)):return
	var local:=_near(at,"player","",4)
	if local.is_empty() or float(local[0][0])>HEADROOM.RANGE_M*HEADROOM.RANGE_M:return
	var budget:={"left":PER_RAY-_rays-2}
	var found:=HEADROOM.probe(eye,movement.normalized(),budget)
	_rays=PER_RAY-2-int(budget.left)
	if found.is_empty():return
	for pair:Array in local:
		if _rays>PER_RAY-2:return
		var id:String=pair[1]
		var p:=_object(id)
		if not _able(p) or _talking(p) or p.get("motion_paused")==true or p.get("_held")==true:continue
		if p.global_position.distance_squared_to(at)>HEADROOM.RANGE_M*HEADROOM.RANGE_M:continue
		if not _visible(p,eye):continue
		_rays+=1
		if not senses.clear_path(p,found.at,found.object):continue
		_repeat["low:player"]=service.now+HEADROOM.COOLDOWN_S
		var name:String=found.kind
		var row:Dictionary=_observed(id,p,"unusual","sight","headroom",access.mode(_room(_slots[id]),_slots[id].area),"low_"+name,"player",body,true)
		_record(id,"warn",name,"player")
		_queue_look(id,"player",row,"attend",2,found.at)
		service.hint.emit(id,HEADROOM.LINES[name])
		break


func tick()->void:
	if not enabled or not is_instance_valid(service.game):return
	var pop:Node=service.game.get("population")
	if not is_instance_valid(pop) or not pop.get("live") is Dictionary:return
	var start:=Time.get_ticks_usec()
	access.update()
	var hour:=access.today*24.+access.hour
	if _last!=-INF and (hour<_last-.01 or hour>=_last+1.):clear()
	_last=hour
	counts.ticks+=1
	_serial+=1
	_rays=0
	if _purge<=service.now:_tidy()
	var keys:Array=pop.live.keys()
	var n:=keys.size()
	# A rolling slice of the streamed roster, no dependence on dialogue
	# participation. A rescanned slot still shares the navigator's cached
	# room shortlist. The grid limits work to a small local neighbourhood.
	for i:int in mini(n,PER_BEAT):
		_cursor%=n
		var key:Variant=keys[_cursor]
		_cursor+=1
		if key is String:_scan(key)
	if not service._manual_clock or is_instance_valid(service.game.get("player")):_scan("player")
	_low_beam()
	_eyes()
	if not _jobs.is_empty():_jobs_step()
	if not _approaching.is_empty() or not _directions.is_empty() or not _retreat.is_empty():_movement()
	counts.rays+=_rays
	counts.peak_rays=maxi(counts.peak_rays,_rays)
	var cost:=Time.get_ticks_usec()-start
	counts.cost_us+=cost
	counts.worst_us=maxi(counts.worst_us,cost)


## Save membership, never dialogue. Only addressed, audible members
## of the same player exchange can carry it over to the next line.
func chat_here(ids:Array)->void:
	for id:String in ids:
		if not _slots.has(id):continue
		var slot:Dictionary=_slots[id]
		slot.erase("chat")
		if ids.size()<2 or not _still_here(id,slot):continue
		var members:Dictionary={}
		for other:String in ids:
			if id==other or not _slots.has(other) or _slots[other].key!=slot.key:continue
			if _still_here(other,slot):members[other]=_slots[other].ref
		slot.chat=members


func shared_chat(first:String,other:String)->bool:
	var a:=_object(first)
	var b:=_object(other)
	if not is_instance_valid(a) or not is_instance_valid(b):return false
	var home:=access.at(a,a.global_position)
	var there:=access.at(b,b.global_position)
	var area:=POLICY.level(home,a.global_position)
	var part:=POLICY.level(there,b.global_position)
	if access.mode(home,area) in ["public","street"] and access.mode(there,part) in ["public","street"]:return true
	if home!=there or area!=part or not _slots.has(first) or not _slots.has(other):return false
	var key:=POLICY.room_key(home,area)
	if _slots[first].key!=key or _slots[other].key!=key:return false
	var one:WeakRef=_slots[first].get("chat",{}).get(other)
	var two:WeakRef=_slots[other].get("chat",{}).get(first)
	return one!=null and two!=null and one.get_ref()==b and two.get_ref()==a


func visible_subject(id:String,p:Node3D,row:Dictionary)->Node3D:
	if row.is_empty() or row.other=="" or not row.has("body") or not _able(p) or p!=_object(id):return null
	var other:=_object(row.other)
	var target:=_target(row.other)
	if other==null or other!=row.body.get_ref() or not is_instance_valid(target) or target.is_queued_for_deletion():return null
	if p.global_position.distance_squared_to(target.global_position)>RANGE2 or not senses.sees_peer(p,target):return null
	return target

