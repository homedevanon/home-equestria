extends Node
## The running world's social agreements, separate from who owns movement.
## No capability, pending decision, node or operation crosses a world load.
signal changed(id: String, reason: String)
signal hint(id: String, text: String)
## Fired once after a successful personal escort, never at proposal time.
signal guided_arrival(id:String, actor:Node3D, place:String, purpose:String, departure:Vector3)
const ADAPTER := preload("res://world/companions/adapter.gd")
const VM := preload("res://world/companions/program.gd")
const CLOSE_REQUEST:=preload("res://world/companions/close_request.gd")
const CHECKOUT:=preload("res://world/companions/checkout_consent.gd")
const RUNNER := preload("res://world/companions/runner.gd")
const VIEW := preload("res://world/companions/observations.gd")
const ROUTINES := preload("res://world/companions/routines.gd")
const IDS := preload("res://world/names/id_alias.gd")
const COORDINATOR := preload("res://world/ai/pony_action_coordinator.gd")
const PERIOD := .12
const MAX_MEMBERS := 4
const SESSION_MODES := ["follow","wait","together","meet","journey"]
const SHARED := ["tea","company","seat","reading","journey","wheel","meal","cooking","music","wash","bath","drink","loan"]
var game: Node
var director: Node
var actions: Node
var library := ROUTINES.new()
var transfers := preload("res://world/companions/transactions.gd").new()
var now := 0.
var epoch := 0
var _serial := 0
var _revisions := {}
var _tickets := {}
var members := {}
var runs := {}
var glances := {}
var offers := {}
var refusals := {}
var adapters := {}
var handlers := {}
var schema := {}
var result_types := {}
var predicates := ["awake","together","at_home","on_train","morning"]
var leases := {}
var recent: Array[Dictionary] = []
var brain: RefCounted
var passengers:=preload("res://world/companions/passenger_request.gd").new()
var speech := preload("res://world/companions/spoken_offers.gd").new(self)
var company: RefCounted
var promises:=preload("res://world/companions/promises.gd").new()
var neighbours:=preload("res://world/ai/awareness_events/neighbours.gd").new()
var controls := preload("res://world/companions/controls.gd").new()
var enabled := true
var disabled: Array = []
var _timer: Timer
var _manual_clock := false
var _saved_domains := {}


func setup(host: Node, manual_clock := false) -> void:
	game = host
	transfers.service = self
	director = host.get("director")
	if is_instance_valid(director): actions = director.get("actions")
	if not is_instance_valid(actions):
		# AI off still has access to direct company controls and learned routines.
		actions = COORDINATOR.new()
		actions.name = "LocalActions"
		add_child(actions)
	_manual_clock = manual_clock
	var senses:RefCounted=director.get("awareness") if is_instance_valid(director) else null
	if senses==null or not senses.has_method("sees_peer"):senses=preload("res://world/ai/pony_awareness.gd").new()
	neighbours.bind(self,senses)
	add_to_group("pony_companions")
	add_to_group("interaction_hint_sources")
	controls.bind(self)
	var context: Node = host.get("world_context")
	if is_instance_valid(context) and context.has_signal("reopened"):
		context.reopened.connect(_reopen)
	company = preload("res://world/companions/company.gd").new()
	register_adapter("company",company)
	register_adapter("abilities",preload("res://world/companions/adapters/abilities.gd").new())
	register_adapter("perception",preload("res://world/companions/adapters/perception.gd").new())
	register_adapter("places",preload("res://world/companions/adapters/places.gd").new())
	register_adapter("kitchen",preload("res://world/companions/adapters/kitchen.gd").new())
	register_adapter("promises",promises)
	register_adapter("drinks",preload("res://world/companions/adapters/drinks.gd").new())
	register_adapter("preparation",preload("res://world/companions/adapters/preparation.gd").new())
	register_adapter("rail",preload("res://world/companions/adapters/rail.gd").new())
	register_adapter("reading",preload("res://world/companions/adapters/reading.gd").new())
	register_adapter("studio",preload("res://world/companions/adapters/studio.gd").new())
	register_adapter("keepsakes",preload("res://world/companions/adapters/keepsakes.gd").new())
	register_adapter("washroom",preload("res://world/companions/adapters/washroom.gd").new())
	register_adapter("occasion",preload("res://world/companions/adapters/occasion.gd").new())
	register_adapter("garden",preload("res://world/companions/adapters/garden.gd").new())
	register_adapter("stations",preload("res://world/companions/adapters/stations.gd").new())
	register_adapter("visits",preload("res://world/companions/adapters/visits.gd").new())
	register_adapter("music",preload("res://world/companions/adapters/music.gd").new())
	# Build the checked catalogue before compiling any stored routines. A
	# disabled pack contributes no signatures. Only a trusted adapter can
	# define an operation, and the existing registration guards still apply.
	var mods := get_node_or_null("/root/Mods") if is_inside_tree() else null
	if mods != null and mods.has_method("filter"):
		var extra: Variant = mods.filter("hoofscript.adapters", {}, {"world":host})
		if extra is Dictionary:
			for domain in extra:
				if domain is String and extra[domain] is ADAPTER: register_adapter(domain,extra[domain])
	if not library.skills.setup(schema,predicates,result_types):push_error("Unable to register built-in HoofScript skill: "+library.skills.problem)
	brain = preload("res://world/companions/decisions.gd").new()
	brain.bind(self)
	if is_instance_valid(director) and "companion_brain" in director:brain.use_game_settings()
	if not manual_clock:
		_timer = Timer.new()
		_timer.wait_time = PERIOD
		_timer.process_callback = Timer.TIMER_PROCESS_PHYSICS
		_timer.timeout.connect(tick.bind(PERIOD))
		add_child(_timer)
		_timer.start()

func interaction_hint() -> Dictionary: return controls.interaction_hint()

## A source or packed mod registers a composition from its own entry
## node after Mods.world_ready. There is no operation for registering
## code from a chat or a mod-supplied callback in an autonomous plan.
func register_skill(owner:Node,name:String,version:int,purpose:String,source:String)->String:
	if not is_inside_tree() or not is_instance_valid(owner) or owner.is_queued_for_deletion():return "unknown_owner"
	var mods:=get_node_or_null("/root/Mods")
	if mods==null or owner.get_parent()!=mods or mods.game!=game:return "unknown_owner"
	var author:=str(owner.name)
	if author=="game" or not VM.identifier(author) or not mods.is_active(author):return "unknown_owner"
	var entry:Script=owner.get_script()
	if entry==null or not entry.resource_path.begins_with("res://mods/"+author+"/"):return "unknown_owner"
	if not library.skills.register(author,name,version,purpose,source,schema):return library.skills.problem
	var close:=_forget_skills.bind(author)
	if not owner.tree_exiting.is_connected(close):owner.tree_exiting.connect(close,CONNECT_ONE_SHOT)
	return "ok"


