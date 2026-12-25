extends "res://world/companions/adapter.gd"
## A shared action at the board or planter. No polling away from the farm.
## A player can lift a rail with a quiet friend or ask a pony to hold one.
const WALK:=preload("res://world/characters/navigation/navigator_commands.gd")
const TX:=preload("res://world/companions/transactions.gd")
const OPTIONS:=preload("res://world/mechanics/stations/station_choices.gd")
const GROW := preload("res://world/mechanics/farm/growing.gd")


func tools() -> Dictionary:
	return {"garden":{"job":["hold","repair","water"]}}


func _site() -> Node3D:
	var hub: Node = game.get("mechanics") if is_instance_valid(game) else null
	var yard: Variant = hub.get("workyard") if is_instance_valid(hub) else null
	return yard if is_instance_valid(yard) and yard.playable() else null


func _near(pony: Node3D, personal: bool) -> Dictionary:
	var yard := _site()
	if yard == null or not is_instance_valid(pony) or not pony.is_inside_tree():return {}
	if pony.has_meta("express_passenger") or pony.has_meta("seating"):return {}
	var spots := {}
	var from := pony.global_position
	var player: Node3D = service.player()
	if not personal and VIEW.near(player,pony,5.): from = player.global_position
	if yard.boards.size()>1 and from.distance_squared_to(yard.boards[1].global_position) <= 56.:
		var i: int = yard.available_board(from)
		if i >= 0 and VIEW.near(pony,yard.boards[i],6.):
			spots.repair = yard.boards[i]
			if not personal and VIEW.near(player,yard.boards[i],4.): spots.hold = yard.boards[i]
	if yard.boxes.size()>1 and VIEW.near(pony,yard.boxes[1],6.) and yard.borrower=="" and yard.can_lend():
		var i: int = yard.thirsty()
		if i >= 0: spots.water = yard.boxes[i]
	return spots


func available(_id: String, pony: Node3D, personal: bool) -> Dictionary:
	var options := _near(pony,personal)
	if options.is_empty():return {}
	return {"garden":{"job":options.keys()}}


func observe(_id: String,pony: Node3D,_view: RefCounted) -> String:
	var here := _near(pony,false)
	if here.is_empty(): return ""
	for job in here: _view.pin("garden_"+job,here[job])
	var facts := []
	if here.has("repair"): facts.append("loose rail. Hold it for a hammer tap or repair it yourself")
	if here.has("water"): facts.append(GROW.NAMES[here.water.index]+" needs water")
	return "Farm · "+". ".join(facts)


func choices(id: String,pony: Node3D) -> Dictionary:
	if not service.paired(id) or service.runs.has(id) or service.occupied(id):return {}
	var here := _near(pony,false)
	var point: Node3D = here.get("hold",here.get("water"))
	if not VIEW.near(point,service.player(),3.6): return {}
	var verbs := ["hold_rail"] if here.has("hold") else ["water_flowers"]
	return {"verbs":verbs,"station":point.get_instance_id(),"distance":point.global_position.distance_to(pony.global_position)}


func choose(id: String,verb: String) -> bool:
	var preview := choices(id,service.actor(id))
	if verb not in preview.get("verbs",[]) or not service.willing(id): return false
	return _submit(id,"hold" if verb=="hold_rail" else "water",preview.station)


func _submit(id: String, job: String, site: int) -> bool:
	var t: Dictionary = service.ticket(id,"direct")
	if t.is_empty(): return false
	t.confirmation = {"span":site}
	return service.submit(t,{"version":1,"goal":"garden","steps":[{"tool":"garden","args":{"job":job}}]}) == "ok"


## Only a free friend who already agreed to follow, and only after a
## deliberate lift by the player. Never replace a conversation or a wait.
func spare_hand(board: Node3D,friends: Dictionary) -> bool:
	for id: String in friends:
		if friends[id] != service.revision(id): continue
		if not service.paired(id) or service.members[id].mode != "follow":continue
		if service.runs.has(id) or service.offers.has(id) or service.occupied(id) or service._tickets.has(id): continue
		var pony: Node3D = service.actor(id)
		if not VIEW.near(pony,board,4.) or not service.willing(id): continue
		var unit: Node = service.executor(id)
		if not is_instance_valid(unit) or unit.movement.get("id") != service.members[id].get("owner",""): continue
		if unit.movement.get("type") == "follow": return _submit(id,"repair",board.get_instance_id())
	return false


