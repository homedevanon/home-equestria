extends RefCounted
## HoofScript source notation for the same checked version 1 instructions.
## No engine language, file names, free text, dynamic dispatch or eval.
## Functions are expanded with fresh locals. No invocation survives in the
## stored routine except an explicit call to another saved routine.
const MAX_TOKENS := 1024
const MAX_DEPTH := 6
const MAX_WORK := 2048
const VALUES := ["count","at","known","min","max","failed","fact"]
const ENDINGS := ["ask","done","later","decline","quiet"]
const FIRST := {
	"go_to_bed":"bed",
	"take_off":"kind","put_on":"kind",
	"offer_copy":"item","accept_copy":"pony","hand_back":"item","collect_return":"pony",
	"call_pony":"pony","send_pony":"pony",
	"circle_over":"target","hover":"seconds","fly_to":"target","trick":"move","air_show":"moves","send_letter":"to",
	"set_out":"target","note":"status","find":"kind","find_surface":"kind","inspect":"target","subject":"target","approach":"target","face":"target",
	"sit":"target","look":"target","lead":"target","hold_open":"target","wait":"seconds","delay":"seconds",
	"wait_for":"event","step":"direction","follow":"side","propose":"activity","visit":"activity","garden":"job",
	"find_place":"place","find_seats":"party","find_item":"type","find_surfaces":"item",
	"collect":"item","place":"item","borrow_player":"target","borrow_copy":"target",
	"turn_page":"direction","answer":"choice","cook":"recipe","eat":"recipe","serve":"recipe",
	"wash":"part","buy":"item","call":"name","find_instrument":"kind","play":"target",
	"prepare_pan":"role","bathe":"seconds","quiet_time":"seconds","share_book":"start",
	"spin":"pace","shape":"form","adjust_clay":"part","travel":"to"}
## Positional arguments have a fixed order. Never take a mod's dictionary
## insertion order as authority to bind a price, destination or gift.
const MORE := {"send_pony":["target"],"fly_to":["via"],"note":["count"],"find_seats":["near"],"find_surface":["fit","near"],"follow":["to","via"],"wait_for":["seconds","target"],"step":["metres"],
	"find":["where","within","near"],"cook":["servings"],"place":["target","face"],
	"offer_copy":["pony"],"hand_back":["pony"],"play":["notes","pace"],"shape":["finish"],"adjust_clay":["amount"]}
const QUERIES := ["pantry","find","find_surface","find_seats","find_surfaces","find_door","find_exit","find_place",
	"find_item","find_copy","find_book","find_stove","find_wheel","find_instrument","inspect","subject"]
# Computed, numeric arguments are expressions on their instruction.
# They receive the same typed check and cost as a bound expression,
# without manufacturing an extra statement for each use.
const NUMERIC:={"hover":["seconds"],"note":["count"],"cook":["servings"],"wait":["seconds"],"delay":["seconds"],"step":["metres"],"wait_for":["seconds"],"find":["within"]}
const BINDING := {"or":1,"and":2,"==":3,"!=":3,">":3,"<":3,">=":3,"<=":3,"+":4,"-":4,"*":5}
var error:=""
var _tokens: Array[String]=[]
var _at:=0
var _work:=0
var _names:=0
var _defs:={}
var _used:={}
var _observations:={}
var _calling:Array[String]=[]
var _yielded:Variant=null


func _reject(reason: String) -> void:
	if error.is_empty(): error=reason


static func _letter(ch: String) -> bool:
	return ch.length()==1 and ch in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"


func _scan(source: String) -> void:
	var at:=0
	var quote:=""
	while at<source.length() and _tokens.size()<MAX_TOKENS:
		var ch:=source[at]
		at+=1
		if ch in " \n\r\t;": continue
		var start:=at-1
		if ch in ["'","\""]:
			quote=ch
			start=at
			while at<source.length() and source[at]!=quote: at+=1
			var literal:=source.substr(start,at-start)
			if at>=source.length() or not literal.is_valid_identifier() or literal.length()>64:
				_reject("invalid_literal");return
			_tokens.append("'"+literal)
			at+=1
		elif _letter(ch):
			while at<source.length() and (_letter(source[at]) or source[at] in "0123456789"): at+=1
			if at-start>64: _reject("name_too_long");return
			_tokens.append(source.substr(start,at-start))
		elif ch in "0123456789":
			while at<source.length() and source[at] in "0123456789.":at+=1
			var token:=source.substr(start,at-start)
			if not token.is_valid_float() or token.length()>14: _reject("invalid_number");return
			_tokens.append(token)
		elif ch in "=!<>" and at<source.length() and source[at]=="=":
			_tokens.append(ch+"=");at+=1
		elif ch=="!": _tokens.append("not")
		elif ch in "&|" and at<source.length() and source[at]==ch:
			at+=1
			_tokens.append("and" if ch=="&" else "or")
		elif ch in "(){},.=<>+*-[]": _tokens.append(ch)
		else: _reject("unexpected_character");return
	if at<source.length(): _reject("too_many_tokens")


