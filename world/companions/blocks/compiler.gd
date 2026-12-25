extends RefCounted
const CIVIC:=preload("res://world/navigation/civic_destinations.gd")
## One lowering pass for both block notations. No runtime code generation.
## Private names and evaluation order are identical for both parsers.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const PARSER:=preload("res://world/companions/blocks/parser.gd")
const VM:=preload("res://world/companions/program.gd")
const TERMS:=preload("res://world/companions/blocks/query_terms.gd")
const MAX_EXPANSION:=512
var error:=""
var original:=""
var normalized:=""
var repaired:=""
var repairs:=PackedStringArray()
var stage:=""
var tree:={}
var explicit_bindings:Array=[]
var program:={}
var proposals:={}
var installed:={}
var _skills:={}
var markers:={}
var calls:={}
var requirements:={}
var effects:={}
var cost:=0
var _work:=0
var _serial:=0
var _menu:={}
var _ops:={}
var _facts:=[]
var _functions:={}
var _stack:Array[String]=[]
var _types:={}
var _names:={}
var _sources:={}
var _seen:={}
## Where a refusal arose, for a correction. Never read by the compiler.
var where:={}
var _literal:={}


func _fail(reason:String)->void:
	if error=="":error=reason


func _blame(name:String,slot:String,rule:Variant)->void:
	if where.is_empty():where={"call":name,"slot":slot,"accepts":rule}


func _spend()->bool:
	_work+=1
	if _work>MAX_EXPANSION:_fail("expansion_limit")
	return error==""


func _fresh(kind:String)->String:
	_serial+=1
	var name:="s"+str(_serial)
	_types[name]=_base(kind)
	_names[name]=kind
	return name


static func _base(kind:String)->String:
	if kind=="nil":return "nil"
	if kind.begins_with("list:"):
		var element:=kind.trim_prefix("list:")
		return VM.EXPR.SEQ.container(element) if element in VM.EXPR.SEQ.SCALARS else "list"
	if kind in ["number","name","recipe","recipe_list","bool","report","pantry",""]:return kind
	return "handle"


static func _value(code:Variant,kind:String)->Dictionary:
	return {"code":code,"kind":kind}


func _emit(rows:Array,op:Dictionary)->void:
	if not _spend():return
	rows.append(op)
	if op.has("tool"):
		cost+=1
		requirements[op.tool]=true


func _load_definitions(menu:Dictionary,facts:Array,known:Dictionary,available:Dictionary)->void:
	_menu=menu
	_ops=C.list(menu)
	for name:String in C.ADDITIONS:
		if known.has(name) or available.has(name):_ops.erase(name)
	_facts=facts
	# Installed routines use the exact same argument and effect checks.
	# Only the registration owner can supply metadata, never the model.
	for name:String in available:
		var skill:Dictionary=available[name]
		var decl:=PARSER.new().parse(skill.source+";done",_ops,{},name)
		if decl.is_empty() or decl.definitions.keys()!=[name] or decl.steps!=[{"op":"done"}]:continue
		_skills[name]=skill
		_functions[name]=decl.definitions[name]
	# Reparse personal blocks against today's exact table. Raw save
	# dictionaries are never trusted as trees, callable code or grants.
	var signatures:Dictionary=_functions.duplicate()
	for n:Variant in known:
		if signatures.size()>=_functions.size()+8:break
		if not n is String or n in signatures or not known[n] is Dictionary or not known[n].get("params") is Dictionary:continue
		signatures[n]={"params":known[n].params}
	for name:Variant in known:
		if _functions.size()-_skills.size()>=8:break
		if name in _skills:continue
		if not name is String or not PARSER.name_ok(name):continue
		var saved:Variant=known[name]
		if not saved is Dictionary or saved.get("version")!=1 or not saved.get("source") is String:continue
		if saved.source.to_utf8_buffer().size()>2048:continue
		var old:=PARSER.new().parse(saved.source+";done",_ops,signatures,name)
		if old.is_empty() or old.has("once") or old.definitions.size()!=1 or not old.definitions.has(name) or old.steps!=[{"op":"done"}]:continue
		if old.definitions[name].params!=saved.get("params") or old.definitions[name].out!=saved.get("out"):continue
		_functions[name]=old.definitions[name]


## The saved source and signature must still agree, including indirect
## dependencies. This pass works with typed inputs and performs no steps.
func check_saved(name:String,menu:Dictionary,facts:Array,results:Dictionary,known:Dictionary,available:Dictionary)->String:
	if stage!="":return "reused_compiler"
	_load_definitions(menu,facts,known,available)
	if name not in known or name in _skills or name not in _functions:return "invalid_definition"
	return check_definition(name,_functions[name],menu,facts,results)


func compile(source:String,menu:Dictionary,facts:Array,results:Dictionary,known:Dictionary={},available:Dictionary={})->Dictionary:
	if stage!="":_fail("reused_compiler");return {}
	original=source
	stage="normalize"
	var clean:=preload("res://world/companions/blocks/source.gd").new()
	normalized=clean.normalize(source)
	if clean.error!="":_fail(clean.error);return {}
	stage="repair"
	repaired=clean.repair(menu)
	repairs=clean.changes
	if clean.error!="":_fail(clean.error);return {}
	stage="parse"
	_load_definitions(menu,facts,known,available)
	var parser:=PARSER.new()
	parser.specialize=true
	tree=parser.parse(repaired,_ops,_functions)
	if tree.is_empty() and parser.error in ["expected_action","separator_required","expected_do"] and repaired.begins_with("HB "):
		# The wrong prefix is recoverable only with a complete parse.
		var words:=PARSER.new()
		words.native=false
		words.specialize=true
		var alternate:="BLOCKS "+repaired.trim_prefix("HB ")
		var trial:=words.parse(alternate,_ops,_functions)
		if not trial.is_empty():
			tree=trial
			parser=words
			repaired=alternate
			_note("readable phrases inside compact field")
	if tree.is_empty():
		if parser.culprit!="":where={"word":parser.culprit}
		_fail(parser.error)
		return {}
	for label:String in parser.conventions:_note(label)
	stage="type"
	_sources=parser.sources
	for name:String in tree.definitions:
		if name in _skills:_fail("reserved_skill");return {}
	_functions.merge(tree.definitions,true)
	if (tree.has("once") or tree.has("save")) and not tree.definitions.is_empty():_fail("deferred_definition");return {}
	if tree.has("save") and tree.on not in VM.EVENTS:_fail("bad_event");return {}
	var rows:=[]
	_body(tree.steps,{},rows,0,0)
	if error!="":return {}
	for key:String in tree.definitions:
		if not key in _seen:_fail("unused_definition");return {}
	var doc:={"version":1,"steps":rows}
	if tree.has("save"):
		# A saved body must stand alone when decoded on another day.
		# The VM enforces read-only hooks across all syntaxes.
		if not installed.is_empty() or not _seen.is_empty():_fail("deferred_definition");return {}
		doc.save=tree.save
		doc.on=tree.on
	if tree.has("once"):
		doc.once=tree.once
		doc.quietly=tree.quietly
	stage="validate"
	var verifier:=VM.new()
	var why:=verifier.start(doc,menu,facts,{},[],results)
	if not why.is_empty():
		if why=="bad_arguments" and not _literal.is_empty():where=_literal
		_fail(why)
		return {}
	explicit_bindings=parser.take_labels()
	stage="ready"
	program=doc
	return doc


