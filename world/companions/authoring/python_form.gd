extends RefCounted
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
## This front end only translates indentation and familiar spellings
## into the checked block grammar. No host language or dynamic dispatch.
const VM:=preload("res://world/companions/program.gd")
const MAX_LINES:=128
const BANNED:=["import","from","global","nonlocal","eval","exec","class","lambda","async","await","yield","while","del","assert","raise","finally","match","case","pass","print","compile","getattr","setattr","globals","locals","breakpoint","input","exit_process"]
const API:=preload("res://world/companions/authoring/operation_names.gd")
const ALIASES:={"len":"count","sum":"total","reversed":"reversed_list","any":"any_true","approach":"go","offer_portion":"offer"}
var error:=""
var line_number:=0
var translations:=PackedStringArray()
var _input:=[]
var _cursor:=0
var _functions:={}
var _locals:={}
var _assignments:={}
const NORMAL:=preload("res://world/companions/blocks/source.gd")
var _units:=0
var _unused:=0


func _reject(reason:String)->String:
	if error=="":error=reason
	return ""


func _record(label:String)->void:
	if label not in translations:translations.append(label)


static func _letter(c:String)->bool:
	return c=="_" or c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"


## A Python string and a local can share a spelling. Reserve names in
## the generated source, so an enum can never mean a target, or a
## reference become a literal action. Keyword slots are not variables.
func _bindings(text:String)->void:
	var declaration:=RegEx.create_from_string(r"^(?:for\s+([A-Za-z_]\w*)\s+in\s|([A-Za-z_]\w*)\s*=(?!=))")
	var taken:={}
	var identifier:=RegEx.create_from_string(r"[A-Za-z_]\w*")
	for m:RegExMatch in identifier.search_all(text):taken[NORMAL.snake(m.get_string())]=true
	var serial:=0
	for row:Dictionary in _input:
		var bound:=declaration.search(row.text)
		if bound==null:continue
		var name:=bound.get_string(1) if bound.get_string(1)!="" else bound.get_string(2)
		var key:=NORMAL.snake(name)
		if key in BANNED or "__" in key or key.length()>40 or key in ["true","false","none","null","and","not","or","if","end","as","else","for","in","def","with","try","except"]: _reject("bad_binding");return
		if bound.get_string(2)!="":_assignments[key]=int(_assignments.get(key,0))+1
		if key in _locals:continue
		var unique:="local"+str(serial)
		while unique in taken:
			serial+=1
			unique="local"+str(serial)
		taken[unique]=true
		_locals[key]=unique
		_record("isolate local "+name+" as "+unique)


