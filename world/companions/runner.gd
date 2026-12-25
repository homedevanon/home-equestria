extends RefCounted
## One actor, one dependency at a time. The owner registers the operation
## before dispatch. Even a synchronous rejection is consumed on a later tick.
const PROGRAM := preload("res://world/companions/program.gd")
var id: String
var origin: String
var serial: int
var revision: int
var epoch: int
var turn: int
var nonce: int
var actor: Node3D:
	get: return _actor.get_ref() if _actor != null else null
var _actor: WeakRef
var view: RefCounted
var vm := PROGRAM.new()
var op := {}
var service: Node
var _expires := 0.0
var _closed := false
var retries := 0
var one_shot := false
var last_instrument:={} # Confirmation of this run’s own completed claim only. Never saved.
var activity := ""
var invitation := 0
var departure := {}
var reading_source:={}
var page_request:={}
var book_request:={}
var directed := false
var spoken_turn := -1
var orientation:={}
var spoken_group := false
var asked_aloud := false
var spoken_at := -1.
var walk_to:=""
var appointment:={}
var findings:={}
const CHECKOUT:=preload("res://world/companions/checkout_consent.gd")
const REPORT:=preload("res://world/companions/errand_report.gd")
var order:={}
var waiting_price:=false
var music_control:=""
var spending:={}
var spent:=false
var quietly:=false
var observing:=false
var adjusting:=""
var confirmation := {}
# Set by a concrete event owner only. Never supplied by source text.
var stimulus:=0
var generations := {}
var skill_versions:={}
var block_versions:={}
var trials:={}
var revision_name:=""
## "Go there" ends with her standing there. Without this a companion walked
## to the door and at once fell back in behind the player. Two minutes, the
## same as a blocked meeting. done(), any later action or a new request wins.
const SETTLE:=120.
var settled:=false
var asked_to_stay:=false
var _arrived:=false
var _hold_step:=false
## Her last act was a walk that got there. walk_to returns on arrival.
var reached:=false


func keep_blocks()->bool:
	if trials.is_empty() or origin!="request" or retries!=0 or spoken_turn<0 or spoken_group or vm.recoveries>0:return true
	var ready:={}
	for key:String in vm.completed_blocks:
		if key not in trials:continue
		if service.library.blocks.generation(id,key)>0 and key!=revision_name:
			service.trace(id,key,"kept_existing")
			continue
		ready[key]=trials[key]
	if ready.is_empty():return true
	return service.library.blocks.publish(id,ready)

func current_code() -> bool:
	for name:String in skill_versions:
		if not service.library.skills.accepts_pin(name,skill_versions[name],origin=="promise"):return false
	for key:String in block_versions:
		if service.library.blocks.generation(id,key)!=block_versions[key]:return false
	for key in generations:
		if service.library.generation(id,key)!=generations[key]: return false
	return true

static func activity_of(tool: String) -> String:
	match tool:
		"serve","cook","set_out","eat","buy","give_item","check_pantry","pantry","find_stove","prepare": return "meal"
		"offer_copy","accept_copy","hand_back","collect_return","loan_copy","put_copy","take_copy","read","pass_turn","share_book","find_copy","find_book","borrow_copy","return_copy","turn_page","close_book": return "reading"
		"departure","travel": return "journey"
		"find_wheel","spin","shape","adjust_clay","fire","swap": return "wheel"
		"prepare_pan": return "cooking"
		"toast","sip","water": return "drink"
		"wash","turn_around","stop_wash": return "wash"
		"bathe","leave_bath": return "bath"
		"play","find_instrument": return "music"
		"borrow_player","return": return "loan"
	return ""

func _scope(steps: Array, known: Dictionary) -> String:
	for row: Dictionary in steps:
		var scope := activity_of(row.get("tool",""))
		if row.get("tool")=="buy" and row.get("args",{}).get("item")=="cider": scope="drink"
		if row.has("call"): scope = _scope(known[row.call].steps,known)
		if not scope.is_empty(): return scope
		for field in ["then","else","do","fail"]:
			if row.get(field) is Array:
				scope = _scope(row[field],known)
				if not scope.is_empty(): return scope
	return ""

var goal := ""
var last_op := ""
var last_value: Variant
## [operation, status, reason] of each step that ended, for a new plan after
## a failure in the world (program_retry.gd). Never saved.
var trail:Array[Array]=[]
const TRAIL:=64
var program: Dictionary:
	get: return vm.code