## Use the normal inliner with symbolic parameters to type check an
## installed definition before advertising it. Concrete calls still need
## today's narrower domains, a live grant and the normal VM start.
func check_definition(name:String,definition:Dictionary,menu:Dictionary,facts:Array,results:Dictionary)->String:
	if stage!="":return "reused_compiler"
	stage="definition"
	_menu=menu
	if _ops.is_empty():_ops=C.list(menu)
	_facts=facts
	_functions[name]=definition
	var inputs:={}
	var bindings:={}
	var kinds:={}
	var params:={}
	for key:String in definition.params:
		var kind:String=definition.params[key]
		var slot:=_fresh(kind)
		inputs[key]=_value("$"+slot,kind)
		bindings[slot]=_base(kind)
		kinds["$"+slot]=kind.trim_prefix("list:")
		params[key]=key
	var rows:=[]
	_custom({"op":name,"args":params},inputs,rows,0,0,definition.out!="",false)
	if error!="":return error
	if rows.is_empty():return "" if definition.out!="" else "empty_block"
	return VM.new().validate_body(rows,menu,facts,results,bindings,kinds)


## Requests, autonomous decisions and local investigations all need
## to notice an intervening change to code before their next step.
func pin_dependencies(ticket:Dictionary,library:RefCounted)->void:
	ticket.skill_versions=installed.duplicate(true)
	ticket.block_versions={}
	for name:String in calls.keys()+proposals.keys():
		ticket.block_versions[name]=library.blocks.generation(ticket.id,name)


func _note(label:String)->void:
	if label not in repairs:repairs.append(label)


## Bound reporters can be tested without knowing why no match was
## seen. A false observation is distinct from an interrupted query.
func _condition(form:Variant,scope:Dictionary,rows:Array,depth:int,loops:int)->Dictionary:
	# Exactly one explicit event wait can be the whole condition.
	# Never hoist an action from an arbitrary expression or a short
	# circuit. Only this wait owner supplies a real Boolean on timeout.
	if form is Dictionary and form.get("op") in ["until","cross"]:
		var signal_value:=_operation(form,scope,rows,depth,loops,true,false)
		if error=="":_note("branch on completed event wait")
		return signal_value
	return _predicate(form,scope,rows,depth,loops)


## Truth conversion belongs only in condition position. For example, an
## observation can be tested for presence. It is never interchangeable
## with a Boolean as an argument. Missing report fields stay unknown.
func _predicate(form:Variant,scope:Dictionary,rows:Array,depth:int,loops:int)->Dictionary:
	if not _spend():return {}
	if form is Array and form.size()==2 and form[0]=="not":
		var inner:=_predicate(form[1],scope,rows,depth,loops)
		if error!="":return {}
		return _value(["not",inner.code],"bool")
	if form is Array and form.size()==3 and form[0] in ["and","or"]:
		var left:=_predicate(form[1],scope,rows,depth,loops)
		if error!="":return {}
		var boundary:=rows.size()
		var right:=_predicate(form[2],scope,rows,depth,loops)
		if error!="":return {}
		return _logical(form[0],left,right,rows,boundary)
	var x:=_eval(form,scope,rows,depth,loops)
	if error!="":return {}
	var kind:=_base(x.kind)
	if kind=="bool":return x
	if kind in ["handle","nil"]:
		_optional(x,rows)
		_note("presence test on bound observation")
		return _value(["known",x.code],"bool")
	if VM.EXPR.SEQ.valid(kind):
		return _value([">",["count",x.code],0],"bool")
	if kind=="number":
		return _value(["!=",x.code,0],"bool")
	if where.is_empty():where={"actual_type":x.kind,"expects":"condition"}
	_fail("expected_condition")
	return {}


## A failed search can be tested only when the owner reports a concrete
## absence. An inaccessible or unavailable world must still fail.
func _optional(x:Dictionary,rows:Array)->void:
	if rows.is_empty() or not x.code is String:return
	var prior:Dictionary=rows.back()
	if prior.has("as") and x.code=="$"+prior["as"] and not prior.has("fail") and (prior.get("pick")=="nearest" or prior.get("tool") in ["find_surface","find_door"]):
		prior.optional=true


func _logical(fn:String,a:Dictionary,b:Dictionary,rows:Array,boundary:int)->Dictionary:
	if a.kind!="bool" or b.kind!="bool":
		if where.is_empty():where={"operator":fn,"left_type":a.kind,"right_type":b.kind}
		_fail("bad_expression")
		return {}
	if rows.size()==boundary:return _value([fn,a.code,b.code],"bool")
	# Validate both arms, but run right-hand observations only on demand.
	var conditional:=rows.slice(boundary)
	rows.resize(boundary)
	var slot:=_fresh("bool")
	_emit(rows,{"let":slot,"value":a.code})
	_emit(conditional,{"update":slot,"value":b.code})
	_emit(rows,{"if":"$"+slot if fn=="and" else ["not","$"+slot],"then":conditional})
	_note("short circuit right operand")
	return _value("$"+slot,"bool")


## A result name must identify a single *issued* value. Never resolve
## "target", "it", a pronoun, a singular from a list or an arbitrary
## nearest object. Require the next instruction to consume the named
## result. Another query that could supply it makes the alias ambiguous.
static func _key_of(row:Dictionary)->PackedStringArray:
	match row.op:
		"find_door":return PackedStringArray(["door","doorway"])
		"exit":return PackedStringArray(["exit"])
		"one","surface":
			var kind:Variant=row.args.get("kind")
			if not kind is String or kind=="any":return PackedStringArray()
			if row.op=="surface" and kind!="surface":return PackedStringArray([kind,"surface"])
			return PackedStringArray(["door","doorway"]) if kind=="door" else PackedStringArray([kind])
	return PackedStringArray()


func _bind_results(steps:Array,scope:Dictionary)->Array:
	var changed:=steps.duplicate()
	var seen:={}
	var counts:={}
	for sibling:Dictionary in steps:
		for symbol:String in _key_of(sibling):counts[symbol]=int(counts.get(symbol,0))+1
	for key:String in scope:
		if key.begins_with("@implicit_"):seen[key.trim_prefix("@implicit_")]=true
	for i in steps.size():
		var row:Dictionary=steps[i]
		var keys:=_key_of(row)
		if keys.is_empty():continue
		for name:String in keys:
			if name in seen or name in scope or row.has("bind") or row.has("fallback") or i+1==steps.size():continue
			var next:Dictionary=steps[i+1]
			if next.op not in ["go","face","hold","check","cross","release","sit","until"]:continue
			var supplied:Variant=next.get("args",{}).get("target")
			if not supplied is String or supplied!=name:continue
			if counts[name]!=1:continue
			changed[i]=row.duplicate()
			changed[i].bind=name
			changed[i].implicit=true
			_note("bind preceding "+name+" result")
			break
		for key:String in keys:seen[key]=true
	return changed