func _simple(line:String)->String:
	if line.is_empty():return _reject("empty_statement")
	if line in ["done()","stop()","ask()","break","continue","return"]:
		if line=="continue":return "next"
		if line=="return":return "done"
		return line.trim_suffix("()")
	if line.begins_with("except ") or line.begins_with("with "):return _reject("unsupported_clause")
	var out:=""
	var i:=0
	var previous:=""
	while i<line.length() and error=="":
		var c:=line[i]
		i+=1
		if c in " \t":
			if not out.ends_with(" "):out+=" "
			continue
		_units+=1
		if _units>1024:return _reject("token_limit")
		if c in ["'",'"']:
			var end:=line.find(c,i)
			if end<i or end-i>40:return _reject("enum_literal")
			var value:=line.substr(i,end-i)
			if "__" in value:return _reject("enum_literal")
			var address:=CIVIC.exact(value)
			if not address.is_empty() and address!=value and RegEx.create_from_string(r"(?:^|[^\w.])(?:go|lead|fly_to|place|find_place|walk_to)\(\s*(?:place\s*=\s*)?$").search(out)!=null:
				value=address
				_record("registered address spelling")
			if ":" in value:
				var search:=RegEx.create_from_string(r"(?:^|[^\w.])(?:one|all)\(\s*(?:kind\s*=\s*)?$")
				if search.search(out)==null:return _reject("enum_literal")
				for piece:String in value.split(":"):
					if not VM.identifier(piece.to_lower()):return _reject("enum_literal")
				value=value.replace(":","__")
				_record("explicit search filters")
			if not VM.identifier(value.to_lower().replace(" ","_")):return _reject("enum_literal")
			out+=c+value+c
			i=end+1
			previous="quoted"
			continue
		if _letter(c):
			var begin:=i-1
			while i<line.length() and (_letter(line[i]) or line[i] in "0123456789"):i+=1
			var word:=line.substr(begin,i-begin)
			var key:=word.to_lower()
			if key in BANNED or "__" in word or word.length()>40:return _reject("unsupported_name")
			var after:=i
			while after<line.length() and line[after] in " \t":after+=1
			var call:=after<line.length() and line[after]=="("
			if previous=="." and call and key not in ["lower","get","index","count","copy","append","extend","clear","reverse","pop","remove","sort"]:return _reject("attribute_call")
			if previous=="." and not call and key.begins_with("is_") and VM.EXPR.FIELDS.get(key.trim_prefix("is_"))=="bool":
				key=key.trim_prefix("is_")
				word=key
				_record("boolean field prefix")
			if previous=="." and not call and key not in VM.EXPR.FIELDS and key not in VM.EXPR.SUPPLIES and key!="space":return _reject("unknown_field")
			if key=="is" and previous!=".":
				var null_test:=line.substr(after)
				var match_null:=RegEx.create_from_string(r"^(not\s+)?(None|True|False)\b").search(null_test)
				if match_null==null:return _reject("identity_test")
				var literal:=match_null.get_string(2)
				# No object identity guesses. Boolean equality still checks
				# type and propagates unknown at the expression owner.
				out+=("!= " if match_null.get_string(1)!="" else "== ")+("null" if literal=="None" else literal.to_lower())
				_record("literal identity test")
				i=after+match_null.get_end()
				previous=literal.to_lower()
				continue
			var label:=previous in ["(",","] and after<line.length() and line[after]=="=" and line.substr(after,2)!="=="
			var binding:=NORMAL.snake(word)
			if binding in _locals and previous!="." and not label:
				if call:return _reject("variable_called")
				if line.begins_with("def "):return _reject("parameter_shadows_local")
				word=_locals[binding]
			elif call and (ALIASES.has(key) or key in API.LONG.values()) and not _functions.has(key):
				word=ALIASES.get(key,API.canonical(key))
				_record("function spelling")
			out+=word
			previous=key
			continue
		if c not in "0123456789,=()+-*/%.<>![]:":return _reject("unsupported_character")
		if c=="(" and previous in ["]",")","quoted"]:return _reject("computed_call")
		if c=="." and previous=="quoted":return _reject("attribute_literal")
		if i<line.length() and c+line[i] in ["**","<<",">>",":="]:return _reject("unsupported_operator")
		out+=c
		previous=c
	var adjust:=RegEx.create_from_string(r"^([A-Za-z_]\w*)\s*([+-])=\s*(.+)$").search(out)
	if adjust!=null:
		out=adjust.get_string(1)+" = "+adjust.get_string(1)+" "+adjust.get_string(2)+" ("+adjust.get_string(3)+")"
		_record("numeric update")
	var assignment:=RegEx.create_from_string(r"^([a-zA-Z_]\w*)\s*=(?!=)").search(line)
	if assignment!=null and (_assignments.get(NORMAL.snake(assignment.get_string(1)),0)>1 or line.substr(assignment.get_end()).strip_edges()=="None"):
		_record("typed local assignment")
		return "local "+out.strip_edges()
	return out.strip_edges()


# A top-level conditional assignment lowers to a checked branch. Never
# read an object, spend a resource, or evaluate an error on the other arm.
func _statement(text:String)->String:
	if " if " not in text or " else " not in text:return _simple(text)
	var assignment:=RegEx.create_from_string(r"^([A-Za-z_]\w*)\s*=(?!=)").search(text)
	if assignment==null:return _simple(text)
	var level:=0
	var quote:=""
	var first:=-1
	var second:=-1
	for i in range(assignment.get_end(),text.length()):
		var ch:=text[i]
		if quote!="":
			if ch==quote:quote=""
		elif ch==char(39) or ch==char(34):quote=ch
		elif ch in "([":level+=1
		elif ch in ")]":level-=1
		elif level==0 and ch==" ":
			if text.substr(i,4)==" if ":
				if first>=0:return _reject("conditional_expression")
				first=i
			elif text.substr(i,6)==" else ":
				if second>=0:return _reject("conditional_expression")
				second=i
	if first<0 or second<first:return _simple(text)
	var lhs:=assignment.get_string(1)+" = "
	var test:=_simple(text.substr(first+4,second-first-4).strip_edges())
	var yes:=_simple(lhs+text.substr(assignment.get_end(),first-assignment.get_end()).strip_edges()).trim_prefix("local ")
	var no:=_simple(lhs+text.substr(second+6).strip_edges()).trim_prefix("local ")
	_record("conditional assignment")
	return "if "+test+" {local "+yes+"} else {local "+no+"}"


