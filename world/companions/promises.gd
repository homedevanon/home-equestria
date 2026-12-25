extends "res://world/companions/adapter.gd"
## A single future task is neither a recurring habit nor a runner left
## asleep for nine hours. It stores checked source data and a date. Bind
## the actual speaker, kitchen, people and supplies again when it is due.
const MEAL:=preload("res://world/companions/kitchen_request.gd")
const PROGRAM:=preload("res://world/companions/program.gd")
const VALUES:=preload("res://world/companions/expressions.gd")
const HOME_COOK:=preload("res://world/life/day/actions/cook_at_home.gd")
const IDS:=preload("res://world/names/id_alias.gd")
const RECIPES:=preload("res://world/cooking/cooking_recipes.gd")
const SLOTS:=16
const ACTIVE_WINDOWS:={"morning":"tomorrow_morning","afternoon":"tomorrow_afternoon","evening":"tomorrow_evening"}
const COOKING:=r"\b(?:cook|bake|fix|kitchen|pantry|supper|brunch|breakfast|dinner|lunch|meal|portions?|food|snacks?|ingredients?|servings?)\b"
const NEGATED:=r"\b(?:never|maybe|hypothetically|what if|said|heard|imagined?|suppose|might|don't (?:cook|make|bake|plan|prepare)|do not (?:cook|make|bake|plan|prepare)|yesterday|last night)\b"
const BACK_OUT:=r"^(?:(?:please|actually|hey|well)[, ]+)*(?:(?:cancel|forget|skip|call off|stop|drop) (?:about )?(?:(?:the|our|that|this|tomorrow's) )?(?:breakfast|meal|dinner|brunch|supper|lunch|cooking|food|order|kitchen plan|plan|promise)|(?:don't|do not) (?:bother|worry) (?:about|with) (?:(?:the|our|tomorrow's) )?(?:breakfast|dinner|lunch|meal))(?: (?:for )?tomorrow)?(?:[, ]+please)?[.!?]*$"
const REFUSE:=r"\b(?:no thanks|nope|not now|not tomorrow|i can't|i cannot|won't|rather not|i decline|i'm too busy|i'll pass|maybe|sorry|pass on|i (?:have|need) to work)\b"
const GARDEN:=preload("res://world/companions/garden_visit.gd")
const TX:=preload("res://world/companions/transactions.gd")
var garden:RefCounted
var exchange:RefCounted:
	get:return service.adapters.reading.exchange
var pending_orders:={}
var _next:=0.
var _intent:=RegEx.create_from_string(COOKING)
var _not_requested:=RegEx.create_from_string(NEGATED)
var _cancel:=RegEx.create_from_string(BACK_OUT)
var _refusal:=RegEx.create_from_string(REFUSE)
var _day:=RegEx.create_from_string(r"\btomorrow(?:'s)?\b")
var _period:=RegEx.create_from_string(r"\b(morning|afternoon|evening)\b")
var inspect_run:Callable


func bind(owner:Node)->void:
	super(owner)
	garden=GARDEN.new(owner)


func tools()->Dictionary:
	return {"meeting_partner":{},"agreed_site":{},"note":{"status":{"open":["ready","shortage","busy","empty"]},"count":Vector2(0,8)}}


func results()->Dictionary:return {"meeting_partner":"handle","agreed_site":"handle"}


func available(_id:String,_p:Node3D,_personal:bool)->Dictionary:return {}


func _kitchen(id:String)->String:
	var home:Node3D=service.home(id)
	if not is_instance_valid(home) or not home.has_method("place_id"):return ""
	return str(home.place_id())


func _enabled(row:Dictionary={})->bool:
	if not service.allowed("promises") or not service.allowed("perception"):return false
	if row.get("scope")=="handoff":return service.allowed("reading")
	if row.get("scope")=="garden":return service.allowed("garden") and service.allowed("stations")
	return service.allowed("kitchen")


