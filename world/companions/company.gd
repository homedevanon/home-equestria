extends "res://world/companions/adapter.gd"
## The executor owns the legs, even with AI disabled. The social agreement
## stays here between moves, during a seat transition and on the Express.
const DIRECTORY := preload("res://world/companions/adapters/places.gd")
const SLOT := preload("res://world/navigation/formation_slot.gd")
var _slots := {}
var _places := {}
const SIDES := ["left","right","behind","loose"]
const TARGET_EVENTS := preload("res://world/companions/program.gd").TARGET_EVENTS
const ACTIONS := ["approach","step","follow","lead","face","wait","regroup","fly_to","trick","air_show","lie_down","sit_down","hover","land","circle_over","go_home","go_to_bed","wake_up"]
const AIR_POINT := preload("res://world/companions/flight_point.gd")
const FIGURES := preload("res://world/characters/locomotion/pony_flight.gd").SHOW_MOVES
const OBS := preload("res://world/companions/observations.gd")
var _guarded := {} # resident -> the last movement issued by this service
var _outcomes := {}
var _flight_failures:={}
var _waiting := {}
var _porches := {} # short approach -> follow handoff, never a saved lease
var _next_check := 0.
var _pins := {}
const NAMES := preload("res://world/names/names.gd")


## One fixed place per wait, never the resident's moving position.
func _meeting(id: String, at := Vector3.INF) -> void:
	if not at.is_finite() and not _pins.has(id): return
	if at.is_finite() and _pins.get(id) == at: return
	var markers: Array[Dictionary] = []
	if at.is_finite():
		_pins[id] = at
		var title := NAMES.display_name(id,id.replace("_"," ").capitalize())
		markers.append({"id":"activity:wait_"+id,"name":"Meet "+title,"kind":"place","position":Vector2(at.x,at.z),"activity":"company"})
	else: _pins.erase(id)
	if not service.is_inside_tree(): return
	for view: Node in service.get_tree().get_nodes_in_group("world_map_views"):
		if view.has_method("set_activity_markers"): view.set_activity_markers("company_"+id,markers)

func tools() -> Dictionary:
	return {"go_home":{}, "go_to_bed":{"?bed":["own","here"]}, "wake_up":{}, "land":{}, "circle_over":{"target":"handle"}, "hover":{"seconds":Vector2(1.,60.)}, "sit_down":{}, "lie_down":{}, "mark_position":{}, "fly_to":{"target":"handle","?via":["direct","sonic_rainboom"]}, "trick":{"move":FIGURES+["sonic_rainboom"]},
		"air_show":{"moves":{"series":FIGURES,"limit":preload("res://world/characters/locomotion/pony_flight.gd").SHOW_LIMIT}},
		"approach":{"target":"handle"}, "step":{"direction":preload("res://world/ai/pony_action_schema.gd").STEP_DIRECTIONS,"?metres":Vector2(1,3)},
		"face":{"target":"handle"}, "follow":{"?side":SIDES,"?to":DIRECTORY.PUBLIC.keys(),"?via":["air","ground"]}, "lead":{"target":"handle"},
		"wait":{"?seconds":Vector2(1,600)}, "delay":{"seconds":Vector2(.1,300)}, "regroup":{}, "join":{}, "leave":{},
		"propose":{"activity":["company","seat","reading","journey","wheel","meal","music","wash","bath","drink","loan"]},
		"answer":{"choice":["yes","no"]},
		"wait_for":{"event":["awake","player_near","player_downstairs","crossed","arrived","morning","seated","home","accepted"]+TARGET_EVENTS,"?seconds":Vector2(1,300),"?target":"handle"}}

func results() -> Dictionary:
	return {"mark_position":"handle"}


static func can_fly(pony:Node3D)->bool:
	var body:Variant=pony.get("identity") if is_instance_valid(pony) else null
	return is_instance_valid(body) and body.has_method("has_wings") and body.has_wings() and body.get("can_fly")==true and pony.has_method("request_flight")


func available(id: String, _pony: Node3D, personal: bool) -> Dictionary:
	var result := tools()
	if not _pony.has_method("request_posture") or not _pony.has_method("posture_status"):
		result.erase("lie_down")
		result.erase("sit_down")
	if not _pony.has_method("posture_status"):result.erase("wake_up")
	var home:Node3D=service.home(id)
	if not is_instance_valid(home) or not home.has_method("center") or not home.has_method("contains"):
		result.erase("go_home")
		result.erase("go_to_bed")
	elif not home.has_method("bed_side") or service.get_tree().get_first_node_in_group("night_rest")==null:
		result.erase("go_to_bed")
	var flying:=can_fly(_pony)
	if not flying:
		result.follow["?via"]=["ground"]
		result.erase("hover")
		result.erase("land")
	if not flying or not _pony.has_method("request_trick"):result.erase("circle_over")
	if not flying or not _pony.has_method("request_show"):
		result.erase("fly_to")
		result.erase("trick")
		result.erase("air_show")
	elif str(_pony.identity.id) != "blue_fast":
		result.trick.move = FIGURES.duplicate()
		result.fly_to["?via"] = ["direct"]
	var offer: Dictionary = service.offers.get(id,{})
	if not offer.get("from_player",false): result.erase("answer")
	if personal and not service.paired(id):
		for verb in ["join","wait","follow","regroup","lead","leave","answer"]: result.erase(verb)
	if not offer.is_empty() or not service.brain.may_interrupt(): result.erase("propose")
	else:
		var choices := ["company","seat"]
		for key: String in service.adapters:
			if service.allowed(key): choices.append_array(service.adapters[key].invitations(id,_pony))
		for rejected in service.declined(id): choices.erase(rejected)
		result.propose.activity = choices
	return result