func _lines(text:String)->void:
	var parens:=[]
	var part:=""
	var indent:=0
	var started:=0
	var row:=0
	var indentation:=""
	for raw:String in text.split("\n"):
		row+=1
		line_number=row
		if row>MAX_LINES:_reject("line_limit");return
		var line:=raw.strip_edges(true,false)
		if line.is_empty() or line.begins_with("#"):continue
		var offset:=raw.length()-line.length()
		if part=="":
			if offset>0:
				var spaces:=raw.left(offset)
				if (" " in spaces and "\t" in spaces) or (indentation!="" and spaces[0]!=indentation) or spaces[0] not in [" ","\t"]:
					_reject("mixed_indent");return
				indentation=spaces[0]
			indent=offset
			started=row
		var quote:=""
		var start:=0
		var i:=0
		while i<line.length():
			var c:=line[i]
			i+=1
			if c=="\\":_reject("escape_or_continuation");return
			if quote!="":
				if c==quote:quote=""
				continue
			if c in ['"',"'"]:quote=c
			elif c=="#":line=line.left(i-1);break
			elif c in ["(","["]:
				parens.append(c)
				if parens.size()>12:_reject("delimiter_limit");return
			elif c in [")","]"]:
				if parens.is_empty() or parens.pop_back()!=("[" if c=="]" else "("):_reject("unbalanced");return
			elif c==";":
				if not parens.is_empty() or part!="":_reject("ambiguous_separator");return
				var statement:=line.substr(start,i-start-1).strip_edges()
				if statement.is_empty() or statement.ends_with(":"):_reject("ambiguous_separator");return
				_input.append({"line":started,"offset":indent,"text":statement,"header":false})
				if _input.size()>MAX_LINES:_reject("line_limit");return
				start=i
				_record("separate statements on one line")
			elif c in ["{","}","@"] or c==char(96):_reject("unsupported_character");return
		if quote!="":_reject("enum_literal");return
		if start!=0:
			line=line.substr(start).strip_edges()
			if line=="":continue
			if line.ends_with(":"):_reject("ambiguous_separator");return
		if _input.size()>=MAX_LINES:_reject("line_limit");return
		part+=(" " if part!="" else "")+line.strip_edges()
		if not parens.is_empty():continue
		var header:=part.ends_with(":")
		_input.append({"line":started,"offset":indent,"text":part.trim_suffix(":").strip_edges() if header else part,"header":header})
		part=""
	if part!="" or not parens.is_empty():_reject("unclosed")


## Text kept in a variable that nothing reads has no effect in Python.
## It is never spoken, and it is no reason to refuse the rest.
func _idle(text:String)->bool:
	if text=="pass":return true
	var kept:=RegEx.create_from_string("^([A-Za-z_]\\w*)\\s*=\\s*(?:\"[^\"]*\"|'[^']*')$").search(text)
	if kept==null or VM.identifier(NORMAL.snake(text.substr(text.find("=")+1).strip_edges().trim_prefix("\"").trim_prefix("'").trim_suffix("\"").trim_suffix("'").replace(" ","_"))):return false
	var name:=kept.get_string(1)
	var quoted:=RegEx.create_from_string("\"[^\"]*\"|'[^']*'")
	var word:=RegEx.create_from_string("\\b"+name+"\\b")
	var writes:=RegEx.create_from_string("^"+name+"\\s*=(?!=)")
	return _input.all(func(row:Dictionary)->bool:
		var bare:=quoted.sub(row.text,"''",true)
		return word.search_all(bare).size()<=(1 if writes.search(bare)!=null else 0))