func _menu(row:Dictionary={})->Dictionary:
	if row.get("scope")=="handoff":return exchange.terms()
	if row.get("scope")=="garden":return garden.menu(row)
	# A delayed program must be independently harmless to others.
	# In particular there is no payment, wake, gift, persistent live
	# reference, access to another party's stock or saved routine call.
	var menu:={"find":{"kind":["person"],"?where":["awake"],"?near":["home","here"]},
		"inspect":service.schema.inspect,"pantry":{},"set_out":service.schema.set_out,
		"guests":{},"eligible":service.schema.eligible,"capacity":service.schema.capacity,
		"offer_portion":service.schema.offer_portion,
		"cook":{"recipe":service.schema.capacity.recipe,"?servings":Vector2(1,8),"?group":"group","?mode":service.schema.cook["?mode"]},
		"note":service.schema.note,"delay":service.schema.delay}
	if row.get("read_only",false):
		menu.erase("cook")
	if row.get("store_only",false) or row.get("read_only",false):
		menu.erase("set_out")
		menu.erase("offer_portion")
	return menu


func _meal_topic(line:String)->bool:
	if _intent.search(line)!=null:return true
	for dish:Dictionary in RECIPES.RECIPES:
		if str(dish.name).to_lower() in line:return true
	return false


func future_meal(words:String)->bool:
	var line:=words.to_lower().replace("’","'")
	return "tomorrow" in line and _day.search(line)!=null and _meal_topic(line)


func invitation(id:String,words:String)->Dictionary:
	if words.is_empty() or words.length()>640 or not service.allowed("promises") or pending_orders.has(id) or pending_orders.size()>=SLOTS:return {}
	var line:=words.to_lower().replace("’","'")
	if "next time" in line and _enabled({"scope":"handoff"}):
		var loan:Dictionary=exchange.invitation(id,line)
		if not loan.is_empty():return loan
	if _day.search(line)==null or _not_requested.search(line)!=null:return {}
	var part:=_period.search(line)
	var window:=""
	if part!=null:window=ACTIVE_WINDOWS[part.get_string(1)]
	# A recipe name alone never addresses the shared plot.
	var place_text:=line
	for dish:Dictionary in RECIPES.RECIPES:
		place_text=place_text.replace(str(dish.name).to_lower(),"")
	if GARDEN._has(place_text,GARDEN.TOPIC):
		if _intent.search(line)!=null or not _enabled({"scope":"garden"}):return {}
		return garden.request(id,line,window)
	if not _meal_topic(line) or not _enabled() or not MEAL.requested(line):return {}
	if window=="":
		if "breakfast" in line:window="tomorrow_morning"
		elif "lunch" in line:window="tomorrow_afternoon"
		elif "dinner" in line or "supper" in line:window="tomorrow_evening"
	var site:=_kitchen(id)
	if window=="" or site=="" or pending_orders.has(id) or pending_orders.size()>=SLOTS:return {}
	var home:Node3D=service.home(id)
	if not home.has_method("contains") or HOME_COOK.stove_of(home)==null:return {}
	var request:={"window":window,"day":service.day()+1,"site":site}
	request.merge(MEAL.conditions(line,service.adapters.kitchen.hold_serving(line)))
	return request


func _refresh_sleep(id:String)->void:
	var rest:Node=service.game.get_node_or_null("NightRest") if is_instance_valid(service.game) else null
	if rest!=null and rest.has_method("refresh_plan"):rest.refresh_plan(id)


func back_out(id:String,words:String)->bool:
	var run:RefCounted=service.runs.get(id)
	var running:bool=run!=null and run.origin=="promise"
	if not pending_orders.has(id) and not running:return false
	var line:=words.to_lower().replace("’","'").strip_edges()
	var appointment:Dictionary=pending_orders.get(id,{})
	var revoked:=running and line in ["stop","stop.","stop!","please stop"]
	if appointment.get("scope")=="handoff":
		if not revoked and not GARDEN._has(line,exchange.CANCEL):return false
	elif appointment.get("scope")=="garden":
		if not revoked and not GARDEN._has(line,r"^(?:(?:please|actually|hey|well)[, ]+)*(?:(?:cancel|forget|skip|call off|stop|drop) (?:about )?(?:(?:the|my|our|that|this|tomorrow's) )?(?:garden(?: visit| plan)?|watering|plants|plan|promise|visit|favour|favor)|(?:don't|do not) (?:water|visit|check|bother)(?: (?:my |the )?(?:garden|plants|watering|flowers|it))?)(?: tomorrow)?[.!?]*$"):return false
	elif _cancel.search(line)==null and not revoked:return false
	if running:service.invalidate(id,"withdrawn")
	pending_orders.erase(id)
	if not running or not appointment.has("scope"):
		if _checkpoint_change(id,"withdrawn")!="":
			service.hint.emit(id,"Cancelled here. Save again before reloading.")
	if appointment.get("window")=="tomorrow_morning":_refresh_sleep(id)
	service.trace(id,"once","withdrawn")
	return true


