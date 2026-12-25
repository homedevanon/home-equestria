extends RefCounted
## Select grammar and envelope on the trusted side of a live ticket.
## Nothing in a response can switch mode. This adapter can construct a
## validated program field. It never invokes an action or a model.
const VM:=preload("res://world/companions/program.gd")
const SAFE_JSON:=preload("res://world/companions/authoring/json_field.gd")
const API:=preload("res://world/companions/authoring/operation_names.gd")
const PY:=preload("res://world/companions/authoring/python_form.gd")
const FUNCTIONS:=preload("res://world/companions/authoring/calls.gd")
const PROTOCOL:=preload("res://world/companions/protocol.gd")
const FORMATS:=["legacy","readable","compact","python","calls"]
const WIRES:=["tag","divider","object","schema","native","tools"]
const MARK:="@program"
const TOOL:="perform_routine"
const NAME:={"legacy":"HoofScript v1","readable":"Readable Blocks","compact":"Compact Blocks","python":"Restricted Python notation","calls":"JSON function calls"}
const STR:={"type":"string"}
const TITLE:="Return one spoken reply and optionally one complete program. No additional turns."
var error:=""
var raw:=""
var converted:=""
var notes:=PackedStringArray()
var _line:=0


static func supported(form:String,wire:String)->bool:
	return form in FORMATS and wire in WIRES and not (form=="calls" and wire=="schema") and (wire!="tools" or form=="calls")


static func settings(args:PackedStringArray)->Dictionary:
	var variant:=""
	var mode:="tag"
	for word:String in args:
		if word.begins_with("--hoofscript-form="):variant=word.get_slice("=",1)
		if word.begins_with("--hoofscript-wire="):mode=word.get_slice("=",1)
	if not supported(variant,mode):return {}
	return {"form":variant,"wire":mode,"guide":"--hoofscript-guide" in args,"compact_names":"--hoofscript-short-names" in args}


## A schema can constrain fields and JSON types, never validate a
## reference, an object owner, a stock balance or an offered favour.
static func schema(form:String,strict:=false)->Dictionary:
	var program:Dictionary=STR.duplicate()
	if form=="calls":
		program={"type":"object","properties":{"steps":{"type":"array","items":{"type":"object"}},"once":STR,"quietly":{"type":"boolean"},"definitions":{"type":"array","items":{"type":"object"}}},"required":["steps"]}
	var out:={"type":"object","properties":{"speech":STR,"program":program},"required":["speech","program"]}
	if strict:out.additionalProperties=false
	return out


## Where native calls are supported, expose context-selected atomic
## functions beside one complete program tool. Handles and pending work
## require a program. No provider can invent a local callback.
static func declarations(menu:Dictionary,keys:Array,compact_names:=false)->Dictionary:
	var ops:=preload("res://world/companions/blocks/catalogue.gd").list(menu)
	var methods:={}
	for name:String in keys:
		if name not in ops or name in methods:continue
		var spec:Dictionary=ops[name]
		var properties:={"speech":{"type":"string","description":"What to say aloud."}}
		var required:=["speech"]
		var valid:=true
		for key:String in spec.slots:
			var slot:Dictionary=spec.slots[key]
			var domain:Variant=slot.domain
			var rule:={}
			if domain is Vector2:
				rule={"type":"integer" if slot.type=="whole" else "number","minimum":domain.x,"maximum":domain.y}
			elif domain is Dictionary and domain.has("series") and domain.series is Array and domain.series.size()<=24:
				rule={"type":"array","items":{"type":"string","enum":domain.series},"minItems":1,"maxItems":int(domain.limit)}
			elif domain is Array and not domain.is_empty() and domain.size()<=24:
				if domain.all(func(x:Variant)->bool:return x is String):rule={"type":"string","enum":domain}
				elif domain.all(func(x:Variant)->bool:return x is int):rule={"type":"integer","enum":domain}
			if rule.is_empty():
				if slot.required:valid=false;break
				continue
			properties[key]=rule
			if slot.required:required.append(key)
		if not valid:continue
		var method:=API.display(name,"calls",compact_names)
		methods[method]={"name":method,"description":spec.effects+". Requires "+spec.preconditions+".","parameters":{"type":"object","properties":properties,"required":required,"additionalProperties":false}}
	return methods


