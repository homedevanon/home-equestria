extends RefCounted
## Only a trailing, explicitly delimited control channel is executable in
## dialogue. No words in a question, book, speech history or subtitle are
## interpreted as commands. Each group participant has a separate ticket.
const VM := preload("res://world/companions/program.gd")
const NAME := "perform_routine"

static func is_blocks(s:String)->bool:
	var prefix:=s.left(7).to_lower()
	return prefix.begins_with("hb ") or prefix.begins_with("hb\n") or prefix.begins_with("hb\t") or prefix in ["blocks ","blocks\n","blocks\t","blocks\r"]


static func split(text: String, group: bool, complete := true, reader:=Callable()) -> Dictionary:
	var out := {"speech":text,"programs":{}}
	if group: return _split_group(text,complete)
	var start := text.find("<plan")
	if start < 0: return out
	var speech := text.left(start).strip_edges()
	out.speech = speech
	if not complete or start > 0 and text[start-1] not in ["\n","\r"]: return out
	var tail := text.substr(start).strip_edges()
	var parsed := {}
	while not tail.is_empty():
		if not tail.begins_with("<plan"): return out
		var end := tail.find(">")
		var stop := tail.find("</plan")
		if end < 0 or stop < end or end > 8: return out
		var name := tail.left(end+1)
		var slot := 0
		if group:
			if name not in ["<plan 1>","<plan 2>","<plan 3>","<plan 4>"]: return out
			slot = int(name[6])-1
		elif name != "<plan>": return out
		# Some speakers close a numbered tag with the same number.
		# Either the shared closer or that exact speaker is required.
		var closing:="</plan>"
		if tail.substr(stop,closing.length())!=closing:
			closing="</plan "+str(slot+1)+">"
			if not group or tail.substr(stop,closing.length())!=closing:return out
		var payload:=tail.substr(end+1,stop-end-1).strip_edges()
		var doc:Dictionary
		if is_blocks(payload):
			if not reader.is_valid() or group or not tail.substr(stop+closing.length()).strip_edges().is_empty():return out
			doc=reader.call(payload)
		else:doc=VM.decode(payload)
		if doc.is_empty() or parsed.has(slot): return out
		parsed[slot] = doc
		tail = tail.substr(stop+closing.length()).strip_edges()
	out.programs = parsed
	return out

## Several ponies answer in one reply, each with a numbered plan. It may follow all lines or stand right
## under its speaker's line, and one speaker's mistake costs nobody else a plan or a line. A plan starts
## and ends a line of its own. A number used twice names nobody, so neither plan runs.
static func _split_group(text: String, complete: bool) -> Dictionary:
	var out := {"speech":text,"programs":{}}
	var opener := RegEx.create_from_string(r"(?m)^[ \t]*<plan(?: ([1-4]))?>")
	var closer := RegEx.create_from_string(r"</plan(?: ([1-4]))?>")
	if text.find("<plan") < 0: return out
	var spoken := ""
	var at := 0
	var parsed := {}
	var twice := {}
	var seen := {}
	while true:
		var begin := opener.search(text,at)
		if begin == null: break
		spoken += text.substr(at,begin.get_start()-at)
		var slot := int(begin.get_string(1))-1
		var next := opener.search(text,begin.get_end())
		var limit := next.get_start() if next != null else text.length()
		var stop := closer.search(text,begin.get_end())
		if stop == null or stop.get_start() >= limit:
			# Unfinished: nothing after it can be told from program text until the next plan.
			if slot >= 0: twice[slot] = true
			at = limit
			continue
		var line_end := text.find("\n",stop.get_end())
		if line_end < 0: line_end = text.length()
		var clean := text.substr(stop.get_end(),line_end-stop.get_end()).strip_edges().is_empty()
		var same := stop.get_string(1).is_empty() or int(stop.get_string(1))-1 == slot
		var payload := text.substr(begin.get_end(),stop.get_start()-begin.get_end()).strip_edges()
		if slot >= 0:
			if seen.has(slot): twice[slot] = true
			seen[slot] = true
			var doc: Dictionary = VM.decode(payload) if clean and same and not is_blocks(payload) else {}
			if not doc.is_empty(): parsed[slot] = doc
		at = line_end
	spoken += text.substr(at)
	# A plan inside somepony's line is not one. Its text is never read aloud.
	spoken = RegEx.create_from_string(r"(?s)<plan[^>\n]*>.*?</plan[^>\n]*>|<plan[^\n]*").sub(spoken,"",true)
	out.speech = RegEx.create_from_string(r"\n[ \t]*(?:\n[ \t]*)+").sub(spoken,"\n",true).strip_edges()
	for slot in twice: parsed.erase(slot)
	if complete: out.programs = parsed
	return out