func start(run: RefCounted,op: Dictionary) -> Dictionary:
	var job: String = op.args.job
	var personal: bool = run.origin in ["self","routine"]
	var yard := _site()
	if yard == null or service.occupied(run.id): return fail("unavailable")
	var spot: Node3D = _near(run.actor,personal).get(job)
	if run.origin == "direct":
		if not service.paired(run.id) or not service.willing(run.id): return fail("declined")
		var which: int = run.confirmation.get("span",0)
		if job == "repair":
			for board in yard.boards:
				if board.get_instance_id() == which and VIEW.near(board,run.actor,5.): spot = board
		if spot == null or which != spot.get_instance_id(): return fail("target_changed")
	if spot == null or not _allowed(spot,job): return fail("unavailable")
	if not run.view.matches("garden_"+job,spot):return fail("target_changed")
	if job == "hold" and (personal or not VIEW.near(service.player(),spot,4.)):return fail("out_of_reach")
	var stance: Vector3 = yard.stance(spot)
	if not stance.is_finite():return fail("unreachable")
	var target := "pump" if job == "water" else "span_"+str(spot.index)
	if not service.claim(["garden_"+target],run.id,op.key,91.):return fail("busy")
	op.station = weakref(spot)
	op.at = stance
	op.day = service.day()
	if run.actor.global_position.distance_to(stance) <= .44: return _begin(run,op,spot)
	var token: String = run.view.issue("fixture",spot,{"front":stance})
	if token.is_empty(): return fail("target_changed")
	op.walk = {"tool":"approach","args":{"target":token},"key":op.key+"_to"}
	return service.company.start(run,op.walk)


func _allowed(spot: Node3D, job: String) -> bool:
	if spot == null or not is_instance_valid(spot.yard) or not spot.yard.playable():return false
	if job == "water":
		return spot.kind == "plant" and spot.index == spot.yard.thirsty() and spot.yard.borrower=="" and spot.yard.can_lend()
	return spot.kind == "rail" and not spot.busy() and spot.supported().is_empty() and spot.yard.state().rails[spot.index] != GROW.GOOD


## The local day plan can resume between getting the can and reaching
## the first plant. Never displace another command, turn or reservation.
func _claim_stance(run:RefCounted,nav:Node,key:String)->String:
	if nav==null or nav.command_owner not in ["","rest_after_command","life:"+run.id]:return "busy"
	if service.interrupted(run.id,run.actor):return "busy"
	if not nav.command_owner.is_empty():
		var unit:Node=service.executor(run.id)
		if unit==null or not unit.movement.is_empty() or unit._latest_turn>service.turn():return "superseded"
	nav.command_owner=key
	if nav.command_owner!=key:return "busy"
	nav.stay()
	return ""


func _begin(run: RefCounted,op: Dictionary,spot: Node3D) -> Dictionary:
	if not _work_allowed(run,op,spot) or run.actor.global_position.distance_to(op.at) > .68: return fail("target_changed")
	var nav: Node = run.actor.get_node_or_null("Navigator")
	var blocked:=_claim_stance(run,nav,op.key)
	if blocked!="":return fail(blocked)
	if spot.kind=="plant" and op.has("loan_key") and nav.has_method("command_contact_approach"):
		var radius:float=run.actor.profile.radius
		# Stop just outside the collision box, on the actual local
		# grade. The navigation owner still certifies each small step.
		var contact:Vector3=op.at-spot.global_basis.z*maxf(0.,1.-.405-radius-.035)
		var floor:Vector3=WALK.contact_floor(nav,contact,.25)
		if not floor.is_finite() or absf(floor.y-contact.y)>run.actor.profile.step_height:return fail("unreachable")
		op.contact=floor
		op.arrive=nav.arrival_distance
		op.adjusting=service.now+7.
		nav.arrival_distance=minf(float(op.arrive),.055)
		nav.face_point=Vector3.INF
		return pending()
	if spot.kind == "rail" and run.actor.global_position.distance_to(op.at)>.275 and nav.has_method("command_contact_approach"):
		var goal: Vector3 = run.actor.global_position.move_toward(op.at,.49)
		if nav.command_contact_approach(goal):
			op.stepping = service.now+2.5
			return pending()
	return _face(op,spot,nav)