func setup(owner: Node, ticket: Dictionary, plan: Dictionary) -> String:
	service = owner
	id = ticket.id
	origin = ticket.origin
	if origin=="routine":stimulus=ticket.get("stimulus",0)
	directed = ticket.get("direction", false)
	if origin=="request":
		spending=ticket.get("spending",{}).duplicate()
		music_control=ticket.get("music_control","")
		if ticket.has("order"):
			order=ticket.order.duplicate(true)
			order.erase("topic")
			var viewer:Node3D=service.player()
			if not is_instance_valid(viewer) or not viewer.is_inside_tree():return "permission_revoked"
			order.viewer=weakref(viewer)
			order.meeting=viewer.global_position
			order.start=ticket.actor.get_ref().global_position
	if origin=="promise":
		appointment=ticket.get("appointment",{})
		quietly=appointment.get("quietly",false)
	departure = ticket.get("departure",{})
	spoken_turn = int(ticket.get("spoken_turn",-1))
	spoken_group = bool(ticket.get("spoken_group",false))
	asked_aloud=ticket.get("question",false)==true
	reading_source=ticket.get("reading_source",{})
	if spoken_turn>=0:
		spoken_at=service.now
		if not directed and not spoken_group and origin=="request" and spoken_turn==ticket.turn and ticket.get("retries",0)==0:
			var walk:Dictionary=ticket.get("walk",{})
			if walk.get("kind")=="guide" and not asked_aloud and not ticket.get("walk_declined",false) and not plan.has("save") and not plan.has("on"):
				orientation={"place":walk.get("to",""),"purpose":walk.get("purpose","")}
			page_request=ticket.get("page_request",{})
			book_request=ticket.get("book_request",{})
	if origin=="direct": confirmation=ticket.get("confirmation",{})
	revision = ticket.rev
	epoch = ticket.epoch
	turn = ticket.turn
	nonce = ticket.nonce
	_actor = ticket.actor
	view = ticket.view
	retries = int(ticket.get("retries",0))
	one_shot = ticket.has("interface")
	asked_to_stay = ticket.get("stay_there",false)==true
	_hold_step = ticket.get("hold_there",false)==true
	goal = str(plan.get("goal",plan.get("save","outing")))
	_expires = service.now + 600.
	var known: Dictionary = service.library.current(id)
	var error := vm.start(plan,ticket.get("tools",service.schema),service.predicates,known,view.handles(),service.result_types)
	if error.is_empty():
		for key in vm.dependencies: generations[key]=service.library.generation(id,key)
		skill_versions=ticket.get("skill_versions",{})
		if ticket.has("block_versions"):
			block_versions=ticket.block_versions
			trials=ticket.get("block_proposals",{})
			if ticket.get("revise",{}).get("kind")=="block":revision_name=ticket.revise.revision
			vm.call_markers=ticket.get("block_markers",{})
		activity = _scope(plan.steps,known)
		if quietly and is_instance_valid(actor): actor.set_meta("soft_steps",get_instance_id())
	return error

func matches() -> bool:
	return not _closed and epoch == service.epoch and revision == service.revision(id) and service.actor(id) == actor and is_instance_valid(actor) and actor.is_inside_tree()

func _debug(stage: String, value: String) -> void:
	if not is_instance_valid(service) or not "director" in service: return
	var director: Node = service.get("director")
	if is_instance_valid(director) and "program_debug" in director:
		director.program_debug.event(epoch,nonce,stage,value)


func _record_call(prior:Dictionary,status:String,why:String)->void:
	if not is_instance_valid(service) or not "director" in service:return
	var director:Node=service.get("director")
	if not is_instance_valid(director) or not "program_debug" in director:return
	var journal:Variant=director.get("program_debug")
	if not is_instance_valid(journal) or not journal.has_method("operation"):return
	var name:String=prior.tool
	if name=="find":name="find_nearest" if prior.get("nearest",false) else "find_all"
	elif name=="wait_for":name="wait_for_crossing" if prior.args.get("event")=="crossed" else "wait_until"
	elif name=="approach":name="walk_to"
	journal.operation(epoch,nonce,prior.key,name,status,why)


func _finish(result: String) -> void:
	if _closed: return
	_closed = true
	_abandon()
	service.finished(self,REPORT.outcome(self,result))

func stop() -> void:
	var notify:=not _closed
	_closed = true
	_abandon()
	if notify:_debug("End","cancelled")

func _abandon() -> void:
	if quietly and is_instance_valid(actor) and actor.get_meta("soft_steps",0)==get_instance_id():
		actor.remove_meta("soft_steps")
	if op.is_empty(): return
	var prior := op
	op = {}
	_record_call(prior,"cancelled","withdrawn")
	prior.adapter.cancel(self,prior)
	service.give_up(prior.key)

