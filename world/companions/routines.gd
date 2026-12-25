extends RefCounted
## Only successful programs are published. History records observed events,
## never the dialogue, prompt, thoughts or model output.
const PROGRAM := preload("res://world/companions/program.gd")
const IDS := preload("res://world/names/id_alias.gd")
const MAX_PER_ACTOR := 12
const LOG_SIZE := 16
var skills:=preload("res://world/companions/blocks/skills.gd").new()
var blocks:=preload("res://world/companions/blocks/personal.gd").new()
var _books := {}
var history := {}
var _bindings := {}
# A first attempt at a future event is separate from a working version.
# Consume it once. Only a real successful run can replace the old version.
var _trials := {}

## Author identity is part of the call. A hidden, invalid or retired
## personal routine must never turn into a similarly named mod routine.
func reserved(id:String)->Dictionary:
	var names:={}
	for name:String in blocks.books.get(id,{}):names[name]=true
	for name:String in _books.get(id,{}):names[name]=true
	return names


func visible_skills(id:String,menu:Dictionary)->Dictionary:
	return skills.available(menu,reserved(id))


func skill_signatures(id:String,terms:PackedStringArray,menu:Dictionary,requested:="")->PackedStringArray:
	# A group batch is relevant only on a kitchen appointment. The same
	# collision, registration and authority checks apply to the hint.
	if menu.has("guests") and menu.has("set_out") and menu.has("cook"):
		terms=terms+PackedStringArray(["share_batch"])
	return skills.signatures(terms,menu,requested,reserved(id))


# Expose at most one explicitly named definition. This is a passive
# request for documentation, outside the executable response channel.
static var _explain:=RegEx.create_from_string(r"^(?:(?:please )?(?:show me|explain|describe) (?:your |the )?(?:hoofscript )?(?:(?:definition|source) of |(?:skill|routine|block) )([a-z_][a-z_0-9 ]{0,39})|what does (?:your |the )?(?:hoofscript )?(?:skill|routine|block) ([a-z_][a-z_0-9 ]{0,39}) do)[?.!]*$")


func explain_request(service:Node,id:String,words:String)->String:
	if words.length()>124 or words.contains("\n") or words.contains("\r"):return ""
	var hit:=_explain.search(words.strip_edges().to_lower())
	if hit==null:return ""
	var name:=(hit.get_string(1)+hit.get_string(2)).strip_edges().replace(" ","_")
	var missing:="No current definition available to you. Answer in words only."
	if not is_instance_valid(service.actor(id)):return missing
	var menu:={}
	for op:String in service.schema:
		if service.allowed(service.adapters.find_key(service.handlers[op])):menu[op]=service.schema[op]
	var row:Dictionary=skills.describe(name,menu,reserved(id))
	if blocks.books.get(id,{}).has(name):
		var saved:Dictionary=blocks.current(id).get(name,{})
		if saved.is_empty():return missing
		# Reparse what was saved. Never include unchecked annotations,
		# source comments, debug output or another resident's code.
		var candidate:=preload("res://world/companions/blocks/skills.gd").new()
		candidate._facts=service.predicates
		candidate._results=service.result_types
		if not candidate.register("self",name,int(saved.generation),"Personal block.",saved.source,menu):return missing
		row=candidate.describe(name,menu)
		if row.is_empty() or row.out!=saved.out or row.params!=saved.params:return missing
	if row.is_empty():return missing
	var brief:={"name":name,"author":row.author,"version":row.version,"purpose":row.purpose,"params":row.params,"returns":row.out,"effects":row.effects,"calls_limit":row.max_calls,"steps_limit":row.max_work,"body":row.source}
	return "Routine reference only. Explain it in your own words. No actions, tags or promises. No permission or current world state is implied.\n"+JSON.stringify(brief)


func retired(id:String,name:String)->bool:
	return _books.get(id,{}).get(name,{}).get("retired",false)==true


func trial(id: String, program: Dictionary) -> bool:
	if not PROGRAM.identifier(program.get("save")) or program.get("on") not in PROGRAM.EVENTS or program.on=="manual": return false
	if retired(id,program.save):return false
	if not _books.get(id,{}).has(program.save) and _books.get(id,{}).size() >= MAX_PER_ACTOR: return false
	if not _trials.has(id): _trials[id] = {}
	_discard(id,program.save)
	_trials[id][program.on] = program.duplicate(true)
	return true

func _discard(id: String, name: String) -> void:
	var drafts: Dictionary = _trials.get(id,{})
	for event in drafts.keys():
		if drafts[event].get("save")==name: drafts.erase(event)

func take_trial(id: String, event: String) -> Dictionary:
	var drafts: Dictionary = _trials.get(id,{})
	var trial_code: Dictionary = drafts.get(event,{})
	drafts.erase(event)
	return {} if retired(id,trial_code.get("save","")) else trial_code


func current(id: String) -> Dictionary:
	var result := {}
	for key: String in _books.get(id,{}):
		var row: Dictionary = _books[id][key]
		if not row.get("retired",false): result[key] = row.code
	return result