func _forget_skills(author:String)->void:
	if author=="game":return
	for name:String in library.skills.entries.keys():
		if library.skills.entries[name].author==author:library.skills.entries.erase(name)


func register_adapter(key: String, adapter: RefCounted) -> bool:
	if not VM.identifier(key) or adapters.has(key) or not adapter is ADAPTER: return false
	var tools: Dictionary = adapter.tools()
	var outputs: Dictionary = adapter.results()
	for name in outputs:
		if not tools.has(name) or outputs[name] not in ["handle","list","pantry","bool","number"]: return false
	for tool in tools:
		if not VM.identifier(tool) or handlers.has(tool) or not tools[tool] is Dictionary: return false
	adapter.bind(self)
	result_types.merge(outputs)
	for tool in tools:
		handlers[tool] = adapter
		schema[tool] = tools[tool]
	for fact in adapter.predicates():
		if VM.identifier(fact) and fact not in predicates: predicates.append(fact)
	adapters[key] = adapter
	if _saved_domains.has(key):
		adapter.restore(_saved_domains[key])
		_saved_domains.erase(key)
	return true

## An entry-only mod may go away while a world stays open. Keep its saved
## state just as on a load without the mod. Action providers need a separate
## cancellation process and cannot be removed through this path.
func suspend_observer(key: String, adapter: ADAPTER) -> bool:
	if adapter == null or adapters.get(key) != adapter: return false
	if not adapter.tools().is_empty() or not adapter.predicates().is_empty(): return false
	var saved := adapter.checkpoint()
	if not saved.is_empty(): _saved_domains[key] = saved
	adapters.erase(key)
	return true


func set_enabled(active: bool) -> void:
	if active == enabled: return
	enabled = active
	if active: return
	# Revocation means landing with the rider before relinquishing
	# control. Only a world restore may clear the mount in midair.
	for pilot:String in passengers.active.keys():passengers.cancel(pilot)
	for id in runs.keys()+glances.keys()+members.keys()+offers.keys()+_tickets.keys():
		if runs.has(id) or glances.has(id) or members.has(id) or offers.has(id) or _tickets.has(id): invalidate(id,"disabled",true)
	if brain != null:
		brain._cancel_background()
		brain.clear_chat()

func allowed(key: String) -> bool:
	return enabled and key not in disabled and adapters.has(key)

func actor(id: String) -> Node3D:
	if not is_instance_valid(game): return null
	var population: Node = game.get("population")
	var pony: Variant
	if is_instance_valid(population): pony = population.live.get(id,{}).get("actor")
	if not is_instance_valid(pony) and is_instance_valid(director): pony = director.characters.get(id,{}).get("node")
	if not is_instance_valid(pony) or not pony is Node3D or not pony.is_inside_tree() or pony.is_queued_for_deletion(): return null
	return pony

func player() -> Node3D:
	var camera: Variant = game.get("player_camera") if is_instance_valid(game) else null
	if is_instance_valid(camera): return camera
	var ui: Node = game.get("inventory") if is_instance_valid(game) else null
	if is_instance_valid(ui) and is_instance_valid(ui.get("camera")): return ui.camera
	if is_instance_valid(director) and is_instance_valid(director.get("player_head")): return director.player_head
	return game.get("player") as Node3D if is_instance_valid(game) else null

func home(id: String) -> Node3D:
	var pop: Node = game.get("population")
	if is_instance_valid(pop) and pop.has_method("home_house"): return pop.home_house(id)
	return null

func clock() -> Node: return get_node_or_null("/root/TimeOfDay")
func day() -> int: return int(clock().day) if clock() != null else 0
func hour() -> float: return float(clock().hours) if clock() != null else 12.
func turn() -> int: return int(director._turn_id) if is_instance_valid(director) else 0
func revision(id: String) -> int: return int(_revisions.get(id,0))
func paired(id: String) -> bool: return members.has(id) and members[id].phase in ["active","paused"]
## A loan is not an agreement to follow, join the party, or take
## another item later. Its one-use lease is never checkpointed.
func loan_agreed(id:String,invitation:=0)->bool:
	var stamp:Dictionary=leases.get("loan:"+id,{})
	if stamp.is_empty() or stamp.until<=now or not allowed("keepsakes"):return false
	if invitation!=0 and stamp.get("agreement")!=invitation:return false
	return adapters.keepsakes.same_loan(id,stamp.get("held",{}))


func agreed(id: String, scope: String) -> bool:
	if scope=="loan":return loan_agreed(id)
	if scope=="journey" and allowed("rail"): return adapters.rail.going(id)
	return paired(id) and (scope == "company" or scope in members[id].grants)

func executor(id: String) -> Node:
	var pony := actor(id)
	if pony == null or not is_instance_valid(actions): return null
	var current: Variant = actions.executors.get(id)
	if not is_instance_valid(current) or not is_instance_valid(current.actor) or current.actor != pony:
		if is_instance_valid(director): return null
		actions.register_actor(id,pony)
	return actions.executors.get(id)

func interrupted(id: String, pony: Node3D, changing_places:=false, checking_sleep:=false) -> bool:
	if pony == null or pony.get("_held") == true or (not checking_sleep and pony.get("sleeping") == true): return true
	if pony.has_meta("player_rider") or pony.has_meta("balloon_passenger") or (not changing_places and pony.has_meta("cuddle_active")): return true
	var encounter: Node = game.get("encounters")
	if is_instance_valid(encounter) and encounter.claimed(id): return true
	var nav := pony.get_node_or_null("Navigator")
	if nav==null or not "reserved_by" in nav or str(nav.reserved_by).is_empty(): return false
	if str(nav.reserved_by)=="vehicle:express" and pony.has_meta("express_passenger") and paired(id):
		var line: Node = game.get("express")
		if is_instance_valid(line):
			var passenger:RefCounted=line.party.members.get(id,line.party.standing.get(id))
			if passenger!=null and passenger.actor==pony and passenger.managed: return false
	return true

func awake() -> bool:
	return game.get("player_sleeping") != true and (not is_instance_valid(game.get("sleep")) or game.sleep.get("sleeping") != true)

func facts(id: String, pony: Node3D) -> Dictionary:
	var residence := home(id)
	var result := {"awake":awake(),
		"together":paired(id), "on_train":pony.has_meta("express_passenger"), "morning":hour() >= 6. and hour() < 11.,
		"at_home":residence != null and residence.has_method("contains") and residence.contains(pony.global_position)}
	for key in adapters:
		if allowed(key): result.merge(adapters[key].facts(id,pony))
	return result