func start(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	var args: Dictionary = op.args
	match op.tool:
		"mark_position":
			var at: Vector3 = run.actor.global_position
			if not at.is_finite(): return fail("no_safe_footing")
			var point := {"front":at,"marked":true}
			var frame: Node3D = run.actor.get("moving_support") as Node3D
			if is_instance_valid(frame) and frame.is_inside_tree():
				point.frame = weakref(frame)
				point.local = frame.to_local(at)
			var mark: String = run.view.issue("place",run.actor,point)
			return ok(mark) if not mark.is_empty() else fail("limit")
		"join":
			return ok() if service.join(id,"together") else fail("busy")
		"leave":
			# Leave is terminal. The owner consumes this dependency before
			# it drops the agreement and cancels the rest of the program.
			return ok(null,"left") if service.paired(id) else fail("not_together")
		"propose":
			if not service.propose(id,args.activity): return fail("declined")
			run.invitation = service.offers[id].key
			return ok()
		"answer":
			var offer: Dictionary = service.offers.get(id,{})
			if offer.is_empty() or not service.answer(id,offer.key,args.choice=="yes",false): return fail("permission_revoked")
			return ok() if args.choice == "yes" else fail("declined")
		"delay":
			# Suspend this program only. No new appointment, posture or map pin.
			op.resume_at=service.now+float(args.seconds)
			op.deadline=op.resume_at+90.
			return pending()
		"wait_for":
			op.deadline = service.now+float(args.get("seconds",45))
			if args.event=="accepted" and run.invitation!=0:
				var offer:Dictionary=service.offers.get(id,{})
				if offer.get("key")==run.invitation:
					# A late yes cannot outlive the script's own answer
					# window. The existing offer owner cancels its run.
					offer.wait_deadline=op.deadline
					offer.expires=minf(offer.expires,op.deadline)
			return _condition(run,op)
	return _move(run,op)

func _condition(run: RefCounted, op: Dictionary) -> Dictionary:
	var id: String = run.id
	var pony: Node3D = run.actor
	if op.args.event in TARGET_EVENTS:
		if not service.allowed("perception"): return fail("unavailable")
		var info: Dictionary = run.view.resolve(op.args.get("target",""))
		if info.is_empty(): return fail("target_changed")
		var observed: Dictionary = service.adapters.perception._detail(run,info)
		if observed.is_empty(): return fail("out_of_sight")
		if not observed.has(op.args.event): return fail("unavailable")
		return ok() if observed[op.args.event]==true else pending()
	match op.args.event:
		"crossed":
			if op.args.has("target") and not service.adapters.places.holding(id,run.view.resolve(op.args.target,"door")):return fail("target_changed")
			return service.adapters.places.crossed(id)
		"accepted":
			if run.invitation==0: return fail("permission_revoked")
			if service.offers.get(id,{}).get("key")==run.invitation: return pending()
			if service.loan_agreed(id,run.invitation):return ok()
			if service.allowed("rail") and service.adapters.rail.requests.get(id,{}).get("key")==run.invitation: return ok()
			return ok() if service.members.get(id,{}).get("agreement")==run.invitation else fail("declined")
		"player_downstairs":
			if service.facts(id,pony).get("player_downstairs",false): return ok()
		"player_near":
			if VIEW.near(pony,service.player(),3.): return ok()
		"seated":
			if pony.has_meta("seated") or pony.has_meta("express_passenger"): return ok()
		"arrived":
			var destination: String=service.members.get(id,{}).get("destination","")
			if destination.is_empty() and run.reached and not op.args.has("target") and not op.has("pair") and not op.has("journey"):return ok()
			if op.args.has("target"):
				var address:Dictionary=run.view.resolve(op.args.target,"place")
				if address.is_empty() or destination.is_empty() or DIRECTORY.PUBLIC.get(destination)!=address.data.get("place"):return fail("target_changed")
			if not destination.is_empty() and not op.has("journey"):
				if not service.allowed("places") or not service.paired(id) or not is_instance_valid(service.player()):return fail("unavailable")
				var uid:int=service.members[id].uid
				if op.get("pair",uid)!=uid or op.get("destination",destination)!=destination:return fail("superseded")
				op.pair=uid
				op.destination=destination
				if service.now<op.get("address_due",0.):return pending()
				op.address_due=service.now+.5
				var site:=DIRECTORY.address(pony,destination)
				if site.is_empty():return fail("unknown_place")
				if op.args.has("target") and site.node!=run.view.resolve(op.args.target).get("node"):return fail("target_changed")
				if DIRECTORY.arrived(site,pony,service.player()):
					service.members[id].erase("destination")
					return ok()
				return pending()
			if op.has("pair"):return fail("superseded")
			if not service.allowed("rail") or not service.paired(id): return fail("unavailable")
			var member: Dictionary = service.members[id]
			if op.has("journey") and op.journey!=member.uid: return fail("superseded")
			if not op.has("journey"):
				if member.mode!="journey" and not service.adapters.rail.going(id): return fail("no_journey")
				op.journey=member.uid
				op.arrivals=int(member.get("arrivals",0))
			elif not pony.has_meta("express_passenger") and int(member.get("arrivals",0))>op.arrivals: return ok()
		"home":
			if service.facts(id,pony).get("at_home"): return ok()
		_:
			if service.facts(id,pony).get(op.args.event,false): return ok()
	return pending()

## Someone else took the seat during the walk. A program that handles
## trouble on the walk hears now and can turn back early. Otherwise she
## still arrives, holds no claim, and sit() reports who has the seat.
## A run which may still ask for one new choice also hears at once.
static func _only_taken(run:RefCounted,op:Dictionary,problem:String)->bool:
	if problem!="occupied" or op.get("caught",false) or not run.one_shot:return false
	op.erase("place")
	return true


func _move(run: RefCounted, op: Dictionary) -> Dictionary:
	var pony: Node3D = run.actor
	var id: String = run.id
	var executor: Node = service.executor(id)
	var nav := pony.get_node_or_null("Navigator")
	if executor == null or nav == null or pony.has_meta("express_passenger"): return fail("busy")
	if op.args.has("target") and op.tool!="face":
		var target:Dictionary=run.view.resolve(op.args.target)
		if target.is_empty():return fail("target_changed")
		if target.kind=="measurement":
			# A negative fit report supplies no usable destination.
			# The original measured item remains a distinct target.
			if op.get("via_report",false):return fail(target.data.reason)
			# Too narrow for a book is not too far to walk. Stand beside it
			# and look. Placing or sitting still needs a suitable handle.
			var stance:=preload("res://world/companions/surface_query.gd").stance(run,target) if op.tool=="approach" else Vector3.INF
			if not stance.is_finite():return fail(target.data.reason)
			target.data.front=stance
		if run.appointment.get("scope")=="garden" and op.tool=="approach" and not op.get("station_step",false):
			if not service.promises.is_site(run,target,target.node):return fail("permission_revoked")
	if op.tool!="face" and pony.has_meta("seating"):
		# Any seat, whoever put her there: she gets up for what she agreed to.
		match service.adapters.places.rise(id,pony):
			"held": return fail("busy")
			"rising":
				op.getting_up = true
				return pending()
	var aim: Node3D = service.player()
	var targets := {}
	if aim != null: targets.player = aim
	var args: Dictionary = op.args
	var action := {"id":op.key,"type":op.tool}
	if args.has("target"):
		var info: Dictionary = run.view.resolve(args.target)
		if info.is_empty() or not info.node is Node3D or info.kind=="event": return fail("target_changed")
		aim = info.node
		# Compositions can approach an address their caller has just
		# reached. The active order, view and site were checked above.
		if info.kind=="site" and op.tool=="approach" and run.findings.get("arrived",false) and not op.get("station_step",false):
			if service.promises.is_site(run,info,info.node) and pony.global_position.distance_to(info.data.front)<=1.75:return ok()
		if info.kind in ["station","animal"] and op.tool=="approach" and service.adapters.stations.at_counter(run,info):return ok()
		if info.kind=="seat" and op.tool=="approach":
			op.resident = run.id
			op.place = args.target
			var problem: String = service.adapters.places.available_pair(info,pony,op)
			if not problem.is_empty() and not _only_taken(run,op,problem): return fail(problem)
		if info.data.has("front") and op.tool == "approach":
			var marker := Node3D.new()
			service.add_child(marker)
			marker.global_position = info.data.front + Vector3.UP * .35
			marker.set_meta(&"fixture_stance",info.data.front)
			op.marker = marker
			if info.data.has("ramp"):
				_drop_porch(id)
				var porch:={"key":op.key,"room":info.data.ramp,"goal":info.data.front,"base":info.data.base,"pony":weakref(pony),"nonce":run.nonce}
				if not run.walk_to.is_empty():
					var site:=DIRECTORY.address(pony,run.walk_to)
					porch.shared=site.get("room")==info.data.ramp.get_ref()
				_porches[id]=porch
				op.porch=porch
				pony.set_meta("porch_approach",porch)
			op.progress = pony.global_position
			op.nearest = pony.global_position.distance_to(info.data.front)
			op.since = service.now
			if pony is CharacterBody3D and pony.get("profile")!=null:
				var home: Node3D = preload("res://world/buildings/house_interior.gd").at(pony.get_tree(),pony.global_position)
				if home!=null and home.is_in_group("capital_addresses"):
					var route := preload("res://world/cantertown/fixture_route.gd").new().build(home,pony,info.data.front)
					if not route.is_empty():
						pony.set_meta("fixture_route",{"op":op.key,"path":route,"house":home.get_instance_id()})
						op.inside=weakref(pony)
			aim = marker
		targets.goal = aim
	match op.tool:
		"go_home","go_to_bed":
			var home:Node3D=service.home(id)
			if not is_instance_valid(home) or not home.has_method("contains") or not home.has_method("center"):return fail("unknown_place")
			if service.paired(id):
				if run.origin!="request":return fail("busy")
				service.part(id)
			if op.tool=="go_home" and home.contains(pony.global_position):return ok(null,"already_home")
			op.home=weakref(home)
			op.deadline=service.now+minf(590.,95.+pony.global_position.distance_to(home.center())/1.2)
			if op.tool=="go_to_bed":
				var rest:Node=service.get_tree().get_first_node_in_group("night_rest")
				if rest==null or not rest.has_method("routine_bed") or not home.has_method("bed_side"):return fail("unavailable")
				action.bed=args.get("bed","own")
				if action.bed=="here" and (not is_instance_valid(aim) or not home.contains(aim.global_position)):return fail("permission_revoked")
				op.rest=weakref(rest)
				op.deadline=minf(service.now+590.,op.deadline+20.)
		"wake_up":
			if not pony.has_method("posture_status"):return fail("unavailable")
			op.deadline=service.now+12.
		"lie_down","sit_down","stand":
			if not pony.has_method("request_posture") or not pony.has_method("posture_status"):return fail("unavailable")
			if op.tool=="sit_down":action.type="sit"
			op.pose=action.type
		"fly_to":
			if not can_fly(pony) or not service.allowed("places"): return fail("no_flight")
			var destination: Dictionary = run.view.resolve(args.target,"place")
			if destination.is_empty(): return fail("target_changed")
			if not executor.has_method("accepts_flight_point"): return fail("executor_unavailable")
			var waypoint := AIR_POINT.new()
			service.add_child(waypoint)
			if not waypoint.bind(pony,destination,op.key,args.get("via","direct")):
				waypoint.queue_free()
				return fail("target_changed")
			op.marker = waypoint
			targets.goal = waypoint
			action.merge({"target_id":"goal","distance_m":1.})
			action.type = "approach"
		"land":
			if not can_fly(pony):return fail("no_flight")
			if pony.flight==null or not pony.flight.active():
				return ok(null,"already_grounded") if pony.has_method("grounded") and pony.grounded() else fail("no_safe_footing")
			if pony.flight.state=="piloted" or not pony.flight.rider_rids.is_empty():return fail("busy")
			op.previous=pony.flight.trip
		"circle_over":
			if not can_fly(pony) or not pony.has_method("request_trick"):return fail("no_flight")
			if pony.flight!=null and (pony.flight.active() or not pony.flight.rider_rids.is_empty()):return fail("busy")
			if pony.has_method("_indoors") and pony._indoors(pony.global_position):return fail("takeoff_indoors")
			if not service.allowed("perception"):return fail("permission_revoked")
			if not service.adapters.perception.visible_focus(run,run.view.resolve(args.target)):return fail("out_of_sight")
			action.target_id="goal"
			op.previous=pony.flight.trip if pony.flight!=null else -1
		"hover":
			if not can_fly(pony):return fail("no_flight")
			if pony.flight!=null and (pony.flight.active() or not pony.flight.rider_rids.is_empty()):return fail("busy")
			if pony.has_method("_indoors") and pony._indoors(pony.global_position):return fail("takeoff_indoors")
			action.duration_s=float(args.seconds)
			op.deadline=service.now+action.duration_s+32.
			op.previous=pony.flight.trip if pony.flight!=null else -1
		"trick","air_show":
			if not can_fly(pony) or not pony.has_method("request_show"): return fail("no_flight")
			if pony.flight != null and (pony.flight.active() or not pony.flight.rider_rids.is_empty()): return fail("busy")
			if pony._indoors(pony.global_position): return fail("takeoff_indoors")
			if op.tool=="trick" and args.move == "sonic_rainboom":
				if str(pony.identity.id) != "blue_fast": return fail("unavailable")
				action.type = "sonic_rainboom"
			else:
				var moves:Array=args.moves.duplicate() if op.tool=="air_show" else [args.move]
				if moves.is_empty() or moves.any(func(m:Variant)->bool:return m not in FIGURES):return fail("unknown_figure")
				op.deadline=service.now+maxf(90.,moves.size()*22.)
				action.type = "air_show"
				action.moves = moves
				action.target_id = "goal"
				targets.goal = pony
			op.previous = pony.flight.trip if pony.flight != null else -1
		"face":
			action.merge({"target_id":"goal","duration_s":1.2})
			action.type = "look_at"
		"step":
			action.direction = args.direction
			action.distance_m = float(args.get("metres",1.2))
		"approach":
			action.target_id = "goal"
			action.distance_m = 1.
		"lead":
			var info: Dictionary = run.view.resolve(args.target)
			if not info.data.has("place"): return fail("target_changed")
			action.merge({"target_id":"player","location_id":info.data.place,"wait_distance_m":5.0})
			if not run.orientation.is_empty() and DIRECTORY.PUBLIC.get(run.orientation.place)==info.data.place:
				op.guide_origin=pony.global_position
				op.guide_place=info.data.place
		"wait":
			action.type = "stay"
			action.duration_s = float(args.get("seconds",300.))
		"follow","regroup":
			var boarding:Dictionary=_porches.get(id,{})
			if boarding.get("nonce")==run.nonce and boarding.has("expires"):
				boarding.handoff=op.key
			if args.get("via")=="air":
				if not can_fly(pony) or run.origin not in ["request","direct"]:return fail("unavailable")
				op.air=true
			if args.has("to"):
				if not service.allowed("places") or DIRECTORY.address(pony,args.to).is_empty():return fail("unknown_place")
				op.destination=args.to
			# The final side belongs to the slot received on acceptance.
			# Other speakers may be waiting for the same tick.
			action.merge({"target_id":"player","formation":args.get("side","loose"),"distance_m":1.35})
			action.type = "follow"
		_: return fail("unavailable")
	if action.type in ["stay","follow","lead"] and not service.paired(id) and (not VIEW.near(pony,service.player(),18.) or service.members.size() >= service.MAX_MEMBERS):
		return fail("out_of_reach")
	var turn: int = service.turn()
	if executor.get("_latest_turn") != null and int(executor._latest_turn) > turn: return fail("superseded")
	# Observe before commit. A coordinator can synchronously call _report.
	var callback := _observe.bind(id,op.key)
	_waiting[op.key] = id
	op.unit = weakref(executor)
	op.callback = callback
	executor.outcome.connect(callback)
	var error: String = service.commit_command(run,op,action,targets,turn)
	if not error.is_empty(): return fail("unavailable")
	if action.type != "look_at" and _outcomes.get(op.key) not in ["failed","cancelled"]:
		_guarded[id] = {"unit":weakref(executor),"key":op.key}
	return pending()

## Legacy dialogue can still emit ordinary follow/stay tags. Observe the
## accepted executor command instead of dispatching a second movement.
func adopted(id: String, batch: Array, unit: Node) -> void:
	if not service.enabled: return
	for action: Dictionary in batch:
		if str(action.id).begins_with("routine_"): continue
		if action.type in ["resume_routine","cancel","request_space","go_home","go_to_bed"]:
			if service.paired(id) and unit.movement.get("id")!=_guarded.get(id,{}).get("key",""):
				service.invalidate(id,"ended",true)
			continue
		if unit.movement.get("id")!=action.id: continue
		var mode := "wait" if action.type=="stay" else "follow" if action.type=="follow" and action.get("target_id")=="player" else ""
		if service.paired(id) or service.runs.has(id): service.invalidate(id,"superseded")
		if mode.is_empty():
			if service.paired(id): service.members[id].mode = "together"
			continue
		if service.join(id,mode):
			_guarded[id] = {"unit":weakref(unit),"key":action.id}
			service.members[id].erase("destination")
			service.members[id].erase("side")
			service.members[id].owner = action.id
			if mode=="follow":_place(id,unit,action.get("formation",""))
			if mode=="wait": service.members[id].until = service.now+float(action.get("duration_s",30.))

func _clear_place(id:String,pony:Node3D)->void:
	if _places.has(id):
		_places[id].release(pony)
		_places.erase(id)


func _place(id:String,unit:Node,side:String)->void:
	if not service.paired(id) or not is_instance_valid(unit.actor):return
	_clear_place(id,unit.actor)
	var member:Dictionary=service.members[id]
	var key:String=member.owner
	if unit.movement.get("id")!=key or unit.movement.get("type")!="follow":return
	var slot:=SLOT.new()
	slot.assign(_slots,unit.actor,service.player(),key,member.slot,side)
	_places[id]=slot
	unit.movement.formation="right" if slot.lane==1 else "left" if slot.lane==-1 else "behind"


func _observe(event: Dictionary, id: String, key: String) -> void:
	if _waiting.get(key) != id or event.get("id") != key or _outcomes.get(key) in ["completed","failed","cancelled"]: return
	_outcomes[key] = event.get("status","failed")
	if _outcomes[key]=="failed":
		var why:String=event.get("reason","")
		if why in ["no_launch_space","takeoff_indoors","no_safe_footing","busy","target_changed","superseded"]:_flight_failures[key]=why

func _unwatch(op: Dictionary) -> void:
	if op.has("unit"):
		var unit: Node = op.unit.get_ref()
		if unit != null and unit.outcome.is_connected(op.callback): unit.outcome.disconnect(op.callback)
	if op.has("marker") and is_instance_valid(op.marker): op.marker.queue_free()
	if op.has("inside"):
		var pony: Node3D=op.inside.get_ref()
		if pony!=null and pony.get_meta("fixture_route",{}).get("op")==op.key: pony.remove_meta("fixture_route")
	_outcomes.erase(op.key)
	_flight_failures.erase(op.key)
	_waiting.erase(op.key)

func _drop_porch(id:String)->void:
	var porch:Dictionary=_porches.get(id,{})
	if porch.is_empty():return
	_porches.erase(id)
	var guest:Node3D=porch.pony.get_ref()
	if not is_instance_valid(guest) or guest.get_meta("porch_approach",{}).get("key")!=porch.key:return
	guest.remove_meta("porch_approach")
	if porch.has("queued") and not porch.has("transferred"):
		var door:Node=porch.queued.get_ref()
		if is_instance_valid(door):door.release_passage(guest)


func poll(run: RefCounted, op: Dictionary) -> Dictionary:
	if op.tool == "delay": return ok() if service.now>=op.resume_at else pending()
	if op.tool == "wait_for": return _condition(run,op)
	if op.get("getting_up",false):
		var up: String = service.adapters.places.rise(run.id,run.actor)
		if up=="held": return fail("busy")
		if up=="rising": return pending()
		op.erase("getting_up")
		return _move(run,op)
	var unit: Node = op.unit.get_ref()
	if unit == null or unit.actor != run.actor: return fail("unloaded_actor")
	var state: String = _outcomes.get(op.key,"")
	if op.tool in ["trick","air_show","hover","circle_over","land","fly_to"] and _flight_failures.has(op.key):return fail(_flight_failures[op.key])
	if op.tool=="circle_over" and state in ["accepted","running","blocked"] and not unit.movement.get("flight_started",false):
		if not service.allowed("perception"):return fail("permission_revoked")
		if not service.adapters.perception.visible_focus(run,run.view.resolve(op.args.target)):return fail("target_changed")
	if op.tool=="approach":
		var goal: Dictionary = run.view.resolve(op.args.target)
		if goal.is_empty(): return fail("target_changed")
		# A blocked fixture can have another approach or a fallback in
		# this same routine. Let that branch run before offscreen rescue.
		if op.has("progress") and state!="completed":
			if op.get("porch",{}).has("waiting"):op.since=service.now
			# At a short fixture approach a turn around the actor's own
			# feet can hide the first part of the final stride. Count new
			# ground toward the same target without credit for oscillation.
			var dist:float=run.actor.global_position.distance_to(goal.data.front)
			if run.actor.global_position.distance_squared_to(op.progress)>.16 or dist+.08<op.nearest:
				op.nearest=minf(op.nearest,dist)
				op.progress=run.actor.global_position
				op.since=service.now
			elif service.now-op.since>=7.5: return fail("unreachable")
		if goal.kind=="exit" and not goal.node.global_position.is_equal_approx(goal.data.at): return fail("target_changed")
		if goal.kind=="copy" and (not service.allowed("reading") or not service.adapters.reading.copies.valid(goal.node,goal.data)):
			return fail("missing_copy")
	if op.has("place"):
		var info: Dictionary = run.view.resolve(op.place,"seat")
		var problem: String = service.adapters.places.available_pair(info,run.actor,op)
		if not problem.is_empty() and not _only_taken(run,op,problem): return fail(problem)
	if op.tool=="fly_to":
		if not is_instance_valid(op.get("marker")) or not op.marker.valid_target(run.actor,op.key):return fail("target_changed")
		if state=="failed" and op.marker.reason!="":return fail(op.marker.reason)
	if op.tool in ["trick","air_show","hover","circle_over","land"] and state=="failed":return fail("no_clear_flight_path")
	if state == "failed": return fail("unreachable")
	if state == "cancelled": return fail("superseded")
	if op.tool in ["follow","regroup","wait"] and state in ["accepted","running","blocked"]:
		if unit.movement.get("id") != op.key: return fail("superseded")
		var mode := "wait" if op.tool == "wait" else "follow"
		if mode=="wait" and run.origin=="resume" and service.members.get(run.id,{}).get("mode")=="meet":
			mode="meet"
		if not service.join(run.id,mode): return fail("busy")
		var member: Dictionary = service.members[run.id]
		member.owner = op.key
		if op.has("destination"):
			member.destination=op.destination
		elif run.origin!="resume": member.erase("destination")
		if op.args.has("side"): member.side=op.args.side
		elif run.origin!="resume" and op.tool!="regroup": member.erase("side")
		if mode=="follow":
			_place(run.id,unit,member.get("side",""))
			if op.get("air",false) and _places.has(run.id):
				_places[run.id].can_shortcut=true
		if mode=="wait" and service.allowed("rail"): service.adapters.rail.cancel_trip(run.id)
		if mode == "wait": member.until = service.now + float(op.args.get("seconds",300.))
		_unwatch(op)
		return ok()
	if op.has("home"):
		var home:Node3D=op.home.get_ref()
		if home==null or home!=service.home(run.id):return fail("target_changed")
		if op.tool=="go_to_bed":
			if unit.movement.get("id")==op.key:return pending()
			var rest:Node=op.rest.get_ref()
			if rest==null:return fail("unavailable")
			var progress:String=rest.routine_bed(run.id,run.actor,op.key)
			if progress=="pending":return pending()
			if progress!="resting":return fail(progress)
			state="completed"
		elif state=="completed" and not home.contains(run.actor.global_position):return fail("did_not_arrive")
	if state != "completed": return pending()
	if op.tool=="wake_up":
		var awake:Dictionary=run.actor.posture_status()
		if run.actor.get("sleeping")==true or str(unit.navigator.command_owner).begins_with("sleep:") or not awake.settled or awake.kind!="stand":return pending()
	if op.has("pose"):
		var posture:Dictionary=run.actor.posture_status()
		if not posture.settled or posture.kind!=op.pose:return fail("posture_changed")
	if op.tool=="land":
		if run.actor.flight==null or run.actor.flight.trip!=op.previous or run.actor.flight.active():return fail("flight_interrupted")
		if not run.actor.grounded():return fail("no_safe_footing")
	if op.tool in ["trick","air_show","hover","circle_over"]:
		var flight:RefCounted = run.actor.flight
		if flight == null or flight.trip == op.previous or flight.landed_trip != flight.trip: return fail("flight_interrupted")
		if op.tool=="circle_over":
			if flight.circled_trip!=flight.trip:return fail("figure_not_completed")
		elif op.tool=="hover":
			if flight.hovered_for+.001<float(op.args.seconds):return fail("flight_interrupted")
		elif op.tool=="air_show":
			if flight.show_log!=op.args.moves:return fail("figure_not_completed")
		elif op.args.move == "sonic_rainboom":
			if not flight._boomed: return fail("sound_barrier_not_reached")
		elif flight.show_log != [op.args.move]: return fail("figure_not_completed")
	if op.tool=="fly_to" and (op.marker._serial < 0 or op.marker.step(run.actor,unit.navigator,op.key)!="completed"): return fail("did_not_arrive")
	if op.tool == "approach":
		var info: Dictionary = run.view.resolve(op.args.target)
		if info.is_empty(): return fail("target_changed")
		var target: Vector3 = info.data.get("front",info.node.global_position)
		if info.kind=="player":
			if info.node!=service.player():return fail("target_changed")
			if OBS.player_reach(run.actor,info.node,1.25)!="":return fail("unreachable")
		elif run.actor.global_position.distance_to(target) > 1.75: return fail("unreachable")
		if info.kind=="site" and run.appointment.get("scope")=="garden":
			if not service.promises.is_site(run,info,info.node):return fail("permission_revoked")
			run.findings.arrived=true
		if op.has("porch"):
			if op.porch.get("shared",false) and op.porch.has("queued"):
				# The same pony and the same trip transfer their place in
				# line to normal navigation. Pausing for a longer chat,
				# cancellation or a change of plan releases it.
				op.porch.expires=service.now+2.4
			else:_drop_porch(run.id)
	if op.tool == "lead":
		var together:bool=service.join(run.id,"together")
		if together and op.has("guide_origin") and not run.orientation.is_empty():
			var purpose:String=run.orientation.purpose
			run.orientation.clear()
			service.guided_arrival.emit(run.id,run.actor,op.guide_place,purpose,op.guide_origin)
	if _guarded.get(run.id,{}).get("key") == op.key: _guarded.erase(run.id)
	_unwatch(op)
	return ok()

func _stop_owned(id: String, key := "") -> void:
	var held: Dictionary = _guarded.get(id,{})
	if held.is_empty() or (not key.is_empty() and key != held.key): return
	_guarded.erase(id)
	var unit: Node = held.unit.get_ref()
	if unit == null or unit.movement.get("id") != held.key: return
	# A venue can take over this exact follow/stay before the slower
	# town observer has seen the release. Never trust a display reason.
	if service.paired(id) and unit.movement.get("type") in ["follow","stay"] and is_instance_valid(unit.actor):
		var m:Dictionary=service.members[id]
		if m.get("owner")==held.key:
			m.released={"actor":weakref(unit.actor),"at":service.now,"revision":service.revision(id),"owner":held.key}
	unit._end_move("cancelled","Companion action ended",true)


func handed_over(id:String, actor:Node3D)->bool:
	if not service.paired(id) or service.actor(id)!=actor or service.interrupted(id,actor):return false
	var m:Dictionary=service.members[id]
	var prior:Dictionary=m.get("released",{})
	return not prior.is_empty() and prior.actor.get_ref()==actor and prior.revision==service.revision(id) and prior.owner==m.get("owner") and service.now-prior.at<=1. and not _guarded.has(id)

func cancel(run: RefCounted, op: Dictionary) -> void:
	if op.has("rest"):
		var rest:Node=op.rest.get_ref()
		if rest!=null and is_instance_valid(run.actor):rest.cancel_bed_request(run.id,run.actor,op.key)
	if _porches.get(run.id,{}).get("nonce")==run.nonce:_drop_porch(run.id)
	_unwatch(op)
	_stop_owned(run.id,op.key)
	if op.tool == "face" and op.has("unit"):
		var unit: Node = op.unit.get_ref()
		if unit != null and unit.gaze.get("id") == op.key: unit._end_gaze("cancelled","Companion action ended")

func release(id: String, pony: Node3D, _reason: String) -> void:
	_drop_porch(id)
	_stop_owned(id)
	_clear_place(id,pony)
	if service.members.has(id):service.members[id].erase("rendezvous")
	_meeting(id)
	if is_instance_valid(pony): pony.remove_meta(&"company_slot")

func meet_here(id: String) -> void:
	var m:Dictionary=service.members[id]
	m.mode="meet"
	m.until=service.now+120.
	var pony:Node3D=service.actor(id)
	if pony==null:return
	m.meeting=pony.global_position
	_meeting(id,m.meeting)


## She lost him or her way was blocked. She agreed to come along, so she tries again, first at once and
## then with longer pauses, and goes on with her day only when he has been far away for LONG_GONE seconds.
const PAUSES := [0.,3.,6.,12.,20.]
const LONG_GONE := 600.
const REACH := 15.

func _again(id: String, m: Dictionary, pony: Node3D, now: float) -> void:
	var tries: int = m.get("tries",0)
	m.tries = tries+1
	m.retry_at = now+float(PAUSES[mini(tries,PAUSES.size()-1)])
	if not VIEW.near(pony,service.player(),REACH): service.quietly(id,"follow","looking_for_player")


func tick(now: float) -> void:
	if now < _next_check: return
	_next_check = now+.45
	if not _porches.is_empty():
		for id:String in _porches.keys():
			var porch:Dictionary=_porches[id]
			if porch.has("transferred") or now>=porch.get("expires",INF) or porch.pony.get_ref()==null:_drop_porch(id)
	for id: String in service.members.keys():
		if not service.paired(id): continue
		var m: Dictionary = service.members[id]
		if m.mode=="meet":
			if not m.has("until"):m.until=now+120.
			if now>=m.until:
				service.withdraw(id,"wait_over")
				continue
		var pony: Node3D = service.actor(id)
		if pony == null or pony.has_meta("express_passenger") or service.interrupted(id,pony):
			m.phase = "paused"
			continue
		pony.set_meta(&"company_slot",m.slot)
		if m.mode!="follow" or VIEW.near(pony,service.player(),REACH):
			for key in ["apart_since","tries","retry_at"]: m.erase(key)
		elif now-float(m.get_or_add("apart_since",now))>=LONG_GONE:
			service.withdraw(id,"lost")
			continue
		if service.runs.has(id) or service.occupied(id): continue
		m.phase = "active"
		if m.has("rendezvous"):
			m.erase("rendezvous")
			if m.mode=="together":
				m.mode="follow"
				_again(id,m,pony,now)
		if m.mode == "wait" and now > float(m.get("until",INF)):
			service.withdraw(id,"wait_over")
			continue
		if m.mode!="follow":m.erase("destination")
		elif m.has("destination") and now>=m.get("address_due",0.) and VIEW.near(pony,service.player(),8.):
			m.address_due=now+2.
			var site:=DIRECTORY.address(pony,m.destination) if service.allowed("places") else {}
			if DIRECTORY.arrived(site,pony,service.player()):
				m.erase("destination")
		if m.mode not in ["wait","meet"]:
			m.erase("meeting")
			m.erase("braking_until")
			_meeting(id)
		elif not _pins.has(id):
			# A spoken stop takes effect immediately. The body still
			# brakes, sometimes for another metre. Publish once at the
			# stopped position. Restored and named places never move.
			if not m.has("meeting"):
				var speed:Variant=pony.get("actual_speed")
				var moving:bool=speed!=null and float(speed)>.12
				if moving and not m.has("braking_until"):m.braking_until=now+1.65
				if not moving or now>=float(m.braking_until):
					m.meeting=pony.global_position
					m.erase("braking_until")
			if m.has("meeting"):_meeting(id,m.meeting)
		if m.mode not in ["follow","wait","meet","journey"]: continue
		if pony.has_meta("seating"):
			if m.mode == "follow" and not VIEW.near(pony,service.player(),4.): service.adapters.places.rise(id,pony)
			continue
		var unit: Node = service.executor(id)
		if unit == null: continue
		var movement: Dictionary = unit.movement
		if not movement.is_empty():
			if movement.get("type") in ["follow","stay"] and not _guarded.has(id) and str(movement.get("id","")).begins_with("routine_"):
				_guarded[id] = {"unit":weakref(unit),"key":movement.id}
			continue
		if _guarded.has(id):
			_guarded.erase(id)
			_clear_place(id,pony)
			if m.mode == "follow": _again(id,m,pony,now)
			if m.mode == "follow" and not VIEW.near(pony,service.player(),15.):
				if m.has("destination") and service.allowed("places") and not service._tickets.has(id):
					# Loss of sight is different from an unknown destination.
					# Resolve the public landmark anew, walk once, then wait.
					var key: String=m.destination
					m.erase("destination")
					if not DIRECTORY.address(pony,key).is_empty():
						var resume: Dictionary=service.ticket(id,"resume")
						var meet:={"version":1,"goal":"rendezvous","steps":[
							{"tool":"find_place","args":{"place":key},"as":"p"},
							{"tool":"approach","args":{"target":"$p"}}]}
						if service.submit(resume,meet)=="ok":
							m.mode="together"
							m.rendezvous=true
							continue
		if m.mode == "journey":
			var line: Node = game.get("express")
			if is_instance_valid(line) and line.party.owns(id): continue
			meet_here(id)
			continue
		if service._tickets.has(id) or service.offers.has(id): continue
		if m.mode == "follow" and now < float(m.get("retry_at",0.)): continue
		# Restore an agreement, not a stored target or a path from yesterday.
		var args := {}
		if m.mode=="follow":
			if m.has("side"):args.side=m.side
			if m.has("destination"):
				if service.allowed("places") and not DIRECTORY.address(pony,m.destination).is_empty():args.to=m.destination
				else:m.erase("destination")
		if m.mode in ["wait","meet"]:
			if not m.has("until"): m.until = now+300.
			args.seconds = clampf(m.until-now,1.,600.)
		var tool:String="wait" if m.mode=="meet" else m.mode
		service.submit(service.ticket(id,"resume"),{"version":1,"goal":tool,"steps":[{"tool":tool,"args":args}]})