static func _direct(name:String,args:Dictionary,config:Dictionary)->String:
	var methods:Dictionary=config.get("methods",{})
	if name not in methods:return ""
	var def:Dictionary=methods[name].parameters
	if not args.get("speech") is String or not VM.fields(args,def.properties.keys()):return ""
	for field:String in def.required:
		if not args.has(field):return ""
	for key:String in args:
		var val:Variant=args[key]
		var contract:Dictionary=def.properties[key]
		if contract.type=="string":
			if not val is String:return ""
		elif contract.type=="array":
			if not val is Array or val.size()<contract.minItems or val.size()>contract.maxItems:return ""
			for item:Variant in val:
				if not item is String or item not in contract.items.enum:return ""
		elif not VM.number(val,contract.get("minimum",-VM.EXPR.NUMBER_LIMIT),contract.get("maximum",VM.EXPR.NUMBER_LIMIT)):return ""
		elif contract.type=="integer" and floorf(val)!=val:return ""
		if contract.has("enum") and val not in contract.enum:
			if contract.type!="integer" or int(val) not in contract.enum:return ""
	var fields:=args.duplicate(true)
	fields.erase("speech")
	return JSON.stringify({"speech":args.speech,"program":{"name":name,"arguments":fields}})


static func configure(body:Dictionary,provider:String,config:Dictionary)->bool:
	var form:String=config.get("form","")
	var wire:String=config.get("wire","")
	if not supported(form,wire):return false
	if wire in ["divider","tag","object"]:return true
	if body.has("tools") or body.has("response_format"):return false
	if wire=="schema":
		# Opt-in only for the local OpenAI-style request builder. No
		# automatic retries or fallback to an unconstrained request.
		if provider in ["anthropic","gemini"]:return false
		body.response_format={"type":"json_schema","json_schema":{"name":"pony_reply","strict":true,"schema":schema(form,true)}}
		return true
	var spec:={"name":TOOL,"description":TITLE,"parameters":schema(form)}
	var methods:=[spec]
	if wire=="tools":methods.append_array(config.get("methods",{}).values())
	if provider=="anthropic":
		body.tools=methods.map(func(fn:Dictionary)->Dictionary:return {"name":fn.name,"description":fn.description,"input_schema":fn.parameters})
	elif provider=="gemini":body.tools=[{"functionDeclarations":methods}]
	else:
		body.tools=methods.map(func(fn:Dictionary)->Dictionary:return {"type":"function","function":fn})
		body.parallel_tool_calls=false
	return true


static func _speech_only(text:String)->String:
	# In native mode assistant text remains solely speech, even if it
	# contains a lookalike JSON record. Only actual function data counts.
	return JSON.stringify({"speech":text,"program":""}) if not text.strip_edges().is_empty() else ""