## Session generation precedes cancellation. A synchronous completion emitted
## during cleanup sees no matching owner, even for the same resident and turn.
func invalidate(id: String, reason: String, close := false, continuing := "") -> void:
	_revisions[id] = revision(id)+1
	_tickets.erase(id)
	if brain != null: brain.invalidate(id)
	_end_glance(id)
	if runs.has(id):
		var prior: RefCounted = runs[id]
		runs.erase(id)
		prior.stop()
		if prior.origin=="promise":promises.finish(prior,reason)
	offers.erase(id)
	if members.has(id) and members[id].has("grants"):
		for scope: String in members[id].grants.duplicate():
			if close or scope!=continuing:
				for a: RefCounted in adapters.values(): a.end_activity(id,scope)
	if close and members.has(id): members[id].phase = "closing"
	for a: RefCounted in adapters.values():
		# A second command to turn or close a solo reader's own copy
		# continues that activity even though there is no shared grant.
		if not close and reason=="superseded" and continuing=="reading" and a==adapters.reading:continue
		a.release(id,actor(id),reason)
	for key in leases.keys():
		if leases[key].id == id: leases.erase(key)
	if close: members.erase(id)
	elif members.has(id):
		members[id].rev = revision(id)
		if continuing.is_empty() or not agreed(id,continuing):
			members[id].grants = []
			members[id].erase("reading_source")
			members[id].erase("agreement")
		else: members[id].grants = [continuing]
	changed.emit(id,reason)

## She goes home, as asked. Being out together ends with that, the steps she is on do not.
func part(id: String) -> void:
	if not members.has(id): return
	for scope: String in members[id].grants.duplicate():
		for a: RefCounted in adapters.values(): a.end_activity(id,scope)
	members.erase(id)
	changed.emit(id,"withdrawn")


func end_scope(id: String, scope: String) -> void:
	if scope=="loan":leases.erase("loan:"+id)
	if not members.has(id) or scope not in members[id].grants: return
	members[id].grants.erase(scope)
	if scope=="reading":members[id].erase("reading_source")
	members[id].erase("agreement")
	for adapter: RefCounted in adapters.values(): adapter.end_activity(id,scope)
	changed.emit(id,"activity_ended")

## Declining is specific to a person and an activity, for the rest of
## this in-game day. Only a new choice about that activity clears it early.
func _declined(id: String, scope: String) -> void:
	if not refusals.has(id): refusals[id] = {}
	refusals[id][scope] = day()

func declined(id: String) -> Array:
	var items: Dictionary = refusals.get(id,{})
	var today := day()
	for scope in items.keys():
		if items[scope]!=today: items.erase(scope)
	if items.is_empty(): refusals.erase(id)
	return items.keys()

func _reconsidered(id: String, scope: String) -> void:
	if not refusals.has(id): return
	refusals[id].erase(scope)
	if refusals[id].is_empty(): refusals.erase(id)

func withdraw(id: String, reason := "withdrawn") -> void:
	passengers.cancel(id)
	if offers.has(id): _declined(id,offers[id].scope)
	invalidate(id,reason,true)
	trace(id,"leave",reason)
	if is_instance_valid(director) and director.get("_current") == id and director.get("state") in ["thinking","rendering","speaking"] and director.has_method("interrupt") and (director.get("group")==null or not director.group.active()):
		director.interrupt()

func propose(id: String, scope: String, from_player := false, label := "") -> bool:
	if not enabled or scope not in SHARED or offers.has(id) or not VIEW.near(actor(id),player(),10.): return false
	if interrupted(id,actor(id)) or (not paired(id) and members.size() >= MAX_MEMBERS): return false
	if not from_player and (scope in declined(id) or (brain!=null and not brain.may_interrupt())): return false
	_serial += 1
	offers[id] = {"key":_serial,"scope":scope,"from_player":from_player,"expires":now+35.,"actor":weakref(actor(id))}
	if scope=="reading" and allowed("reading"):
		var reader:RefCounted=adapters.reading.readers
		var asking:RefCounted=runs.get(id)
		if not from_player and asking!=null and asking.spoken_turn>=0 and not reader.same_source(id,asking.reading_source):
			offers.erase(id)
			return false
		offers[id].reading_source=reader.shared_source(id)
	if scope=="loan":
		var stamp:Dictionary=adapters.keepsakes.loan_snapshot(id) if allowed("keepsakes") else {}
		if stamp.is_empty():
			offers.erase(id)
			return false
		offers[id].loan_item=stamp
	if scope=="journey":
		var departure:Dictionary=adapters.rail.departure(actor(id)) if allowed("rail") else {}
		var active:RefCounted=runs.get(id)
		if departure.is_empty() or (not from_player and active!=null and active.spoken_turn>=0 and active.departure!=departure):
			offers.erase(id)
			return false
		offers[id].departure=departure
	if not label.is_empty(): offers[id].label = label.left(42)
	if not from_player:
		if not speech.present(id,offers[id]):
			offers.erase(id)
			return false
		brain.count_interrupt()
	changed.emit(id,"invited")
	return true

func defer_offer(id:String, key:int)->bool:
	var offer:Dictionary=offers.get(id,{})
	if offer.get("key")!=key or offer.from_player or not offer.has("heard") or offer.expires<=now:return false
	if offer.actor.get_ref()!=actor(id) or not VIEW.near(actor(id),player(),6.):return false
	offers.erase(id)
	_declined(id,offer.scope)
	# A background proposal may be waiting on the answer. The
	# unfinished program must not take an approval branch later.
	var run:RefCounted=runs.get(id)
	if run!=null and run.invitation==key:
		run._finish("later")
	trace(id,"invitation","later")
	changed.emit(id,"postponed")
	return true