## Called only on a new observation. Do not build a menu or take a
## candidate just because a visitor went by.
func listens(id:String,event:String)->bool:
	if _trials.has(id) and _trials[id].has(event):return true
	if not _books.has(id):return false
	for name:String in _books[id]:
		var row:Dictionary=_books[id][name]
		if not row.get("retired",false) and row.code.get("on","manual")==event:return true
	return false


func for_event(id: String, event: String) -> Dictionary:
	var book := current(id)
	for name: String in book:
		if book[name].get("on","manual") == event: return book[name]
	return {}

func generation(id: String, key: String) -> int:
	return int(_books.get(id,{}).get(key,{}).get("generation",0))

func keep(id: String, code: Dictionary) -> bool:
	if not code.has("save"): return true
	var name: String = code.save
	_discard(id,name)
	var book: Dictionary = _books.get(id,{})
	if not book.has(name) and book.size() >= MAX_PER_ACTOR: return false
	var before: Dictionary = book.get(name,{})
	if before.get("retired",false):return false
	if before.get("code") == code:return true
	var row := {"code":code.duplicate(true),"generation":int(before.get("generation",0))+1}
	if before.has("code"): row.previous = before.code
	book[name] = row
	_books[id] = book
	return true

func manage(id: String, key: String, action: String, tools: Dictionary, facts: Array, results := {}) -> String:
	var row: Dictionary = _books.get(id,{}).get(key,{})
	if row.is_empty(): return "unknown_routine"
	if action == "retire":
		row.retired = true
	elif action == "restore":
		var plan: Dictionary = row.get("code",{}) if row.get("retired",false) else row.get("previous",{})
		if plan.is_empty(): return "no_previous"
		var error := PROGRAM.new().start(plan,tools,facts,current(id),[],results)
		if not error.is_empty(): return error
		if not row.get("retired",false): row.previous = row.code
		row.code = plan
		row.erase("retired")
	else: return "invalid_decision"
	_discard(id,key)
	row.generation = int(row.generation)+1
	return "ok"

func note(id: String, goal: String, result: String, reason: String, day: int) -> void:
	var rows: Array = history.get(id,[])
	rows.append({"goal":goal.left(40),"result":result.left(40),"reason":reason.left(40),"day":day})
	history[id] = rows.slice(-LOG_SIZE)

func remember(id: String, key: String, stable: String) -> void:
	var known: Dictionary = _bindings.get(id,{})
	if not PROGRAM.identifier(key) or stable.is_empty() or stable.length() > 128: return
	if known.size() >= 24 and not known.has(key): known.erase(known.keys()[0])
	known[key] = stable
	_bindings[id] = known

func recall(id: String, key: String) -> String:
	return str(_bindings.get(id,{}).get(key,""))

func checkpoint() -> Dictionary:
	var doc:={"routines":_books.duplicate(true),"history":history.duplicate(true),"known":_bindings.duplicate(true),"trials":_trials.duplicate(true)}
	if not blocks.books.is_empty():doc.blocks=blocks.books.duplicate(true)
	return doc

func restore(doc: Dictionary) -> void:
	blocks.restore(doc.get("blocks"))
	_books.clear()
	_trials.clear()
	_bindings.clear()
	history.clear()
	for field in ["routines","history","known","trials"]:
		var store: Variant = doc.get(field,{})
		if not store is Dictionary: continue
		for raw in store:
			if not raw is String or raw.length() > 96: continue
			var id := IDS.canon_id(raw)
			var data: Variant = store[raw]
			if field == "history":
				if not data is Array: continue
				for e in data.slice(-LOG_SIZE):
					if e is Dictionary and PROGRAM.identifier(e.get("goal")) and PROGRAM.identifier(e.get("result")) and PROGRAM.number(e.get("day"),0,999999):
						note(id,e.goal,e.result,str(e.get("reason","")) if PROGRAM.identifier(e.get("reason")) else "",int(e.day))
			elif data is Dictionary:
				for key in data:
					if not PROGRAM.identifier(key): continue
					var row: Variant = data[key]
					if field=="trials":
						if row is Dictionary and row.get("on")==key and JSON.stringify(row).length()<=PROGRAM.MAX_BYTES: trial(id,row)
					elif field == "known":
						if row is String: remember(id,key,row)
					elif row is Dictionary and row.get("code") is Dictionary and row.code.get("save") == key and JSON.stringify(row).length() <= 2*PROGRAM.MAX_BYTES+256:
						# Bindings and schemas are checked again at every use, including
						# when the mod that supplied a tool is currently absent.
						if not _books.has(id): _books[id] = {}
						if _books[id].size() >= MAX_PER_ACTOR: break
						var restored := {"code":row.code.duplicate(true),"generation":int(row.generation) if PROGRAM.number(row.get("generation"),1,999999) else 1,"retired":row.get("retired")==true}
						if row.get("previous") is Dictionary and row.previous.get("save")==key: restored.previous = row.previous.duplicate(true)
						_books[id][key] = restored
