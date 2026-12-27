extends RefCounted
## The short card of the plain notation. It lists tools with their real values
## and the facts of this turn. How a thing is found, reached or waited for is
## not on it: authoring/chain.gd fills that in. The selection of tools and every
## permission stay with teaching.gd and the ticket.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
const REFERENCE:=preload("res://world/companions/authoring/reference.gd")
const BASE:=["follow","go","sit","wait","leave"]
## Searches and handles. Naming the thing does their work.
const HIDDEN:=["one","all","place","exit","seats","seat_members","surface","find_door","find_instrument","find_stove","find_wheel","find_item","find_surfaces","guests","copy","agreed_site","mark_position","available","capacity","join","who","watch","choices","meeting_partner","delay","note"]
const LABEL:={"hold":"hold_door","release":"release_door","cross":"wait_crossing","check":"inspect","leave":"stop_following","until":"wait_until","survey":"look_around","take":"pick_up","put":"put_down"}
## A word on the few tools whose name alone was misread.
const HINT:={"wait":" stay where you are","leave":" part ways, only when asked to","hold":" goes to the door and holds it open","eat":" eats a portion yourself","cook":" checks the pantry itself","set_out":" puts food out for others (only when asked to serve or share)","check":" looks closely"}
const TARGET:={"go":"where","lead":"where","fly_to":"where","sit":"left|right|pair?","face":"who","check":"thing","hold":"","release":"","cross":"","set_out":"","offer":"who","play":"","put":"table|shelf|counter","take":"","use":"thing","circle_over":"who","call_pony":"who","send_pony":"who","collect":"thing","display":"table|shelf","look":"thing"}
## Lines of the long card that explain its own syntax and searches.
const SYNTAX:=["Now ","Kinds ","Use where","Limits ","Branch on","Flight requires","Optional via","Indoors now","Follow lets","Walk to one","One relative","Events ","Cook stores","Leaving ends","Use party","Free seats","One surface","choices(s)","An exit result","Destination accepts","Inspection records","Face changes","Survey nearby","Lead requires","Places ","Hold retains","Pass an observed","Circle a visible","find_nearest","Watch waits","One flight","One figure","Choose a visible","Personal routines","Skills ","check_pantry fails","Pantry gives"]


static func fits(ctx:Dictionary,t:Dictionary)->bool:
	if ctx.deferred or ctx.teach or t.has("edit") or t.has("reviewing") or t.has("touch"):return false
	# A built-in recipe that only happens to share a word with the turn is no reason for the long card.
	return ctx.custom.is_empty() and not ctx.named_skill


static func _signature(name:String,spec:Dictionary,seen:Dictionary)->String:
	var parts:=PackedStringArray()
	var values:=PackedStringArray()
	for slot:String in spec.slots:
		if name=="follow" and slot!="side":continue
		var field:Dictionary=spec.slots[slot]
		if slot in ["site","with_item"] or name in ["go","one"] and not field.required:continue
		var domain:Variant=field.domain
		if domain is String:
			if TARGET.get(name,"-")=="" or field.type in ["batch","group","copy"] and name!="offer":continue
			if field.required and slot in ["target","to","pony","person"] and TARGET.has(name):parts.append(TARGET[name])
			elif field.required:parts.append(slot)
			continue
		if TARGET.has(name) and slot in ["target","to"] and field.required:parts.append(TARGET[name])
		else:parts.append(slot+("" if field.required else "?"))
		var list:Array=domain if domain is Array else domain.series if domain is Dictionary and domain.has("series") else []
		if not list.is_empty() and list.size()<=16 and list.all(func(v:Variant)->bool:return v is int or v is String and v.length()<40 and not v.begins_with("_")):
			var shown:="|".join(PackedStringArray(list.map(func(v:Variant)->String:return str(v))))
			if not seen.has(slot+shown):values.append(slot+" "+shown)
			seen[slot+shown]=true
	return LABEL.get(name,name)+"("+", ".join(parts)+")"+(HINT.get(name,"")if values.is_empty() else "")+("  "+", ".join(values) if not values.is_empty() else "")


## The same tools for several ponies in one reply, one plan line each.
static func group(menus:Array,details:PackedStringArray,words:String)->String:
	if menus.is_empty():return ""
	var common:Dictionary=menus.front().duplicate()
	for other:Dictionary in menus.slice(1):
		for key:String in common.keys():
			if not other.has(key) or common[key]!=other[key]:common.erase(key)
	var lines:=PackedStringArray()
	var seen:={}
	var shared:=_tools(common,seen)
	if shared!="":lines.append("Tools for each "+shared)
	if common.has("find_place") and common.find_place.get("place") is Array:
		lines.append("Places "+", ".join(CIVIC.relevant(common.find_place.place,words))+". outside, door, seat, player or a thing by its name also work.")
	for i in details.size():
		var row:String=details[i]
		if menus.size()>1:
			var extra:Dictionary=menus[i].duplicate()
			for key:String in common:extra.erase(key)
			var own:=_tools(extra,seen)
			if own!="":row+=" Also "+own
		if not row.is_empty():lines.append(row)
	return "\n".join(lines)


