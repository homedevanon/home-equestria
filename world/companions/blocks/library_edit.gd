extends RefCounted
## The two existing v1 library records are control messages, never VM
## steps. Bind a spoken edit to one named local entry and one generation.
const SAFE:=preload("res://world/companions/authoring/json_field.gd")
const WORDS:=preload("res://world/relationships/relationship_intent.gd")
const VM:=preload("res://world/companions/program.gd")
const GUIDE:=preload("res://world/companions/authoring/teaching.gd")
const NAMES:=preload("res://world/names/names.gd")
const PREFIX:=r"^(?:(?:could|would|will|can) you (?:please )?|please )?"
const LABEL:=r"(?:the |your |my )?(?:saved |personal )?(block|routine) (?:called |named )?([a-z_][a-z0-9_ ]{0,39}?)"
static var _choice:=RegEx.create_from_string(PREFIX+r"(retire|restore|roll back|rollback|revert) "+LABEL+r"$")
static var _revision:=RegEx.create_from_string(PREFIX+r"(?:revise|change|improve|replace|update|edit|rewrite|fix) "+LABEL+r"(?: and (?:try it|test it|give it a try)|[,:] .+)?$")
static var _command:=RegEx.create_from_string(r"^(?:(?:hs|blocks|hb)\s+)?(retire|restore|rollback)(?:\s*\(\s*(?:name\s*=\s*)?(['\x22]?)([a-z_][a-z0-9_]*)\2\s*\)|\s+([a-z_][a-z0-9_]*))\s*;?$")


static func _words(id:String,words:String)->String:
	if words.length()>250 or "\n" in words or "\r" in words:return ""
	return WORDS.normalize(words,NAMES.display_name(id,id.replace("_"," ").capitalize()))


static func request(id:String,words:String,library:RefCounted)->Dictionary:
	var text:=words.to_lower()
	if not ("block " in text or "routine " in text):return {}
	var line:=_words(id,words)
	var item:=_choice.search(line)
	if item==null:
		var revision:=_revision.search(line)
		if revision==null:return {}
		var name:=revision.get_string(2).strip_edges().replace(" ","_")
		var category:=revision.get_string(1)
		var entry:Dictionary=library.blocks.current(id).get(name,{}) if category=="block" else library._books.get(id,{}).get(name,{})
		if not VM.identifier(name) or entry.is_empty() or entry.get("retired",false):return {"missing":true}
		return {"revision":name,"kind":category,"generation":entry.generation}
	var key:=item.get_string(3).strip_edges().replace(" ","_")
	var operation:=item.get_string(1)
	if operation in ["revert","roll back"]:operation="rollback"
	var kind:=item.get_string(2)
	var row:Dictionary=library.blocks.books.get(id,{}).get(key,{}) if kind=="block" else library._books.get(id,{}).get(key,{})
	var ok:=not row.is_empty() and VM.identifier(key)
	var retired:bool=row.get("retired",false)
	if operation=="rollback":ok=ok and not retired and row.has("previous")
	else:ok=ok and retired==(operation=="restore")
	if not ok:return {"missing":true}
	return {"key":key,"op":operation,"kind":kind,"generation":row.generation}


static func instruction(t:Dictionary)->String:
	var config:Dictionary=t.get("interface",{})
	var form:String=config.get("form","v1")
	var edit:Dictionary=t.edit
	var line:="Speak naturally. If accepting, add a separate final <plan>program</plan> line." if config.is_empty() else GUIDE._wire(form,config.wire,false)
	var call:="%s('%s')"%[edit.op,edit.key]
	if form=="calls":
		call=JSON.stringify({"steps":[{"name":edit.op,"arguments":{"name":edit.key}}]})
		if config.wire=="tools":config.methods={}
	t.display_reference={"form":form,"signatures":PackedStringArray([call])}
	return "\n"+line+"\nOnly if you agree to "+edit.op+" your "+edit.kind+", use "+call+" alone. This edits the library without running the saved instructions."


static func record(edit:Dictionary)->Dictionary:
	var message:={"version":1}
	message["retire" if edit.op=="retire" else "restore"]=edit.key
	return message