func answer(id: String, key: int, yes: bool, by_player: bool) -> bool:
	var offer: Dictionary = offers.get(id,{})
	if offer.is_empty() or offer.key != key or by_player == offer.from_player or now >= offer.expires: return false
	if offer.scope=="purchase":return false # Only the immediate, addressed speech channel can confirm a price.
	if offer.actor.get_ref() != actor(id) or not VIEW.near(actor(id),player(),10.): return false
	if yes and offer.scope=="journey" and (not allowed("rail") or not adapters.rail.matches(actor(id),offer.get("departure",{}))):
		offers.erase(id)
		trace(id,"travel","changed_departure")
		changed.emit(id,"expired")
		return false
	if yes and (interrupted(id,actor(id)) or (not paired(id) and members.size()>=MAX_MEMBERS)): return false
	if offer.scope=="tea":
		if not by_player or not allowed("occasion") or not adapters.occasion.answer(id,offer,yes):return false
		offers.erase(id)
		if not yes:_declined(id,"tea")
		trace(id,"tea","agreed" if yes else "declined")
		changed.emit(id,"accepted" if yes else "declined")
		return true
	offers.erase(id)
	if not yes:
		_declined(id,offer.scope)
		var run: Variant = runs.get(id)
		if run != null and run.invitation == key: invalidate(id,"declining")
		trace(id,"invitation","declined")
		changed.emit(id,"declined")
		return true
	if offer.scope=="reading" and not offer.get("reading_source",{}).is_empty() and (not allowed("reading") or not adapters.reading.readers.same_source(id,offer.reading_source)):
		trace(id,"reading","target_changed")
		if runs.has(id) and runs[id].invitation==key:invalidate(id,"target_changed")
		return false
	if offer.scope=="loan":
		if not allowed("keepsakes") or not adapters.keepsakes.same_loan(id,offer.get("loan_item",{})):
			trace(id,"loan","target_changed")
			if runs.has(id) and runs[id].invitation==key:invalidate(id,"target_changed")
			return false
		var slot:="loan:"+id
		if not claim([slot],id,"loan_%d"%key,5.):return false
		leases[slot].held=offer.loan_item
		leases[slot].agreement=key
		_reconsidered(id,"loan")
		changed.emit(id,"accepted")
		return true
	if not paired(id) and not join(id,"together"): return false
	if offer.scope=="journey":
		if not adapters.rail.accept(id,key,offer.departure): return false
		_reconsidered(id,offer.scope)
		changed.emit(id,"accepted")
		return true
	var old: Array = members[id].grants
	if not old.is_empty() and offer.scope not in old:
		for a: RefCounted in adapters.values(): a.end_activity(id,old[0])
	members[id].erase("reading_source")
	if offer.scope=="reading":members[id].reading_source=offer.get("reading_source",{})
	members[id].grants = [offer.scope]
	members[id].agreement = key
	members[id].actor = weakref(actor(id))
	_reconsidered(id,offer.scope)
	changed.emit(id,"accepted")
	return true

## Direct invitations are evaluated locally even when dialogue is off.
## A busy pony or one who has asked for space can decline. This entry
## point is unavailable to generated plans.
# A future job can reserve time, never the resident or the other
# party. A meeting-triggered loan has no time window to reserve.
func duty_window(id:String,day_number:int)->Vector2:
	if not allowed("promises") or brain==null or brain.classic:return Vector2.ZERO
	var job:Dictionary=promises.pending_orders.get(id,{})
	if job.get("day")!=day_number or job.get("scope")=="handoff" or not promises._enabled(job):return Vector2.ZERO
	return VM.WINDOWS.get(job.get("window",""),Vector2.ZERO)


func morning_shift(id:String,day_number:int)->bool:
	# Starting a shift can remove the pending order. Keep today's waking
	# schedule on reload without recreating the order or its permissions.
	if transfers.records.get("morning_work",{}).get(id)==day_number:return true
	return duty_window(id,day_number)==VM.WINDOWS.tomorrow_morning


func willing(id: String) -> bool:
	var pony := actor(id)
	if pony==null or interrupted(id,pony) or not VIEW.near(pony,player(),4.): return false
	var context: Node = game.get("world_context")
	var bonds: Node = context.get("player_bonds") if is_instance_valid(context) else null
	if is_instance_valid(bonds) and bonds.has_method("record_for"):
		var record: Dictionary = bonds.record_for(id)
		if bonds.anger(id)>=35. or bonds.now()<float(record.get("cooldowns",{}).get("boundary",0.)): return false
	var day_runner := game.get_node_or_null("DayRunner")
	if day_runner!=null and day_runner.cards.has(id):
		var card: Dictionary = day_runner.cards[id]
		if card.index<card.steps.size():
			var step: Dictionary = card.steps[card.index]
			if step.get("fixed",false) and float(step.start)<=day_runner._card_hours()+.25: return false
	return true

func invite(id: String, scope: String) -> bool:
	if agreed(id,scope): return true
	if not propose(id,scope,true): return false
	var key: int = offers[id].key
	var yes := willing(id)
	if not answer(id,key,yes,false): return false
	return yes

func occupied(id: String) -> bool:
	if passengers.ongoing(id):return true
	for key in adapters:
		if allowed(key) and adapters[key].occupied(id): return true
	return false

func join(id: String, mode: String) -> bool:
	if not enabled or mode not in SESSION_MODES or actor(id) == null: return false
	if not members.has(id):
		if members.size() >= MAX_MEMBERS or not VIEW.near(actor(id),player(),18.): return false
		_serial += 1
		var slot := 0
		var occupied: Array = members.values().map(func(m: Dictionary) -> int: return m.slot)
		while slot in occupied: slot += 1
		members[id] = {"uid":_serial,"rev":revision(id),"phase":"active","mode":mode,"grants":[],"slot":slot}
	else:
		members[id].mode = mode
		members[id].phase = "active"
	members[id].actor = weakref(actor(id))
	changed.emit(id,mode)
	return true

func ticket(id: String, origin: String, retries := 0) -> Dictionary:
	var pony := actor(id)
	if not enabled or pony == null: return {}
	if brain != null and brain.classic and origin not in ["direct","resume"]: return {}
	_serial += 1
	var t := {"id":id,"epoch":epoch,"rev":revision(id),"nonce":_serial,"actor":weakref(pony),
		"turn":turn(),"view":VIEW.new(_serial),"origin":origin,"retries":retries,"expires":now+100.}
	if origin in ["request","direct"]:
		for key in adapters:
			if not allowed(key) or not adapters[key].occupied(id):continue
			var current:Dictionary=adapters[key].control_tokens(id)
			for tool:String in current:
				if handlers.get(tool)!=adapters[key] or not current[tool] is String or current[tool].is_empty():continue
				if not t.has("controls"):t.controls={}
				t.controls[tool]=current[tool]
	if offers.has(id): t.offer = offers[id].key
	_tickets[id] = t
	return t

func fresh(t: Dictionary) -> bool:
	if t.is_empty() or not enabled or t.epoch != epoch or t.turn != turn() or now >= t.expires: return false
	if t.has("customer") and not CHECKOUT.present_together(self,t.id,t.actor.get_ref(),t.customer):return false
	if t.rev != revision(t.id) or _tickets.get(t.id,{}).get("nonce") != t.nonce: return false
	return actor(t.id) != null and t.actor.get_ref() == actor(t.id)

## A request may be asked again only while nothing about its permission has
## changed: the same world, body, agreements and open offer.
func renewable(t:Dictionary)->bool:
	if t.is_empty() or not enabled or t.epoch!=epoch or t.rev!=revision(t.id):return false
	if actor(t.id)==null or t.actor.get_ref()!=actor(t.id):return false
	if t.has("offer") and offers.get(t.id,{}).get("key",0)!=t.offer:return false
	return not t.has("customer") or CHECKOUT.present_together(self,t.id,t.actor.get_ref(),t.customer)