## The wire wrapper is optional. Some text-only servers reject tools.
## Deliver the same JSON payload to the same validator in every protocol.
static func add_tool(body: Dictionary, provider: String, dialogue:=false) -> void:
	var schema := {"type":"object","properties":{"program":{"type":"string","description":"One HoofScript program beginning HS or an equivalent version 1 JSON routine."}},"required":["program"]}
	if dialogue:
		schema={"type":"object","properties":{"speech":{"type":"string","description":"One sentence the player can hear."},"program":{"type":"string","description":"One complete program starting HB or BLOCKS."}},"required":["speech","program"],"additionalProperties":false}
	var spec := {"name":NAME,"description":"Submit one bounded routine for this pony.","parameters":schema}
	if provider == "anthropic":
		body.tools = [{"name":NAME,"description":spec.description,"input_schema":schema}]
	elif provider == "gemini": body.tools = [{"functionDeclarations":[spec]}]
	else: body.tools = [{"type":"function","function":spec}]

## The dialogue transport carries two fields. Neither a tool invocation
## without a spoken answer nor a second text channel can grant agreement.
static func unpack(reply: Dictionary,dialogue:=false) -> String:
	var calls := []
	var choices: Variant = reply.get("choices")
	if choices is Array and not choices.is_empty() and choices[0] is Dictionary:
		var message: Variant = choices[0].get("message")
		if message is Dictionary and message.get("tool_calls") is Array:
			for raw in message.tool_calls:
				if not raw is Dictionary: return "{}"
				calls.append(raw.get("function"))
	if reply.get("content") is Array:
		for raw in reply.content:
			if raw is Dictionary and raw.get("type") == "tool_use": calls.append(raw)
	var candidates: Variant = reply.get("candidates")
	if candidates is Array and not candidates.is_empty() and candidates[0] is Dictionary:
		var content: Variant = candidates[0].get("content")
		if content is Dictionary and content.get("parts") is Array:
			for raw in content.parts:
				if raw is Dictionary and raw.has("functionCall"): calls.append(raw.functionCall)
	if calls.is_empty(): return ""
	if dialogue and (choices is Array and choices.size()!=1 or candidates is Array and candidates.size()!=1):return "{}"
	if calls.size() != 1 or not calls[0] is Dictionary or calls[0].get("name") != NAME: return "{}"
	var call: Dictionary = calls[0]
	var params: Variant = call.get("arguments",call.get("input",call.get("args")))
	if params is String: params = VM.decode(params)
	if dialogue:
		if not params is Dictionary or params.size()!=2 or not params.get("speech") is String or not params.get("program") is String:return "{}"
		var speech:String=params.speech.strip_edges()
		var source:String=params.program.strip_edges()
		if speech=="" or speech.length()>1024 or speech.contains("<") or speech.contains(">") or not is_blocks(source):return "{}"
		if source.contains("<plan") or source.contains("</plan") or source.to_utf8_buffer().size()>VM.MAX_BYTES:return "{}"
		return speech+"\n<plan>"+source+"</plan>"
	if not params is Dictionary or params.size()!=1 or not params.get("program") is String: return "{}"
	return str(params.program)