func refusal(text:String)->bool:
	var line:=text.strip_edges().to_lower().replace("’","'").trim_prefix('"')
	return line=="" or line.ends_with("?") or line in ["no","no."] or line.begins_with("no,") or _refusal.search(MEAL.refusal_text(line))!=null


func language_card(request:Dictionary={})->String:
	var labels:={}
	for label:String in VALUES.SUPPLIES:labels[VALUES.SUPPLIES[label]]=label
	var choices:=PackedStringArray()
	for r:Dictionary in RECIPES.RECIPES:
		var items:=PackedStringArray()
		for item:String in r.inputs:items.append(labels[item])
		choices.append(r.id+" "+",".join(items))
	var card:="""
You can agree, ask or decline. Say one natural sentence now. For an agreement, write the complete executable program yourself on a separate final line <plan>{"hs":"..."}</plan>. Valid JSON. No code fences or extra keys. Use semicolons between statements. No claims about future results.
HoofScript v1, household tasks
Start with once TIME and optionally quietly (silent work, no announcements). TIME is tomorrow_morning, tomorrow_afternoon or tomorrow_evening. Runs once in the shared home kitchen. No new model turn at execution. Tomorrow's occupants and supplies are unknown now.
Immutable locals x=EXPR. Assign results with x=call(args). if TEST { ... } else { ... } (else optional). done ends the run. Numeric + - *, min(a,b,...), max(a,b,...), comparisons == != < <= > >=, and or not. Tool arguments may use locals. Calls can have else { ... } on failure. Max 40 commands including branches, 64 lines with calculations, 32 calls, 6 levels. Use a fresh variable for each assignment. No comments, arrays, strings or other syntax.
Available calls
find(person) or find(person,awake) lists the others here, including the player and excluding you. The second form skips sleepers. count(list) gives its size. inspect(handle) returns a report.
p=pantry() reads current quantities p.egg, p.oats etc and p.space (free slots, max 8). Use the ingredient names below directly. Read again for fresh counts.
cook(recipe,number) makes 1 to 8 whole servings of one named dish. Returns a batch handle. Deducts ingredients and space only on success. Fails if either is insufficient. Use bare recipe names.
set_out(handle) makes just that batch available for self-service. Otherwise portions remain stored. No shopping.
note(status,number) leaves a silent result with the count. Status is ready, shortage (missing portions), empty or busy. delay(seconds) pauses execution 0.1 to 300 seconds.
Recipes use one of each listed ingredient per serving.
"""+"\n".join(choices)
	if request.get("read_only",false) or request.get("store_only",false):
		var kept:=PackedStringArray()
		for line:String in card.split("\n"):
			if line.begins_with("set_out(") or request.get("read_only",false) and line.begins_with("cook("):continue
			kept.append(line)
		card="\n".join(kept)+("\nInspection only." if request.get("read_only",false) else "\nStore only. No serving.")
	return card