func _children(parent:int,depth:int)->String:
	if _cursor>=_input.size() or int(_input[_cursor].offset)<=parent:return _reject("expected_indentation")
	return _block(int(_input[_cursor].offset),depth+1)


func _if(test:String,offset:int,depth:int)->String:
	if depth>VM.MAX_DEPTH:return _reject("nesting_limit")
	var condition:=_simple(test)
	var yes:=_children(offset,depth)
	if error!="":return ""
	var out:="if "+condition+" {"+yes+"}"
	if _cursor<_input.size() and int(_input[_cursor].offset)==offset:
		var other:Dictionary=_input[_cursor]
		if other.header and (other.text=="else" or other.text.begins_with("elif ")):
			_cursor+=1
			line_number=other.line
			var no:=_children(offset,depth) if other.text=="else" else _if(other.text.substr(5),offset,depth+1)
			out+=" else {"+no+"}"
	return out


func _block(offset:int,depth:int)->String:
	if depth>VM.MAX_DEPTH:return _reject("nesting_limit")
	var idle:=false
	var cmds:=PackedStringArray()
	while _cursor<_input.size() and error=="":
		var row:Dictionary=_input[_cursor]
		line_number=row.line
		if row.offset<offset:break
		if row.offset!=offset:return _reject("inconsistent_indent")
		var text:String=row.text
		_cursor+=1
		if not row.header and _idle(text):
			_record("statement without an effect")
			idle=true
		elif not row.header:
			cmds.append(_statement(text))
		elif text.begins_with("if "):
			cmds.append(_if(text.substr(3),offset,depth))
		elif text.begins_with("for "):
			var parts:=RegEx.create_from_string(r"^for\s+([a-zA-Z_]\w*)\s+in\s+(.+)$").search(text)
			if parts==null:return _reject("bad_loop")
			var local:=parts.get_string(1)
			if "__" in local or local.to_lower() in BANNED:return _reject("unsupported_name")
			local=_locals.get(NORMAL.snake(local),local)
			var source:=_simple(parts.get_string(2))
			var head:="each "+local+" in "+source
			if source.begins_with("range(") and source.ends_with(")"):
				head="indices "+local+" in "+source.substr(6,source.length()-7)
			cmds.append(head+" {"+_children(offset,depth)+"}")
		elif text.begins_with("def "):
			if depth!=0:return _reject("nested_definition")
			var decl:=RegEx.create_from_string(r"^def\s+([A-Za-z_]\w*)\s*\(").search(text)
			if decl==null:return _reject("bad_definition")
			var name:=decl.get_string(1).to_lower()
			if name in ALIASES or name in API.LONG.values() or name in _functions:return _reject("duplicate_or_reserved")
			if NORMAL.snake(name) in _locals:return _reject("function_shadows_local")
			_functions[name]=true
			# Function parameters are lexical. An unrelated top-level
			# binding with the same spelling cannot capture the body.
			var outer:=_locals
			_locals=_locals.duplicate()
			var names:=RegEx.create_from_string(r"(?:\(|,)\s*([a-zA-Z_]\w*)\s*(?=[:,)])")
			for arg:RegExMatch in names.search_all(text):
				var key:=NORMAL.snake(arg.get_string(1))
				if _locals.erase(key):_record("lexical function parameter")
			var bare:=_locals
			_locals={}
			var signature:=_simple(text)
			_locals=bare
			var implementation:=_children(offset,depth)
			_locals=outer
			cmds.append(signature+" {"+implementation+"}")
		elif text=="try":
			var start:=_cursor
			var guarded:=_children(offset,depth)
			if error!="" or _cursor>=_input.size():return _reject("missing_handler")
			var single:bool=_cursor==start+1 and not _input[start].header
			var handler:Dictionary=_input[_cursor]
			if handler.offset!=offset or not handler.header or handler.text not in ["except Unavailable","except"]:return _reject("unbounded_handler")
			# The VM only raises known gameplay obstacles to a handler.
			# Stop, refusal, failed save and invalid authority remain terminal.
			var short:bool=handler.text=="except"
			if short:_record("bare except means except Unavailable (recoverable gameplay only)")
			_cursor+=1
			var rescue:=""
			if _cursor<_input.size() and _input[_cursor].offset>offset and _input[_cursor].text=="pass" and not _input[_cursor].header:
				_cursor+=1
				if _cursor<_input.size() and _input[_cursor].offset>offset:return _reject("mixed_handler")
			else:
				rescue=_children(offset,depth)
			var after:=""
			if _cursor<_input.size() and _input[_cursor].offset==offset and _input[_cursor].header and _input[_cursor].text=="else":
				_cursor+=1
				after=_children(offset,depth)
				if not after.is_empty():_record("success path outside exception handler")
			var binding:=single and RegEx.create_from_string(r"^[a-zA-Z_]\w*\s*=(?!=)").search(_input[start].text)!=null
			if after=="" and binding and not short and rescue!="":
				# Keep the original single-result binding visible to the caller.
				cmds.append(guarded+" else {"+rescue+"}")
			else:
				var code:="try {"+guarded+"} else "+("pass" if rescue=="" else "{"+rescue+"}")
				if not after.is_empty():code+=" then {"+after+"}"
				cmds.append(code)
				_record("bounded failure handler")
		elif text.begins_with("with "):
			if depth!=0 or not cmds.is_empty():return _reject("invalid_window")
			var date:=RegEx.create_from_string("^with once\\(\\s*([\"'])([a-z_]+)\\1\\s*,\\s*quietly\\s*=\\s*(True|False)\\s*\\)$").search(text)
			if date==null or date.get_string(2) not in VM.WINDOWS:return _reject("invalid_window")
			var body:=_children(offset,depth)
			if _cursor!=_input.size():return _reject("mixed_window")
			cmds.append("once "+date.get_string(2)+(" quietly" if date.get_string(3)=="True" else "")+";"+body)
		else:return _reject("unknown_clause")
	if cmds.is_empty() and idle and depth>0:
		_unused+=1
		cmds.append("unused%d=true"%_unused)
	if cmds.is_empty():return _reject("empty_block")
	return ";".join(cmds)


