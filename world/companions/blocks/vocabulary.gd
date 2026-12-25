extends RefCounted
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
## A prompt is a view of the same ticket and slot catalogue the compiler
## uses. Topic selection only controls which signatures are explained.
## It cannot manufacture a plan, permission or observation.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const REFERENCE:=preload("res://world/companions/authoring/reference.gd")
const ANIMALS:=REFERENCE.ANIMALS
const CARE:="Look for kind animal. Inspect name, type, owner, awake and state. Leave a sleeping animal to rest. Use an allowed, available choice."


static func stock_terms(menu:Dictionary)->String:
	var note:="Pantry gives counts and space. Capacity uses current stock and storage."
	if menu.get("capacity",{}).has("?mode"):
		note+=" Shared mode also requires room to put out the first plate now."
	return note


static func meal_terms(menu:Dictionary)->String:
	var note:="Guests are other awake people in sight at home, including the player. Max 8."
	if not menu.has("cook"):return note+" Inspection only."
	note+=" Whole portions. A group rechecks all diners."
	if not menu.has("set_out"):return note+" Store only."
	if menu.get("cook",{}).has("?mode"):note+=" Shared cooking requires serving space but still stores."
	return note+" Offer sets out one per guest. For a mix, check capacity again after each batch."


static func _show(spec:Dictionary,readable:bool)->String:
	var bits:=PackedStringArray()
	for key:String in spec.slots:
		var s:Dictionary=spec.slots[key]
		if key=="site" and not s.required:continue
		var label:=key
		var listed:Variant=s.domain.open if s.domain is Dictionary and s.domain.has("open") else s.domain
		if listed is Array and listed.size()<=6 and not listed.is_empty():
			label="|".join(PackedStringArray(listed.map(func(v:Variant)->String:return str(v))))
		if readable and s.prefix!="":
			if s.prefix==label:label={"to":"place","where":"filter","within":"metres","group":"guests","price":"number","amount":"number","item":"object"}.get(key,key)
			label=s.prefix.to_upper()+" "+label
		elif not readable and not s.required and label!=key:label=key+"="+label
		if not s.required:label="["+label+"]"
		bits.append(label)
	if readable:return (" ".join(spec.words).to_upper()+" "+" ".join(bits)).strip_edges()
	return spec.op+"("+",".join(bits)+")"


static func _grammar(readable:bool)->String:
	if readable:
		return "Use ; or newlines. Bind a result with AS x. SET n TO COUNT xs. IF test THEN ... ELSE ... END. FOR EACH x IN xs DO ... END. DONE exits. On failure append OTHERWISE ASK, OTHERWISE NEXT (loop) or OTHERWISE DO ... END."
	return "Separate by ; or newlines. x=block(); n=count(xs); if test { ... } else { ... }; each x in xs { ... }; done exits. On failure append else ask, else next (loop) or else { ... }."