func confirms(t:Dictionary,spoken:Variant)->bool:
	if not spoken is String or refusal(spoken):return false
	var order:Dictionary=t.get("booking",{})
	if not order.has("scope"):return MEAL.assent(spoken.to_lower().replace("’","'"))
	if order.get("scope")=="handoff":
		var words:String=spoken.to_lower().replace("’","'")
		return GARDEN._has(words,r"\b(?:i will|i'll|i can|sure|yes|of course|count on me|you bet|happy to)\b") and not GARDEN._has(words,r"\b(?:already|finished|returned|gave|done|can't|won't|not|might|maybe|later today|maybe later|if i|no|never)\b")
	if order.get("scope")=="garden":
		var text:String=spoken.to_lower().replace("’","'")
		if not GARDEN._has(text,r"\b(?:i will|i'll|i can|sure|yes|of course|absolutely|count on me|you bet|happy to)\b"):return false
		if order.get("window_offered",false) and "morning" not in text:return false
		if GARDEN._has(text,r"\b(?:already|finished|completed|watered|did it|done it|won't|can't|maybe|no thanks)\b"):return false
	return true


func _checkpoint_change(id:String,action:String)->String:
	var status:String=service.transfers.commit(TX.key(),"commitment_"+action,func(_records:Dictionary,_ctx:Dictionary,_bag:RefCounted)->String:return "")
	if status!="":service.trace(id,"once",status)
	return status


func accept(t:Dictionary,code:Dictionary)->String:
	var wanted:Dictionary=t.get("booking",{})
	if not _enabled(wanted) or t.origin!="request" or t.get("retries",0)>0 or t.get("spoken_group",false) or t.get("spoken_turn")!=service.turn():return "permission_revoked"
	if not t.get("confirmed",false) or t.get("question",false) or t.get("deferred_decline",true):return "declined"
	if wanted.is_empty() or wanted.window!=code.get("once"):return "bad_event"
	if wanted.get("scope")=="handoff":
		if not exchange.valid(wanted) or not exchange.same_copy(t.id,wanted) or wanted.day!=service.day():return "target_changed"
		wanted.armed=not exchange.near(t.id,wanted.lender)
	elif wanted.day!=service.day()+1 or wanted.window=="next_meeting":return "bad_event"
	elif wanted.get("scope")=="garden":
		if not GARDEN.valid(wanted) or garden.yard()==null:return "bad_event"
	elif wanted.site!=_kitchen(t.id):return "bad_event"
	if pending_orders.size()>=SLOTS or pending_orders.has(t.id) or service.runs.get(t.id)!=null and service.runs[t.id].origin=="promise":return "busy"
	if wanted.get("require_quiet",false):
		code=code.duplicate(true)
		code.quietly=true
	var error:=_validate(code,wanted)
	if error!="":return error
	var entry:=wanted.duplicate()
	entry.code=code.duplicate(true)
	entry.skills=t.get("skill_versions",{}).duplicate(true)
	if not _pins_current(entry.skills,false):return "superseded"
	pending_orders[t.id]=entry
	var status:=_checkpoint_change(t.id,"scheduled")
	if status!="":
		pending_orders.erase(t.id)
		return status
	if entry.window=="tomorrow_morning":_refresh_sleep(t.id)
	service.trace(t.id,"once","scheduled")
	service.changed.emit(t.id,"scheduled")
	return "ok"


func _validate(code:Dictionary,row:Dictionary={})->String:
	if not code.has("once") or code.get("preview",false):return "bad_event"
	if row.get("require_quiet",false) and code.get("quietly")!=true:return "bad_event"
	if (code.once=="next_meeting")!=(row.get("scope")=="handoff"):return "bad_event"
	if row.get("scope")=="handoff":
		if code.get("quietly")!=true:return "bad_event"
		if not code.get("steps") is Array:return "bad_block"
	# No known routines or live handles may be captured in a promise.
	var status:=PROGRAM.new().start(code,_menu(row),[],{},[],service.result_types)
	if status!="":return status
	if row.get("scope")=="handoff":
		var required:={}
		_operations(code.steps,required)
		for key:String in ["meeting_partner","loan_copy","hand_back"]:
			if not required.has(key):return "missing_transfer"
	if row.get("scope")=="garden":
		# Check a capability set, not a sequence. Nested calls and
		# branches may reach those observations in different orders.
		var needs:={}
		_operations(code.steps,needs)
		if "agreed_site" not in needs:return "missing_site"
		if "approach" not in needs:return "missing_visit"
		if "inspect" not in needs:return "missing_inspection"
	return ""


