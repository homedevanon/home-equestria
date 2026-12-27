extends "res://world/companions/adapter.gd"
## Travel consent covers a single departure. The Express alone owns the
## passenger list, moving supports, positions and saved carriage seats.
const ROUTE := preload("res://world/express/diagram.gd")
const KIT := preload("res://world/express/workshop.gd")
const TIMETABLE := preload("res://world/express/timetable.gd")
const SIGN := preload("res://world/express/departures.gd")
var requests := {}
var _next := 0.

func tools() -> Dictionary:
	return {"departure":{},"travel":{"?to":["valley","mountain"]}}

func _line() -> Node:
	var line: Node = game.get("express")
	return line if is_instance_valid(line) and line.get("initialized")==true else null

func _stop(pony: Node3D) -> String:
	var line := _line()
	if line==null or pony==null or pony.has_meta("express_passenger"): return ""
	if VIEW.near(pony,line.stops.low,36.): return "valley"
	if VIEW.near(pony,line.stops.high,42.): return "mountain"
	if VIEW.near(pony,_halt(line),36.): return "meadows"
	return ""

func _halt(line: Node) -> Node3D:
	return line.get("halt") as Node3D

func _to(pony: Node3D) -> String:
	match _stop(pony):
		"valley": return "mountain"
		"mountain": return "valley"
		"meadows": return "mountain" if _halt(_line()).next_up() else "valley"
	return ""

## Bind the proposal and the answer to the departure that was visible.
## At arrival the same incoming service changes direction and opens.
## No clock value, train ref or seat reservation is persisted.
func departure(pony: Node3D) -> Dictionary:
	var to := _to(pony)
	if to.is_empty(): return {}
	var line := _line()
	var sheet: RefCounted = line.sheet
	if _stop(pony)=="meadows":
		var up := to=="mountain"
		if sheet.halted(up) and not sheet.boarding(up): return {}
		var later: bool = not sheet.halted(up) and sheet.halts[up]<=sheet.seconds
		return {"station":"meadows","destination":to,"train":0 if (sheet.forward(0)!=later)==up else 1,
			"circuit":int(sheet.circuit)+int(later),"until":sheet.halts[up],
			"epoch":service.epoch,"line":line.get_instance_id()}
	if sheet.seconds >= TIMETABLE.SHUT and sheet.seconds < 0.: return {}
	var incoming: bool = sheet.seconds >= 0.
	var first: bool = sheet.forward(0) != incoming
	return {"station":"valley" if to=="mountain" else "mountain","destination":to,
		"train":0 if first==(to=="mountain") else 1,"circuit":int(sheet.circuit)+int(incoming),
		"epoch":service.epoch,"line":line.get_instance_id()}


func matches(pony: Node3D, ticket: Dictionary) -> bool:
	return not ticket.is_empty() and ticket==departure(pony)


## A pronoun in a spoken question can refer to a single departure
## just named by the player. Never infer a destination from vague talk
## about objects aboard the train or two competing routes.
const BOARD:=r"(?:take|catch|board|ride|(?:get|come|hop|step) on)"
const BOARDING:=r"(?:taking|catching|boarding|riding|(?:getting|coming|hopping|stepping) on)"
static var _proposal:=RegEx.create_from_string(
	r"^(?:(?:how|what) about (?:"+BOARDING+r" )?|(?:please )?(?:(?:can|could|should|shall|would|will) (?:we|you) (?:please )?|let's |do you want to )?(?:"+BOARD+"|"+BOARDING+r") )"+
	r"(?:the |a |this |that )?(?:next |current )?(?:train|express)(?: (up|down))?(?: (?:to|for) (canterlot|cantertown|ponyville|horseville|the capital|the valley))?(?: with me| together)?(?:,? please)?$")
static var _reference:=RegEx.create_from_string(
	r"^(?:(?:(?:could|can|may|would|should|shall|will) we|(?:do you want|want|would you like) to) "+BOARD+r"|(?:how|what) about "+BOARDING+r") (?:it|(?:this|that) one)(?: (?:together|with me))?$")


