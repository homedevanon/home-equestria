extends RefCounted
## Parses only a complete, explicitly selected program field. Both surface
## syntaxes produce the same named slot tree, before any world action.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const MAX_TOKENS:=1024
var error:=""
var position:=0
var readable:=false
var _tokens:=PackedStringArray()
var _ops:={}
var _functions:={}
var _names:=PackedStringArray()
var sources:={}
var conventions:=PackedStringArray()
var _labeled:Array[Dictionary]=[]
var _work:=0
var culprit:=""


## False when another notation is only being read with the Blocks grammar.
## Then = never compares and an arrow never names a result.
var native:=true
var specialize:=false
var _testing:=false
var _definition:=false


func _fail(reason:String,word:="")->void:
	if error=="":
		error=reason
		culprit=word


func _peek(offset:=0)->String:
	return _tokens[position+offset] if error=="" and position+offset<_tokens.size() else ""


func _pop()->String:
	_work+=1
	var token:=_peek()
	if _work>2048:_fail("parse_limit")
	elif token.is_empty():_fail("unexpected_end")
	else:position+=1
	return token


func _eat(t:String)->bool:
	if _peek()!=t:return false
	_pop()
	return true


func _need(t:String)->void:
	if not _eat(t):_fail("expected_"+t)


func _gaps()->void:
	while _eat(";"):pass


static func name_ok(s:String)->bool:
	return C.VM.identifier(s) and s[0] in "abcdefghijklmnopqrstuvwxyz_" and s not in ["true","false","as","else","end"]


func _name()->String:
	var v:=_pop()
	if not name_ok(v):_fail("expected_identifier")
	return v


func _signature_type()->String:
	var kind:=_name()
	if kind=="list" and _eat("["):
		kind+=":"+_name()
		_need("]")
	return kind


func _scan(s:String)->void:
	if s.to_utf8_buffer().size()>C.VM.MAX_BYTES:_fail("source_limit");return
	s=s.strip_edges().to_lower().replace("\r\n","\n").replace("\r","\n")
	var i:=0
	var parens:=0
	while i<s.length() and error=="":
		if _tokens.size()>=MAX_TOKENS:_fail("token_limit");break
		var c:=s[i]
		i+=1
		if c in " \t":continue
		if c=="\n":
			if parens>0 or _tokens.is_empty() or _tokens[-1] in [";","{",","]:continue
			c=";"
		if c in "abcdefghijklmnopqrstuvwxyz_":
			var start:=i-1
			while i<s.length() and s[i] in "abcdefghijklmnopqrstuvwxyz0123456789_":i+=1
			c=s.substr(start,i-start)
			if c.length()>40:_fail("token_length")
		elif c in "0123456789":
			var start:=i-1
			while i<s.length() and s[i] in "0123456789":i+=1
			if i+1<s.length() and s[i]=="." and s[i+1] in "0123456789":
				i+=1
				while i<s.length() and s[i] in "0123456789":i+=1
			c=s.substr(start,i-start)
			if c.length()>18:_fail("number_length")
		elif i<s.length() and c+s[i] in ["->","==","!=",">=","<=","//"]:
			c+=s[i]
			i+=1
		elif c in "([":parens+=1
		elif c in ")]":parens-=1
		elif c not in ",.:;{}+-*/%=<>":_fail("unexpected_character")
		if parens<0 or parens>12:_fail("delimiter_limit")
		if c=="one" and _tokens.size()>0 and _tokens[-1]=="find":c="nearest"
		_tokens.append(c)
	if parens!=0:_fail("unclosed")