# Locals never rewrite a result slot, handle, fact, argument or caller
# variable. Each mutable source name has its own checked storage slot.
# The declaration is finalized once the possible writes have been typed.
func _declare_local(key:String,scope:Dictionary,rows:Array)->void:
	if key in scope or not PARSER.name_ok(key):_fail("bad_binding");return
	var name:=_fresh("nil")
	var declaration:={"local":name,"type":"nil"}
	scope[key]={"code":"$"+name,"kind":"nil","storage":declaration,"nullable":true}
	_emit(rows,declaration)


static func _common_kind(left:String,right:String)->String:
	if left=="list:nil" and right.begins_with("list:"):return right
	if right=="list:nil" and left.begins_with("list:"):return left
	return VM.ROLES.common(left,right)


func _store(row:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int)->void:
	var alias:String=row.bind
	var fresh:=not scope.has(alias)
	if fresh:_declare_local(alias,scope,rows)
	if error!="":return
	var local:Dictionary=scope[alias]
	if not local.has("storage"):_fail("immutable_binding");return
	var binding:Dictionary=local.storage
	if row.has("fallback"):
		var bare:=row.duplicate()
		bare.erase("fallback")
		var group:={"guard":true,"do":[],"fail":[]}
		_store(bare,scope.duplicate(),group["do"],depth+1,loops)
		_body(row.fallback,scope.duplicate(),group.fail,depth+1,loops)
		_emit(rows,group)
		return
	if row.op=="let" and row.value is String and row.value in ["none","null","nil"] and not scope.has(row.value):
		# A fresh VM local is null every time its declaration runs. Keep the
		# clear on reassignments, including those inside repeated branches.
		if not fresh:_emit(rows,{"update":binding.local,"clear":true})
		scope.erase("@"+alias)
		return
	var x:=_eval(row.value,scope,rows,depth,loops) if row.op=="let" else _operation(row,scope,rows,depth,loops,true,false)
	if error!="":return
	if x.is_empty() or x.kind in ["","recipe_list"]:_fail("bad_value");return
	_update_local(local,x,rows)
	scope.erase("@"+alias)


func _update_local(local:Dictionary,x:Dictionary,rows:Array)->void:
	var binding:Dictionary=local.storage
	var target:=_common_kind(local.kind,x.kind)
	if target.is_empty():
		if where.is_empty():where={"actual_type":x.kind,"expects":local.kind}
		_fail("binding_type")
		return
	binding.type=_base(target)
	if binding.type in ["handle","list"]:binding.origin="seat" if target in ["seat_pair","list:seat_pair"] else target.trim_prefix("list:")
	_types[binding.local]=binding.type
	_names[binding.local]=target
	local.kind=target
	if not rows.is_empty():
		var last:Dictionary=rows[-1]
		if last.has("as") and x.code is String and x.code=="$"+last["as"] and (last.get("pick")=="nearest" or last.tool in ["find_surface","find_door"]):
			last.optional=true
	# A dictionary .get() is allowed to return an absent value. Materialize
	# the optional lookup before assigning, like any other captured local.
	var result:=_pin(x,rows) if x.get("nullable",false) and x.code is String and x.code.contains(".") else x
	_emit(rows,{"update":binding.local,"value":result.code})


# Only a binding definitely written in both arms becomes visible after
# an if. A loop may have no iterations. A block may fail at its first call.
static func _guaranteed(body:Array)->Dictionary:
	var found:={}
	for item:Dictionary in body:
		if item.get("variable",false):found[item.bind]=true
		elif item.op in ["if","try"] and item.has("fallback"):
			var first:=_guaranteed(item.body)
			if item.has("success"):first.merge(_guaranteed(item.success))
			var other:=_guaranteed(item.fallback)
			for name:String in first:
				if name in other:found[name]=true
	return found


func _joined(row:Dictionary,scope:Dictionary,rows:Array)->void:
	if not row.has("fallback"):return
	var first:=_guaranteed(row.body)
	if row.has("success"):first.merge(_guaranteed(row.success))
	var other:=_guaranteed(row.fallback)
	for key:String in first:
		if key in other and key not in scope:_declare_local(key,scope,rows)


func _members(pair:Dictionary,rows:Array)->Dictionary:
	if "seat_members" not in _ops or pair.get("kind")!="seat_pair":_fail("expected_list");return {}
	if not pair.code is String:pair=_pin(pair,rows)
	if error!="":return {}
	var temp:=_fresh("list:seat")
	_emit(rows,{"tool":"seat_members","args":{"target":pair.code},"as":temp})
	effects[_ops.seat_members.effects]=true
	_note("enumerate the bound seat pair")
	return _value("$"+temp,"list:seat")


func _sequence_value(items:Array,scope:Dictionary,rows:Array,depth:int,loops:int)->Dictionary:
	if items.size()>VM.MAX_OPTIONS:_fail("collection_limit");return {}
	var element:=""
	var data:=[]
	for source:Variant in items:
		var value:=_eval(source,scope,rows,depth,loops)
		if error!="":return {}
		if element.is_empty():element=value.kind
		if element!=value.kind or element.begins_with("list:") or element=="recipe_list":_fail("collection_type");return {}
		data.append(value.code)
	return _value(["sequence",data],"list:"+(element if not element.is_empty() else "nil"))


func _edit_list(row:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int)->void:
	if not row.source is String or not scope.has(row.source) or row.has("fallback"):_fail("expected_list");return
	var seq:Dictionary=scope[row.source]
	if not seq.kind.begins_with("list:") or not seq.code is String or not seq.code.begins_with("$"):_fail("expected_list");return
	var target:String=seq.code.substr(1)
	var edit:={"sequence":target,"method":row.method}
	var element:String=seq.kind.trim_prefix("list:")
	if row.has("value"):
		var value:=_eval(row.value,scope,rows,depth,loops)
		if error!="":return
		var supplied:String=value.kind
		if row.method=="extend":
			if not supplied.begins_with("list:"):_fail("expected_list");return
			supplied=supplied.trim_prefix("list:")
		if supplied.begins_with("list:") or supplied in ["nil","recipe_list"]:_fail("collection_type");return
		if element=="nil" and row.method in ["extend","append"] and seq.has("storage"):
			element=supplied
			seq.kind="list:"+element
			seq.storage.type=_base(seq.kind)
			if seq.storage.type=="list":seq.storage.origin="seat" if element=="seat_pair" else element
			_types[target]=seq.storage.type
			_names[target]=seq.kind
		if supplied!=("number" if row.method=="pop" else element):_fail("collection_type");return
		edit.value=value.code
	if row.has("bind"):
		if row.method!="pop" or row.bind in scope or element=="nil":_fail("bad_binding");return
		edit["as"]=_fresh(element)
		scope[row.bind]=_value("$"+edit["as"],element)
	_emit(rows,edit)


# Only the first operation of a conditional can inherit its predecessor.
# Reaching a target dominates a pure test. A loop, guard, reassignment or
# any intervening instruction is a boundary, even when the local names match.
static func _before(scope:Dictionary,rows:Array)->Dictionary:
	if not rows.is_empty():return rows.back()
	if is_same(scope.get("@branch"),rows):return scope.get("@previous",{})
	return {}


static func _branch_scope(scope:Dictionary,rows:Array,child:Array)->Dictionary:
	var local:=scope.duplicate()
	local["@branch"]=child
	local["@previous"]=_before(scope,rows)
	return local