## Called once by the client on the response belonging to its request.
## A hallucinated tool call in the content string is not a tool call.
static func from_provider(reply:Dictionary,text:String,config:Dictionary)->String:
	var wire:String=config.get("wire","")
	if not supported(config.get("form",""),wire):return ""
	var nodes:=[]
	var shapes:=0
	if reply.has("choices"):
		shapes+=1
		var choices:Variant=reply.choices
		if not choices is Array or choices.size()!=1 or not choices[0] is Dictionary:return ""
		if choices[0].get("finish_reason","stop") not in ["stop","tool_calls","end_turn"]:return ""
		var msg:Variant=choices[0].get("message")
		if not msg is Dictionary or msg.has("function_call"):return ""
		if msg.get("role","assistant")!="assistant" or msg.get("refusal")!=null:return ""
		var calls:Variant=msg.get("tool_calls",[])
		if not calls is Array:return ""
		for obj:Variant in calls:
			if not obj is Dictionary or obj.get("type","function")!="function":return ""
			nodes.append(obj.get("function"))
	if reply.has("content"):
		shapes+=1
		if not reply.content is Array or reply.get("role","assistant")!="assistant" or reply.get("stop_reason","end_turn") not in ["end_turn","tool_use","stop_sequence"]:return ""
		for piece:Variant in reply.content:
			if not piece is Dictionary:return ""
			if piece.get("type")=="tool_use":nodes.append(piece)
	if reply.has("candidates"):
		shapes+=1
		if not reply.candidates is Array or reply.candidates.size()!=1 or not reply.candidates[0] is Dictionary:return ""
		if str(reply.candidates[0].get("finishReason","STOP")).to_lower()!="stop":return ""
		var message:Variant=reply.candidates[0].get("content")
		if not message is Dictionary or message.get("role","model")!="model" or not message.get("parts") is Array:return ""
		for part:Variant in message.parts:
			if not part is Dictionary:return ""
			if part.has("functionCall"):
				if part.get("thought",false):return ""
				nodes.append(part.functionCall)
	if shapes!=1:return ""
	if wire not in ["native","tools"]:return text if nodes.is_empty() else ""
	if nodes.is_empty():return _speech_only(text)
	if not text.strip_edges().is_empty() or nodes.size()!=1:return ""
	var call:Variant=nodes[0]
	if not call is Dictionary or not call.get("name") is String:return ""
	var args:Variant=null
	var count:=0
	for field:String in ["arguments","input","args"]:
		if call.has(field):
			count+=1
			args=call[field]
	if count!=1:return ""
	if args is String:
		var decode:=SAFE_JSON.new()
		args=decode.decode(args)
		if decode.error!="":return ""
	if not args is Dictionary:return ""
	if call.name!=TOOL:return _direct(call.name,args,config) if wire=="tools" else ""
	if not VM.fields(args,["speech","program"]) or not args.has("program"):return ""
	return JSON.stringify(args)


func _reject(reason:String)->Dictionary:
	error=reason
	return {"speech":"","body":""}


static func _clean_speech(text:String)->bool:
	if text.length()>1024 or text.is_empty():return false
	var test:=text.to_lower()
	for marker:String in [MARK,"<plan","</plan","[hs]","[/hs]"]:
		if marker in test:return false
	return true


func separate(text:String,complete:bool,wire:String,channel:RefCounted)->Dictionary:
	if text.length()>24576:return _reject("message_limit")
	if wire=="tag":return channel.frame(text,complete)
	var line:=text.strip_edges()
	if not complete:return _reject("incomplete")
	if wire=="divider":
		line=line.replace("\r\n","\n").replace("\r","\n")
		var pieces:=line.split("\n"+MARK+"\n",true)
		if pieces.size()==1 and MARK not in line:
			return {"speech":line,"body":""} if _clean_speech(line) else _reject("untrusted_text")
		if pieces.size()!=2 or line.count(MARK)!=1 or pieces[1].strip_edges().is_empty():return _reject("ambiguous_divider")
		var words:=pieces[0].strip_edges()
		if not _clean_speech(words):return _reject("untrusted_text")
		return {"speech":words,"body":pieces[1].strip_edges()}
	if wire not in ["object","schema","native","tools"]:return _reject("unknown_wire")
	# Only a complete response on a ticket expecting a JSON object can
	# have an outer Markdown fence. Never search other text for objects.
	var fence:=char(96).repeat(3)
	if wire=="object" and line.begins_with(fence):
		var lines:=line.replace("\r\n","\n").replace("\r","\n").split("\n",true)
		if lines.size()<3 or line.count(fence)!=2 or lines[-1].strip_edges()!=fence:return _reject("ambiguous_fence")
		var language:=lines[0].substr(3).strip_edges().to_lower()
		if language not in ["","json"]:return _reject("unknown_fence")
		line="\n".join(lines.slice(1,lines.size()-1)).strip_edges()
		if not line.begins_with("{") or not line.ends_with("}"):return _reject("invalid_record")
		channel.report.envelope=text
		channel.report.repairs.append("whole JSON response fence")
		notes.append("whole JSON response fence")
	var field:=SAFE_JSON.new()
	var record:Variant=field.decode(line)
	if field.error!="":return _reject(field.error)
	if not record is Dictionary or not VM.fields(record,["speech","program"]) or not record.get("speech") is String:return _reject("invalid_record")
	if wire in ["native","schema","tools"] and not record.has("program"):return _reject("missing_field")
	var speech:String=record.speech.strip_edges()
	if not _clean_speech(speech):return _reject("untrusted_text")
	var program:Variant=record.get("program","")
	if wire=="schema" and not program is String:return _reject("invalid_program")
	if program==null:
		program=""
	if program is Dictionary:
		if program.keys()==["steps"] and program.steps is Array and program.steps.is_empty():program=""
		else:program=JSON.stringify(program)
	elif program is Array:program=JSON.stringify(program) if not program.is_empty() else ""
	if not program is String:return _reject("invalid_program")
	return {"speech":speech,"body":program.strip_edges()}