## Called only after transport has isolated an authorized program.
static func decode(field:String,edit:Dictionary)->Dictionary:
	if field.length()>512:return {}
	var expected:=record(edit)
	var raw:=field.strip_edges()
	if raw.begins_with("{"):
		var parser:=SAFE.new()
		var body:Variant=parser.decode(raw)
		if parser.error!="" or not body is Dictionary:return {}
		# JSON reads numbers as floats. Godot compares nested dictionary
		# values by exact type. Normalize only the checked format version.
		if VM.number(body.get("version"),1,1):body.version=1
		if body==expected:return expected
		if body.keys()==["hs"] and body.hs is String:raw=body.hs.strip_edges()
		elif body=={"steps":[{"name":edit.op,"arguments":{"name":edit.key}}]}:return expected
		else:return {}
	var call:=_command.search(raw.to_lower())
	if call==null or call.get_string(1)!=edit.op:return {}
	return expected if call.get_string(3)+call.get_string(4)==edit.key else {}


## An edit needs a positive spoken agreement too. A question, a
## conditional or a conversational acknowledgment does not authorize it.
static var _yes:=RegEx.create_from_string(r"\b(?:yes|sure|ok(?:ay)?|all right|alright|you bet|of course|absolutely|certainly|happy to|i (?:will|can|agree)|i'll|let me|consider it done)\b")
static var _maybe:=RegEx.create_from_string(r"\b(?:don't|not|can't|cannot|no|won't|later|think|if|unless|perhaps|maybe|might|before|instead|but|wait|unsure|uncertain|only|after|would|should|could|never|rather|tomorrow)\b")


static func agreed(line:Variant)->bool:
	if not line is String or line.length()>512 or "?" in line or "？" in line:return false
	var text:String=line.to_lower().replace("’","'")
	return _yes.search(text)!=null and _maybe.search(text)==null


static func _validate(service:Node,id:String,edit:Dictionary)->String:
	var library:RefCounted=service.library
	var row:Dictionary=library.blocks.books[id][edit.key]
	var entry:Dictionary=row.get("previous",{}) if edit.op=="rollback" else row
	if entry.is_empty():return "no_previous"
	var known:Dictionary=library.blocks.current(id)
	known[edit.key]=entry
	var menu:={}
	for op:String in service.schema:
		if service.allowed(service.adapters.find_key(service.handlers[op])):menu[op]=service.schema[op]
	var compiler:=preload("res://world/companions/blocks/compiler.gd").new()
	var reason:=compiler.check_saved(edit.key,menu,service.predicates,service.result_types,known,library.visible_skills(id,menu))
	if reason!="":return reason
	if compiler.requirements.size()!=entry.needs.size() or not compiler.requirements.has_all(entry.needs):return "requirements_changed"
	return ""


static func apply(service:Node,t:Dictionary,data:Dictionary)->String:
	var edit:Dictionary=t.edit
	if t.origin!="request" or t.get("direction",false) or t.get("spoken_group",true) or t.retries>0 or t.get("spoken_turn",-1)!=t.turn:return "permission_revoked"
	if data!=record(edit):return "wrong_definition"
	var book:RefCounted=service.library
	var result:String
	if edit.kind=="block":
		if book.blocks.generation(t.id,edit.key)!=edit.generation:return "superseded"
		if edit.op!="retire":
			var reason:=_validate(service,t.id,edit)
			if reason!="":return reason
		result=book.blocks.manage(t.id,edit.key,"retire" if edit.op=="retire" else "restore")
	else:
		if book.generation(t.id,edit.key)!=edit.generation:return "superseded"
		result=book.manage(t.id,edit.key,"retire" if edit.op=="retire" else "restore",service.schema,service.predicates,service.result_types)
	if result=="ok":
		if service.glances.has(t.id) and not service.glances[t.id].current_code():service._end_glance(t.id)
		if service.runs.has(t.id) and not service.runs[t.id].current_code():service.invalidate(t.id,"superseded")
		service.trace(t.id,edit.key,edit.op)
	return result