## The autonomous channel never contains conversation. A single complete
## fenced answer is accepted here only, with no other words on either side.
static func spoken_reply(reply:Dictionary,text:String)->String:
	var combined:=unpack(reply,true)
	if combined.is_empty():return text
	if combined=="{}" or not text.strip_edges().is_empty():return ""
	return combined


static func decision(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > VM.MAX_BYTES: return {}
	var code := text.strip_edges()
	if code.begins_with("```"):
		var lines := code.split("\n")
		if lines.size()<3 or lines[0].strip_edges().to_lower() not in ["```","```hs","```hoofscript","```json"] or lines[-1].strip_edges()!="```": return {}
		code = "\n".join(lines.slice(1,lines.size()-1)).strip_edges()
	return VM.decode(code)


## Include the shared language once, then only the speaker-specific differences.
## Each ticket retains its full schema for validation.
static func catalogue(menus: Array, details: PackedStringArray) -> String:
	if menus.is_empty(): return ""
	var common: Dictionary = menus.front().duplicate()
	for other: Dictionary in menus.slice(1):
		for key in common.keys():
			if not other.has(key) or common[key]!=other[key]: common.erase(key)
	var lines := PackedStringArray()
	if not common.has("visit") and common.has("find_seats") and common.has("approach") and common.has("sit"):
		lines.append("Pairs: for s in find_seats(2,near=here) { approach(s) else next sit(s) else next done } ask")
	if common.has("inspect") and common.has("find") and common.has("face"):
		lines.append("face(find(pony,awake)) picks nearest. for x in find(seat,free) { r=inspect(x) if r.side==left { ... } }")
	if ["wait","delay","find_door","hold_open","approach","wait_for","release"].all(func(k:String)->bool:return common.has(k)):
		lines.append("wait(60) stays 60s. delay(3) pauses code. d=find_door() approach(d) hold_open(d) wait_for(crossed) release()")
	if common.has("follow") and common.has("find_place"):lines.append("To accompany someone, follow(to=place).")
	if common.has("lead") and common.has("find_place"):lines.append("To guide, lead(find_place(place)).")
	if common.has("leave"):lines.append("End company with leave() alone.")
	if common.has("find_exit") and common.has("approach") and common.has("wait"):
		lines.append("To go out with a waiting stop, e=find_exit() approach(e) wait()")
	if not common.is_empty():lines.append("Calls (? optional): "+menu(common))
	for i in details.size():
		var row: String = details[i]
		if menus.size()>1:
			var extra: Dictionary = menus[i].duplicate()
			for key in common: extra.erase(key)
			if not extra.is_empty(): row+=" Also "+menu(extra)
		if not row.is_empty(): lines.append(row)
	return "\n".join(lines)


## Explain how to express a class of task without giving a solution.
## These notes are never programs. Only the tools on this ticket
## may appear here. Maximum two short notes per single-speaker turn.
const HELP:=[
	["subject",r"\b(?:notice|saw|hear|heard|knocked|knocking|arrived|came in|walked in|left|visitor|interrupted)\b","find(event) newest first. inspect(e) has kind, state, source, area, age, expected, witnessed and visible. subject(e) needs fresh sight."],
	["find",r"\b(?:chair|seat|stool|only|taken|occupied|vacant|vacated|somepony|awake|one for sale)\b","find returns a list. only(xs) requires one. Filter before moving. Reuse the exact handle."],
	["find_surface",r"\b(?:sill|windowsill|counter|sideboard|fit|space|room for|shelf)\b","r=inspect(x) then r.usable tests fit, clearance and reach. Handle a failed search with else { ... done }."],
	["wait",r"\b(?:stand|beside|by the|wait|stay)\b","approach(x) just gets there. wait() holds position. leave() ends the program."],
	["delay",r"\b(?:seconds?|minutes?|asleep|awake|later|until)\b","delay(n) then test awake for a snapshot. wait_for(awake,n) resumes early on waking."],
	["find_exit",r"\b(?:exit|out of|outside|other side|leave)\b","An exit is a meeting point outside. Only a door has a handle."],
	["cook",r"\b(?:ingredients?|flour|pantry|cupboard)\b","Test can_cook or has_flour at execution with if ... { ... } else { ... }."],
]
static var _help_patterns:Dictionary={}


static func hint(words:String,menu:Dictionary)->String:
	if words.is_empty():return ""
	var phrase:=words.left(600).to_lower()
	var notes:=PackedStringArray()
	for note:Array in HELP:
		if not menu.has(note[0]):continue
		if not _help_patterns.has(note[1]):_help_patterns[note[1]]=RegEx.create_from_string(note[1])
		if _help_patterns[note[1]].search(phrase)!=null:notes.append(note[2])
		if notes.size()==2:break
	return "\n"+" ".join(notes) if not notes.is_empty() else ""


static func menu(schema: Dictionary) -> String:
	return " ".join(signatures(schema))


static func signatures(schema: Dictionary) -> PackedStringArray:
	var tools := PackedStringArray()
	for tool: String in schema:
		match tool:
			"follow":
				tools.append("follow(?side=left/right/behind/loose,?to=place)")
				continue
			"eat", "serve":
				if schema.has("cook") and schema[tool].get("recipe")==schema.cook.get("recipe"):
					tools.append(tool+"(recipe)")
					continue
			"set_out":
				tools.append("b=cook(recipe) set_out(b) for self-service")
				continue
			"pantry":
				tools.append("p=pantry() raw counts e.g. p.egg, p.flour, p.space")
				continue
			"subject":
				tools.append("find(event,?where=arrival/knock/departure/interruption/activity/unusual) subject(e)")
				continue
			"find":
				tools.append("find(seat/pony/person/door/player/food/drink/book/surface,?where=free/occupied/awake/for_sale/left/right,?within,?near)")
				continue
			"find_surface":
				tools.append("s=find_surface(table/counter/sill/sideboard/shelf,?fit=plate/book/cup or item=x,?near) else { ... }")
				continue
			"step":
				tools.append("step(direction,?metres)")
				continue
			"wait_for":
				tools.append("wait_for(event,?seconds=1..300,?target=x) e.g. wait_for(free,30,x) events="+"/".join(PackedStringArray(schema[tool].get("event",[]))))
				continue
			"find_seats":
				tools.append("find_seats(?party,?near=here/station/home/player/cafe/hayburger)")
				continue
		var args := PackedStringArray()
		for key: String in schema[tool]:
			var spec: Variant = schema[tool][key]
			if spec is Dictionary and spec.has("open"):
				spec=spec.open
				if spec.is_empty():continue
			var name := key.trim_prefix("?")
			var first: bool = args.is_empty() and preload("res://world/companions/syntax.gd").FIRST.get(tool)==name
			var value := ""
			if spec is Array:
				for item in spec: value+=("/" if not value.is_empty() else "")+str(item)
			elif spec is Dictionary and spec.get("series") is Array: value="["+"/".join(PackedStringArray(spec.series))+"] max "+str(spec.limit)
			elif spec is Dictionary and spec.get("notes") is Array: value="["+"/".join(PackedStringArray(spec.notes))+"]"
			elif spec is Vector2: value=str(spec.x)+".."+str(spec.y)
			elif spec=="handle": value="x"
			if name=="seconds": value="seconds"
			var prefix := "?" if key.begins_with("?") else ""
			if first or value.is_empty() or name==value: args.append(prefix+(value if first and not value.is_empty() else name))
			else: args.append(prefix+name+"="+value)
		tools.append(tool+"("+",".join(args)+")")
	return tools