static func _operations(rows:Array,out:Dictionary)->void:
	for item:Dictionary in rows:
		if item.has("tool"):out[item.tool]=true
		for k:String in ["then","else","do","fail"]:
			if item.get(k) is Array:_operations(item[k],out)


func _valid_live(id:String,entry:Dictionary)->bool:
	if not _enabled(entry):return false
	if entry.get("scope")=="handoff":return exchange.eligible(id,entry)
	if service.day()!=entry.day:return false
	var actor:Node3D=service.actor(id)
	var home:Node3D=service.home(id)
	var hours:Vector2=PROGRAM.WINDOWS[entry.window]
	if not is_instance_valid(actor) or service.hour()<hours.x or service.hour()>=hours.y:return false
	if entry.get("scope")=="garden":return garden.valid_live(id,entry)
	return entry.site==_kitchen(id) and is_instance_valid(home) and home.has_method("contains") and home.contains(actor.global_position+Vector3.UP*.1) and is_instance_valid(HOME_COOK.stove_of(home))


func permitted(run:RefCounted,cmd:String)->bool:
	return not run.appointment.is_empty() and _menu(run.appointment).has(cmd) and _valid_live(run.id,run.appointment)


func tick(now:float)->void:
	if pending_orders.is_empty() or now<_next:return
	_next=now+.6
	if not service.allowed("promises") or service.brain.classic:return
	var today:int=service.day()
	for id:String in pending_orders.keys():
		var entry:Dictionary=pending_orders[id]
		if today<entry.day or not _enabled(entry):continue
		if service.runs.has(id) and service.runs[id].origin=="promise":continue
		var hours:Vector2=PROGRAM.WINDOWS[entry.window]
		var meeting:bool=entry.get("scope")=="handoff"
		if meeting and not exchange.same_copy(id,entry):
			pending_orders.erase(id)
			service.trace(id,"once","returned" if exchange.delivered(id,entry) else "target_changed")
			continue
		if (today>=entry.until_day if meeting else today>entry.day or service.hour()>=hours.y):
			pending_orders.erase(id)
			service.library.note(id,entry.window,"expired","not_available",today)
			service.trace(id,"once","expired")
			continue
		if meeting:
			# A single nearby observation is enough. Do not wake anybody
			# or interrupt an existing appointment, order or conversation.
			if not entry.armed:
				if not exchange.near(id,entry.lender):entry.armed=true
				continue
			if service.runs.has(id) or service._tickets.has(id) or service.glances.has(id) or service.occupied(id) or service.paired(id) or service.offers.has(id) or not _valid_live(id,entry):continue
		elif service.hour()<hours.x or not _valid_live(id,entry) or not service.brain._ready_for(id,service.actor(id)):continue
		var code:Dictionary=entry.code.duplicate(true)
		var error:=_validate(code,entry)
		if error!="":
			pending_orders.erase(id)
			service.trace(id,"once",error)
			continue
		if not _pins_current(entry.get("skills",{}),true):
			pending_orders.erase(id)
			service.trace(id,"once","superseded")
			continue
		var request:Dictionary=service.ticket(id,"promise")
		if request.is_empty():continue
		request.appointment={"day":entry.day,"site":entry.site,"window":entry.window,"quietly":code.get("quietly",false)}
		if meeting:
			request.appointment.merge({"scope":"handoff","order":entry.order,"lender":entry.lender,"until_day":entry.until_day,"armed":true})
		elif entry.get("scope")=="garden":
			request.appointment.merge({"scope":"garden","order":entry.order,"watering":entry.watering})
		else:
			for key:String in MEAL.FIELDS:
				if entry.has(key):request.appointment[key]=entry[key]
		request.skill_versions=entry.get("skills",{})
		request.tools=_menu(entry)
		code.erase("once")
		code.erase("quietly")
		code.goal=entry.window
		# A kitchen spends a batch once. A garden keeps its agreement
		# until settled, with one recorded effect per actual plant.
		if not entry.has("scope"):pending_orders.erase(id)
		error=service.submit(request,code)
		if error!="ok":
			pending_orders.erase(id)
			service.trace(id,"once",error)
			continue
		if entry.window=="tomorrow_morning":
			var mornings:Dictionary=service.transfers.records.get_or_add("morning_work",{})
			for name in mornings.keys():
				if mornings[name]!=today:mornings.erase(name)
			mornings[id]=today
		if not meeting:service.brain._seen[id+"/free_morning"]=today
		if inspect_run.is_valid():inspect_run.call(service.runs[id])
		break