## Only an existing local library definition may keep a name the
## catalogue acquired later. The author channel never passes restoring.
func parse(text:String,catalogue:Dictionary,stored:Dictionary={},restoring:="")->Dictionary:
	if position>0 or not _tokens.is_empty():_fail("reused_parser");return {}
	_ops=catalogue
	_scan(text)
	readable=_eat("blocks")
	if not readable:_need("hb")
	_gaps()
	var tree:={"blocks":1,"definitions":{}}
	if _peek()=="save" and _peek(2)=="on":
		_pop()
		tree.save=_name()
		_need("on")
		tree.on=_name()
		_gaps()
	elif _eat("once"):
		tree.once=_name()
		tree.quietly=_eat("quietly")
		_gaps()
	for k:String in stored:
		if stored[k] is Dictionary and stored[k].get("params") is Dictionary:_functions[k]=stored[k].params
	while _peek() in ["define","def"]:
		var start:=position
		_pop()
		var name:=_name()
		var native_name:bool=name in C.ACTIONS and (name!=restoring or name not in C.ADDITIONS)
		if native_name or name in C.TERMS or name in C.CONTROLS or name in _names or _names.size()>=6:
			_fail("definition_name")
			break
		_names.append(name)
		var params:={}
		_need("(")
		if _peek()!=")":
			while error=="":
				var k:=_name()
				var kind:=""
				if _eat(":"):
					kind=_signature_type()
					if not C.signature_type(kind):_fail("bad_parameter");break
				elif not specialize or restoring!="" or _peek() not in [")",","]:
					_fail("bad_parameter");break
				if k in params or params.size()>=5:_fail("bad_parameter");break
				params[k]=kind
				if not _eat(","):break
		_need(")")
		var out:=""
		if _eat("->"):
			out=_signature_type()
			if not C.signature_type(out):_fail("bad_return_type")
		_functions[name]=params
		_definition=true
		var body:=_body(0)
		_definition=false
		sources[name]=("BLOCKS " if readable else "HB ")+" ".join(_tokens.slice(start,position))
		tree.definitions[name]={"params":params,"out":out,"body":body}
		_gaps()
	tree.steps=_sequence(0)
	if _peek()!="":_fail("trailing_input")
	return tree if error=="" else {}


func _sequence(depth:int,then_branch:=false)->Array:
	var rows:=[]
	if depth>C.VM.MAX_DEPTH:_fail("nesting_limit");return []
	_gaps()
	while _peek() not in ["","}","end","else"]:
		var before:=position
		var row:=_statement(depth,then_branch)
		if position==before:_fail("expected_statement")
		if row.is_empty() or error!="":break
		rows.append(row)
		if _peek() not in ["",";","}","end","else"] and _tokens[position-1] not in ["}","end",";"]:_fail("separator_required")
		_gaps()
	if rows.is_empty():_fail("empty_block")
	return rows


func _body(depth:int)->Array:
	_gaps()
	var brace:=_eat("{")
	if not brace:_need("do")
	var body:=_sequence(depth+1)
	_need("}" if brace else "end")
	return body


## The VM already distinguishes quiet, later and refusal. A bare
## ending selects the outcome. An older personal block called with
## parentheses retains its original definition, including a zero-arg one.
const PASSIVE:=["quiet","decline","later"]


func _finish()->Dictionary:
	var key:=_peek()
	if key not in PASSIVE and key not in ["done","ask","stop"]:return {}
	# A word inside a longer command (e.g. QUIET TIME FOR 30)
	# cannot terminate the program.
	if _peek(1) not in ["",";","}","else","end","("]:return {}
	if _peek(1)=="(":
		if key in _functions or _peek(2)!=")":return {}
		_pop()
		_pop()
		_pop()
		conventions.append("empty call for "+key)
	else:_pop()
	return {"op":"stop","outcome":key} if key in PASSIVE else {"op":key}