func _peek(offset:=0)->String:
	var i:=_at+offset
	return _tokens[i] if error.is_empty() and i>=0 and i<_tokens.size() else ""


func _eat(wanted:String)->bool:
	if _peek()!=wanted: return false
	_take()
	return true


func _need(wanted:String)->void:
	if not _eat(wanted):_reject("expected_"+wanted)


func _take()->String:
	_work+=1
	if _work>MAX_WORK:_reject("expansion_limit")
	var token:=_peek()
	if token.is_empty(): _reject("unexpected_end");return ""
	_at+=1
	return token


func _name()->String:
	var name:=_take()
	if name.is_empty() or not _letter(name[0]) or name.length()>40: _reject("expected_name")
	return name


func _symbol()->String:
	_names+=1
	return "v"+str(_names)


func compile(source:String)->Dictionary:
	if not error.is_empty() or not _tokens.is_empty() or source.to_utf8_buffer().size()>6144: return {}
	source=source.strip_edges()
	if not (source.begins_with("HS ") or source.begins_with("HS\n") or source.begins_with("hs ") or source.begins_with("hs\n")): return {}
	_scan(source.substr(2))
	var doc:={"version":1}
	var enclosed:=false
	if _peek()=="once" and _peek(1)!="(" and _peek(1)!="=":
		_take()
		doc.once=_name()
		if _eat("quietly"):doc.quietly=true
		enclosed=_eat("{")
	elif _eat("save"):
		doc.save=_name()
		if _eat("on"): doc.on=_name()
	while _eat("fn"): _definition()
	doc.steps=_block({},0,enclosed)
	if not _peek().is_empty(): _reject("extra_token")
	if _used.size()!=_defs.size(): _reject("unused_function")
	return doc if error.is_empty() else {}


func _definition()->void:
	var id:=_name()
	if _defs.has(id) or id in VALUES or id in ENDINGS or id in FIRST or _defs.size()>=8:
		_reject("reserved_function");return
	var params: Array[String]=[]
	_need("(")
	if _peek()!=")":
		while error.is_empty():
			var p:=_name()
			if p in params or params.size()>=8:_reject("bad_parameter");return
			params.append(p)
			if not _eat(","):break
	_need(")")
	_need("{")
	var start:=_at
	var depth:=1
	while depth>0 and error.is_empty():
		var token:=_take()
		if token=="{":depth+=1
		elif token=="}":depth-=1
		if depth>MAX_DEPTH:_reject("too_deep")
	_defs[id]={"params":params,"at":start}