## The same ticket for the same request (program_retry.gd). Only its turn and
## its time limit are new. Its tools, budget and grants stay as they were.
func renew(t:Dictionary)->bool:
	if not renewable(t):return false
	t.turn=turn()
	t.expires=now+100.
	_tickets[t.id]=t
	return true


func abandon(t: Dictionary) -> void:
	if not t.is_empty() and _tickets.get(t.id,{}).get("nonce") == t.nonce: _tickets.erase(t.id)

## Internal entry point for a resident's own bounded investigation.
## Only programs are accepted here, never dialogue or event text.
## Do not displace an in-flight user answer or override a physical action.
func investigate(id:String,source:String)->String:
	if not allowed("perception") or brain==null or brain.classic:return "disabled"
	if _tickets.has(id) or glances.has(id):return "busy"
	var current:=actor(id)
	if not is_instance_valid(current) or current.get("sleeping")==true:return "unavailable"
	var menu:Dictionary=adapters.perception.available(id,current,true)
	if allowed("reading") and not adapters.reading.copies.loan(id).is_empty():menu.loan_copy={}
	if allowed("stations"):menu.choices=schema.choices
	if allowed("places"):
		menu.find_seats=schema.find_seats
		menu.seat_members=schema.seat_members
	if allowed("kitchen"):
		var culinary:Dictionary=adapters.kitchen.available(id,current,true)
		for op:String in ["capacity","pantry"]:
			if culinary.has(op):menu[op]=culinary[op]
	var compiler:=preload("res://world/companions/blocks/compiler.gd").new()
	var doc:=compiler.compile(source,menu,predicates,result_types,library.blocks.current(id),library.visible_skills(id,menu))
	if doc.is_empty():return compiler.error
	if not compiler.proposals.is_empty() or doc.has("once") or doc.has("save") or not preload("res://world/companions/outing_request.gd").only_read(doc.steps):return "permission_revoked"
	var t:=ticket(id,"investigation")
	if t.is_empty():return "unavailable"
	t.tools=menu
	compiler.pin_dependencies(t,library)
	return submit(t,doc)


func _end_glance(id:String)->void:
	if not glances.has(id):return
	var glance:RefCounted=glances[id]
	glances.erase(id)
	glance.stop()