func _body(body:Array,scope:Dictionary,rows:Array,depth:int,loops:int)->void:
	if depth>VM.MAX_DEPTH:_fail("nesting_limit");return
	if body.size()>VM.MAX_WITH_VALUES:_fail("limit");return
	for row:Dictionary in _bind_results(body,scope):
		if not _spend():return
		if row.op=="edit_list":
			_edit_list(row,scope,rows,depth,loops)
			if error!="":return
			continue
		if row.op=="let" and row.value is Dictionary and row.value.has("sequence") and row.value.sequence.is_empty() and not scope.has(row.bind):
			_declare_local(row.bind,scope,rows)
			if error!="":return
			var local:Dictionary=scope[row.bind]
			local.kind="list:nil"
			local.storage.empty=true
			local.storage.type="seq_nil"
			_types[local.storage.local]="seq_nil"
			_names[local.storage.local]=local.kind
			continue
		if row.get("variable",false) or (row.has("bind") and row.op not in ["each","repeat"] and scope.get(row.bind,{}).has("storage")):
			_store(row,scope,rows,depth,loops)
			if error!="":return
			continue
		if row.has("bind"):
			if not PARSER.name_ok(row.bind):_fail("shadowed_binding");return
			if row.bind in scope:
				if row.op=="let" and scope[row.bind].get("writable",false):
					if row.has("fallback"):_fail("no_observation");return
					var val:=_eval(row.value,scope,rows,depth,loops)
					if error!="":return
					if val.kind!=scope[row.bind].kind:
						if where.is_empty():where={"actual_type":val.kind,"expects":scope[row.bind].kind}
						_fail("binding_type")
						return
					_emit(rows,{"update":str(scope[row.bind].code).trim_prefix("$"),"value":val.code})
					continue
				# Narrow a list with a programmer-specified selection. Do
				# not reinterpret a second lookup as the original identity.
				var rhs:Variant=row.get("value")
				if row.op!="let" or _base(scope[row.bind].kind)!="list" or not rhs is Dictionary or rhs.get("op") not in ["only","at"] or rhs.args[0]!=row.bind:
					_fail("shadowed_binding");return
				_note("explicit list selection into a fresh binding")
		match row.op:
			"if":
				var test:=_condition(row.test,scope,rows,depth,loops)
				if error!="":return
				if VM.EXPR.SEQ.valid(_base(test.kind)):test=_value([">",["count",test.code],0],"bool")
				if test.kind!="bool":_fail("expected_condition");return
				_joined(row,scope,rows)
				var branch:={"if":test.code,"then":[]}
				_body(row.body,_branch_scope(scope,rows,branch.then),branch.then,depth+1,loops)
				if row.has("fallback"):
					branch["else"]=[]
					_body(row.fallback,_branch_scope(scope,rows,branch["else"]),branch["else"],depth+1,loops)
				_emit(rows,branch)
			"try":
				_joined(row,scope,rows)
				var region:={"guard":true,"do":[],"fail":[]}
				var passed:=scope.duplicate()
				_body(row.body,passed,region["do"],depth+1,loops)
				if row.has("success"):
					region["then"]=[]
					_body(row.success,passed,region["then"],depth+1,loops)
				_body(row.fallback,scope.duplicate(),region.fail,depth+1,loops)
				_emit(rows,region)
			"each","repeat":
				var inner:=scope.duplicate()
				var source:Variant
				var kind:=""
				if row.op=="repeat":
					var n:=_eval(row.times,scope,rows,depth,loops)
					if n.get("kind")!="number":_fail("expected_quantity");return
					source={"times":n.code}
					kind="number"
				elif row["in"] is String and scope.get(row["in"],{}).get("kind")=="recipe_list":
					source=scope[row["in"]].code
					kind="recipe"
				elif row["in"] is Dictionary and row["in"].has("recipes"):
					source=row["in"]
					kind="recipe"
				else:
					var seq:=_eval(row["in"],scope,rows,depth,loops)
					if seq.get("kind")=="seat_pair":seq=_members(seq,rows)
					if seq.is_empty() or not VM.EXPR.SEQ.valid(_base(seq.kind)):_fail("expected_list");return
					if not seq.code is String:seq=_pin(seq,rows)
					source=seq.code
					kind=seq.kind.trim_prefix("list:")
				var name:=_fresh(kind)
				if row.has("bind"):inner[row.bind]=_value("$"+name,kind)
				var loop:={"for":name,"in":source,"do":[]}
				_body(row.body,inner,loop["do"],depth+1,loops+1)
				_emit(rows,loop)
			"break":
				if loops<1:_fail("outside_loop");return
				_emit(rows,{"break":true})
			"next":
				if loops<1:_fail("outside_loop");return
				_emit(rows,{"continue":true})
			"return":_fail("misplaced_return");return
			"done","ask","stop":
				if not _stack.is_empty() and row.op=="done":_fail("return_required");return
				_emit(rows,{"return":row.get("outcome","cancelled") if row.op=="stop" else row.op})
			"let":
				if row.has("fallback"):_fail("no_observation");return
				if row.value is Dictionary and row.value.has("notes"):
					var choices:Array=row.value.notes
					var allowed:Variant=_menu.get("capacity",_menu.get("cook",{})).get("recipe",[])
					# A plain list of names can be a menu, a set of observed
					# labels or a sequence of figures. Only actual recipe
					# identifiers enter the recipe iteration path.
					if choices.any(func(entry:Variant)->bool:return entry in scope or not allowed is Array or entry not in allowed):
						var items:=_sequence_value(choices,scope,rows,depth,loops)
						if error!="":return
						scope[row.bind]=_pin(items,rows)
						continue
					if not allowed is Array or choices.is_empty() or choices.size()>C.LIMIT:_fail("bad_choices");return
					for dish:Variant in choices:
						if dish not in allowed or choices.count(dish)!=1:_fail("bad_choices");return
					scope[row.bind]=_value({"recipes":choices.duplicate()},"recipe_list")
					continue
				var x:=_eval(row.value,scope,rows,depth,loops)
				if error!="":return
				scope[row.bind]=_pin(x,rows)
				if error!="":return
				if x.kind in ["number","bool"]:scope[row.bind].writable=true
			_:
				var query:Variant=row.get("args",{}).get("target") if row.op=="check" else null
				var reusable:bool=query is String and scope.has(query) and not scope[query].has("storage") and not row.has("fallback")
				var out:=_operation(row,scope,rows,depth,loops,row.has("bind") or reusable,false)
				if error!="":return
				if row.has("bind"):scope[row.bind]=out
				if row.get("implicit",false):scope["@implicit_"+row.bind]=true
				if reusable:scope["@"+str(query)]=out


func _pin(x:Dictionary,rows:Array)->Dictionary:
	if x.is_empty() or x.kind in ["","recipe"]:_fail("bad_value");return {}
	var name:=_fresh(x.kind)
	var save:={"let":name,"value":x.code}
	var copy:=_value("$"+name,x.kind)
	if x.get("nullable",false):
		save.nullable=true
		copy.nullable=true
	_emit(rows,save)
	return copy