func start(run:RefCounted,op:Dictionary)->Dictionary:
	if op.tool=="meeting_partner":
		var found:String=exchange.partner(run)
		return ok(found,"present") if found!="" else fail("out_of_sight")
	if op.tool=="agreed_site":
		var ref:String=garden.resolve(run)
		return ok(ref,"agreed_address") if ref!="" else fail("unavailable")
	if op.tool!="note" or run.origin!="promise" or not permitted(run,"note"):return fail("permission_revoked")
	var number:float=op.args.count
	if number!=floorf(number):return fail("bad_arguments")
	var row:Dictionary=service.adapters.kitchen.STOCK.edit(service.transfers.records,run.id)
	row.report={"day":service.day(),"status":op.args.status,"count":int(number)}
	return ok(null,op.args.status+"_"+str(int(number)))


func observe(id:String,_actor:Node3D,_view:RefCounted)->String:
	if service.brain!=null and service.brain._collective:return ""
	if pending_orders.get(id,{}).get("scope")=="handoff":return exchange.describe(pending_orders[id])
	if pending_orders.get(id,{}).get("scope")=="garden":
		var order:Dictionary=pending_orders[id]
		return "Agreed to check the community garden on day %d in the %s."%[order.day,order.window.trim_prefix("tomorrow_")]
	var earlier:String=garden.recall(id)
	if not earlier.is_empty():return earlier
	if pending_orders.has(id):return "Agreed kitchen task on day "+str(pending_orders[id].day)+", "+str(pending_orders[id].window).trim_prefix("tomorrow_")+"."
	if not service.allowed("kitchen"):return ""
	var report:Variant=service.adapters.kitchen._row(id).get("report")
	if report is Dictionary and report.get("day")==service.day() and PROGRAM.identifier(report.get("status")) and PROGRAM.number(report.get("count"),0,8):
		if report.status=="stopped":
			var why:=str(report.get("why","")) if PROGRAM.identifier(report.get("why")) else ""
			return "Your kitchen visit stopped early"+("" if why=="" else ", "+str(STOPPED.get(why,why.replace("_"," "))))+"."
		return "Kitchen note "+str(report.status)+" "+str(int(report.count))+"."
	return ""


func _pins_current(versions:Dictionary,resuming:bool)->bool:
	if versions.size()>4:return false
	for name:String in versions:
		if not service.library.skills.accepts_pin(name,versions[name],resuming):return false
	return true


static func _valid_pins(raw:Variant)->bool:
	if not raw is Dictionary or raw.size()>4:return false
	for name:Variant in raw:
		if not name is String or not PROGRAM.identifier(name) or not raw[name] is Dictionary:return false
		var pin:Dictionary=raw[name]
		if not PROGRAM.fields(pin,["author","version","source_id"]) or not PROGRAM.identifier(pin.get("author")) or not PROGRAM.number(pin.get("version"),1,1000000) or pin.version!=floorf(pin.version):return false
		if pin.has("source_id") and (not pin.source_id is String or pin.source_id.length()!=64 or not pin.source_id.is_valid_hex_number(false)):return false
	return true


func checkpoint()->Dictionary:return pending_orders.duplicate(true)