func _statement(depth:int,then_branch:bool)->Dictionary:
	if _eat("if"):
		# Blocks assign with SET x TO, so = inside a test can only compare.
		_testing=readable and native
		var condition:Variant=_expr(0,0)
		_testing=false
		var row:={"op":"if","test":condition}
		if readable and _eat("then"):
			row.body=_sequence(depth+1,true)
			if _eat("else"):row.fallback=_sequence(depth+1)
			_need("end")
		else:
			row.body=_body(depth)
			_gaps()
			if _eat("else"):row.fallback=_body(depth)
		return row
	if _peek()=="try" and _peek(1) in ["{","do"]:
		_pop()
		var attempt:={"op":"try","body":_body(depth)}
		_gaps()
		_need("else")
		attempt.fallback=[] if _eat("pass") else _body(depth)
		if _eat("then"):attempt.success=_body(depth)
		return attempt
	if _eat("indices"):
		var index:=_name()
		_need("in")
		var n:Variant=_expr(0,0)
		return {"op":"repeat","bind":index,"times":n,"body":_body(depth)}
	if _eat("repeat"):
		var times:Variant=_expr(0,0)
		return {"op":"repeat","times":times,"body":_body(depth)}
	if _peek()=="for":
		_pop()
		_need("each")
		return _loop(depth)
	if _eat("each"):return _loop(depth)
	if _eat("break"):return {"op":"break"}
	# The advertised top-level RETURN BOOK and RETURN ITEM are
	# physical actions. Inside a function, keep return expressions
	# (including a parameter called book) free of side effects.
	if _peek()=="return" and not (readable and not _definition and _match_words() in ["return_copy","give_back"]):
		_pop()
		return {"op":"return","value":_expr(0,0)}
	if _peek()=="try" and _peek(1)=="next":_pop()
	if _peek()=="next":return {"op":_pop()}
	var ending:=_finish()
	if not ending.is_empty():return ending
	var mutable_local:=_peek()=="local" and _peek(2)=="="
	if mutable_local:_pop()
	var assign:=""
	if _peek()=="let":_pop()
	if _peek(1)=="=":
		assign=_name()
		_pop()
	if readable and _peek()=="set" and _peek(2)=="to":
		_pop()
		assign=_name()
		_need("to")
	var value:Variant=_expr(0,0)
	var action:Dictionary
	if value is Dictionary and value.has("op") and value.op not in C.TERMS:action=value
	elif assign!="":action={"op":"let","value":value}
	else:_fail("expected_action");return {}
	# The card shows results as FIND DOORWAY -> target, so an arrow names one too.
	if readable and (_eat("as") or native and _eat("->")):
		if assign!="":_fail("multiple_bindings")
		assign=_name()
	if assign!="":action.bind=assign
	if mutable_local:action.variable=true
	if (not then_branch and _eat("else")) or _eat("otherwise"):
		if _peek()=="try":_pop()
		var alternative:=_finish()
		if not alternative.is_empty():action.fallback=[alternative]
		elif _peek() in ["next","break"]:action.fallback=[{"op":_pop()}]
		else:action.fallback=_body(depth)
	return action


func _loop(depth:int)->Dictionary:
	var key:=_name()
	_need("in")
	var sequence:Variant
	if _eat("["):
		var options:=[]
		while error=="":
			var recipe:=_name()
			if recipe in options or options.size()>=C.LIMIT:_fail("bad_choices")
			options.append(recipe)
			if not _eat(","):break
		_need("]")
		sequence={"recipes":options}
	else:sequence=_expr(0,0)
	return {"op":"each","bind":key,"in":sequence,"body":_body(depth)}


