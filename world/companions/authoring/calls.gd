extends RefCounted
## One structured submission can be a single native-style function call
## or a complete program. Only closed JSON values enter the ordinary
## block compiler. A string is a symbol or an explicit reference, never
## executable source. This class neither calls a provider nor runs a tool.
const API:=preload("res://world/companions/authoring/operation_names.gd")
const C:=preload("res://world/companions/blocks/catalogue.gd")
const PARSER:=preload("res://world/companions/blocks/parser.gd")
const JSON_FIELD:=preload("res://world/companions/authoring/json_field.gd")
const SPELL:=preload("res://world/companions/blocks/source.gd")
const ENDINGS:=["done","ask","stop","break","next","quiet","decline","later"]
var error:=""
var position:=0
var _ops:={}
var _facts:=[]
var _functions:={}
var _work:=0


func _fail(why:String)->String:
	if error=="":error=why
	return ""


func _spend(depth:int)->bool:
	_work+=1
	if _work>512 or depth>16:_fail("expression_limit")
	return error==""


static func _name(raw:Variant)->bool:
	return raw is String and PARSER.name_ok(raw) and not "__" in raw


func _read(value:Variant,scope:Dictionary,depth:int)->String:
	if not _spend(depth):return ""
	if value is bool:return "true" if value else "false"
	if value is int or value is float:
		if not C.VM.number(value,-C.VM.EXPR.NUMBER_LIMIT,C.VM.EXPR.NUMBER_LIMIT):return _fail("bad_number")
		var text:=str(int(value)) if floorf(value)==value else JSON.stringify(value)
		if not text.is_valid_float() or text.to_float()!=value:return _fail("bad_number")
		return text
	if value is String:
		if value.begins_with("$"):
			var ref:PackedStringArray=value.substr(1).split(".")
			if ref.size()>2 or not _name(ref[0]) or ref[0] not in scope:return _fail("unbound_reference")
			if ref.size()==2 and (not _name(ref[1]) or ref[1] not in C.VM.EXPR.FIELDS and ref[1] not in C.VM.EXPR.SUPPLIES and ref[1]!="space"):return _fail("unknown_field")
			return value.substr(1)
		if not _name(value) or value in scope or value in C.CONTROLS or value in ["not","true","false","or","and","if","then","otherwise"]:return _fail("expected_literal")
		return value
	if value is Dictionary:
		if value.has("name"):return _call(value,scope,true,depth+1)
		if value.keys()==["ref"] and value.ref is String:return _read("$"+value.ref,scope,depth+1)
		if value.keys()==["fact"] and value.fact is String and value.fact in _facts:return "fact("+value.fact+")"
		if not C.VM.fields(value,["op","args"]) or not value.get("op") is String or not value.get("args") is Array:return _fail("invalid_value")
		var op:String=value.op
		if op in C.PRECEDENCE and value.args.size()==2:
			return "("+_read(value.args[0],scope,depth+1)+" "+op+" "+_read(value.args[1],scope,depth+1)+")"
		if op=="not" and value.args.size()==1:return "not ("+_read(value.args[0],scope,depth+1)+")"
		if op in C.TERMS and value.args.size()==C.TERMS[op]:
			var params:=PackedStringArray()
			for a:Variant in value.args:params.append(_read(a,scope,depth+1))
			return op+"("+",".join(params)+")"
		return _fail("unknown_operator")
	return _fail("invalid_value")