static func card(service:Node,t:Dictionary,words:String,style:String,native:bool)->String:
	var readable:=style=="readable"
	var menu:Dictionary=t.tools
	var ops:=C.list(menu)
	var delayed:=t.has("booking")
	var gardening:bool=t.get("booking",{}).get("scope")=="garden"
	var terms:=REFERENCE.tokens(words)
	var wanted:=REFERENCE.select(t,terms,service,ops)
	var unique:={}
	var requests:=[]
	var entries:=PackedStringArray()
	for key:String in wanted:
		if key not in ops or key in unique:continue
		unique[key]=true
		var spec:Dictionary=ops[key]
		requests.append(spec.owner)
		entries.append(_show(spec,readable))
	t.display_reference={"form":style,"signatures":entries,"routines":PackedStringArray()}
	var facts:Dictionary=service.facts(t.id,t.actor.get_ref())
	var state:=PackedStringArray()
	if not delayed:
		var visible:=["awake","at_home","together"]
		if unique.has("pantry") or "flour" in terms or "kitchen" in terms:visible.append_array(["has_flour","can_cook"])
		if unique.has("surface"):visible.append("has_copy")
		if unique.has("hold"):visible.append("door_held")
		for fact:String in visible:
			if facts.has(fact):state.append(fact+"="+str(facts[fact]))
		if t.get("walk",{}).has("to") and t.walk.to!="":state.append("place="+t.walk.to)
		if service.paired(t.id):state.append("company="+str(service.members[t.id].mode))
		if menu.has("answer"):state.append("pending invitation from player")
	var notes:String=service.adapters.perception.observe(t.id,t.actor.get_ref(),t.view)
	var simple:=not delayed and not (unique.has("go") or unique.has("one") or unique.has("check") or unique.has("pantry") or unique.has("seats") or "if" in terms or "when" in terms or "until" in terms)
	var prefix:="BLOCKS" if readable else "HB"
	var reply:="Say one sentence. No program for quotes, memories, hypotheticals or refusals."
	if native:
		reply+=" When agreeing or investigating, use the tool once with speech and a HoofScript program starting with "+prefix+"."
	else:
		reply+=" To act or investigate, write your HoofScript program on a separate final line in place of ...\n<plan>"+prefix+" ...</plan>"
	var lines:=PackedStringArray([reply])
	if t.has("order"):lines.append(preload("res://world/companions/shop_request.gd").instructions(t.order))
	if delayed:lines.append("After "+prefix+" start with ONCE "+t.booking.window+" QUIETLY. No future facts yet. Runs once without further input.")
	if not state.is_empty():lines.append("Now "+", ".join(state)+". awake means player."+(" Test conditions at execution." if not simple else ""))
	if simple:lines.append("Separate blocks with ; and use bare values.")
	else:
		lines.append(_grammar(readable)+" Use bare names, x.field, == != < <= > >=, and or not. Never guess missing values.")
	if not notes.is_empty():lines.append(notes)
	if not entries.is_empty():
		lines.append(("Blocks ([] optional) " if readable else "Blocks ([] optional, use key=value to skip a slot) ")+", ".join(entries))
	if unique.has("follow"):
		lines.append("Follow lets the player lead. Omit unknown destination. Wait holds position in seconds.")
	if unique.has("propose"):lines.append("Ask about one activity aloud. Propose it and wait for accepted before acting.")
	if unique.has("toast"):lines.append("Toast raises your mug for an agreed drink. Sip consumes it.")
	if unique.has("delay"):lines.append("Delay pauses code only.")
	if unique.has("step"):lines.append("Step once by 1 to 3 metres. Directions include left, right, forward and back.")
	if unique.has("place"):
		lines.append("Lead needs a place result. Places "+", ".join(CIVIC.relevant(menu.find_place.place,words))+".")
	if unique.has("face"):lines.append("Face turns your gaze in place.")
	if unique.has("watch"):lines.append("Watch waits for a new event. Find kind event for recent ones. Heard and seen are different. Filters include arrival, departure, knock.")
	if unique.has("exit") and ("exit" in terms or "out" in terms or "outside" in terms or "air" in terms):
		lines.append("Exit finds the outside point of this room. Walk there to go out.")
	if unique.has("one") and not gardening:
		lines.append("Nearest gives one visible target. All gives a list up to 8. Kinds include door, seat, pony, player, held_item, book, food, furniture. Filters include awake, free, occupied, left, right, for_sale. Within is metres.")
	if unique.has("survey"):
		lines.append("Survey returns a list. Inspect each target for visible fields like type, activity, who, owner, holding, top, affords, changed, previous. Observations alone count and are remembered briefly.")
	if unique.has("hold"):lines.append("Hold approaches and keeps the door open. Crossing observes the player at the same door. Release ends the hold.")
	if unique.has("surface"):lines.append("Surface finds a fitting, clear top. Mode measure also returns a poor fit. Inspect for fits, usable, width, depth. No placement unless requested.")
	if unique.has("choices"):
		if ANIMALS.any(func(word:String)->bool:return word in terms):lines.append(CARE)
		else:lines.append("Stations have a list of choices. Inspect for action, allowed, available, price, stock, item. Use a choice to select one free action. Player-only menus are unavailable.")
		if t.has("spending"):lines.append("One purchase allowed for "+str(t.spending.amount)+" "+t.spending.item+" up to "+str(t.spending.limit)+" bits total from your purse. Supply buy, exact amount and unit price.")
	if unique.has("seats"):lines.append("Seats gives a list near here, home or player. Party 2 gives pairs. Walk to a seat before sitting. The free event watches one bound seat.")
	if unique.has("pantry"):
		lines.append(stock_terms(menu))
	if unique.has("cook") and not delayed:lines.append("Cook stores food by default. Eat takes one. Set out needs a batch from cooking.")
	if t.get("booking",{}).get("scope")=="handoff":
		lines.append("Meeting within seven days. Check the actual borrowed copy. Find the agreed person. Only hand back a carried copy.")
	elif gardening:
		var slot:String=t.booking.window.trim_prefix("tomorrow_")
		lines.append("At the shared community beds. Agree to the "+slot+" aloud or clarify. Site is an address. Travel is separate. Inspect on site for count, need, thirsty, raining. Watering "+("allowed when dry." if t.booking.watering else "NOT requested. Check only."))
		if menu.has("use"):lines.append("Search at a bound site. A loan lasts only for this visit. "+("Use CALL name(input) AS result for a skill." if readable else "Use result=name(input) for a skill."))
	elif delayed:
		lines.append(meal_terms(menu))
		if menu.has("set_out"):lines.append("Set out a batch for self-service. "+("CALL name(args) AS result" if readable else "result=name(args)")+" calls a skill.")
		lines.append("Note writes a quiet result. shortage counts missing portions. Arithmetic + - * min(a,b) max(a,b). Numeric locals may be updated. Recipe lists [a,b] can be looped over. Limit 8 per loop, 32 calls, 40 commands, 6 levels.")
		var available:Dictionary=menu.get("capacity",menu.get("cook",{}))
		if available.has("recipe"):lines.append("Recipes "+", ".join(PackedStringArray(available.recipe))+".")
	else:
		var custom:PackedStringArray=service.library.blocks.signatures(t.id,requests,menu,terms)
		if not custom.is_empty():
			t.display_reference.routines=custom.duplicate()
			lines.append("Your blocks "+", ".join(custom))
		if "remember" in terms or "block" in terms or "define" in terms:
			lines.append("Define and call once to learn. DEF name(p:pony) { ... }; name(target). Optional -> bool with RETURN value. No recursion or future authority.")
	var skills:PackedStringArray=service.library.skill_signatures(t.id,terms,menu,"tend_garden" if gardening else "return_loan" if t.get("booking",{}).get("scope")=="handoff" else "")
	if not skills.is_empty():
		var shown:PackedStringArray=t.display_reference.routines
		shown.append_array(skills)
		t.display_reference.routines=shown
		lines.append("Installed skills "+", ".join(skills))
	return "\n"+"\n".join(lines)+"\n"
