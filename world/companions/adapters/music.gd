extends "res://world/companions/adapter.gd"
## The phrase is data. Timing, visible key travel, strings and spatial
## sound all stay on the room's existing instrument. Player input wins.
const FIX := preload("res://world/companions/fixtures.gd")
const NOTES := {"C":60,"D":62,"E":64,"F":65,"G":67,"A":69,"B":71,"C5":72,"rest":0}
const BEATS := {"slow":.51,"steady":.36,"quick":.24}
const PHRASE := ["C","E","G","C5","B","A","rest","G","E","D","C"]
var playing := {}
var quiet := {}
var personal := {}

func tools() -> Dictionary:
	return {"find_instrument":{"?kind":["piano","harp","any"]},
		"play":{"target":"handle","notes":{"notes":NOTES.keys()},"?pace":BEATS.keys()},
		"quiet_time":{"?seconds":Vector2(10.,600.)}}

func _spot(pony: Node3D, kind: String = "any") -> Node3D:
	return FIX.near(pony,[kind] if kind!="any" else ["piano","harp"],9.)

func _instrument(spot: Node3D) -> Node3D:
	if not is_instance_valid(spot) or not spot.is_inside_tree() or spot.is_queued_for_deletion(): return null
	var room := spot.get_parent()
	if not room.get("instruments") is Dictionary: return null
	return room.instruments.get(spot.get_meta("fixture_id",""))

func _available(spot: Node3D) -> bool:
	var instrument := _instrument(spot)
	return is_instance_valid(instrument) and not is_instance_valid(instrument.get("practice")) and not is_instance_valid(instrument.get("ensemble")) and not instrument.music_mode and not spot.has_meta("pony_music")

func invitations(_id: String, pony: Node3D) -> Array:
	var spot:=_spot(pony)
	if _available(spot) and FIX.usable(pony,spot) and FIX.usable(service.player(),spot,3.,true): return ["music"]
	return []

func choices(id: String, pony: Node3D) -> Dictionary:
	if playing.has(id): return {"verbs":["stop_music"],"stamp":playing[id].key,"distance":0.}
	if service.runs.has(id): return {}
	var spot:=_spot(pony)
	if not _available(spot) or not FIX.usable(pony,spot) or not FIX.usable(service.player(),spot,3.,true): return {}
	return {"verbs":["play_music"],"stamp":spot.get_instance_id(),"distance":spot.global_position.distance_to(pony.global_position)}

func choose(id: String, verb: String) -> bool:
	if verb=="stop_music":
		service.invalidate(id,"stopped")
		return true
	if verb=="quiet_company" or verb=="resume_talk":
		if not service.paired(id): return false
		if verb=="resume_talk": quiet.erase(id)
		else:
			quiet[id]=service.now+600.
			service.brain._cancel_background()
		service.hint.emit(id,"Quiet company · 10 minutes" if quiet.has(id) else "Quiet time over")
		service.trace(id,"quiet_time","started" if quiet.has(id) else "ended")
		return true
	var pony: Node3D=service.actor(id)
	var spot:=_spot(pony)
	if not _available(spot) or not FIX.usable(pony,spot): return false
	if not service.invite(id,"music"): return true
	quiet.erase(id)
	var t: Dictionary=service.ticket(id,"direct")
	if t.is_empty(): return false
	var token: String=t.view.issue("instrument",spot)
	var result: String=service.submit(t,{"version":1,"goal":"song","steps":[{"tool":"play","args":{"target":token,"notes":PHRASE}}]})
	if result!="ok": service.end_scope(id,"music")
	return result=="ok"

func predicates() -> Array: return ["quiet_now"]

func facts(id: String, _pony: Node3D) -> Dictionary:
	return {"quiet_now":quiet.has(id) or personal.has(id)}

func occupied(id: String) -> bool: return playing.has(id)

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	if quiet.has(id) or personal.has(id): return "Quiet company. No need to interrupt."
	var spot := _spot(pony)
	if _available(spot):
		return "Nearby "+str(spot.get_meta("action","instrument"))+". find_instrument then approach then play a short phrase. C4 to B4, C5 and rest. A phrase releases the instrument automatically."
	if service.paired(id): return "You can spend time quietly together."
	return ""

func available(id: String, pony: Node3D, _personal: bool) -> Dictionary:
	var menu:=tools()
	if not _available(_spot(pony)) or quiet.has(id) or personal.has(id):
		menu.erase("play")
		menu.erase("find_instrument")
	return menu

func _end(id: String, key: String) -> void:
	var row: Dictionary = playing.get(id,{})
	if row.get("key")!=key: return
	playing.erase(id)
	var pony: Node3D=row.actor.get_ref()
	var spot: Node3D=row.spot.get_ref()
	if spot!=null and spot.get_meta("pony_music","")==key:
		spot.remove_meta("pony_music")
		var room:=spot.get_parent()
		if room!=null and room.has_meta("company_music"):
			var group: Dictionary = room.get_meta("company_music")
			group.erase(key)
			if group.is_empty(): room.remove_meta("company_music")
	if pony!=null:
		if pony.has_method("set_action_gaze"): pony.set_action_gaze(null)
		FIX.release(pony,key)
	service.give_up(key)