func _compile(field:String,ticket:Dictionary,service:Node,form:String)->String:
	raw=field
	if field.to_utf8_buffer().size()>VM.MAX_BYTES:
		error="source_limit"
		return ""
	var low:=field.to_lower()
	for reserved:String in ["<plan","</plan","[hs]","[/hs]",MARK]:
		if reserved in low:
			error="nested_field"
			return ""
	# A library record occupies the same isolated field in each notation.
	# The channel validates its entire contents against the named edit.
	if ticket.has("edit"):return field
	if form=="calls":
		var library:Dictionary=service.library.visible_skills(ticket.id,ticket.tools)
		if not ticket.has("booking"):library.merge(service.library.blocks.current(ticket.id))
		var source:=FUNCTIONS.new()
		var text:=source.translate(field,ticket.tools,[] if ticket.has("booking") else service.predicates,library)
		if source.error!="":error=source.error
		return text
	if form=="python":
		var compiler:=PY.new()
		var text:=compiler.translate(field)
		if compiler.error!="":
			error=compiler.error
			_line=compiler.line_number
		notes.append_array(compiler.translations)
		return text
	if form=="legacy":
		if low.begins_with("hs ") or low.begins_with("hs\n"):return field
		return "HS "+field
	if form in ["readable","compact"]:
		if PROTOCOL.is_blocks(field):return field
		return ("HB " if form=="compact" else "BLOCKS ")+field
	error="unknown_form"
	return ""


## All surfaces arrive here while the caller still owns the original
## live ticket. The normal channel performs the only validation pass.
func read(text:String,complete:bool,t:Dictionary,service:Node,channel:RefCounted)->Dictionary:
	var config:Dictionary=t.get("interface",{})
	if not supported(config.get("form",""),config.get("wire","")):return _reject("unknown_form")
	var answer:=separate(text,complete,config.wire,channel)
	if not (t.has("edit") and config.form=="legacy") and config.form!="calls" and answer.body.begins_with("{") and config.wire in ["object","schema","native","tools"] and not answer.body.is_empty():
		answer=_reject("wrong_form")
	channel.report.form=config.form
	channel.report.transport=config.wire
	var field:String=answer.get("body","")
	if field!="":
		converted=_compile(field,t,service,config.form)
		if converted!="":answer.body=converted
		else:answer.body=""
	if error!="":
		channel.report.original=field.left(VM.MAX_BYTES)
		channel.report.stage="transport" if field=="" else "translate"
		channel.report.reason=error
		if _line>0:channel.report.where={"line":_line}
	return answer


func finish(report:Dictionary)->void:
	if raw!="":
		report.original=raw
		report.translated=converted
		report.conversions=notes