## This is a reserved spelling for the existing delay block. It
## grants no module object and no access to clocks, files or attributes.
## Only an initial, exact declaration and a whole statement are eligible.
func _timing_namespace()->void:
	if _input.is_empty():return
	var declaration:Dictionary=_input[0]
	if declaration.offset!=0 or declaration.header or not RegEx.create_from_string(r"^import\s+time$").search(declaration.text):return
	_input.pop_front()
	_record("time.sleep denotes the bounded game delay only")
	var call:=RegEx.create_from_string(r"^time\s*\.\s*sleep\s*\(")
	var word:=RegEx.create_from_string(r"\btime\b|^\s*(?:def\s+|for\s+)?delay\s*(?:=|in\b)")
	var quoted:=RegEx.create_from_string("\"[^\"]*\"|'[^']*'")
	for row:Dictionary in _input:
		line_number=row.line
		if not row.header and call.search(row.text):
			row.text=call.sub(row.text,"delay(")
			_record("time.sleep to delay")
		if word.search(quoted.sub(row.text,"''",true)):
			_reject("unsupported_name")
			return


func translate(raw:String)->String:
	if not _input.is_empty() or error!="":return _reject("reused")
	if raw.to_utf8_buffer().size()>VM.MAX_BYTES:return _reject("source_limit")
	var text:=raw.replace("\r\n","\n").replace("\r","\n").strip_edges()
	var fence:=char(96).repeat(3)
	if text.begins_with(fence) and text.ends_with(fence):
		if text.get_slice("\n",0).trim_prefix(fence).strip_edges().to_lower() not in ["","py","python","python3"]:return _reject("wrong_language")
		var start:=text.find("\n")
		if start<0:return _reject("empty_block")
		text=text.substr(start+1,text.length()-start-4).strip_edges()
		_record("program fence")
	_lines(text)
	if error!="":return ""
	_timing_namespace()
	if error!="":return ""
	_bindings(text)
	if error!="":return ""
	var result:=_block(0,0)
	if error!="" or _cursor!=_input.size():return _reject("bad_suite")
	return "HB "+result