static func discussing(words:String,ticket:Dictionary)->bool:
	if ticket.is_empty() or words.length()>140:return false
	var to:String=ticket.get("destination","")
	if to not in ["mountain","valley"]:return false
	var text:String=preload("res://world/relationships/relationship_intent.gd").normalize(words)
	var parts:=_proposal.search(text)
	if parts==null:return false
	var direction:=parts.get_string(1)
	if direction!="" and (direction=="up")!=(to=="mountain"):return false
	var place:=parts.get_string(2)
	return place=="" or (place in ["canterlot","cantertown","the capital"])==(to=="mountain")


static func refers_to_departure(line:String,ticket:Dictionary)->bool:
	if not ticket.get("named_departure",false) or ticket.get("departure",{}).is_empty():return false
	var text:String=preload("res://world/relationships/relationship_intent.gd").normalize(line)
	return _reference.search(text)!=null


func _details(pony: Node3D) -> String:
	var line := _line()
	if line==null: return ""
	var sheet: RefCounted = line.sheet
	if pony.has_meta("express_passenger"): return line.situation(pony)
	var to := _to(pony)
	if to.is_empty(): return ""
	var label := KIT.station(to=="mountain")
	if _stop(pony)=="meadows":
		var up := to=="mountain"
		if sheet.standing!=0: return "Express to "+label+" ("+to+") is standing at the Meadows and departs in "+SIGN.clock_text(ceili(sheet.leaving()))+"."
		return "Express to "+label+" ("+to+") reaches the Meadows in "+SIGN.clock_text(ceili(_halt(line).lead(up)))+(". The bell was rung, so it will stop." if up in sheet.booked else ". It stops when someone rings the bell.")
	if sheet.open(): return "Express to "+label+" ("+to+") departs in "+SIGN.clock_text(ceili(-sheet.seconds))+"."
	if sheet.seconds<0.: return "Express to "+label+" ("+to+"), doors moving."
	return "Express to "+label+" ("+to+") arrives in "+SIGN.clock_text(ceili(ROUTE.RUN-sheet.seconds))+"."

func available(id: String, pony: Node3D, _personal: bool) -> Dictionary:
	var result := {"departure":{}}
	var to := _to(pony)
	if not to.is_empty() and (going(id) or (service.brain.may_interrupt() and not departure(pony).is_empty())): result.travel = {"?to":[to]}
	return result

func invitations(_id: String, pony: Node3D) -> Array:
	return ["journey"] if not departure(pony).is_empty() else []

func observe(id: String, pony: Node3D, _view: RefCounted) -> String:
	var info := _details(pony)
	if info.is_empty(): return ""
	if going(id): return info+" Agreed to travel together."
	if not departure(pony).is_empty(): info += " travel asks to go together. Ask one question aloud and wait. The player boards when ready."
	return info

func choices(id: String, pony: Node3D) -> Dictionary:
	var ticket:=departure(pony)
	if ticket.is_empty() or not VIEW.near(pony,service.player(),4.): return {}
	return {"verbs":["skip_trip" if going(id) else "invite_trip"],"stamp":[ticket.destination,ticket.circuit,ticket.train,ticket.line],"alternate":true}

func choose(id: String, verb: String) -> bool:
	if verb=="skip_trip":
		# Skipping this departure leaves the underlying walk intact.
		if service.paired(id):service.members[id].skipped_train=departure(service.actor(id))
		cancel_trip(id)
		service.hint.emit(id,"I'll stay here.")
		return true
	if not service.invite(id,"journey"): return true
	service.hint.emit(id,"I'll come on the Express.")
	return true

func going(id: String) -> bool:
	var member: Dictionary = service.members.get(id,{})
	return service.paired(id) and requests.has(id) and requests[id].uid==member.get("uid")

## Following the player through a door can continue onto the train. A
## pending answer, a refusal, or a ticket for a different leg takes priority.
func following(id: String, on_deck:=false) -> bool:
	var member: Dictionary = service.members.get(id,{})
	if member.has("skipped_train") and matches(service.actor(id),member.skipped_train):return false
	# Picking up a companion temporarily pauses the existing follow.
	return (member.get("phase")=="active" or (on_deck and service.paired(id))) and member.get("mode")=="follow" \
		and not requests.has(id) and not service.offers.has(id) and "journey" not in service.declined(id)