static func _tools(menu:Dictionary,seen:Dictionary)->String:
	var ops:=C.list(menu)
	var out:=PackedStringArray()
	for name:String in ops:
		if name not in HIDDEN:out.append(_signature(name,ops[name],seen).replace("  "," "))
	for owner:String in menu:
		if not C.known(owner):out.append(owner+"("+", ".join(PackedStringArray(menu[owner].keys().map(func(k:Variant)->String:return str(k)) if menu[owner] is Dictionary else []))+")")
	return "; ".join(out)


static func render(service:Node,t:Dictionary,ctx:Dictionary,words:String)->String:
	var ops:Dictionary=ctx.ops
	var keys:Array=[]
	for name:String in BASE:
		if ops.has(name) and REFERENCE._eligible(name,ops[name],t) and (name!="leave" or service.paired(t.id) or name in ctx["keys"]):keys.append(name)
	for name:String in ctx["keys"]:
		if name not in keys and name not in HIDDEN:keys.append(name)
	# Looking first never helps here: there is one reply, and every tool looks for what it needs by itself.
	var terms:=REFERENCE.tokens(words)
	if "cook" in keys and not REFERENCE.intersects(["pantry","stock","supplies","ingredients","left","count","enough"],terms):
		for look:String in ["pantry","check_pantry"]:keys.erase(look)
	if not REFERENCE.intersects(["around","nearby","surroundings","search","survey","scan","notice"],terms):keys.erase("survey")
	var pony:Node3D=t.actor.get_ref()
	var sitting:=is_instance_valid(pony) and pony.has_meta("seated")
	if sitting and ops.has("stand") and "stand" not in keys:keys.append("stand")
	var purchase:bool="choices" in ctx["keys"] and t.has("spending")
	if purchase:keys.erase("use")
	var signatures:=PackedStringArray()
	var seen:={}
	for name:String in keys:signatures.append(_signature(name,ops[name],seen))
	if purchase and not "buy" in keys:signatures.append("buy(item, max_price)")
	t.display_reference={"form":"python","signatures":signatures,"routines":ctx.routines}
	var lines:=PackedStringArray()
	var rule:="Use tools ONLY when the player asks you to act right now. For small talk, banter, questions, quotes, stories or a refusal, always use \"do\": []."
	if t.get("direction",false):rule="Act on the private direction. Use [] if it is only talk."
	lines.append('Reply with JSON only: {"speech":"what you say","do":["tool(value)","tool(value)"]}. '+rule+" Tools run in order; list only the steps you promise.")
	lines.append("Tools\n"+"\n".join(signatures))
	var where:=PackedStringArray()
	if ["go","lead","fly_to"].any(func(k:String)->bool:return k in keys):
		var names:Array=ops.place.slots.place.domain if ops.has("place") and ops.place.slots.place.domain is Array else []
		if not names.is_empty():where.append("Places "+", ".join(CIVIC.relevant(names,words)))
		where.append("outside, back, door, seat, player or a thing by its name also work" if "go" in keys else "back returns to where you stand now")
	if not where.is_empty():lines.append(". ".join(where)+".")
	var actor:Node3D=t.actor.get_ref()
	var facts:Dictionary=service.facts(t.id,actor)
	var now:=PackedStringArray()
	if facts.has("awake"):now.append("awake" if facts.awake else "not awake")
	if facts.has("at_home"):now.append("at_home" if facts.at_home else "not at_home")
	if sitting:now.append("sitting on a seat")
	# "Come here" was answered with "where are you?".
	var beside:Node3D=service.player()
	if is_instance_valid(pony) and is_instance_valid(beside) and pony.global_position.distance_to(beside.global_position)<9.:now.append("the player is %d steps away"%maxi(1,roundi(pony.global_position.distance_to(beside.global_position)*1.5)))
	if service.paired(t.id):now.append("with the player ("+str(service.members[t.id].mode)+")")
	if t.get("walk",{}).get("to","")!="":now.append("destination "+str(t.walk.to))
	if ops.has("answer"):now.append("an invitation from the player is open")
	if not now.is_empty():lines.append("Now "+", ".join(now)+".")
	for fact:String in ctx.facts:
		if SYNTAX.any(func(head:String)->bool:return fact.begins_with(head)):continue
		if fact.begins_with("Authorized "):fact=fact.get_slice(" Item label",0)
		lines.append(fact)
	if "surface" in ctx["keys"] and "go" in keys:lines.append("go(table, plate) goes to one with room for a cup, plate or book. Also shelf, counter, sill, sideboard.")
	if REFERENCE.intersects(["if","unless","whether","otherwise"],REFERENCE.tokens(words)):
		var tests:=PackedStringArray()
		for name:String in ["awake","at_home","together","has_flour","can_cook","door_held"]:
			if facts.has(name):tests.append(name)
		lines.append('A step can have a test: "if awake: follow()", then "else: wait(60)". Tests '+", ".join(tests)+'. "else: ..." after a plain step runs only if that step failed, as when nothing like it is here: "go(door)", "else: follow()".')
	return "\n"+"\n".join(lines)+"\n"