func _expr(minimum:int,depth:int)->Variant:
	if depth>C.VM.MAX_DEPTH:_fail("expression_depth");return null
	var left:Variant
	if _eat("("):
		left=_expr(0,depth+1)
		_need(")")
	elif _eat("not"):left=["not",_expr(6,depth+1)]
	elif _eat("-"):
		if _peek().is_valid_float():left=-_pop().to_float()
		else:left=["-",0,_expr(6,depth+1)]
	elif _eat("true"):left=true
	elif _eat("false"):left=false
	elif _peek().is_valid_float():
		var word:=_pop()
		left=word.to_float()
		if not is_finite(left):_fail("nonfinite")
	elif _eat("["):
		var items:=[]
		while error=="" and _peek()!="]":
			if items.size()>=16:_fail("notes_limit");return null
			items.append(_expr(0,depth+1))
			if items.size()==1 and _eat("for"):
				var iterator:=_name()
				_need("in")
				left={"gather":iterator,"from":_expr(0,depth+1),"value":items[0]}
				if _eat("if"):left.test=_expr(0,depth+1)
				break
			if not _eat(","):break
		_need("]")
		if left is Dictionary and left.has("gather"):pass
		elif not items.is_empty() and items.all(func(v:Variant)->bool:return v is String):left={"notes":items}
		else:left={"sequence":items}
	elif _peek(1)=="(":
		left=_call(depth)
	elif readable and _eat("nearest"):
		var first:=_name()
		var fields:={}
		if first in ["awake","free","occupied","open","reachable","edible","for_sale","mine"]:
			fields.where=first
			first=_name()
		fields.kind=first
		left={"op":"one","args":fields}
	elif readable and _peek() in ["count","known"]:
		var t:=_pop()
		left={"op":t,"args":[_expr(6,depth+1)]}
	elif readable and _peek()=="call" and _peek(2)=="(":
		_pop()
		left=_call(depth)
	elif readable and (position==0 or _tokens[position-1] not in ["==","!="] or _peek(1) not in ["{","}","then","and","or",";","end","else","",")"]) and _match_words()!="":
		left=_phrase(_match_words(),depth)
	else:left=_name()
	var postfix:=0
	while _peek() in [".","["] and error=="":
		postfix+=1
		if depth+postfix>C.VM.MAX_DEPTH:_fail("expression_depth");return null
		if _eat("."):
			var field:=_name()
			if _eat("("):
				match field:
					"get":
						var key:=_name()
						left=["lookup",left,key]
						if _eat(","):
							var fallback:Variant=_expr(0,depth+1)
							if fallback not in ["null","nil","none"]:left=["default",left,fallback]
					"index","count":
						left=["position" if field=="index" else "occurrences",left,_expr(0,depth+1)]
					"copy":left=["copy_list",left]
					"lower":left=["lower",left]
					"append","extend","remove","pop","reverse","clear","sort":
						var operation:={"op":"edit_list","method":field,"source":left}
						if field in ["append","extend","remove"]:operation.value=_expr(0,depth+1)
						if field=="pop":operation.value=-1 if _peek()==")" else _expr(0,depth+1)
						left=operation
					_:_fail("unknown_method");return null
				_need(")")
			else:left=["field",left,field]
		else:
			_need("[")
			var index:Variant=_expr(0,depth+1) if _peek()!=":" else null
			if _eat(":"):
				var end:Variant=_expr(0,depth+1) if _peek() not in [":","]"] else null
				var stride:Variant=null
				if _eat(":") and _peek()!="]":stride=_expr(0,depth+1)
				left=["portion",left,[index,end,stride]]
			else:left=["at",left,index]
			_need("]")
	while error=="":
		var invert:=_peek()=="not" and _peek(1)=="in"
		var operator:="in" if invert else "==" if _testing and _peek()=="=" else _peek()
		if operator not in C.PRECEDENCE or int(C.PRECEDENCE[operator])<minimum:break
		if invert:_pop()
		_pop()
		left=[operator,left,_expr(C.PRECEDENCE[operator]+1,depth+1)]
		if invert:left=["not",left]
	return left