func submit(t: Dictionary, data: Variant) -> String:
	if not fresh(t): return "stale"
	abandon(t)
	var id: String = t.id
	if not data is Dictionary: return "invalid_decision"
	if t.has("stimulus"):
		if t.origin!="routine" or t.get("event")!=data.get("on") or not data.has("save") or data.has("once"):return "permission_revoked"
		if not allowed("perception") or not neighbours.enabled or neighbours.book.lookup(id,actor(id),t.stimulus).is_empty():return "target_changed"
	if t.has("order"):
		var payment_issue:=CHECKOUT.validate(t,data)
		if not payment_issue.is_empty():return payment_issue
	if t.has("edit"):
		return preload("res://world/companions/blocks/library_edit.gd").apply(self,t,data)
	if t.origin=="request" and t.has("walk") and (data.has("retire") or data.has("restore")):return "permission_revoked"
	if t.has("revise"):
		var revision_info:Dictionary=t.revise
		var name:String=revision_info.revision
		if t.origin!="request" or t.get("spoken_group",true) or t.get("spoken_turn",-1)!=t.turn or t.retries>0:return "permission_revoked"
		if revision_info.kind=="block":
			if not t.get("block_proposals",{}).has(name) or data.has("save"):return "wrong_definition"
			if library.blocks.generation(id,name)!=revision_info.generation:return "superseded"
		else:
			if data.get("save")!=name:return "wrong_definition"
			if library.generation(id,name)!=revision_info.generation:return "superseded"
	if t.has("ride_problem"):return "ride_unavailable"
	if t.has("passage") and (t.get("touch")!="give_ride" or data.size()!=2 or not CLOSE_REQUEST.standalone(data) or data.steps[0].get("tool")!="give_ride"):return "permission_revoked"
	if t.get("direction",false):
		for change: String in ["save","on","once","retire","restore"]:
			if data.has(change):return "direction_is_one_turn"
		if not t.get("block_proposals",{}).is_empty():return "direction_is_one_turn"
	if t.origin=="request" and t.get("walk",{}).get("kind") in ["story","other","farewell"]:return "not_addressed"
	if t.origin=="request" and t.get("walk",{}).get("kind")=="inquiry":
		for mutation:String in ["retire","restore","on","save","once"]:
			if data.has(mutation):return "not_addressed"
		if not t.get("block_proposals",{}).is_empty():return "not_addressed"
	if t.has("booking") or data.has("once"):
		if interrupted(id,actor(id)):return "busy"
		return promises.accept(t,data)
	if t.origin=="promise" and (not t.has("appointment") or not allowed("promises")):return "permission_revoked"
	# A repair may finish a movement using the limited schema, never
	# install a program or manage the resident's saved library.
	if t.get("retries",0)>0 and (data.has("save") or data.has("restore") or data.has("retire")):return "permission_revoked"
	if data.has("save") and data.save is String:
		if library.retired(id,data.save):return "retired"
		var current:Dictionary=library.current(id).get(data.save,{})
		if not current.is_empty() and current!=data:
			# Only the requested named change or a review of this exact
			# routine may replace it. Replaying a scheduled trial uses its
			# normal event path. No candidate inherits a recurring grant.
			if t.origin=="request" and t.has("walk") and not t.has("revise"):return "revision_not_requested"
			if t.origin=="self" and t.has("event") and t.get("reviewing")!=current:return "wrong_definition"
	if data.get("version") == 1 and data.size() == 2:
		for action in ["retire","restore"]:
			if data.has(action) and VM.identifier(data[action]):
				if t.origin not in ["direct","request"]:return "permission_revoked"
				var change := library.manage(id,data[action],action,schema,predicates,result_types)
				if change=="ok":
					if runs.has(id) and not runs[id].current_code(): invalidate(id,"superseded")
					trace(id,data[action],action)
				return change
	# A physical invitation is valid only as a witnessed single step.
	# Remove the extra verb before validating any other program.
	var close:=t.has("touch") and CLOSE_REQUEST.standalone(data)
	if t.has("touch") and (not close or not t.get("block_proposals",{}).is_empty() or not t.get("block_versions",{}).is_empty() or not t.get("skill_versions",{}).is_empty()):return "permission_revoked"
	var run := RUNNER.new()
	var error := run.setup(self,t,data)
	if not error.is_empty(): return error
	if data.get("preview",false): return "valid"
	if not t.get("walk",{}).is_empty() and not close:
		# Bind only after the original program, including every branch,
		# passed. Revalidate a private copy against the same tools.
		var bound:Dictionary=data.duplicate(true)
		var reason:=preload("res://world/companions/outing_request.gd").bind_trip(t,bound)
		if reason!="":return reason
		if t.has("inherited") or t.has("accepted_invitation") or t.has("gaze_only"):
			data=bound
			run=RUNNER.new()
			error=run.setup(self,t,data)
			if error!="":return error
			if t.has("gaze_only"):trace(id,"face","preserve_activity")
			else:trace(id,"follow","supplied_place" if t.has("inherited") else "existing_invitation")
	# The existing bed partner may agree to leave her place in this
	# same rest. Carry, sleep, story reservations and other holds win.
	if passengers.aloft(id,actor(id)):return passengers.on_the_way(self,id,data)
	if interrupted(id,actor(id),close and CLOSE_REQUEST.changing_places(game,actor(id),t)): return "busy"
	if t.has("walk_to"):
		run.walk_to=t.walk_to
		if not run.walk_to.is_empty() and (not allowed("places") or company.DIRECTORY.address(actor(id),run.walk_to).is_empty()):return "unknown_place"
	if close:return CLOSE_REQUEST.accept(self,t,data.steps[0].tool,data.steps[0].get("args",{}))
	# A turn or stop operates on its current owner, not a new wash,
	# visit or workshop. Never cancel that owner before its own control
	# can run. Use the existing short, non-displacing execution slot.
	if data.steps.size()==1 and t.has("controls") and not data.has("save") and not data.has("on") and t.get("block_proposals",{}).is_empty():
		var control:String=data.steps[0].get("tool","")
		if t.controls.has(control):
			if data.steps[0].has("fail") or glances.has(id):return "busy"
			if handlers[control].control_tokens(id).get(control)!=t.controls[control]:return "target_changed"
			run.adjusting=t.controls[control]
			glances[id]=run
			trace(id,"control","started")
			return "ok"
	var read_only:=VM.only_read(data.steps)
	if t.origin=="investigation" and not read_only:return "permission_revoked"
	# A saved listener uses the normal view, generation pins and
	# cancellation path. No movement or company owner is displaced.
	if t.origin=="routine" and run.stimulus>0 and read_only:
		if glances.has(id) or not allowed("perception"):return "busy"
		run.observing=true
		glances[id]=run
		trace(id,run.goal,"observing")
		return "ok"
	var inquiry:bool=t.origin=="request" and t.get("walk",{}).get("kind")=="inquiry" and preload("res://world/companions/outing_request.gd").inquiry_steps(data.steps)
	if t.origin in ["self","request","investigation"] and (read_only or inquiry) and not data.has("save"):
		if glances.has(id):return "busy"
		run.observing=true
		glances[id]=run
		trace(id,"investigate","started")
		return "ok"
	if t.origin=="request" and not data.has("save") and not data.has("on") and preload("res://world/companions/outing_request.gd").only_gaze(data.steps):
		_end_glance(id)
		glances[id]=run
		trace(id,"glance","started")
		return "ok"
	if t.origin in ["self","routine"] and (runs.has(id) or paired(id)): return "busy"
	if t.origin=="self" and t.has("event") and data.has("on") and data.on!=t.event and data.on!="manual":
		if not library.trial(id,data): return "library_full"
		trace(id,data.save,"scheduled")
		return "ok"
	var first: Dictionary = data.steps[0]
	# Only the pony may answer a player invitation. A response is bound to
	# the offer she saw. A reply to a different question cannot accept it.
	if first.get("tool")=="answer":
		if not offers.has(id) or not offers[id].from_player or t.get("offer")!=offers[id].key: return "permission_revoked"
		if data.steps.size()==1:
			# Direct answers complete synchronously. Keep a receipt
			# even when no movement or follow-up action was requested.
			var accepted: bool = first.args.choice=="yes"
			var completed := answer(id,t.offer,accepted,false)
			var outcome := ("agreed" if accepted else "declined") if completed else "permission_revoked"
			trace(id,"answer",outcome)
			if brain!=null:brain._debug_event(t,"Answer",outcome)
			if not completed: return "permission_revoked"
			trace(id,"invitation","done")
			return "ok"
		if first.args.choice!="yes": return "permission_revoked"
		run.invitation = t.offer
	# A question creates a ticket without replacing an agreement. A real
	# correction invalidates movement, pending chat and old capabilities.
	if first.get("return") in ["quiet","later","ask","decline"] and t.origin=="request": return "ok"
	# Reading the board or asking to board does not replace a walk.
	# Only a confirmed place on the train can release ground control.
	var timetable:bool = data.steps.size()==1 and first.get("tool") in ["departure","travel"] and not first.has("fail")
	if runs.has(id) or (t.origin in ["direct","request","repair"] and not timetable) or offers.has(id):
		var answering: Dictionary = offers.get(id,{}) if run.invitation!=0 else {}
		invalidate(id,"superseded",false,run.activity)
		if not answering.is_empty(): offers[id] = answering
		run.revision = revision(id)
	runs[id] = run
	if t.has("order"):CHECKOUT.hold(self,run,t)
	trace(id,run.goal,"started")
	return "ok"

func direct(id: String, tool: String, args := {}) -> String:
	if tool == "leave":
		withdraw(id)
		return "ok"
	# A request beside someone doesn't override a boundary or an appointment.
	# Existing agreements can still be stopped immediately at any distance.
	if tool in ["follow","wait","join","regroup"] and not paired(id) and not willing(id):
		hint.emit(id,"I can’t come along right now.")
		return "declined"
	if tool not in ["follow","wait","join","stand","return","pass_turn","look","read","regroup","release","toast","water","swap"]: return "permission_revoked"
	return submit(ticket(id,"direct"),{"version":1,"goal":tool,"steps":[{"tool":tool,"args":args}]})

## A caller may know the text of an earlier action ID. Only the exact
## order handed over during the current operation is a runner command.
## Consume it before the executor can report back or trigger callbacks.
func commit_command(run:RefCounted,op:Dictionary,action:Dictionary,targets:Dictionary,serial_turn:int)->String:
	if run==null or not run.matches() or op.get("key","")!=action.get("id"):return "stale command"
	var step:Dictionary=run.op
	# Kitchen and garden run the approach as a child of the current step.
	if not is_same(step,op) and not is_same(step.get("walk"),op):return "stale command"
	step.command=action
	var result:String=actions.commit(run.id,[action],targets,serial_turn)
	step.erase("command")
	return result