# One list comprehension lowers to a checked loop, an optional test
# and a bounded append. The iteration variable is never exported.
func _gather(value:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int)->Dictionary:
	if depth>=VM.MAX_DEPTH:_fail("nesting_limit");return {}
	var source:=_eval(value["from"],scope,rows,depth,loops)
	if error!="":return {}
	if source.kind=="seat_pair":source=_members(source,rows)
	if error!="" or not source.kind.begins_with("list:"):_fail("expected_list");return {}
	if not source.code is String:source=_pin(source,rows)
	if error!="":return {}
	var name:=_fresh("list:nil")
	var empty:={"local":name,"type":"seq_nil","empty":true}
	var result:={"code":"$"+name,"kind":"list:nil","storage":empty}
	var element:String=source.kind.trim_prefix("list:")
	var key:=_fresh(element)
	var inner:=scope.duplicate()
	inner[value.gather]=_value("$"+key,element)
	inner.erase("@"+value.gather)
	inner["@output"]=result
	var loop:={"for":key,"in":source.code,"do":[]}
	var destination:Array=loop["do"]
	if value.has("test"):
		var check:=_eval(value.test,inner,destination,depth+1,loops+1)
		if error!="" or check.kind!="bool":_fail("expected_condition");return {}
		var branch:={"if":check.code,"then":[]}
		_emit(destination,branch)
		destination=branch.then
	_edit_list({"source":"@output","method":"append","value":value.value},inner,destination,depth+1,loops+1)
	if error!="":return {}
	_emit(rows,empty)
	_emit(rows,loop)
	_note("bounded comprehension")
	return _value(result.code,result.kind)


func _eval(value:Variant,scope:Dictionary,rows:Array,depth:int,loops:int)->Dictionary:
	if not _spend():return {}
	if value is String:
		if scope.has(value):return scope[value]
		if value in _facts:return _value(["fact",value],"bool")
		return _value(value,"name")
	if value is bool:return _value(value,"bool")
	if value is int or value is float:return _value(value,"number")
	var exp:=[]
	if value is Dictionary:
		if value.has("gather"):return _gather(value,scope,rows,depth,loops)
		if value.has("sequence") or value.has("notes"):return _sequence_value(value.get("sequence",value.get("notes",[])),scope,rows,depth,loops)
		if value.get("op")=="edit_list":_fail("effect_in_value");return {}
		if not value.has("op"):_fail("bad_value");return {}
		if value.op=="all" and value.args.keys()==["kind"] and value.args.kind is String and scope.get(value.args.kind,{}).get("kind")=="list:bool":
			return _value(["all_true",scope[value.args.kind].code],"bool")
		if value.op not in C.TERMS:return _operation(value,scope,rows,depth,loops,true,true)
		if value.op=="fact":
			if value.args[0] not in _facts:_fail("unknown_fact");return {}
			return _value(["fact",value.args[0]],"bool")
		exp=[value.op]+value.args
	elif value is Array:exp=value
	else:_fail("expected_value");return {}
	var fn:String=exp[0]
	if fn in ["==","!="]:
		var left_none:bool=exp[1] is String and exp[1] in ["null","none","nil"] and not scope.has(exp[1])
		var right_none:bool=exp[2] is String and exp[2] in ["null","none","nil"] and not scope.has(exp[2])
		if left_none and right_none:return _value(fn=="==","bool")
		if left_none or right_none:
			var candidate:=_eval(exp[2] if left_none else exp[1],scope,rows,depth,loops)
			if error!="":return {}
			if candidate.kind=="name" and candidate.code is String and not candidate.code.begins_with("$"):_fail("unknown_target");return {}
			if _base(candidate.kind)=="handle":_optional(candidate,rows)
			var present:=["known",candidate.code]
			_note("test for missing observation")
			return _value(["not",present] if fn=="==" else present,"bool")
	var a:=_eval(exp[1],scope,rows,depth,loops)
	if error!="":return {}
	if a.kind=="seat_pair" and fn in ["at","count","portion","copy_list","reversed_list"]:
		a=_members(a,rows)
		if error!="":return {}
	if fn=="known" and _base(a.kind)=="handle":_optional(a,rows)
	var code:Variant=[fn,a.code]
	var rhs_type:=""
	var nullable:=fn=="lookup"
	if nullable:fn="field"
	if fn=="at" and exp[2] is String and not scope.has(exp[2]) and a.kind in ["report","pantry"]:
		fn="field"
		_note("dictionary access on checked data")
	if fn=="field":
		if not exp[2] is String:_fail("bad_field");return {}
		if exp[2].begins_with("is_") and VM.EXPR.FIELDS.get(exp[2].trim_prefix("is_"))=="bool":
			exp=exp.duplicate()
			exp[2]=exp[2].trim_prefix("is_")
			_note("boolean field prefix")
		if a.kind not in ["report","pantry"] and _base(a.kind)=="handle" and exp[2] in VM.EXPR.FIELDS:
			if a.kind!="choice" and exp[1] is String and scope.has("@"+exp[1]):
				a=scope["@"+exp[1]]
				_note("field on explicitly inspected target")
			else:
				# A read of a known property is an actual inspect command.
				# It costs a call and can fail like any other observation.
				if "inspect" not in _menu:_fail("inspect_first");return {}
				if not a.code is String:a=_pin(a,rows)
				var previous:Dictionary=rows.back() if not rows.is_empty() else {}
				var temp:=""
				# choices() returns observations made when the menu was listed.
				# Reading fields on that record does not re-price it. Only an
				# explicit inspect(choice) is a fresh look at the same entry.
				var listed:bool=a.kind=="choice"
				if previous.get("tool")=="inspect" and previous.get("listed",false)==listed and previous.get("args",{}).get("target")==a.code and not previous.has("fail") and previous.has("as"):
					temp=previous["as"]
				else:
					temp=_fresh("report")
					var read:={"tool":"inspect","args":{"target":a.code},"as":temp}
					if listed:read.listed=true
					_emit(rows,read)
				a=_value("$"+temp,"report")
				_note("read listed fields" if listed else "inspect visible field")
		if a.kind not in ["report","pantry"]:_fail("inspect_first");return {}
		if not a.code is String:a=_pin(a,rows)
		code=a.code+"."+exp[2]
	elif fn=="portion":
		var bounds:=[]
		for part:Variant in exp[2]:
			if part==null:bounds.append(null);continue
			var x:=_eval(part,scope,rows,depth,loops)
			if x.get("kind")!="number":_fail("bad_slice");return {}
			bounds.append(x.code)
		code.append(bounds)
	elif exp.size()>2:
		var boundary:=rows.size()
		var b:=_eval(exp[2],scope,rows,depth,loops)
		if error!="":return {}
		if fn=="or" and a.kind.begins_with("list:") and b.kind=="list:nil" and b.code==["sequence",[]] and rows.size()==boundary:
			return _value(["or_empty",a.code],a.kind)
		if fn in ["and","or"]:return _logical(fn,a,b,rows,boundary)
		rhs_type=b.kind
		code.append(b.code)
	var kind:=VM.EXPR.new().check(code,_types,_facts)
	if kind=="":
		if where.is_empty():
			where={"operator":fn,"left_type":a.kind,"expression":str(exp).left(180)}
			if rhs_type!="":where.right_type=rhs_type
		_fail("bad_expression")
		return {}
	if fn in ["portion","copy_list","reversed_list"]:kind=a.kind
	if kind=="handle" and str(a.kind).begins_with("list:"):kind=a.kind.trim_prefix("list:")
	var result:=_value(code,kind)
	if nullable:result.nullable=true
	return result


