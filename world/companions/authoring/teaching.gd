extends RefCounted
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
## A shared selection of facts and actions, presented by the chosen
## notation. Selection never grants an operation absent from the ticket.
const WIRE:=preload("res://world/companions/authoring/transport.gd")
const C:=preload("res://world/companions/blocks/catalogue.gd")
const V:=preload("res://world/companions/blocks/vocabulary.gd")
const TRIP:=preload("res://world/companions/outing_request.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
const WORLD:=["door","seat","pony","player","held_item","food","furniture","book","instrument","station","event"]
const FILTERS:=["free","occupied","left","right","open","awake","for_sale","available"]
const SPEECH:=preload("res://world/companions/authoring/conversation.gd")
const REFERENCE:=preload("res://world/companions/authoring/reference.gd")
const FLAT:=preload("res://world/companions/authoring/flat_card.gd")


## Select a conversation format only. This never interprets words as
## actions. One owner handles an entire reply. In particular the existing
## relationship, job, mail and appointment grammars still see their requests.
static func program_request(words:String,trip:Dictionary,service:Node,id:String)->bool:
	if words.is_empty():return false
	var kind:String=trip.get("kind","")
	if kind in ["other","story","report","farewell","cancel"]:return false
	var text:=TRIP.plainly(TRIP._rx(r"\s+").sub(words.strip_edges().to_lower().replace("’","'")," ",true))
	var terms:=REFERENCE.tokens(text)
	if TRIP._has(text,r"^(?:hey[, ]+|well[, ]+|you know[, ]+)?(?:thank(?:s| you)|tell me (?:about|a story)|do you remember|remember when|how (?:do you feel|are you|was your)|i (?:feel like|used to|thought|remember|wish|enjoyed|love|like|liked|saw|really enjoyed)|that's (?:a|an)|what a |you (?:look|seem|told))\b") and not TRIP._has(text,r"[.!?] (?:please|would|could|can|now|let's)\b") and not TRIP._has(text,r", (?:so |now |please |go |then |and )*(?:make|eat|cook|bake|sit|come|follow|go|take|buy|grab|have|get|let's|help|bring|wait|stay)\b"):return false
	if TRIP._has(text,r"^(?:(?:okay|ok|come on|now|and|then)[, ]+)*(?:everypony|everyone|everybody|all of you|both of you|you two|you all) (?:to|over|out|in|inside|outside|down|up|back)\b"):return true
	if "hoofscript" in terms or (kind=="guide" and trip.has("purpose")):return true
	if TRIP._has(text,r"^(?:(?:please |could you |can you |would you |do |perform )+)(?:an? )?[a-z_]+[!?.]*$") and REFERENCE.intersects(service.schema.get("trick",{}).get("move",[]),terms):return true
	if REFERENCE.intersects(["show","fireworks","performance"],terms) and not REFERENCE.intersects(["price","cost","bits","bit","credit","paid","pay","paying","hire","buy","private"],terms) and service.allowed("abilities"):
		var stage:RefCounted=service.adapters.abilities
		if stage._can_announce(id,service.actor(id)):return true
	if REFERENCE.intersects(["letter","scroll","mail"],terms) and "celeste" in terms:
		var writer:Node3D=service.actor(id)
		if is_instance_valid(writer) and writer.has_method("write_for"):return true
	if SPEECH.owns(text,id):return false
	if kind in ["along","guide","glance","inquiry"]:return true
	if TRIP._has(text,r"(?:^|[.!?,] )(?:(?:okay|ok|alright|all right|well|hey|so|now|then|and|please)[, ]+)*(?:let's|lets|let us|(?:get|hop|head|run|fly|sit|hurry|climb|leave|lie|step|grab|fetch|open|close|keep|hang|stick|stop|split|up you) (?:\w+ )?(?:up|down|out|in|on|off|over|here|there|back|to|with|away|close|by|me|us|the|a|your|get)\b|over here\b)"):return true
	if TRIP._has(text,r"\b(?:show me|your turn|take a look|what's (?:here|around)|what (?:is|are) (?:here|around))\b"):return true
	if REFERENCE.explicit(terms):return true
	if TRIP._has(text,r"^(?:(?:please|now|just|(?:would|will|can|could) you(?: please)?) )?(?:serve|spin|swap|release|prepare|raise|regroup|hold|land|orbit|return|adjust|offer|mark|stop|rejoin|catch up|head back)\b"):return true
	if REFERENCE.intersects(["follow","come","lead","investigate","compare","inspect","use","read","approach","watch","wait","go","walk","pick","take","bring","buy","share","make","give","stay","put","drop","move","join","improvise","rehearse","routine","play","visit","check","find","look","show","perform","turn","stand","stop","park","plop","split"],terms):return true
	for group:Array in REFERENCE.TOPICS:
		if REFERENCE.intersects(group[0],terms):return true
	for name:String in service.library.skills.entries:
		if service.library.skills.named(name,terms):return true
	for name:String in service.library.blocks.current(id):
		if name in terms or name.replace("_"," ") in text:return true
	for name:String in service.library.current(id):
		if name in terms or name.replace("_"," ") in text:return true
	return false


static func _filter(values:Variant,names:Array)->String:
	var keys:=PackedStringArray()
	if values is Array:
		for key:String in names:
			if key in values:keys.append(key)
	return ",".join(keys)


static func context(service:Node,t:Dictionary,words:String)->Dictionary:
	var terms:=REFERENCE.tokens(words)
	var menu:Dictionary=t.tools
	var ops:=C.list(menu)
	var chosen:=REFERENCE.select(t,terms,service,ops)
	var details:=PackedStringArray()
	var actor:Node3D=t.actor.get_ref()
	var owners:=[]
	for name:String in chosen:owners.append(ops[name].owner)
	var conditional:=REFERENCE.intersects(["if","unless","until","whether","otherwise","when","during","only","before","after","then","still","later"],terms)
	var complex_case:=conditional or t.has("booking") or chosen.any(func(k:String)->bool:return k in ["surface","all","one","cook","seats","choices","watch","survey","pantry"])
	var deferred:=t.has("booking")
	if not deferred:
		var facts:Dictionary=service.facts(t.id,actor)
		var flags:=PackedStringArray()
		var visible:=["awake","at_home","together"]
		if "flour" in terms or "pantry" in chosen or "kitchen" in terms:visible.append_array(["has_flour","can_cook"])
		if "surface" in chosen:visible.append("has_copy")
		if "hold" in chosen:visible.append("door_held")
		for name:String in visible:
			if facts.has(name):flags.append(name+"="+str(facts[name]))
		if t.get("walk",{}).get("to","")!="":flags.append("destination="+t.walk.to)
		if service.paired(t.id):flags.append("company="+str(service.members[t.id].mode))
		if menu.has("answer"):flags.append("invitation from player pending")
		details.append("Now "+", ".join(flags)+". awake is a Boolean about the player.")
		var notes:String=service.adapters.perception.observe(t.id,actor,t.view)
		if not notes.is_empty():details.append(notes)
	if conditional or deferred:
		details.append("Branch on live facts, even if shown. Unknown differs from false.")
	if deferred:
		details.append("One quiet visit "+t.booking.window+". Future supply, weather and people are unknown. No waking, shopping or extra turns.")
		if t.booking.get("scope")=="handoff":
			details.append("At the next meeting within seven days. Use the agreed partner and actual copy. Inspect held before returning. If safely in reach, take a placed copy and find it again. No other recipient or replacement.")
		elif t.booking.get("scope")=="garden":
			details.append("Shared beds. Say the agreed "+t.booking.window.trim_prefix("tomorrow_")+" aloud. Resolve the agreed address. Walk there before direct inspection. Site fields need, thirsty, count, raining.")
			if t.booking.get("watering",false):
				if menu.has("use"):details.append("Can actions borrow, fill with pump, return_tool. Water thirsty plant with can only when dry.")
			else:details.append("Inspect only. No permission to water.")
		else:
			details.append(V.meal_terms(menu))
	if "note" in chosen and menu.has("note"):
		details.append("Note status "+", ".join(PackedStringArray(menu.note.status.open))+". Count 0–8. Shortage means missing portions.")
	if "follow" in chosen:
		details.append("Follow lets the player lead.")
		if "place" in chosen:details.append("Destination accepts a registered place name or place result.")

	if "fly_to" in chosen:
		var names := CIVIC.relevant(menu.get("find_place",{}).get("place",[]),words)
		details.append("Flight requires open sky. Walk to an exit first when indoors. Each flight waits for a real landing. For a return trip, store mark_position() in a variable before leaving. The mark is a snapshot of where you stand. Reuse that variable to come back. Destinations are place results or marks. Named places " + ", ".join(names) + ".")
		if "sonic_rainboom" in menu.fly_to.get("?via",[]): details.append("Optional via='sonic_rainboom' affects only the flight it is on. For a return effect set via on the return leg. A separate trick ends near its own start. A previous obstacle may have moved. The game rechecks the route when you try again.")
		if actor.has_method("_indoors"): details.append("Indoors now = " + str(actor._indoors(actor.global_position)))
	if "magic_show" in chosen:details.append("Announce one free public stage show. The event runs separately. A booking on credit requires the usual conversation.")
	if "call_pony" in chosen or "send_pony" in chosen:
		details.append("Pass an observed awake pony. Calling brings them here. Sending needs a second observed person. Both wait for arrival.")
	if "take_off" in chosen or "put_on" in chosen:
		var worn:=PackedStringArray()
		for piece:String in actor.get_meta("wardrobe",{}):worn.append(piece.replace("-","_"))
		details.append("Only your own clothes. Currently wearing "+(", ".join(worn) if not worn.is_empty() else "none")+".")
	if "borrow_player" in chosen or "look" in chosen:
		details.append("find_nearest('held_item') identifies what they show. Ask aloud before borrowing a vase. Your own vase is a different object.")
	if "offer_copy" in chosen:details.append("Offer your own checked-out copy to one visible pony. Offering transfers nothing. They must accept in a separate turn.")
	if "accept_copy" in chosen:details.append("Only accept a current offer from its visible lender.")
	if "hand_back" in chosen:details.append("Hand back only your carried copy to its original visible lender.")
	if "collect_return" in chosen:details.append("Collection requires a return already agreed by that borrower.")
	if "circle_over" in chosen:details.append("Circle a visible person or object. Pass the observation itself.")
	if "air_show" in chosen:
		details.append("One flight. Ordered list of 1–%d figures. No rainboom in this list. Figures "%int(menu.air_show.moves.limit)+_names(menu.air_show.moves.series)+".")
	if "trick" in chosen:
		details.append("One figure per trick.")
	if "propose" in chosen:
		details.append("Ask aloud about one joint activity. First propose(activity), then wait for accepted before acting.")
		if "wash" in chosen or "bathe" in chosen:details.append("Bath and help washing are separate.")
	if "toast" in chosen:
		details.append("Toast raises your mug. Sip consumes it. "+("You already agreed to this round." if service.agreed(t.id,"drink") else "Ask about a toast. The activity is drink."))
	if "invite_tea" in chosen:
		details.append("You host tea at Sugarcube Corner at 16:00. If inviting the player, ask one audible question about tea. The invitation alone cannot arrange attendance.")
	if "answer" in chosen:details.append("Answer a pending invitation yes or no.")
	if "go" in chosen:details.append("Walk to one target. To stay there, wait on arrival.")
	if "step" in chosen:details.append("One relative step.")
	if "lead" in chosen and "place" in chosen and t.get("walk",{}).has("purpose"):
		var outcome:String={
			"tour":"Start at Town Hall. The guest room stays available.",
			"welcome":"Only a visit request on arrival. No promise of a meeting or house.",
			"supplies":"Show the stalls. Leave the shopping to them."
		}.get(t.walk.purpose,"")
		details.append("If you agree, lead them to the destination via find_place. "+outcome)
	elif "place" in chosen and "fly_to" not in chosen:details.append(("Lead requires a place result. " if "lead" in chosen else "")+"Places "+", ".join(CIVIC.relevant(menu.find_place.place,words))+".")
	if "exit" in chosen:details.append("An exit result is the outside waypoint for this room.")
	if "one" in chosen or "all" in chosen:
		var farm:bool=t.get("booking",{}).get("scope")=="garden" or REFERENCE.intersects(["plant","watering","seed","pump","watering_can","water_source","garden","farm","thirsty"],terms)
		var wildlife:bool=REFERENCE.intersects(V.ANIMALS,terms)
		var kinds:String=_filter(menu.find.kind,WORLD+(["animal"] if wildlife else [])+(["plant","watering_can","water_source"] if farm else []))
		var where:String=_filter(menu.find.get("?where",[]),FILTERS+(["thirsty","wet","ready","empty"] if farm else []))
		var any_name:=", or an object's own name such as lamp" if "thing" in menu.find.kind else ""
		details.append("Kinds "+kinds+any_name+". Filters "+where+". Within 0.25–10m.")
		if not deferred:details.append("Use where for state, side for direction. Near here or player. Keep the requested identity.")
	if "check" in chosen:details.append("Inspection records visible fields for later dialogue.")
	if "face" in chosen:details.append("Face changes gaze in place.")
	if "survey" in chosen:details.append("Survey nearby, people, objects, furniture, changes, pony or player. Fields type, who, activity, holding, top, owner, affords, change.")
	if "surface" in chosen:details.append("One surface. Kind table, counter, shelf, sill or sideboard. Fit cup, plate or book. In measure mode inspect first. Check usable for clearance and fits for size.")
	if "choices" in chosen and REFERENCE.intersects(V.ANIMALS,terms):
		details.append(V.CARE)
	if "choices" in chosen and REFERENCE.intersects(["machine","operate","press","workstation","work"],terms):
		details.append("Choose a visible station. For a permitted and available work choice, use the station with action work. It waits for actual output.")
	if "seat_members" in chosen:details.append("Use party=2. Each result is a pair. Inspect each seat via seat_members(pair).")
	if "seats" in chosen:details.append("Free seats near here, home or player. Party 2 returns iterable pairs. For occupied seats use a filtered search. Approach and sit can both fail.")
	if "play" in chosen:details.append("Notes C4 through B4, C5 and rest. A phrase ends on its own and releases the instrument.")
	if "hold" in chosen:details.append("Hold retains a door. Crossing observes the player passing that door. Release before leaving.")
	if "until" in chosen:
		var events:String=_filter(menu.wait_for.get("event",[]),["free","awake","crossed","open","arrived","accepted"])
		if not events.is_empty():details.append("Events "+events+". Wait 1–300 seconds. A timeout returns false.")
	if "leave" in chosen:details.append("Leaving ends the program. A new stay or follow replaces movement.")
	if "watch" in chosen:details.append("Watch waits for a new event. Recent event filters include arrival, departure and knock. Heard is different from seen.")
	if t.has("pending_parcel"):details.append("You already have a paid portion of "+t.pending_parcel+" for the player. Ask if they want it now. Do not buy again.")
	if t.has("order"):details.append(preload("res://world/companions/shop_request.gd").instructions(t.order))
	if "buy" in chosen and t.get("spending",{}).has("quote"):
		details.append("buy purchases one "+str(t.spending.item)+" for "+str(t.spending.quote.price)+" bits from your purse. Use it once or use one matching station purchase.")
	if "choices" in chosen:
		details.append("choices(s) snapshots action, allowed, available, item, price, stock. inspect(c) rechecks. Use the exact choice. No menus.")
		if t.has("spending"):
			var catalogue:=preload("res://world/food/food_catalog.gd")
			var product:String=t.spending.item
			var label:String=catalogue.slug(product).replace("-","_") if catalogue.has(product) else product
			details.append("Authorized "+str(t.spending.amount)+" "+product+" at most "+str(t.spending.limit)+" bits total from your purse. Item label "+label+". Buy requires explicit action, amount and unit price. No with_item.")
	if "visit" in chosen:details.append("The venue handles approach, queue, seat and service.")
	if "finish" in chosen:details.append("Ends only your current visit.")
	elif menu.has("finish_visit") and t.get("walk",{}).get("kind")=="inquiry" and REFERENCE.intersects(["customer","spa","restaurant","visit","leave","lunch"],terms):details.append("Your current visit is still active.")
	if "check_pantry" in chosen:details.append("check_pantry fails if no recipe can be made. For counts use pantry.")
	if "prepare_pan" in chosen:
		var roles:Variant=menu.prepare_pan.role
		details.append("Ask aloud about the existing pan."+(" Role prep leaves heat to the player." if roles is Array and "prep" in roles else "")+(" Role stove puts you on heat." if roles is Array and "stove" in roles else ""))
	if "serve" in chosen:details.append("Serve needs an existing dish and meal permission.")
	if "quiet_time" in chosen:details.append("Rest quietly together.")
	if "departure" in chosen:
		var schedule:String=service.adapters.rail._details(actor)
		if schedule!="":details.append(schedule)
	if "pantry" in chosen:details.append(V.stock_terms(menu))
	if "cook" in chosen:
		var preparation:="Cook stores a batch." if deferred else "Cook stores one portion by default and returns a batch."
		if "eat" in chosen:preparation+=" Eat takes one."
		if "set_out" in chosen:preparation+=" Set out offers a batch for self-service."
		if t.get("store_only",false):preparation+=" Keep stored. No serving."
		details.append(preparation)
	if complex_case:details.append("Limits 8 per loop, 32 calls, 40 commands, depth 6.")
	var custom:PackedStringArray=service.library.blocks.signatures(t.id,owners,menu,terms) if not deferred else PackedStringArray()
	var skills:PackedStringArray=service.library.skill_signatures(t.id,terms,menu,"tend_garden" if t.get("booking",{}).get("scope")=="garden" else "return_loan" if t.get("booking",{}).get("scope")=="handoff" else "")
	if not custom.is_empty():details.append("Personal routines "+", ".join(custom))
	if not skills.is_empty():details.append("Skills "+", ".join(skills))
	return {"keys":chosen,"ops":ops,"custom":custom,"named_skill":service.library.skills.entries.keys().any(func(k:String)->bool:return service.library.skills.named(k,terms)),"routines":custom+skills,"facts":details,"advanced":complex_case,"deferred":deferred,"teach":REFERENCE.intersects(["remember","define","block","learn"],terms)}


static func _signature(spec:Dictionary,form:String,compact_names:bool)->String:
	var readable:=form=="readable"
	var head:String=spec.op
	var names:PackedStringArray=spec.words
	if form=="legacy":head=spec.owner
	elif form in ["python","calls"]:head=API.display(head,form,compact_names)
	elif readable:head=" ".join(names).to_upper()
	var needed:=PackedStringArray()
	var opt:=PackedStringArray()
	for name:String in spec.slots:
		var field:Dictionary=spec.slots[name]
		if name=="site" and not field.required:continue
		var label:=name
		if readable and field.prefix!="":
			var hint:String={"to":"place","where":"filter","near":"reference","within":"metres","mode":"value","via":"method","group":"guests","item":"object","price":"bits","amount":"quantity"}.get(name,name)
			label=field.prefix.to_upper()+" "+hint
		if field.required or (readable and field.prefix==""):needed.append(label)
		else:opt.append(label)
	if form=="legacy":
		if head=="wait_for":return "wait_for(event) optional seconds,target"
		if head=="release":return "release()"
	if readable:head+=(" "+" ".join(needed) if not needed.is_empty() else "")
	elif form=="calls":head+="{"+",".join(needed)+"}"
	else:head+="("+",".join(needed)+")"
	if not opt.is_empty():head+=" optional "+", ".join(opt)
	var out:String=spec.out
	if spec.op in ["one","all"]:
		out="list" if form=="legacy" or spec.op=="all" else "target"
	if out!="":head+=" -> "+C.type_label(out)
	return head



## A ticket may narrow a global schema to one activity, stop, garment or
## recipe. Show the actual values, never a historical example or arbitrary
## player / mod text. Large location and search dictionaries are selected
## by the contextual reference. Do not copy them all into every chat.
static func _names(domain:Variant,maximum:int=16)->String:
	if not domain is Array or domain.is_empty() or domain.size()>maximum:return ""
	var labels:=PackedStringArray()
	for value:Variant in domain:
		if not value is String and not value is int:return ""
		var plain:=str(value)
		if plain.is_empty() or plain.length()>42 or plain.begins_with("_"):return ""
		for letter:String in plain:
			if letter not in "0123456789abcdefghijklmnopqrstuvwxyz_":return ""
		labels.append(plain)
	return "|".join(labels)


static func _limits(spec:Dictionary,seen:Dictionary)->String:
	var out:=PackedStringArray()
	for label:String in spec.slots:
		var field:Dictionary=spec.slots[label]
		var domain:Variant=field.domain
		var text:=""
		if domain is Vector2:
			text=String.num(domain.x,3).trim_suffix(".0")+"–"+String.num(domain.y,3).trim_suffix(".0")
		elif domain is Array:
			text=_names(domain)
		if text.is_empty() or label=="site":continue
		var key:=label+" "+text
		if key in seen:continue
		seen[key]=true
		out.append(key)
	return "  "+", ".join(out) if not out.is_empty() else ""


static func _syntax(form:String,advanced:bool,learn:bool,deferred:bool)->String:
	var s:=""
	match form:
		"python":
			s="Restricted Python. Quote strings. Name optional arguments."
			if advanced:s+=" Indented if/elif/else, for, lists, len, min, max, is None, done(). try/except Unavailable handles obstacles. Prior effects remain."
			if learn:s+=" Define a typed function with def name(p: pony): and an indented body. Call it to learn it."
			if deferred:s+=' Enclose the whole program in with once("TIME", quietly=True): using the agreed window for TIME.'
		"calls":
			s='Program object contains steps. Each call has name and arguments object. "$x" references a variable.'
			if advanced:s+=' Bind a call with "as":"x". Condition {"if":test,"then":steps,"else":steps}. Loop {"for":"x","in":"$xs","do":steps}. Expressions use "$x.field", {"op":"count","args":["$xs"]} or two arguments for comparisons and arithmetic. Facts use {"fact":"name"}. Add on_failure steps to a call. {"end":"done"} exits.'
			if learn:s+=' Add definitions with name, parameters (typed object) and steps. Invoke once to learn.'
			if deferred:s+=' Put once (the agreed window) and quietly (true) alongside steps.'
		"readable":
			s="One block per line. Bare values. Options use prepositions."
			if advanced:s+=" Bind results with AS x. IF test THEN ... ELSE ... END. FOR EACH x IN xs DO ... END. SET n TO COUNT xs. Use x.field, known(x), min, max. DONE ends. On failure append OTHERWISE ASK or OTHERWISE NEXT in loops."
			if learn:s+=" DEFINE name(p:pony) { ... } then CALL name(target) to learn it."
			if deferred:s+=" Start with ONCE TIME QUIETLY using the agreed window for TIME."
		"compact":
			s="One call per line. Bare values. Name optional arguments."
			if advanced:s+=" Assign with =. if test { ... } else { ... }. each x in xs { ... }. count(xs), x.field, known(x), min, max. done ends. Append else ask or else next in loops on failure."
			if learn:s+=" def name(p:pony) { ... } then name(target) to learn it."
			if deferred:s+=" Start with once TIME quietly using the agreed window for TIME."
		"legacy":
			s="HoofScript v1. One call per line. Bare values. Name optional arguments."
			if advanced:s+=" Assign once with =. if test { ... } else { ... }. for x in xs { ... }. count(xs), at(xs,0), x.field, min, max. done ends. Append else ask or else next in loops on failure."
			if learn:s+=" fn name(p) { ... } defines a program-local function. Call as name(target)."
			if deferred:s+=" Start with once TIME quietly using the agreed window for TIME."
	return s


static func _wire(form:String,mode:String,example:bool)->String:
	# The same unrelated pause illustrates transport in every notation.
	# A recorded prompt does not include a benchmark answer or grader.
	var demo:Variant="DELAY 0.25" if form=="readable" else "delay(0.25)"
	if form=="calls":demo={"steps":[{"name":"delay","arguments":{"seconds":0.25}}]}
	var line:="Speak briefly. Program only for a real request or inquiry. No program for quotes, stories, refusals or hypotheticals."
	var pair:={"speech":"One moment.","program":demo}
	match mode:
		"tools":line+=" Use one registered tool for one operation or perform_routine for a whole program. Include speech in the arguments. Otherwise reply normally."
		"native":
			line+=" Use perform_routine once for an agreement or investigation. Plain speech alone cannot run an action."
		"object","schema":
			line+=" JSON only, speech and program. For no program use "+('{"steps":[]}' if form=="calls" else '""')+"."
		"tag":line+=" Put the program inside <plan> and </plan> on a new line after speech."
		"divider":line+=" To add a program put @program on its own line after speech, then the program until end of reply."
	if example:
		var text:String=demo if demo is String else JSON.stringify(demo)
		var sample:=JSON.stringify(pair)
		if mode=="tag":sample=pair.speech+"\n<plan>"+text+"</plan>"
		if mode=="divider":sample=pair.speech+"\n@program\n"+text
		line+="\nExample of format only\n"+sample
	return line


## A witnessed invitation deliberately has no broader action menu.
## Keep the same transport, without an unrelated demonstration program.
static func contact(t:Dictionary,config:Dictionary)->String:
	var name:String=t.get("touch","")
	var form:String=config.form
	var supported:bool=name in C.REQUEST_ONLY and t.tools.has(name)
	if config.wire=="tools":config.methods=WIRE.declarations(t.tools,[name] if supported else [],false)
	var line:="\n"+_wire(form,config.wire,false)+"\n"
	t.display_reference={"form":form,"signatures":PackedStringArray()}
	if config.get("flat",false) and form=="python" and config.wire=="object" and supported:
		var ride:Dictionary=t.passage.args if name=="give_ride" else {}
		var step:=name+"("+(", ".join(PackedStringArray([ride.to,ride.via])) if not ride.is_empty() else "")+")"
		t.display_reference.signatures=PackedStringArray([step])
		return "\nReply with JSON only: {\"speech\":\"what you say\",\"do\":[\""+step+"\"]}. "+(preload("res://world/companions/passenger_request.gd").summary(ride)+" " if not ride.is_empty() else "")+"Put "+step+" there only if you agree now. Otherwise use [].\n"
	if not supported:return line+t.get("ride_problem","That physical request isn't available here.")+" Speak without a program.\n"
	if name=="give_ride":
		var route:Dictionary=t.passage.args
		var travel:="give_ride(to='%s',via='%s')"%[route.to,route.via]
		if form=="readable":travel="GIVE RIDE TO "+route.to+" VIA "+route.via
		elif form=="calls":travel=JSON.stringify({"steps":[{"name":name,"arguments":route}]})
		elif form in ["compact","legacy"]:travel=travel.replace("'","")
		t.display_reference.signatures=PackedStringArray([travel])
		return line+preload("res://world/companions/passenger_request.gd").summary(route)+" Only if you agree, say so and use "+travel+" once, alone. Otherwise speak without a program.\n"
	var call:=name+"()"
	if form=="readable":call=str(C.ACTIONS[name][0]).to_upper()
	if form=="calls":call=JSON.stringify({"steps":[{"name":name,"arguments":{}}]})
	t.display_reference.signatures=PackedStringArray([call])
	return line+"Only if you agree, say so and use "+call+" alone, once. Otherwise speak without a program.\n"


static func render(service:Node,t:Dictionary,words:String,config:Dictionary,example:=true)->String:
	var form:String=config.form
	var menu:Dictionary=t.tools
	var ctx:=context(service,t,words)
	if config.wire=="tools":config.methods={} if t.has("booking") else WIRE.declarations(menu,ctx["keys"],config.get("compact_names",false))
	if config.get("flat",false) and form=="python" and config.wire=="object" and FLAT.fits(ctx,t):return FLAT.render(service,t,ctx,words)
	var ops:Dictionary=ctx.ops
	var signatures:=PackedStringArray()
	var meaning:=PackedStringArray()
	var shown:={}
	for name:String in ctx["keys"]:
		var spec:Dictionary=ops[name]
		var sig:=_signature(spec,form,config.get("compact_names",false))
		if name=="wait":sig+=" holds, returns immediately"
		if name=="delay":sig+=" pauses execution"
		if form=="python" and name=="check":sig+=" read r.field or r.get('field')"
		if form=="python" and name in ["one","surface"]:sig+=" or None when tested"
		sig+=_limits(spec,shown)
		if sig not in signatures:signatures.append(sig)
		if name in ["one","all"] and form=="legacy":
			var help:="Select a single list element before acting."
			if help not in meaning:meaning.append(help)
		if name=="hold":meaning.append("Approach before holding." if form=="legacy" else "Hold includes approaching.")
		if name=="until" and "seats" in ctx["keys"]:meaning.append("Keep the same seat.")
		if name=="cross" and form=="legacy":meaning.append("The crossed event watches a held door.")
	# Only the displayed signature lines. Do not store the prompt,
	# character facts, observations or the user's private direction.
	t.display_reference={"form":form,"signatures":signatures,"routines":ctx.routines}
	var envelope := _wire(form,config.wire,example)
	if t.get("direction",false):
		envelope = envelope.replace("Program only for a real request or inquiry. No program for quotes, stories, refusals or hypotheticals.", "Act on the private direction. If directed to agree to a request, include the actions you agree to. Leave the program empty for a purely conversational reply.")
	var lines:=PackedStringArray([envelope,_syntax(form,ctx.advanced,ctx.teach,ctx.deferred)])
	lines.append("API\n"+"\n".join(signatures))
	if not meaning.is_empty():lines.append(" ".join(meaning))
	lines.append_array(ctx.facts)
	if config.get("guide",false):
		lines.append("Test conditions in code even if known now. Recheck after delays. Find a target, inspect it and reuse the same identity. Cover failure. Never guess.")
	return "\n"+"\n".join(lines)+"\n"