func _block(names:Dictionary,depth:int,braced:=true,fn:=false)->Array:
	var rows:=[]
	if depth>MAX_DEPTH:_reject("too_deep");return rows
	while not _peek().is_empty() and _peek()!="}":
		if rows.size()>=64: _reject("too_many_statements");break
		if _eat("if"):
			var test:Variant
			if _peek()=="find" and _peek(1)=="(":
				var local:=_symbol()
				_call(_take(),local,names,rows,depth+1,false)
				test=[">",["count","$"+local],0]
			else:test=_expr(names,0,0,true)
			_need("{")
			var row:={"if":test,"then":_block(names.duplicate(),depth+1)}
			if _eat("else"):
				_need("{")
				row["else"]=_block(names.duplicate(),depth+1)
			rows.append(row)
		elif _eat("for"):
			var iterator:=_name()
			if names.has(iterator):_reject("shadowed_binding");break
			_need("in")
			var source:=_name()
			var sequence:Variant=names.get(source)
			if _peek()=="(":
				var variable:=_symbol()
				_call(source,variable,names,rows,depth)
				sequence="$"+variable
				# Iteration over a singular finder visits at most its one result.
				# The author still has to handle a failed lookup explicitly.
				if source in QUERIES and source not in ["find","find_surfaces","find_seats"]:
					var singleton:=_symbol()
					rows.append({"let":singleton,"value":["one",sequence]})
					sequence="$"+singleton
			if not sequence is String: _reject("expected_list");break
			var loop:=names.duplicate()
			var variable:=_symbol()
			loop[iterator]="$"+variable
			_need("{")
			rows.append({"for":variable,"in":sequence,"do":_block(loop,depth+1)})
		elif _eat("next") or _eat("continue"):
			rows.append({"continue":true})
		elif _eat("give"):
			if not fn: _reject("outside_function");break
			_yielded=_expr(names)
			if _peek()!="}":_reject("give_must_end_function")
			break
		elif _peek(1)!="(" and (_eat("return") or _peek() in ENDINGS):
			rows.append({"return":_name()})
		else:
			var key:=""
			var variable:=""
			var command:=_name()
			if _eat("="):
				key=command
				if names.has(key):_reject("shadowed_binding");break
				variable=_symbol()
				if _peek(1)!="(" or _peek() in VALUES or _peek()=="not" or (_peek()=="only" and not _defs.has("only")):
					rows.append({"let":variable,"value":_value(names,rows,depth)})
					names[key]="$"+variable
					continue
				command=_name()
			_call(command,variable,names,rows,depth)
			if not key.is_empty():names[key]="$"+variable
	if braced: _need("}")
	# find_surface normally requires a usable spot. Asking to inspect
	# that exact result can also describe a visible rejected candidate.
	# An explicit failure branch always wins and keeps its old meaning.
	for i in range(1,rows.size()):
		var check:Dictionary=rows[i]
		if check.get("tool")!="inspect":continue
		var query:Dictionary=rows[i-1]
		if query.get("tool")!="find_surface" or not query.has("as") or query.has("fail"):continue
		var args:Dictionary=query.get("args",{})
		if args.has("mode") or not (args.has("fit") or args.has("item")):continue
		if check.get("args",{}).get("target")=="$"+str(query["as"]):
			args.mode="measure"
	return rows


## Only a unique observation supplies an identity. Hoist the query
## once, just like face(find(...)). A user-defined only still wins.
func _value(names:Dictionary,rows:Array,depth:int)->Variant:
	if _peek() in ["only","count"] and _peek(1)=="(" and _peek(2) in ["find","find_seats","find_surfaces"] and _peek(3)=="(" and not _defs.has(_peek()):
		var select:=_take()
		_need("(")
		var local:=_symbol()
		_call(_take(),local,names,rows,depth+1,false)
		_need(")")
		return [select,"$"+local]
	return _expr(names)