func claim_command(id:String,action:Dictionary)->bool:
	for owners:Dictionary in [runs,glances]:
		var run:RefCounted=owners.get(id)
		if run==null or not run.matches():continue
		var current:Dictionary=run.op
		if not is_same(current.get("command"),action):continue
		current.erase("command")
		return true
	return false


func permitted(run: RefCounted, row: Dictionary) -> bool:
	# The bed owner may finish reporting a night-time arrival.
	# Asleep actors still cannot start the next operation.
	var checking_sleep:bool=row.tool=="go_to_bed" and row.has("rest")
	if not enabled or not run.matches() or interrupted(run.id,run.actor,false,checking_sleep): return false
	if adapters.find_key(handlers.get(row.tool)) in disabled: return false
	if not run.adjusting.is_empty() and handlers[row.tool].control_tokens(run.id).get(row.tool)!=run.adjusting:return false
	if run.origin=="promise" and not promises.permitted(run,row.tool):return false
	if row.tool in ["note","offer_portion"] and run.origin!="promise":return false
	if row.tool=="answer" and (run.invitation==0 or offers.get(run.id,{}).get("key")!=run.invitation): return false
	if row.tool=="borrow_player" and run.origin in ["self","routine"]:return run.invitation!=0 and loan_agreed(run.id,run.invitation)
	if run.origin in ["self","routine"] and row.tool in ["join","follow","wait","lead","regroup","pass_turn","toast","wash","bathe","leave"]:
		var m: Dictionary = members.get(run.id,{})
		if run.invitation==0 or m.get("agreement")!=run.invitation: return false
		var scope: String = run.activity_of(row.tool)
		if not scope.is_empty() and not agreed(run.id,scope): return false
	return true

func _publish_completed(run:RefCounted,outcome:String)->String:
	if outcome=="done" and not run.current_code():return "superseded"
	if outcome=="done" and not run.keep_blocks():outcome="library_full"
	if outcome == "done" and run.program.has("save"):
		if run.vm.successes==0: outcome = "quiet"
		elif run.vm.recoveries>0 and library.current(run.id).has(run.program.save) and library.current(run.id)[run.program.save]!=run.program:outcome="trial_incomplete"
		elif not library.keep(run.id,run.program): outcome = "library_full"
	return outcome


func finished(run: RefCounted, result: String) -> void:
	if run.waiting_price and offers.get(run.id,{}).get("key")==run.invitation:offers.erase(run.id)
	if glances.get(run.id)==run:
		if not run.adjusting.is_empty():
			glances.erase(run.id)
			run._debug("End",result)
			trace(run.id,"control",result)
			if run.directed:hint.emit(run.id,"HoofScript · "+result.replace("_"," ").capitalize())
			return
		result=_publish_completed(run,result)
		glances.erase(run.id)
		if run.observing:library.note(run.id,run.goal,result,run.vm.last_reason,day())
		run._debug("End",result)
		trace(run.id,"investigate" if run.observing else "glance",result)
		if (brain==null or not brain.ended(run.nonce,result,run)) and run.directed:hint.emit(run.id, "HoofScript · " + ("Finished looking" if result == "done" else str(run.vm.last_reason).replace("_", " ")))
		return
	if runs.get(run.id) != run: return
	runs.erase(run.id)
	for adapter: RefCounted in adapters.values(): adapter.settled(run,result)
	var outcome:String=promises.finish(run,result) if run.origin=="promise" else result
	outcome=_publish_completed(run,outcome)
	if not run.order.is_empty():run.REPORT.remember(run,outcome)
	library.note(run.id,run.goal,outcome,run.vm.last_reason,day())
	run._debug("End",outcome)
	trace(run.id,run.goal,outcome)
	# The retry message says it already, with its own buttons.
	var told:bool=brain!=null and brain.ended(run.nonce,outcome,run)
	# An order that failed before anything was paid or handed over is hers to explain, not the game's.
	var goods:bool=run.order.get("delivered",false) or run.order.has("paid") or run.order.get("collect",false)
	if not told and not run.directed and not run.order.is_empty() and outcome!="done" and not goods:
		quietly(run.id,run.goal,str(run.vm.last_reason) if str(run.vm.last_reason) not in ["","ok"] else outcome)
	elif not told and (run.directed or not run.order.is_empty()):
		var info := "Finished" if outcome == "done" else outcome.replace("_"," ").capitalize()
		if run.order.get("delivered",false):info="Delivered" if outcome=="done" else "Delivered · "+info
		elif run.order.has("paid") or run.order.get("collect",false):info+=" · Paid, held for you"
		if outcome != "done" and not str(run.vm.last_reason) in ["", "ok", outcome]:
			info += " · " + str(run.vm.last_reason).replace("_", " ")
		hint.emit(run.id, "HoofScript · " + info)
	changed.emit(run.id,outcome)
	if brain != null and not told: brain.after(run,outcome)

func claim(keys: Array, id: String, op: String, seconds: float) -> bool:
	var ordered := keys.duplicate()
	ordered.sort()
	for key in ordered:
		var existing: Dictionary = leases.get(key,{})
		if not existing.is_empty() and existing.until > now and existing.op != op: return false
	for key in ordered: leases[key] = {"id":id,"op":op,"until":now+seconds}
	return true

func give_up(op: String) -> void:
	for key in leases.keys():
		if leases[key].op == op: leases.erase(key)

## What went wrong with a pony's plan is for the log and the inspector. While the player talks to her it is
## never put on the screen (Anon, 27 December 2026).
func quietly(id: String, what: String, reason: String) -> void:
	print("[hoofscript] %s: %s (%s)" % [id,what,reason])
	trace(id,what,reason)


func trace(id: String, tool: String, reason: String, key := "") -> void:
	recent.append({"id":id,"at":snappedf(now,.1),"tool":tool,"reason":reason,"op":key})
	if recent.size() > 80: recent.pop_front()