func _face(op: Dictionary,spot: Node3D,nav: Node) -> Dictionary:
	nav.stay()
	nav.face_point = spot.focus_point()
	if spot.kind == "rail": nav.face_point = spot.to_global(Vector3(.45,0,0))
	op.turn_until = service.now+.98
	return pending()


func poll(run: RefCounted,op: Dictionary) -> Dictionary:
	var spot: Node3D = op.station.get_ref()
	if spot == null or not is_instance_valid(spot.yard) or _site() != spot.yard or op.day != service.day(): return fail("target_changed")
	if (op.args.get("job")=="hold" or run.origin=="direct") and not VIEW.near(service.player(),spot,5.):return fail("out_of_reach")
	if op.has("walk"):
		var status: Dictionary = service.company.poll(run,op.walk)
		if status.status != "ok":return status
		op.erase("walk")
		return _begin(run,op,spot)
	var nav: Node = run.actor.get_node_or_null("Navigator")
	if nav == null or nav.command_owner != op.key or run.actor.global_position.distance_to(op.at) > .8: return fail("superseded")
	if op.has("adjusting"):
		if service.now>op.adjusting:return fail("out_of_reach")
		if nav._has_target:return pending()
		var gap:Vector3=run.actor.global_position-op.contact
		if absf(gap.y)>run.actor.profile.step_height:return fail("out_of_reach")
		if Vector2(gap.x,gap.z).length()>.068:
			var goal:Vector3=run.actor.global_position.move_toward(op.contact,.48)
			if not (nav.has_method("command_short_step") and nav.command_short_step(goal)) and not nav.command_contact_approach(goal):
				op.attempts=int(op.get("attempts",0))+1
				if op.attempts>=4:return fail("unreachable")
			return pending()
		op.erase("adjusting")
		_restore_arrival(op,nav)
		return _face(op,spot,nav)
	if op.has("stepping"):
		if nav._has_target and op.stepping>service.now:return pending()
		if run.actor.global_position.distance_to(op.at)>.4:return fail("out_of_reach")
		op.erase("stepping")
		return _face(op,spot,nav)
	if service.now < op.turn_until:return pending()
	if not op.has("working"):
		if op.has("contact") and service.now<op.turn_until+1.45:
			var toward:Vector3=spot.global_position-run.actor.global_position
			toward.y=0.
			if -run.actor.global_basis.z.dot(toward.normalized())<.983 or run.actor.actual_speed>.06:return pending()
		if not _work_allowed(run,op,spot): return fail("target_changed")
		if spot.kind == "plant":
			if not spot.yard.pour(spot.index,run.id,op.key,op.get("loan_key","")): return fail("busy")
			if not op.has("loan_key") and run.actor.has_method("gesture"): run.actor.gesture("hoofraise:right")
		else:
			spot.support(run.id)
			_lean(run,op,nav)
		op.working = service.now
		return pending()
	var row: Dictionary = spot.yard.state()
	if spot.kind == "plant":
		if spot.yard.pouring():return pending()
		if op.has("loan_key") and spot.yard._pour_result!="":return fail(spot.yard._pour_result)
		if not row.wet[spot.index] or row.last_water != run.id:return fail("target_changed")
		_release(run,op)
		return ok(null,"watered")
	if row.rails[spot.index] == GROW.GOOD:
		if spot.busy():return pending()
		if not run.id in str(row.last_help).split("+"): return fail("target_changed")
		_release(run,op)
		return ok(null,"repaired")
	if spot.supported()!=run.id: return fail("superseded")
	if op.args.get("job") == "repair" and service.now-op.working >= 1.48 and not spot.busy():
		spot.drive(run.id)
	elif op.args.get("job") == "hold":
		if service.now-op.working > 42. and not spot.busy(): return fail("timeout")
		_lean(run,op,nav)
	return pending()


func _lean(run: RefCounted,op: Dictionary,nav: Node) -> void:
	var hold: Variant = run.actor.get("hoof_hold")
	if is_instance_valid(hold) and hold.has_method("push_door") and hold.push_door(0,nav.face_point,6.):
		op.raised = hold.target


static func _restore_arrival(op:Dictionary,nav:Node)->void:
	if not op.has("arrive"):return
	if is_instance_valid(nav) and is_equal_approx(nav.arrival_distance,minf(float(op.arrive),.055)):
		nav.arrival_distance=op.arrive
	op.erase("arrive")