static func _fits(actual:String,wanted:String)->bool:
	if actual==wanted or (wanted=="seat" and actual=="seat_pair"):return true
	if wanted=="releasable":return actual in ["door","instrument"]
	if wanted=="person":return VM.ROLES.admits("person",actual)
	if wanted=="group":return actual=="list:guest"
	if wanted=="item":return actual in ["book","food","copy","drink","item"]
	if wanted=="object":return _base(actual)=="handle"
	if wanted=="physical":return _base(actual)=="handle" and actual not in ["batch","event","choice"]
	if wanted=="whole":return actual=="number"
	return false


func _arg(raw:Variant,slot:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int,key:String)->Variant:
	var rule:Variant=slot.domain
	if raw is String and not scope.has(raw) and (key in ["place","to"] or slot.type=="place"):
		var address:=CIVIC.exact(raw)
		if address!="" and address!=raw and address in _menu.get("find_place",{}).get("place",[]):
			_note("exact public address")
			raw=address
	if rule is Dictionary and rule.has("series"):
		if raw is Dictionary and raw.has("notes") and raw.notes.all(func(x:Variant)->bool:return x is String and not scope.has(x)):
			if raw.notes.is_empty() or raw.notes.size()>int(rule.limit):_fail("collection_limit");return null
			for item:String in raw.notes:
				if item not in rule.series:_fail("unknown_"+key);return null
			return raw.notes.duplicate()
		var seq:=_eval(raw,scope,rows,depth,loops)
		if error!="":return null
		if seq.kind!="list:name":_fail("expected_name_list");return null
		if not seq.code is String:seq=_pin(seq,rows)
		return seq.code if error=="" else null
	if rule is Dictionary and rule.get("notes") is Array and raw is Dictionary and raw.has("notes"):
		var notes:=[]
		for k:String in raw.notes:
			var note:=k if k=="rest" else k.to_upper()
			if note not in rule.notes and note.length()==2 and note[1]=="4" and note[0] in "ABCDEFG" and note[0] in rule.notes:
				_note("fourth-octave pitch spelling")
				note=note[0]
			if note not in rule.notes:_fail("unknown_note");return null
			notes.append(note)
		return notes
	# Literal enums take precedence over facts with the same name, e.g.
	# awake in one(pony,awake). A variable can only fill a typed slot.
	if rule is Array and (raw is String or raw is float or raw is int):
		if raw in rule:return raw
		if raw is float and floorf(raw)==raw and int(raw) in rule:return int(raw)
	if rule is Dictionary and rule.has("open"):
		if raw is String and not scope.has(raw) and VM.identifier(raw):return raw
		var word:=_eval(raw,scope,rows,depth,loops)
		if error=="" and word.kind!="name":_fail("expected_name")
		if error=="" and not word.code is String:word=_pin(word,rows)
		return word.code if error=="" else null
	if rule is String and rule=="handle" and raw is String and not scope.has(raw):
		# A word here is a direction. Only the game's own search turns it
		# into a target, and it can come back with nothing.
		if slot.type=="place" and raw in _menu.get("find_place",{}).get("place",[]):
			raw={"op":"place","args":{"place":raw}}
			_note("resolve named destination")
		elif slot.type in ["physical","object","person"] and raw=="player" and "player" in _menu.get("find",{}).get("kind",[]):
			raw={"op":"one","args":{"kind":"player"}}
			_note("observe the specified player")
	var x:=_eval(raw,scope,rows,depth,loops)
	if error!="":return null
	if rule is Array:
		if key=="recipe" and x.kind=="recipe":return x.code
		if x.kind=="name" and x.code in rule:return x.code
		_fail("unknown_"+key)
		return null
	if rule is Vector2:
		if x.kind!="number":_fail("expected_number");return null
		if slot.type=="whole" and x.code is float and x.code!=floorf(x.code):_fail("fractional_quantity")
		return x.code
	if rule not in ["group","handle"]:_fail("unsupported_slot");return null
	var kind:String=slot.type if slot.type!="" else "object"
	if not _fits(x.kind,kind):_fail("expected_"+kind);return null
	if not x.code is String:
		x=_pin(x,rows)
		if error!="":return null
	return x.code