func advance() -> void:
	if _closed: return
	if not matches():
		_finish("unloaded_actor")
		return
	if not current_code():
		_finish("superseded")
		return
	if service.now >= _expires:
		_finish("timeout")
		return
	if waiting_price and CHECKOUT.waiting(service,self):return
	if not op.is_empty():
		if not service.permitted(self,op):
			_finish("permission_revoked")
			return
		if service.now >= op.deadline:
			_complete({"status":"failed","reason":"timeout"})
			return
		var answer: Dictionary = op.adapter.poll(self,op)
		if not _closed and answer.get("status") != "pending": _complete(answer)
		return
	for i in 4:
		var row := vm.next(service.facts(id,actor))
		if row.has("return"):
			if not _stays(row["return"]):
				_finish(row["return"])
				return
			settled=true
			row={"tool":"wait","args":{"seconds":SETTLE}}
		if not row.has("tool"): return
		var adapter: RefCounted = service.handlers.get(row.tool)
		if adapter == null or not service.permitted(self,row):
			_finish("permission_revoked")
			return
		if row.tool in PROGRAM.NEEDS_FREE_MOVEMENT and service.adapters.places.supporting_door(id):
			if row.tool!="approach" or not service.adapters.places.holding(id,view.resolve(row.args.target,"door")):
				_finish("release_door_first")
				return
		if row.has("anchor") and not _same_reference(row):
			_finish("target_changed")
			return
		if not PROGRAM.valid_args(row.args,service.schema[row.tool],{},view.handles()):
			_finish("target_changed")
			return
		serial += 1
		var key := "routine_%d_%d_%d" % [epoch,nonce,serial]
		op = {"key":key, "tool":row.tool, "args":row.args, "adapter":adapter,
			"deadline":service.now+90., "started":service.now}
		if row.get("via_report",false):op.via_report=true
		if row.get("nearest",false):op.nearest=true
		if row.get("caught",false):op.caught=true
		if row.get("listed",false):op.listed=true
		_debug(row.tool,"begin")
		service.trace(id,row.tool,"begin",key)
		var answer: Dictionary = adapter.start(self,op)
		if _closed or op.is_empty() or answer.get("status") == "pending": return
		_complete(answer)
		if _closed: return

## Only a spoken request, only at the end of a successful walk to a place,
## and only through the ordinary wait with its own consent and range checks.
func _stays(result:String)->bool:
	if settled or not _arrived or result!="done" or vm.released:return false
	if origin!="request" or observing or program.has("save") or program.has("on"):return false
	if not service.schema.has("wait") or not service.permitted(self,{"tool":"wait","args":{"seconds":SETTLE}}):return false
	# Waiting joins the player's company. A walk on its own is no such
	# agreement, so a pony who isn't along goes back to her own day.
	return service.paired(id) or asked_to_stay and service.willing(id)


func _complete(answer: Dictionary) -> void:
	var prior := op
	op = {}
	if answer.get("status") != "ok": prior.adapter.cancel(self,prior)
	service.give_up(prior.key)
	if not order.is_empty():REPORT.observed(self,prior,answer)
	last_op = prior.tool
	if prior.tool in ["approach","fly_to"]:_arrived=answer.get("status")=="ok" and view.resolve(prior.args.target).get("kind","") not in ["","player","pony","person","guest"]
	elif prior.tool=="step":_arrived=answer.get("status")=="ok" and _hold_step
	elif prior.tool not in ["inspect","note"] and not (prior.tool=="wait_for" and prior.args.get("event")=="arrived" and reached):_arrived=false
	if prior.tool not in ["inspect","note","wait_for"]:reached=prior.tool in ["approach","fly_to"] and answer.get("status")=="ok"
	last_value = answer.get("value")
	_record_call(prior,str(answer.get("status","failed")),str(answer.get("reason","ok")))
	trail.append([prior.tool,str(answer.get("status","failed")),str(answer.get("reason","ok"))])
	if trail.size()>TRAIL:trail.pop_front()
	_debug(prior.tool,str(answer.get("reason","ok")))
	service.trace(id,prior.tool,str(answer.get("reason","ok")),prior.key)
	vm.receive(answer)
	if prior.tool=="leave" and answer.get("status")=="ok" and prior.adapter==service.company and matches():
		# Never run a fallback or another step (even join) after withdrawing.
		# An unfinished saved candidate has not earned publication.
		_finish("left")
		if service.revision(id)==revision:service.invalidate(id,"left",true)


func _same_reference(row:Dictionary)->bool:
	if row.tool=="follow":
		if not service.allowed("places"):return false
		var place:Dictionary=view.resolve(row.anchor,"place")
		if place.is_empty():return false
		var directory:=preload("res://world/companions/adapters/places.gd")
		var live:Dictionary=directory.address(actor,row.args.to)
		return not live.is_empty() and place.node==live.node and place.data.get("place")==live.place and place.data.get("front")==live.front
	if row.tool not in ["find","find_seats"] or not service.allowed("perception"):return false
	var player_info:Dictionary=view.resolve(row.anchor,"player")
	return not player_info.is_empty() and player_info.node==service.player() and service.adapters.perception.visible_anchor(actor,player_info.node)