# Playback always relinquishes its claim, including on interruption.
# An explicit release verifies that result. It cannot stop another song
# or operate on a guessed, replaced, or previously occupied instrument.
func confirm_release(run:RefCounted,info:Dictionary,handle:String)->Dictionary:
	var last:Dictionary=run.last_instrument
	if last.get("handle")!=handle or last.spot.get_ref()!=info.node or last.instrument.get_ref()!=_instrument(info.node):return fail("target_changed")
	if not FIX.usable(run.actor,info.node):return fail("out_of_reach")
	if not _available(info.node) or playing.has(run.id):return fail("busy")
	return ok(null,"already_released")


func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var args: Dictionary=op.args
	var id: String=run.id
	if op.tool=="quiet_time":
		personal[id]=service.now+float(args.get("seconds",600.))
		return ok(null,"resting")
	if quiet.has(id): return fail("declined")
	if op.tool=="find_instrument":
		var spot := _spot(run.actor,args.get("kind","any"))
		if not _available(spot): return fail("unavailable")
		var front:=FIX.stance(run.actor,spot)
		if not front.is_finite(): return fail("unreachable")
		return ok(run.view.issue("instrument",spot,{"front":front}),"found")
	run.last_instrument={}
	var info: Dictionary=run.view.resolve(args.target,"instrument")
	if info.is_empty(): return fail("target_changed")
	var spot: Node3D=info.node
	if not _available(spot): return fail("busy")
	if not FIX.usable(run.actor,spot): return fail("out_of_reach")
	var instrument:=_instrument(spot)
	var audible:=false
	for note: String in args.notes:
		if note=="rest": continue
		if not instrument.keys.has(NOTES[note]): return fail("unavailable")
		audible=true
	if not audible: return fail("no_notes")
	if not service.claim(["instrument_"+str(spot.get_instance_id())],id,op.key,18.): return fail("occupied")
	if not FIX.take(run.actor,spot,op.key): return fail("busy")
	personal.erase(id)
	var room := spot.get_parent()
	if not room.has_meta("company_music"): room.set_meta("company_music",{})
	room.get_meta("company_music")[op.key]=true
	spot.set_meta("pony_music",op.key)
	playing[id]={"actor":weakref(run.actor),"spot":weakref(spot),"instrument":weakref(instrument),"key":op.key}
	op.strikes = instrument.strikes
	op.index = 0
	op.beat = BEATS[args.get("pace","steady")]
	op.next = service.now+.42
	op.deadline = service.now+17.
	return pending()

func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	var row: Dictionary=playing.get(run.id,{})
	if row.get("key")!=op.key: return fail("cancelled")
	var spot: Node3D=row.spot.get_ref()
	var instrument:=_instrument(spot)
	if not is_instance_valid(instrument) or not FIX.usable(run.actor,spot): return fail("out_of_reach")
	if row.instrument.get_ref()!=instrument or spot.get_meta("pony_music","")!=op.key:return fail("superseded")
	if instrument.music_mode or instrument.strikes!=op.strikes or not FIX.face(run.actor,spot,op.key): return fail("superseded")
	if service.now<op.next: return pending()
	if op.index>=op.args.notes.size():
		_end(run.id,op.key)
		run.last_instrument={"spot":row.spot,"instrument":row.instrument,"handle":op.args.target}
		return ok(null,"played")
	var key: int=NOTES[op.args.notes[op.index]]
	if key!=0:
		if not instrument.play(key,.76 if op.index%4==0 else .54): return fail("unavailable")
		op.strikes+=1
		if run.actor.has_method("set_action_gaze"): run.actor.set_action_gaze(instrument.keys[key].node)
	op.index+=1
	op.next=maxf(service.now+.13,op.next+op.beat)
	return pending()

func cancel(run: RefCounted, op: Dictionary) -> void: _end(run.id,op.key)

func end_activity(id: String, scope: String) -> void:
	if scope=="music" and playing.has(id): _end(id,playing[id].key)

func settled(run: RefCounted, _result: String) -> void:
	if run.activity=="music": service.end_scope(run.id,"music")

func release(id: String, _actor: Node3D, reason: String) -> void:
	if playing.has(id): _end(id,playing[id].key)
	personal.erase(id)
	if reason!="superseded": quiet.erase(id)

func tick(now: float) -> void:
	for id in quiet.keys():
		if now>=quiet[id] or not service.paired(id): quiet.erase(id)
	for id in personal.keys():
		if now>=personal[id]: personal.erase(id)

func restore(_raw: Dictionary) -> void:
	for id in playing.keys(): _end(id,playing[id].key)
	quiet.clear()
	personal.clear()