func _operation(row:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int,want:bool,nested:bool)->Dictionary:
	if not _spend():return {}
	var name:String=row.op
	if name in _functions:return _custom(row,scope,rows,depth,loops,want,nested)
	if name=="offer" and "offer" in _ops and row.args.get("guest") is String and scope.get(row.args.guest,{}).get("kind")=="list:guest":
		# An explicitly named, typed group means each guest in that
		# exact set. Reject a short batch instead of choosing recipients.
		if want or nested or row.has("fallback") or row.args.size()!=2 or not row.args.has("batch"):_fail("ambiguous_offer");return {}
		var spec_group:Dictionary=_ops.offer
		if not "?group" in _menu.get("offer_portion",{}):_fail("expected_person");return {}
		var batch:Variant=_arg(row.args.batch,spec_group.slots.batch,scope,rows,depth,loops,"batch")
		if error!="":return {}
		var group:Variant=scope[row.args.guest].code
		var guest:=_fresh("guest")
		var body:=[]
		_emit(body,{"tool":"offer_portion","args":{"batch":batch,"guest":"$"+guest,"group":group}})
		_emit(rows,{"for":guest,"in":group,"do":body})
		effects[spec_group.effects]=true
		_note("one offer per named guest with exact batch size")
		return {}
	if name=="find_door" and row.args.has("within") and not row.args.has("kind") and "one" in _ops:
		row=row.duplicate(true)
		row.args.kind="door"
		name="one"
		_note("bounded door search")
	if name not in _ops:_fail("unknown_block");return {}
	var spec:Dictionary=_ops[name]
	if row.has("verb") and not (row.args.get("target") is String and scope.has(row.args.target)):
		where={"word":row.verb}
		_fail("unknown_block")
		return {}
	if name=="use" and row.args.get("action") is String and row.args.action=="buy" and row.args.has("with_item") and not row.args.has("item") and spec.slots.has("item"):
		var goods:Variant=row.args.with_item
		if goods is String and not scope.has(goods) or goods is Array and goods.size()==3 and goods[0]=="field":
			row=row.duplicate(true)
			row.args.item=goods
			row.args.erase("with_item")
			_note("name the item to buy")
	for key:String in row.args.keys():
		# "where" can denote an explicit search location or a
		# filter. Never redirect a named movement or effect argument.
		var location_filter:=key=="where" and name in ["one","all","seats"]
		if key in row.get("labels",[]) and not location_filter:continue
		var word:Variant=row.args[key]
		var own:Dictionary=spec.slots.get(key,{})
		if not word is String or not own.get("domain") is Array or own.required or word in own.domain or scope.has(word) or word in _facts:continue
		var takers:Array=spec.slots.keys().filter(func(k:String)->bool:return k not in row.args and spec.slots[k].domain is Array and word in spec.slots[k].domain)
		if takers.size()!=1 or location_filter and takers[0] not in ["near","side","site"]:continue
		row=row.duplicate(true)
		row.args.erase(key)
		row.args[takers[0]]=word
		_note("word moved to the only argument that takes it")
	var called:=""
	if name in ["one","all"] and row.args.get("kind") is String and not scope.has(row.args.kind) and row.args.kind not in spec.slots.kind.domain:
		var expanded:=TERMS.resolve(row.args.kind,spec.slots)
		if expanded.is_empty() and not _binds(tree,row.args.kind):
			expanded={"kind":"thing","called":row.args.kind} if TERMS.named(row.args.kind,spec.slots) else TERMS.described(row.args.kind,spec.slots)
			if _binds(tree,expanded.get("called","")):expanded={}
			if not expanded.is_empty():_note("look for an object by name")
		if expanded.is_empty():
			_blame(name,"kind",spec.slots.kind.domain)
			_fail("unknown_kind")
			return {}
		row=row.duplicate(true)
		for key:String in expanded:
			if key!="kind" and key in row.args:_fail("conflicting_filter");return {}
			row.args[key]=expanded[key]
		if not expanded.has("called"):_note("separate registered kind and filters")
	if name in C.KEYWORDS and row.args.has("called"):
		# An own name narrows one kind of object. It never picks a person,
		# and a local variable is never read as somebody's name.
		var word:Variant=row.args.called
		if row.args.get("kind") not in TERMS.ROLES.NAMED+["thing"]:_fail("unknown_slot");return {}
		if not word is String or not VM.identifier(word) or scope.has(word) or _binds(tree,word):_fail("expected_name");return {}
		called=word
		row=row.duplicate(true)
		row.args.erase("called")
	if nested and spec.owner not in ["nearby","meeting_partner","mark_position","choices","agreed_site","survey","find","find_surface","find_seats","seat_members","inspect","find_place","find_exit","find_book","find_copy","find_item","find_surfaces","find_instrument","find_stove","find_wheel","find_door","guests","capacity","pantry","eligible","subject","loan_copy","struck","wielder","everyone"]:
		_fail("effect_in_value");return {}
	if name=="go" and row.args.get("target") is String and not scope.has(row.args.target):
		var point:String=row.args.target
		if point in _menu.get("find_place",{}).get("place",[]) and point not in _menu.get("find",{}).get("kind",[]):
			row=row.duplicate(true)
			row.args.target={"op":"place","args":{"place":point}}
			_note("look up the named walk target")
	# Inspecting a category and looking towards it are read-only or
	# gaze-only. Require exactly one visible match. A mutation or walk
	# needs an explicit target, selection or actual prior result.
	if name in ["check","face","go"] and row.args.get("target") is String:
		var label:String=row.args.target
		if not scope.has(label) and label not in _facts and not _binds(tree,label):
			var query:Dictionary={}
			if label in ["exit","outside"] and "exit" in _ops:
				query={"op":"exit","args":{}}
			elif name!="go" and label not in TERMS.PEOPLE and label not in _menu.get("find_place",{}).get("place",[]):
				if label in _menu.get("find",{}).get("kind",[]) and "all" in _ops:
					query={"op":"only","args":[{"op":"all","args":{"kind":label}}]}
				elif name=="check" and "surface" in _ops and label!="any" and label in _ops.surface.slots.get("kind",{}).get("domain",[]) and _ops.surface.slots.has("mode"):
					query={"op":"surface","args":{"kind":label,"mode":"measure"}}
			if not query.is_empty():
				row=row.duplicate(true)
				row.args.target=query
				_note("observe a named category")
	if name=="surface" and row.args.get("item") is String and not scope.has(row.args.item):
		var which:String=row.args.item
		if which in spec.slots.get("fit",{}).get("domain",[]) and row.args.get("fit",which) is String and row.args.get("fit",which)==which:
			row=row.duplicate(true)
			row.args.fit=which
			row.args.erase("item")
			_note("explicit size category")
	if name=="surface" and row.args.has("fit") and row.args.fit is String and scope.has(row.args.fit) and not row.args.has("item"):
		var supplied:Dictionary=scope[row.args.fit]
		if spec.slots.has("fit") and spec.slots.has("item") and _fits(supplied.kind,"item") and row.args.fit not in spec.slots.fit.domain:
			row=row.duplicate(true)
			row.args.item=row.args.fit
			row.args.erase("fit")
			_note("use the bound item for measurement")
	# Places and the player are registered reference points. Keep the
	# actual lookup and attach its issued reference to the later command.
	# No enum guessed from a display name, no hidden second query.
	var anchor:=""
	var anchor_key:="to" if name=="follow" else "near" if name in ["one","all","seats"] else ""
	if anchor_key!="" and row.args.has(anchor_key) and spec.slots.has(anchor_key):
		var raw:Variant=row.args[anchor_key]
		if raw is Dictionary or (raw is String and scope.has(raw)):
			var point:=_eval(raw,scope,rows,depth,loops)
			if error!="":return {}
			var label:=""
			if anchor_key=="to" and point.kind=="place":label=point.get("address","")
			elif anchor_key=="near" and point.kind=="player":label="player"
			if label.is_empty() or label not in spec.slots[anchor_key].domain or not point.code is String or not point.code.begins_with("$"):
				_fail("bad_reference_point")
				return {}
			anchor=point.code
			row=row.duplicate(true)
			row.args[anchor_key]=label
			_note("keep the checked reference point")
	var args:={}
	for key:String in spec.slots:
		var slot:Dictionary=spec.slots[key]
		if key in row.args:
			args[key]=_arg(row.args[key],slot,scope,rows,depth,loops,key)
			if error!="":
				_blame(name,key,slot.domain)
				return {}
			if slot.domain is Vector2 and (args[key] is float or args[key] is int) and not VM.interval(args[key],slot.domain) and _literal.is_empty():
				_literal={"call":name,"slot":key,"accepts":slot.domain}
		elif slot.required:
			_blame(name,key,slot.domain)
			_fail("missing_"+key)
			return {}
	if args.size()!=row.args.size():_fail("unknown_slot");return {}
	if called!="":args.called=called
	var out:String=spec.out
	if name in ["one","all"]:
		var kind:=VM.ROLES.observed(args.kind)
		out=("list:" if name=="all" else "")+kind
	if name=="guests":out="list:guest"
	if name=="seats" and args.get("party")==2:out="list:seat_pair"
	if want and out=="":_fail("no_result");return {}
	var op:={"tool":spec.owner,"args":args}
	if not anchor.is_empty():op.anchor=anchor
	if name=="one":op.pick="nearest"
	if name=="play" and args.has("notes") and args.notes.is_empty():_fail("empty_phrase");return {}
	if name=="cross":
		args.event="crossed"
		if not args.has("seconds"):args.seconds=35.
	if name=="until" and args.event=="crossed":_fail("bind_crossing");return {}
	# The standing point belongs to the chosen seat. Ask the ordinary
	# approach owner to reach it first, then let seating recheck this exact
	# target and occupant. A caller with no walk grant, or a local fallback
	# on the sit itself, keeps the strict in-reach behaviour.
	var reach_seat:bool=name=="sit" and "approach" in _menu and not row.has("fallback")
	if name=="hold" or reach_seat:
		var prior:=_before(scope,rows)
		if prior.get("tool")!="approach" or prior.get("args",{}).get("target")!=args.target or prior.has("fail"):
			if reach_seat:_note("approach the selected seat")
			_emit(rows,{"tool":"approach","args":{"target":args.target}})
	if row.has("fallback"):
		if row.fallback.size()==1 and row.fallback[0].op=="next":
			if loops<1:_fail("outside_loop");return {}
			op.fail="next"
		else:
			op.fail=[]
			_body(row.fallback,scope.duplicate(),op.fail,depth+1,loops)
	var value:={}
	if want:
		op["as"]=_fresh(out)
		value=_value("$"+op["as"],out)
		if name=="place":value.address=args.place
	effects[spec.effects]=true
	_emit(rows,op)
	return value