func _call(command:String,variable:String,names:Dictionary,rows:Array,depth:int,fallback:=true)->void:
	if depth>MAX_DEPTH:_reject("too_deep");return
	_need("(")
	var args:={}
	var spec:Dictionary=_defs.get(command,{})
	if _peek()!=")":
		while error.is_empty():
			var key:=""
			var positional:=_peek(1)!="="
			if not positional:
				key=_name()
				_need("=")
			elif not spec.is_empty() and args.size()<spec.params.size():
				key=spec.params[args.size()]
			elif args.is_empty(): key=FIRST.get(command,"")
			elif MORE.has(command) and args.size()<=MORE[command].size(): key=MORE[command][args.size()-1]
			if key.is_empty() or args.has(key):_reject("bad_argument");return
			var value:Variant
			if _peek(1)=="(" and _peek() in QUERIES:
				var local:=_symbol()
				_call(_take(),local,names,rows,depth+1,false)
				value="$"+local
			elif spec.is_empty() and key in ["moves","notes"] and _eat("["):
				var series:=[]
				while error.is_empty() and _peek()!="]":
					var item:=_take().trim_prefix("'")
					if item.is_empty() or not _letter(item[0]) or series.size()>=16:_reject("bad_series");return
					series.append(item)
					if not _eat(","):break
				_need("]")
				value=series
			else: value=_value(names,rows,depth)
			if positional and command=="find" and key=="where" and value is String and value in ["here","player"]:
				key="near"
			elif positional and command=="find_surface" and key=="fit" and value is String and value.begins_with("$"): key="item"
			if args.has(key):_reject("bad_argument");return
			# A crossing always refers to the observed player passing
			# the held door. An explicit player is the same event.
			if command=="wait_for" and args.get("event")=="crossed" and key=="target" and value=="player" and _peek()==")":
				break
			# The nearest visible match is meaningful for observation and
			# movement. Transfers, consent, payment and seating always need
			# a specific item or chair selected by the program.
			if command in ["face","approach","inspect","subject"] and key=="target" and value is String:
				if value=="player":
					var seen:=_symbol()
					rows.append({"tool":"find","args":{"kind":"player"},"as":seen})
					value=["at","$"+seen,0]
				elif _observations.has(value):value=["at",value,0]
			var calculated:bool=value is Array or value is String and value.begins_with("$") and value.contains(".")
			if calculated and not (spec.is_empty() and key in NUMERIC.get(command,[])):
				var local:=_symbol()
				rows.append({"let":local,"value":value})
				value="$"+local
			args[key]=value
			if not _eat(","):break
	_need(")")
	if not error.is_empty(): return
	if not spec.is_empty():
		if command in _calling or _calling.size()>=MAX_DEPTH: _reject("recursive_function");return
		if args.size()!=spec.params.size():_reject("arity");return
		for p:String in spec.params:
			if not args.has(p):_reject("missing_parameter");return
		var after:=_at
		_used[command]=true
		_calling.append(command)
		_at=spec.at
		var prior:Variant=_yielded
		_yielded=null
		rows.append_array(_block(args,depth+1,true,true))
		if not variable.is_empty():
			if _yielded==null:_reject("missing_give")
			else: rows.append({"let":variable,"value":_yielded})
		_yielded=prior
		_calling.pop_back()
		_at=after
		return
	if command=="call":
		if not variable.is_empty() or args.size()!=1 or not args.has("name"):_reject("bad_call");return
		rows.append({"call":args.name})
		return
	if command=="find" and not variable.is_empty():_observations["$"+variable]=true
	var row:={"tool":command}
	if not args.is_empty():row.args=args
	if not variable.is_empty():row["as"]=variable
	if fallback and _eat("else"):
		if _eat("next") or _eat("continue"):row.fail="next"
		elif _peek() in ENDINGS: row.fail=[{"return":_take()}]
		else:
			_need("{")
			row.fail=_block(names.duplicate(),depth+1)
	rows.append(row)


func _expr(names:Dictionary,minimum:=0,depth:=0,condition:=false)->Variant:
	if depth>MAX_DEPTH:_reject("expression_too_deep");return null
	var token:=_take()
	if token.is_empty():return null
	var value:Variant
	if token=="(":
		value=_expr(names,0,depth+1,condition)
		_need(")")
	elif token=="not":value=["not",_expr(names,6,depth+1,true)]
	elif token=="-":value=["-",0,_expr(names,6,depth+1)]
	elif token=="true" or token=="false":value=token=="true"
	elif token.begins_with("'"):value=token.substr(1)
	elif token.is_valid_float():value=token.to_float()
	elif (token in VALUES or token=="only" and not _defs.has("only")) and _eat("("):
		value=[token,_expr(names,0,depth+1)]
		if _eat(","):value.append(_expr(names,0,depth+1))
		if token in ["min","max"]:
			# Variadic min/max lower to balanced ordinary expression
			# trees. No larger node, term or evaluation budget.
			var operands:Array=value.slice(1)
			while _eat(","):
				if operands.size()>=8:_reject("arity");return null
				operands.append(_expr(names,0,depth+1))
			if operands.size()<2:_reject("arity");return null
			while operands.size()>1:
				var reduced:=[]
				for i in range(0,operands.size(),2):
					reduced.append([token,operands[i],operands[i+1]] if i+1<operands.size() else operands[i])
				operands=reduced
			value=operands[0]
		_need(")")
	elif names.has(token):
		value=names[token]
		if _eat("."):
			if not value is String or not value.begins_with("$"):_reject("bad_field");return null
			var field:=_name()
			if field=="ingredient" and _eat("."):
				# A pantry key may be qualified, but may never become a
				# general object path. Normal type checking still applies.
				field=_name()
				if not preload("res://world/companions/expressions.gd").SUPPLIES.has(field):
					_reject("bad_field")
					return null
			if field=="direction":field="side"
			if field=="fit":field="fits"
			value+="."+field
		elif condition and value is String and _observations.has(value):
			value=[">",["count",value],0]
	elif _letter(token[0]):value=["fact",token] if condition else token
	else:_reject("bad_operand");return null
	while error.is_empty() and BINDING.has(_peek()) and int(BINDING[_peek()])>=minimum:
		var op:=_take()
		var second:Variant=_expr(names,int(BINDING[op])+1,depth+1,op in ["and","or"])
		value=[op,value,second]
	return value