func accept(id: String, key: int, ticket: Dictionary) -> bool:
	if not service.paired(id) or not matches(service.actor(id),ticket): return false
	service.members[id].erase("skipped_train")
	requests[id] = ticket.duplicate()
	requests[id].uid=service.members[id].uid
	requests[id].key=key
	if service.members[id].mode in ["wait","meet"]:service.members[id].mode="together"
	return true

func cancel_trip(id: String) -> void:
	requests.erase(id)

func wanted(line: Node, train: Node3D) -> Array:
	var group := []
	for id: String in requests:
		var row: Dictionary = requests[id]
		if not going(id) or int(row.circuit)!=line.sheet.circuit: continue
		if row.get("line")!=line.get_instance_id() or row.get("train")!=train.id or row.get("epoch")!=service.epoch:continue
		if (row.destination=="mountain")!=line.sheet.forward(train.id): continue
		group.append(id)
	return group

func before_board(id: String) -> void:
	# Pause ground actions only after a place is guaranteed. The moving
	# support and membership survive independently of page-turn control.
	if not service.paired(id): return
	# Only an explicit arrival wait may span the handover. Clear the old
	# navigator, controls, speech tickets, grants and claims as usual. Keep
	# the callback-free wait only for this body and this exact journey.
	var waiting: RefCounted = service.runs.get(id)
	var rev: int = service.revision(id)
	if going(id) and waiting!=null and waiting.matches() and waiting.op.get("tool")=="wait_for" and waiting.op.has("journey") and waiting.op.journey==service.members[id].uid:
		service.runs.erase(id)
	else: waiting=null
	service.invalidate(id,"boarding",false,"reading")
	if waiting!=null:
		if service.revision(id)==rev+1 and service.actor(id)==waiting.actor and not service.runs.has(id) and going(id):
			waiting.revision=rev+1
			service.runs[id]=waiting
		else: waiting.stop()

func aboard(id: String) -> void:
	requests.erase(id)
	if not service.paired(id): return
	service.members[id].mode = "journey"
	service.members[id].phase = "paused"
	service.trace(id,"travel","boarded")

func alighted(id: String) -> void:
	if not service.paired(id): return
	var member: Dictionary = service.members[id]
	if member.mode!="journey": return
	member.arrivals=int(member.get("arrivals",0))+1
	member.mode = "follow"
	member.phase = "active"
	service.trace(id,"travel","arrived")
	service.changed.emit(id,"arrived")

func missed(id: String) -> void:
	requests.erase(id)
	if not service.paired(id): return
	service.invalidate(id,"missed")
	if not service.paired(id):return
	service.company.meet_here(id)
	service.hint.emit(id,"I missed it. I’ll wait here for two minutes. Check the map.")
	service.trace(id,"travel","missed_departure")

func tick(now: float) -> void:
	if requests.is_empty() or now<_next: return
	_next = now+.35
	var line := _line()
	for id in requests.keys():
		if not going(id) or line==null or requests[id].get("line")!=line.get_instance_id():
			requests.erase(id)
			continue
		var round_trip: int = requests[id].circuit
		var gone: bool = line.sheet.seconds>requests[id].until if requests[id].has("until") else line.sheet.seconds>=0.
		if line.sheet.circuit>round_trip or (line.sheet.circuit==round_trip and gone): missed(id)

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var details := _details(run.actor)
	if details.is_empty(): return fail("unknown_place")
	if op.tool=="departure":
		if run.origin in ["direct","request"]: service.hint.emit(run.id,details)
		return ok(null,"checked_timetable")
	var to := _to(run.actor)
	if to.is_empty() or op.args.get("to",to)!=to: return fail("target_changed")
	if going(run.id): return ok(null,"trip_agreed") if requests[run.id].destination==to else fail("target_changed")
	if run.spoken_turn>=0 and not matches(run.actor,run.departure): return fail("target_changed")
	if not service.propose(run.id,"journey",false,"Express to "+KIT.station(to=="mountain")): return fail("declined")
	run.invitation = service.offers[run.id].key
	return pending()

func poll(run: RefCounted, _op: Dictionary) -> Dictionary:
	if service.offers.has(run.id): return pending()
	return ok(null,"trip_agreed") if going(run.id) else fail("declined")

func release(id: String, _pony: Node3D, reason: String) -> void:
	if reason!="superseded" and reason!="boarding": requests.erase(id)

func restore(_raw: Dictionary) -> void:
	requests.clear()