func _release(run: RefCounted,op: Dictionary) -> void:
	var spot: Node3D = op.station.get_ref() if op.has("station") else null
	if spot != null and is_instance_valid(spot.yard):
		if spot.kind == "rail" and spot.supported()==run.id: spot.support("")
		if spot.kind == "plant": spot.yard.end_pour(op.key)
	var pony: Node3D = run.actor
	if not is_instance_valid(pony):return
	var hold: Variant = pony.get("hoof_hold")
	if op.has("raised") and is_instance_valid(hold) and hold.gesture_left>0. and hold.target == op.raised and hold.active(): hold.release()
	var nav: Node = pony.get_node_or_null("Navigator")
	_restore_arrival(op,nav)
	if nav != null and nav.command_owner==op.key:
		if op.has("stepping") or op.has("adjusting"): nav.stay()
		nav.face_point = Vector3.INF
		nav.command_owner = ""


func cancel(run: RefCounted, op: Dictionary) -> void:
	if op.has("walk"):service.company.cancel(run,op.walk)
	_release(run,op)


## A station action is one contact. The choice of plant, whether to
## fetch water and whether to continue are made by the checked program.
func contains_station(node:Node3D)->bool:
	var yard:=_site()
	return yard!=null and (node==yard.pump or node in yard.boxes)


static func _key(run:RefCounted)->String:
	return "can_%d_%d"%[run.epoch,run.nonce]


func _work_allowed(run:RefCounted,op:Dictionary,spot:Node3D)->bool:
	if not op.has("loan_key"):return _allowed(spot,op.args.job)
	var yard:=_site()
	if yard==null or not yard.has_can(run.id,_key(run)) or not yard.can_lend():return false
	if spot not in yard.boxes or yard.rain_observed()!=false or not GROW.needs_water(yard.state(),spot.index):return false
	return int(yard.state().get("water_left",GROW.DOSES))>0 and service.promises.in_scope(run,spot)


func begin_use(run:RefCounted,op:Dictionary,entity:Dictionary,option:Dictionary,other:Dictionary)->Dictionary:
	var yard:=_site()
	if yard==null or not service.promises.in_scope(run,entity.station):return fail("permission_revoked")
	if not other.is_empty() and (other.station!=yard.pump or not service.promises.in_scope(run,other.station)):return fail("target_changed")
	op.action=option.action
	op.loan_key=_key(run)
	op.day=service.day()
	op.station=weakref(entity.station)
	op.at=entity.get("front",Vector3.INF)
	op.observed=entity.node.global_position
	if not op.at.is_finite():return fail("unreachable")
	if op.action!="borrow" and not yard.has_can(run.id,op.loan_key):return fail("permission_revoked")
	if op.action=="water" and not yard.carry.active:
		if not yard.carry.lift(run.actor):return fail("out_of_reach")
		op.lift_until=service.now+.62
		return pending()
	return _at_or_go(run,op)


func _at_or_go(run:RefCounted,op:Dictionary)->Dictionary:
	var spot:Node3D=op.station.get_ref()
	if not is_instance_valid(spot):return fail("target_changed")
	if run.actor.global_position.distance_to(op.at)<=.54:return _contact(run,op,spot)
	var ref:String=run.view.issue("fixture",spot,{"front":op.at})
	if ref=="":return fail("limit")
	op.walk={"tool":"approach","args":{"target":ref},"key":op.key+"_to","station_step":true}
	return service.company.start(run,op.walk)