func _call(row:Dictionary,scope:Dictionary,nested:bool,depth:int)->String:
	if not _spend(depth):return ""
	if not C.VM.fields(row,["name","arguments"] if nested else ["name","arguments","as","on_failure"]):return _fail("unexpected_key")
	if not _name(row.get("name")):return _fail("bad_call")
	var name:String=row.name
	if name not in _functions and name not in _ops:name=SPELL.TASK_NAMES.get(name,API.canonical(name))
	if name not in _ops and name not in _functions:return _fail("unknown_block")
	var args:Variant=row.get("arguments",{})
	if args is String:
		var field:=JSON_FIELD.new()
		args=field.decode(args)
		if field.error!="":return _fail(field.error)
	if not args is Dictionary or args.size()>12:return _fail("invalid_arguments")
	var schema:Dictionary=_ops[name].slots if name in _ops else _functions[name]
	# In JSON $book is an explicit reference, never the book size
	# category. Make the handle slot explicit before lowering to text.
	if name=="surface" and args.has("fit") and not args.has("item") and schema.has("item"):
		var supplied:Variant=args.fit
		if supplied is String and supplied.begins_with("$") or supplied is Dictionary and supplied.keys()==["ref"]:
			args=args.duplicate()
			args["item"]=supplied
			args.erase("fit")
	var pieces:=PackedStringArray()
	for key:Variant in args:
		if name in _ops and key in C.KEYWORDS.get(name,[]) and _name(args[key]):
			pieces.append(key+"="+args[key])
			continue
		if not _name(key) or key not in schema:return _fail("unknown_slot")
		var val:Variant=args[key]
		# A reference never becomes an enum merely because a binding is
		# named after one. Keep the value type and fail any ambiguous alias.
		if name in _ops and schema[key].domain is Array:
			var ref:Variant=val.substr(1) if val is String and val.begins_with("$") else val.get("ref") if val is Dictionary else null
			if ref is String and ref in schema[key].domain:return _fail("literal_reference_collision")
		if name in _ops and schema[key].domain is Dictionary and schema[key].domain.has("series") and val is Array:
			var spec:Dictionary=schema[key].domain
			if val.is_empty() or val.size()>int(spec.limit):return _fail("invalid_series")
			for item:Variant in val:
				if not _name(item) or item not in spec.series or item in scope:return _fail("invalid_series")
			pieces.append(key+"=["+",".join(PackedStringArray(val))+"]")
		elif name=="play" and key=="notes" and val is Array:
			if val.is_empty() or val.size()>16 or not val.all(func(x:Variant)->bool:return _name(x)):return _fail("invalid_notes")
			pieces.append("notes=["+",".join(PackedStringArray(val))+"]")
		elif val is String and name in _ops and schema[key].domain is Array and val in schema[key].domain and _name(val):
			pieces.append(key+"="+val)
		elif name in _ops and schema[key].domain is Dictionary and schema[key].domain.has("open") and _name(val):pieces.append(key+"="+val)
		else:pieces.append(key+"="+_read(val,scope,depth+1))
	if error!="":return ""
	var line:=name+"("+",".join(pieces)+")"
	if row.has("on_failure"):
		if nested:return _fail("bad_fallback")
		line+=" else {"+_rows(row.on_failure,scope.duplicate(),depth+1)+"}"
	if row.has("as"):
		if nested or not _name(row["as"]) or scope.has(row["as"]):return _fail("bad_binding")
		line=row["as"]+"="+line
		scope[row["as"]]=true
	return line