func _call(depth:int)->Dictionary:
	var op:=_name()
	_need("(")
	var term:=op in C.TERMS
	var verb:=""
	if not term and op not in _ops and op not in _functions and "use" in _ops and not C.known(op):
		verb=op
		op="use"
	var names:Array=[]
	if op=="find_door" and op in _ops and "one" in _ops and _peek()=="within" and _peek(1)=="=":names=["within","where","near"]
	elif op in _ops:
		names=_ops[op].slots.keys()
		if verb!="":names.erase("action")
	elif op in _functions:names=_functions[op].keys()
	elif not term:_fail("unknown_block",op)
	var explicitly_named:={}
	var values:=[]
	if _peek()!=")":
		while error=="":
			var key:=""
			if not term:
				if _peek(1)=="=":
					key=_name()
					_pop()
					if key not in names and key not in C.KEYWORDS.get(op,[]) or key in explicitly_named:_fail("unknown_slot",key);break
				elif not explicitly_named.is_empty() or values.size()>=names.size():_fail("extra_argument",op);break
			var v:Variant=_expr(0,depth+1)
			if key=="":values.append(v)
			else:explicitly_named[key]=v
			if not _eat(","):break
	_need(")")
	if term:
		if op in ["min","max"] and values.size()==1:
			return {"op":"lowest" if op=="min" else "highest","args":values}
		if op in ["min","max"] and values.size()>2 and values.size()<=C.LIMIT:
			# Lower a bounded variadic reduction in source order. Each
			# argument is evaluated once, with normal type and cost checks.
			conventions.append("reduce "+op+" arguments")
			var nested:Dictionary={"op":op,"args":values.slice(0,2)}
			for index in range(2,values.size()):nested={"op":op,"args":[nested,values[index]]}
			return nested
		if values.size()!=C.TERMS[op]:_fail("term_arity")
		return {"op":op,"args":values}
	# A restricted gameplay menu can make a normally optional slot
	# required. Prefer every complete legacy layout. Only try the
	# documented required-first layout when the original cannot bind.
	var required:=[]
	var optional:=[]
	if op in _ops:
		for key:String in names:
			if _ops[op].slots.get(key,{}).get("required",false):required.append(key)
			else:optional.append(key)
	var positional:=names.slice(0,values.size())
	# wait_until(event, seconds) matches the original wait_for API.
	# A number can never name a live target. Do not redirect a named
	# target, or a variable whose type is not yet known.
	if op=="until" and values.size() in [2,3] and (values[1] is int or values[1] is float) and positional[1]=="target" and names.has("seconds") and not explicitly_named.has("seconds"):
		positional[1]="seconds"
		if positional.size()==3:positional[2]="target"
		conventions.append("explicit numeric wait duration before target")
	var collision:=positional.any(func(k:String)->bool:return k in explicitly_named)
	var missing:=required.any(func(k:String)->bool:return k not in positional and k not in explicitly_named)
	if (collision or missing) and not values.is_empty() and required+optional!=names:
		var canonical:Array=(required+optional).slice(0,values.size())
		if not canonical.any(func(k:String)->bool:return k in explicitly_named) and required.all(func(k:String)->bool:return k in canonical or k in explicitly_named):
			positional=canonical
			conventions.append("documented positional arguments for "+op)
	var slots:={}
	for index in values.size():
		var key:String=positional[index]
		if key in explicitly_named:_fail("unknown_slot");return {}
		slots[key]=values[index]
	slots.merge(explicitly_named)
	if verb!="":
		if not slots.has("target"):_fail("unknown_block",verb);return {}
		slots.action=verb
		return {"op":op,"args":slots,"verb":verb}
	# Remember explicit labels until type checking. Positional arguments may
	# use alternate orderings. An explicitly wrong slot must not quietly
	# become e.g. an agreed destination.
	return _slots(op,slots,explicitly_named.keys())


func _match_words()->String:
	var best:=""
	var length:=0
	for k:String in _ops:
		var words:PackedStringArray=_ops[k].words
		if words.size()<=length or _peek()!=words[0]:continue
		var match_all:=true
		for i in range(1,words.size()):
			if _peek(i)!=words[i]:match_all=false;break
		if match_all:
			length=words.size()
			best=k
	return best


func _phrase(key:String,depth:int)->Dictionary:
	for word:String in _ops[key].words:_need(word)
	var fields:Dictionary=_ops[key].slots
	var slots:={}
	var labels:={}
	var supplied:=[]
	for name:String in fields:
		var slot:Dictionary=fields[name]
		if slot.prefix!="":labels[slot.prefix]=name
		else:slots[name]=_expr(6,depth+1)
	for name:String in C.KEYWORDS.get(key,[]):labels[name]=name
	while _peek() in labels and error=="":
		var name:String=labels[_pop()]
		if slots.has(name):_fail("duplicate_slot");break
		supplied.append(name)
		var domain:Variant=fields.get(name,{}).get("domain")
		slots[name]=_pop() if domain is Array and _peek() in domain else _expr(6,depth+1)
	return _slots(key,slots,supplied)

func _slots(op:String,args:Dictionary,named:Array)->Dictionary:
	var row:={"op":op,"args":args}
	if not named.is_empty():
		row.labels=named
		_labeled.append(row)
	return row


## Explicit labels affect type checking. Keep their provenance next
## to the source after validation, so equivalent named and positional
## calls can present the same action tree to tools and saved routines.
func take_labels()->Array:
	var bindings:=[]
	for row:Dictionary in _labeled:
		if row.has("labels"):
			bindings.append({"op":row.op,"labels":row.labels})
			row.erase("labels")
	_labeled.clear()
	return bindings