func _contact(run:RefCounted,op:Dictionary,spot:Node3D)->Dictionary:
	var yard:=_site()
	if yard==null or not service.promises.in_scope(run,spot):return fail("permission_revoked")
	if run.actor.global_position.distance_to(op.at)>.79:return fail("out_of_reach")
	var info:Dictionary=run.view.resolve(op.args.target)
	var current:Dictionary=service.adapters.stations._refresh(run,info)
	if current.is_empty() or current.station!=spot:return fail("target_changed")
	if op.action!="return_tool" and not current.node.global_position.is_equal_approx(op.observed):return fail("target_changed")
	if op.action in ["borrow","return_tool"] and not op.has("turned"):
		var nav:Node=run.actor.get_node("Navigator")
		var blocked:=_claim_stance(run,nav,op.key)
		if blocked!="":return fail(blocked)
		nav.face_point=spot.to_global(spot.yard.HOME+Vector3.UP*.32)
		op.turned=service.now+1.
		op.facing=true
		return pending()
	var choice:=OPTIONS.select(current,op.action)
	if not choice.get("available",false):return fail("target_changed")
	if op.args.has("with_item"):
		var second:Dictionary=service.adapters.stations._refresh(run,run.view.resolve(op.args.with_item))
		if second.is_empty() or second.station!=yard.pump or choice.get("with")!=second.kind:return fail("target_changed")
	match op.action:
		"water":
			if not service.claim(["garden_pump"],run.id,op.key,91.):return fail("busy")
			return _begin(run,op,spot)
		"borrow":
			if not yard.reserve_can(run.id,op.loan_key):return fail("busy")
			return ok(null,"borrowed_can")
		"return_tool":
			if not yard.has_can(run.id,op.loan_key):return fail("permission_revoked")
			if yard.carry.active:
				yard.carry.lower()
				op.lower_until=service.now+.6
				return pending()
			yard.return_can(run.id,op.loan_key)
			return ok(null,"returned_can")
		"fill":
			if not yard.has_can(run.id,op.loan_key) or not yard.can_lend():return fail("permission_revoked")
			var stage:=func(records:Dictionary,_ctx:Dictionary,_bag:RefCounted)->String:
				if not yard.has_can(run.id,op.loan_key) or not service.promises.in_scope(run,spot):return "permission_revoked"
				if not GROW.fill(records.get("workyard",{})):return "dry_source"
				return ""
			var reason:String=service.transfers.commit(TX.key(),"fill",stage)
			if reason!="":return fail(reason)
			yard.show_fill()
			op.filling=service.now+.4
			return pending()
	return fail("unavailable")


func poll_use(run:RefCounted,op:Dictionary)->Dictionary:
	var spot:Node3D=op.station.get_ref()
	if not is_instance_valid(spot) or not service.promises.in_scope(run,spot):return fail("permission_revoked")
	if op.day!=service.day():return fail("target_changed")
	var yard:Node3D=spot.yard
	if op.has("lift_until"):
		if not yard.carry.active:return fail("target_changed")
		if service.now<op.lift_until or yard.carry.weight<.99:return pending()
		op.erase("lift_until")
		return _at_or_go(run,op)
	if op.has("facing"):
		var nav:Node=run.actor.get_node("Navigator")
		if nav.command_owner!=op.key:return fail("superseded")
		if service.now<op.turned:return pending()
		nav.face_point=Vector3.INF
		nav.command_owner=""
		op.erase("facing")
		return _contact(run,op,spot)
	if op.has("lower_until"):
		if service.now<op.lower_until or yard.carry.active:return pending()
		yard.return_can(run.id,op.loan_key)
		return ok(null,"returned_can")
	if op.has("walk"):
		var status:Dictionary=service.company.poll(run,op.walk)
		if status.status!="ok":return status
		op.erase("walk")
		return _contact(run,op,spot)
	if op.has("filling"):
		if service.now<op.filling:return pending()
		return ok(null,"filled_can")
	if op.action!="water":return fail("unavailable")
	var result:=poll(run,op)
	if result.status=="ok":service.adapters.perception.finding(run,run.view.resolve(op.args.target))
	return result


## Called at the visible pour, after approach, turn and animation.
## Soil, one dose, who did the work and the receipt commit together.
func complete_pour(run:RefCounted,yard:Node3D,index:int)->String:
	if _site()!=yard or not service.permitted(run,run.op) or not service.promises.in_scope(run,yard.boxes[index]):return "permission_revoked"
	var stage:=func(records:Dictionary,_ctx:Dictionary,_bag:RefCounted)->String:
		if not yard.has_can(run.id,_key(run)) or not service.promises.in_scope(run,yard.boxes[index]):return "permission_revoked"
		if yard.rain_observed()!=false or not GROW.pour(records.workyard,index,run.id):return "target_changed"
		return service.promises.add_effect(run,records,"water",index)
	return service.transfers.commit(TX.key(),"water",stage)


func settled(run:RefCounted,_result:String)->void:
	if run.appointment.get("scope")!="garden":return
	var yard:=_site()
	if yard!=null:yard.return_can(run.id,_key(run))


func release(id:String,_pony:Node3D,_reason:String)->void:
	var mechanics:Node=game.get("mechanics") if is_instance_valid(game) else null
	var yard:Node3D=mechanics.get("workyard") if is_instance_valid(mechanics) else null
	if is_instance_valid(yard) and yard.borrower==id:yard.return_can(id,yard._loan_key)