func restore(raw:Dictionary)->void:
	var previous:=pending_orders.keys()
	pending_orders.clear()
	for who in previous:_refresh_sleep(who)
	_next=0.
	if not raw is Dictionary:return
	for raw_id in raw:
		if pending_orders.size()>=SLOTS:break
		var row:Variant=raw[raw_id]
		if not raw_id is String or raw_id.length()>96 or not row is Dictionary:continue
		if not row.get("site") is String or row.site.length()>186 or not row.get("window") is String or not PROGRAM.WINDOWS.has(row.window):continue
		if not PROGRAM.number(row.get("day"),0.,1.e7) or row.day!=floorf(row.day):continue
		if MEAL.FIELDS.any(func(k:String)->bool:return row.has(k) and not row[k] is bool):continue
		if not row.get("code") is Dictionary or row.window!=row.code.get("once") or _validate(row.code,row)!="":continue
		var id:=IDS.canon_id(raw_id)
		if id.is_empty():continue
		var entry:={"day":int(row.day),"window":row.window,"site":row.site,"code":row.code.duplicate(true)}
		if not _valid_pins(row.get("skills",{})):continue
		entry.skills=row.get("skills",{}).duplicate(true)
		# JSON loads whole numbers as floats. Membership in a list of
		# allowed legacy versions is type-sensitive. Normalize only after
		# validating every pin and never coerce malformed save data.
		for pin:Dictionary in entry.skills.values():pin.version=int(pin.version)
		if row.has("scope"):
			if row.scope=="handoff":
				if not exchange.valid(row) or not exchange.same_copy(id,row) or row.day>service.day() or row.until_day<=service.day():continue
				entry.merge({"scope":"handoff","order":row.order,"lender":row.lender,"until_day":int(row.until_day),"armed":row.armed})
			elif GARDEN.valid(row):
				var visited:Variant=service.transfers.records.get("favour_effects",{}).get(id,{})
				if not visited is Dictionary:continue
				if visited.get("order")==row.order:
					if visited.get("day")!=row.day or visited.get("site")!=row.site or not GARDEN.validated_beds(visited):continue
				entry.merge({"scope":"garden","order":row.order,"watering":row.watering})
			else:continue
		else:
			for key:String in MEAL.FIELDS:
				if row.has(key):entry[key]=row[key]
		pending_orders[id]=entry
		if entry.window=="tomorrow_morning":_refresh_sleep(id)

func is_site(run:RefCounted,info:Dictionary,object:Node3D)->bool:return garden.bound(run,info,object)


func in_scope(run:RefCounted,node:Node3D)->bool:
	return run.appointment.get("watering")==true and run.findings.get("checked",false) and garden.contains(run,node)


func add_effect(run:RefCounted,records:Dictionary,action:String,index:int)->String:return garden.effect(run,records,action,index)


func report_site(run:RefCounted,info:Dictionary)->Dictionary:return garden.inspect(run,info)


func missing(run:RefCounted,kind:String)->void:
	if run.appointment.get("scope")=="garden":run.findings.missing=kind


const STOPPED:={"superseded":"something else came first","changed_group":"the guests at home changed","unloaded_actor":"you had to leave the kitchen"}


## A visit that ends early leaves its reason behind. Without this the cook
## had no answer the next time somebody asked about breakfast. A request the
## player withdrew needs no excuse, and a note from the program is kept.
func _kitchen_stopped(run:RefCounted,reason:String)->void:
	if reason in ["done","withdrawn","cancelled"] or not PROGRAM.identifier(reason):return
	var kitchen:RefCounted=service.adapters.kitchen
	var earlier:Variant=kitchen._row(run.id).get("report")
	if earlier is Dictionary and earlier.get("day")==service.day():return
	kitchen.STOCK.edit(service.transfers.records,run.id).report={"day":service.day(),"status":"stopped","count":0,"why":reason}


func finish(run:RefCounted,reason:String)->String:
	if run.origin!="promise" or reason=="world_changed":return reason
	if run.appointment.get("scope")=="handoff":
		if pending_orders.get(run.id,{}).get("order")!=run.appointment.order:return "superseded"
		pending_orders.erase(run.id)
		if exchange.delivered(run.id,run.appointment):return "done"
		_checkpoint_change(run.id,"undelivered")
		return "not_returned" if reason=="done" else reason
	if run.appointment.get("scope")!="garden":
		_kitchen_stopped(run,reason)
		return reason
	var entry:Dictionary=pending_orders.get(run.id,{})
	if entry.get("order")!=run.appointment.order:return "superseded"
	pending_orders.erase(run.id)
	return garden.remember(run,reason)