func _rows(rows:Variant,scope:Dictionary,depth:int)->String:
	if not _spend(depth):return ""
	if not rows is Array or rows.is_empty() or rows.size()>C.VM.MAX_WITH_VALUES:return _fail("bad_steps")
	var lines:=PackedStringArray()
	for row:Variant in rows:
		position+=1
		if error!="":return ""
		if not row is Dictionary or row.is_empty():return _fail("expected_call")
		if row.has("name"):
			lines.append(_call(row,scope,false,depth+1))
		elif row.has("try") and row.has("on_failure") and C.VM.fields(row,["try","on_failure"]):
			var block:=_rows(row["try"],scope.duplicate(),depth+1)
			var fail:=_rows(row.on_failure,scope.duplicate(),depth+1)
			lines.append("try {"+block+"} else {"+fail+"}")
		elif row.has("if") and C.VM.fields(row,["if","then","else"]):
			var test:=_read(row["if"],scope,depth+1)
			var yes:=_rows(row.get("then"),scope.duplicate(),depth+1)
			var line:="if "+test+" {"+yes+"}"
			if row.has("else"):line+=" else {"+_rows(row["else"],scope.duplicate(),depth+1)+"}"
			lines.append(line)
		elif row.has("for") and C.VM.fields(row,["for","in","do"]):
			var key:Variant=row["for"]
			if not _name(key) or key in scope:return _fail("bad_loop_variable")
			var seq:Variant=row.get("in")
			var src:=""
			if seq is Array:
				if seq.size()>C.LIMIT or seq.is_empty() or not seq.all(func(x:Variant)->bool:return _name(x)):return _fail("bad_list")
				src="["+",".join(PackedStringArray(seq))+"]"
			else:src=_read(seq,scope,depth+1)
			var inner:=scope.duplicate()
			inner[key]=true
			lines.append("each "+key+" in "+src+" {"+_rows(row.get("do"),inner,depth+1)+"}")
		elif row.has("repeat") and C.VM.fields(row,["repeat","do"]):
			var times:=_read(row.repeat,scope,depth+1)
			lines.append("repeat "+times+" {"+_rows(row.get("do"),scope.duplicate(),depth+1)+"}")
		elif row.has("set") and C.VM.fields(row,["set","value"]):
			if not _name(row.set):return _fail("bad_binding")
			lines.append(row.set+"="+_read(row.get("value"),scope,depth+1))
			scope[row.set]=true
		elif row.keys()==["end"] and row.end in ENDINGS:lines.append(row.end)
		elif row.keys()==["return"]:lines.append("return "+_read(row["return"],scope,depth+1))
		else:return _fail("unknown_statement")
	return ";".join(lines)


func _definition(row:Dictionary)->String:
	if not C.VM.fields(row,["name","parameters","returns","steps"]):return _fail("definition_keys")
	if not _name(row.get("name")) or not row.get("parameters") is Dictionary or row.parameters.size()>5:return _fail("bad_definition")
	var name:String=row.name
	if name in _functions or name in C.ACTIONS or name in C.TERMS or name in C.CONTROLS or name in SPELL.TASK_NAMES or name in API.LONG.values():return _fail("reserved_name")
	var fields:=PackedStringArray()
	for arg:Variant in row.parameters:
		if not _name(arg) or not C.signature_type(row.parameters[arg]):return _fail("bad_parameter")
		fields.append(arg+":"+C.type_label(row.parameters[arg]))
	var text:="def "+name+"("+",".join(fields)+")"
	if row.has("returns"):
		if not C.signature_type(row.returns):return _fail("return_type")
		text+=" -> "+C.type_label(row.returns)
	_functions[name]=row.parameters.duplicate()
	return text+" {"+_rows(row.get("steps"),row.parameters.duplicate(),0)+"}"


func translate(value:Variant,menu:Dictionary,facts:Array,available:Dictionary={})->String:
	if not _ops.is_empty() or error!="":return _fail("reused")
	if value is String:
		var field:=JSON_FIELD.new()
		value=field.decode(value)
		if field.error!="":return _fail(field.error)
	if value is Array:value={"steps":value}
	if value is Dictionary and value.has("name"):value={"steps":[value]}
	if not value is Dictionary or not C.VM.fields(value,["once","quietly","definitions","steps"]):return _fail("invalid_program")
	_ops=C.list(menu)
	_facts=facts
	for name:String in available:
		if available[name] is Dictionary and available[name].get("params") is Dictionary:_functions[name]=available[name].params
	var lines:=PackedStringArray()
	if value.has("once"):
		if not value.once is String or value.once not in C.VM.WINDOWS or not value.get("quietly",false) is bool:return _fail("bad_window")
		lines.append("once "+value.once+(" quietly" if value.get("quietly",false) else ""))
	elif value.has("quietly"):return _fail("no_window")
	if value.has("definitions"):
		if not value.definitions is Array or value.definitions.size()>6:return _fail("bad_definitions")
		for row:Variant in value.definitions:
			if not row is Dictionary:return _fail("bad_definition")
			lines.append(_definition(row))
			if error!="":return ""
	lines.append(_rows(value.get("steps"),{},0))
	if error!="":return ""
	var body:="HB "+";".join(lines)
	if body.to_utf8_buffer().size()>C.VM.MAX_BYTES:return _fail("source_limit")
	return body