func tick(delta: float) -> void:
	now += delta
	if not is_instance_valid(game): return
	if not _manual_clock:
		var saves: Node = game.get("saves")
		if not is_instance_valid(saves) or not saves.ready_to_save or saves.restoring: return
		# Sensing remains physical with the planner disabled or no director.
		neighbours.tick()
	if not enabled:
		# Placed copies and ceramics belong to the world. Rebuild their
		# physical presence on streamed supports even with activity off.
		# The display owners already bound work to their own cadence.
		if adapters.has("keepsakes"):adapters.keepsakes.display.sync(now)
		if adapters.has("reading") and adapters.has("keepsakes"):adapters.reading.cover.tick(now)
		return
	controls.tick(delta)
	for id in members.keys():
		var member: Dictionary = members[id]
		var pony := actor(id)
		if member.has("actor") and (pony == null or member.actor.get_ref() != pony):
			invalidate(id,"actor_changed")
			member.erase("actor")
			member.phase = "paused"
		elif not member.has("actor") and pony != null: member.actor = weakref(pony)
	for key in leases.keys():
		if leases[key].until <= now: leases.erase(key)
	for id in offers.keys():
		speech.pause(id,delta)
		var offer:Dictionary=offers[id]
		if offer.get("scope")=="purchase" and offer.has("request") and not CHECKOUT.pending(self,id,offer):
			offers.erase(id)
			trace(id,"purchase","permission_revoked")
			changed.emit(id,"expired")
			continue
		if now >= offers[id].expires or actor(id) == null or offers[id].actor.get_ref() != actor(id):
			_declined(id,offers[id].scope)
			var expired: int = offers[id].key
			offers.erase(id)
			if runs.has(id) and runs[id].invitation == expired: invalidate(id,"timed_out")
			changed.emit(id,"expired")
	for id in _tickets.keys():
		if not fresh(_tickets[id]): _tickets.erase(id)
	for key in adapters:
		if allowed(key): adapters[key].tick(now)
	passengers.tick(self,delta)
	for id in runs.keys():
		if runs.has(id): runs[id].advance()
	if not glances.is_empty():
		for id in glances.keys():
			if glances.has(id):glances[id].advance()
	if brain != null: brain.tick(now)

## Console only. No conversation text, prompts or provider details.
func describe() -> String:
	var lines: PackedStringArray = []
	var ids := members.keys()
	for id in runs:
		if id not in ids: ids.append(id)
	for id: String in ids:
		var m: Dictionary = members.get(id,{})
		var pony := actor(id)
		var nav := pony.get_node_or_null("Navigator") if pony != null else null
		var row := "%s · %s · %s · slot %s" % [id,m.get("mode","independent"),m.get("phase","active"),str(m.get("slot","—"))]
		if nav != null:
			row += "\n  owner %s · reserved %s · %s" % [nav.get("command_owner"),nav.get("reserved_by"),nav.get("reason")]
			if nav.get("_has_target")==true and nav.get("target") is Vector3:
				row += " · goal %s" % [nav.target.snapped(Vector3.ONE*.1)]
			if pony.has_method("posture_status"): row += " · "+str(pony.posture_status().get("kind",""))
		else: row += "\n  outside active area"
		for i in range(recent.size()-1,-1,-1):
			if recent[i].id != id: continue
			row += "\n  last %s · %s · %s" % [recent[i].tool,recent[i].reason,recent[i].op]
			break
		lines.append(row)
	return "\n".join(lines) if not lines.is_empty() else "No current outings."


func checkpoint() -> Dictionary:
	var saved := {}
	for id: String in members:
		if not paired(id): continue
		var m: Dictionary = members[id]
		saved[id] = {"mode":m.mode,"slot":m.slot}
		if m.mode=="follow":
			if m.has("destination"):saved[id].destination=m.destination
			if m.has("side"):saved[id].side=m.side
		if m.mode in ["wait","meet"] and m.has("until"):
			saved[id].remaining = clampf(m.until-now,0.,600.)
			if m.has("meeting"):
				var at: Vector3 = m.meeting
				saved[id].point = [at.x,at.z]
	var domains := _saved_domains.duplicate(true)
	for key in adapters:
		var row: Dictionary = adapters[key].checkpoint()
		if not row.is_empty(): domains[key] = row
	if brain != null: domains["decisions"] = brain.checkpoint()
	var quiet := {}
	for id: String in refusals.keys():
		if not declined(id).is_empty(): quiet[id]=refusals[id].duplicate()
	return {"version":1,"members":saved,"declined":quiet,"library":library.checkpoint(),"transfers":transfers.checkpoint(),"domains":domains}

func restore(data: Variant) -> void:
	_reset()
	if not data is Dictionary or data.get("version") != 1: return
	transfers.restore(data.get("transfers",{}))
	if data.get("library") is Dictionary: library.restore(data.library)
	if data.get("declined") is Dictionary:
		for old in data.declined:
			if not old is String or old.is_empty() or old.length()>96 or not data.declined[old] is Dictionary: continue
			for scope in SHARED:
				if data.declined[old].get(scope)==day(): _declined(IDS.canon_id(old),scope)
	if data.get("members") is Dictionary:
		var taken := {}
		var repair := []
		for old in data.members:
			if not old is String or old.length() > 96 or members.size() >= MAX_MEMBERS: continue
			var row: Variant = data.members[old]
			if not row is Dictionary or row.get("mode") not in SESSION_MODES: continue
			var id := IDS.canon_id(old)
			if id.is_empty() or members.has(id): continue
			_serial += 1
			var slot := -1
			if VM.number(row.get("slot"),0,MAX_MEMBERS-1) and int(row.slot)==row.slot and not taken.has(int(row.slot)):
				slot=int(row.slot)
				taken[slot]=true
			else: repair.append(id)
			members[id] = {"uid":_serial,"rev":0,"phase":"paused","mode":row.mode,"grants":[],"slot":slot}
			if row.mode=="follow":
				if row.get("side") in company.SIDES:members[id].side=row.side
				if row.get("destination") in company.DIRECTORY.PUBLIC:members[id].destination=row.destination
			if row.mode in ["wait","meet"] and VM.number(row.get("remaining"),0.,600.):
				members[id].until = now+row.remaining
				var p: Variant = row.get("point")
				if p is Array and p.size()==2 and VM.number(p[0],-100000.,100000.) and VM.number(p[1],-100000.,100000.):
					members[id].meeting = Vector3(p[0],0.,p[1])
		for slot in MAX_MEMBERS:
			if repair.is_empty(): break
			if not taken.has(slot): members[repair.pop_front()].slot=slot
	if data.get("domains") is Dictionary:
		for key in data.domains:
			if not VM.identifier(key) or not data.domains[key] is Dictionary: continue
			if key == "decisions" and brain != null: brain.restore(data.domains[key])
			elif adapters.has(key): adapters[key].restore(data.domains[key].duplicate(true))
			else: _saved_domains[key] = data.domains[key].duplicate(true)

func _reopen(_world: String) -> void: _reset()

func _reset() -> void:
	passengers.clear()
	neighbours.clear()
	epoch += 1
	if brain != null: brain.reset()
	var people := runs.keys() + glances.keys() + members.keys() + offers.keys()
	for id in people:
		if runs.has(id) or glances.has(id) or members.has(id) or offers.has(id): invalidate(id,"world_changed",true)
	_tickets.clear()
	_revisions.clear()
	leases.clear()
	refusals.clear()
	recent.clear()
	library.restore({})
	transfers.restore({})
	_saved_domains.clear()
	for adapter: RefCounted in adapters.values(): adapter.restore({})

func _exit_tree() -> void: _reset()