## Is this a variable anywhere in the program? Then it is never a noun,
## even where Python would call it undefined.
static func _binds(node:Variant,name:String)->bool:
	if node is Array:return node.any(func(x:Variant)->bool:return _binds(x,name))
	if not node is Dictionary:return false
	if node.get("bind") is String and node.bind==name or node.get("params") is Dictionary and node.params.has(name):return true
	return node.values().any(func(x:Variant)->bool:return _binds(x,name))


static func _assigns(body:Array,name:String)->bool:
	for step:Dictionary in body:
		if step.get("bind")==name and step.op not in ["each","repeat"]:return true
		for branch:String in ["body","fallback","success"]:
			if step.has(branch) and _assigns(step[branch],name):return true
	return false


func _custom(row:Dictionary,scope:Dictionary,rows:Array,depth:int,loops:int,want:bool,nested:bool)->Dictionary:
	var name:String=row.op
	if name in _stack or _stack.size()>=VM.MAX_DEPTH:_fail("recursive_block");return {}
	if row.has("fallback"):_fail("fallback_inside_custom");return {}
	var fn:Dictionary=_functions[name]
	if row.args.size()!=fn.params.size():_fail("bad_arity");return {}
	# A new local function with one unconditional final result can be
	# specialized from its statically checked expression. Never reinterpret
	# stored code or a signature supplied by another author.
	var infer:bool=fn.out=="" and _sources.has(name) and not fn.body.is_empty() and fn.body[-1].op=="return" and fn.body[-1].has("value")
	if want and fn.out=="" and not infer:_fail("return_type");return {}
	var locals:={}
	var typed:=false
	for key:String in fn.params:
		if key not in row.args:_fail("missing_parameter");return {}
		var x:=_eval(row.args[key],scope,rows,depth,loops)
		if error!="":return {}
		if fn.params[key]=="":
			# Specialize once, from the type of an explicit checked argument.
			# Reuse of the definition must agree on every subsequent call.
			if name not in _sources or not C.signature_type(x.kind):_fail("bad_parameter_type");return {}
			fn.params[key]=x.kind
			typed=true
			_note("inferred parameter "+name+"."+key+" as "+C.type_label(x.kind))
		if fn.params[key]=="recipe" and x.kind=="name" and x.code is String:
			# This is the same ticket-local enum used by capacity and cook.
			# Never treat a made-up identifier or a dynamic string as a recipe.
			var allowed:Variant=_menu.get("capacity",_menu.get("cook",{})).get("recipe",[])
			if not allowed is Array or x.code not in allowed:_fail("unknown_recipe");return {}
			x=_value(x.code,"recipe")
		if not _fits(x.kind,fn.params[key]):_fail("bad_parameter_type");return {}
		locals[key]=x.duplicate()
		locals[key].erase("writable")
		locals[key].erase("storage")
	if typed:
		var header:String=_sources[name]
		var args:=PackedStringArray()
		for param:String in fn.params:args.append(param+" : "+C.type_label(fn.params[param]))
		_sources[name]=header.left(header.find("(")+1)+" "+" , ".join(args)+" "+header.substr(header.find(")"))
	_seen[name]=true
	_stack.append(name)
	var first:=rows.size()
	var body:Array=fn.body.duplicate()
	for key:String in fn.params:
		if not _assigns(body,key):continue
		# Assignment to a parameter writes to a fresh callee slot. A
		# shared list keeps Python's distinction between mutation and
		# rebinding. A scalar or object reference cannot alter its caller.
		var incoming:Dictionary=locals[key]
		locals.erase(key)
		_declare_local(key,locals,rows)
		if error!="":_stack.pop_back();return {}
		_update_local(locals[key],incoming,rows)
		_note("local parameter copy")
	var last:Dictionary=body.pop_back() if not body.is_empty() and body[-1].op=="return" else {}
	# Calls are inlined, not VM branches. Account for nested definitions
	# with _stack, and count actual branches/loops with the VM depth bound.
	_body(body,locals,rows,depth,0)
	var value:={}
	# Evaluate the result even if the call discards its value.
	if (fn.out!="" or infer) and last.has("value"):value=_eval(last.value,locals,rows,depth,0)
	_stack.pop_back()
	if error!="":return {}
	if infer:
		var result:String=value.get("kind","")
		if not C.signature_type(result):_fail("return_type");return {}
		# Sources are parsed token streams. Parameters are simple typed
		# names, so the first closing parenthesis ends the signature.
		var source:String=_sources[name]
		var close:=source.find(")")
		if close<0:_fail("return_type");return {}
		_sources[name]=source.insert(close+1," -> "+C.type_label(result))
		fn.out=result
		_note("inferred result "+name+" -> "+result)
	if (fn.out!="")!=last.has("value") or fn.out!="" and not _fits(value.get("kind",""),fn.out):_fail("return_type");return {}
	value=value.duplicate()
	value.erase("writable")
	value.erase("storage")
	if want and value.get("code") is String and value.code.begins_with("$") and value.kind not in ["recipe","recipe_list"]:
		value=_pin(value,rows)
	# Successful execution of a call is required before a revision
	# may be saved. A skipped branch cannot publish a new definition.
	var needs:={}
	var actions:={}
	_collect(rows.slice(first),needs,actions)
	if nested and not actions.is_empty():_fail("effect_in_value");return {}
	if name in _sources:
		var marker:=_fresh("bool")
		_emit(rows,{"let":marker,"value":true})
		markers[marker]=name
		proposals[name]={"version":1,"params":fn.params,"out":fn.out,"source":_sources[name],
			"needs":needs.keys(),"effects":actions.keys()}
	elif name in _skills:
		installed[name]={"author":_skills[name].author,"version":_skills[name].version}
		if _skills[name].has("source_id"):installed[name].source_id=_skills[name].source_id
	else:calls[name]=true
	return value


func _collect(rows:Array,needs:Dictionary,actions:Dictionary)->void:
	for row:Dictionary in rows:
		if row.has("tool"):
			needs[row.tool]=true
			for spec:Dictionary in _ops.values():
				if spec.owner==row.tool and spec.effects not in ["read","read current supplies"]:actions[spec.effects]=true
		for k:String in ["then","else","fail","do"]:
			if row.get(k) is Array:_collect(row[k],needs,actions)
