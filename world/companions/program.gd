extends RefCounted
## Small, versioned data language. No Node access. A tool starts only after
## every branch and every reachable subroutine has passed the same checks.
const EXPR := preload("res://world/companions/expressions.gd")
var _expr := EXPR.new()
const ROLES:=preload("res://world/companions/target_roles.gd")
const VERSION := 1
## Pure, typed bindings do not dispatch game operations. Let a long
## calculation use up to 24 extra bindings while keeping the same cap
## over branches, loops, calls and commands, including all fallbacks.
const MAX_NODES := 40
const MAX_WITH_VALUES := 64
const MAX_DEPTH := 6
const MAX_WORK := 128
const MAX_CALLS := 32
const MAX_OPTIONS := 8
const MAX_BYTES := 6144
const INQUIRY_EVENTS:=["visitor_arrived","heard_sound"]
const EVENTS := ["manual", "free_morning", "shift_end", "home_arrival", "friend_arrived", "quiet", "after_trip", "book_found", "visitor_arrived", "heard_sound"]
## Moving the actor while it supplies physical door support would
## silently drop another person's crossing. No operation may do both.
const NEEDS_FREE_MOVEMENT := ["buy","give_item","approach","step","follow","regroup","lead","travel","fly_to","trick","sit","visit","go_home","go_to","go_to_bed","air_show","hover","lie_down","sit_down","stand","land","circle_over"]
const TARGET_EVENTS := ["free","occupied","open","empty","reachable","visible","ready","held"]
const TERMINAL := ["cancelled", "superseded", "permission_revoked", "declined", "save_failed",
	"receipt_pending", "invalid_decision", "limit", "unloaded_actor", "withdrawn"]
# Ordinary gameplay obstacles a group can recover from. A new or
# unknown result cannot silently route a plan into a different action.
const UNAVAILABLE := ["no_flight","none_seen","unavailable","busy","occupied","no_space","no_door","door_locked","too_narrow",
	"no_seats","no_surface","unreachable","too_far","seat_taken","no_table","out_of_reach","no_path",
	"out_of_stock","no_supply","not_available","not_visible","no_ingredients","timeout","no_room",
	"no_safe_landing","no_launch_space","no_clear_flight_path","takeoff_indoors","did_not_arrive","no_safe_footing"]
# A bound action can answer false only for an ordinary, observed
# obstacle. It can never convert an invalid grant, refusal, lost identity
# or save error to a value. Explicit error handlers take precedence.
const NEGATIVE_RESULTS:={
	"buy":["out_of_stock","unaffordable","counter_closed","no_counter_nearby"],
	"give_item":["out_of_reach","out_of_sight","no_space"]
}
const RETURNS := ["done", "ask", "later", "decline", "quiet", "cancelled"]
const HEADER := ["version", "goal", "steps", "save", "on", "preview", "once", "quietly"]
const WINDOWS:={"next_meeting":Vector2(0.,24.),"tomorrow_morning":Vector2(6.,11.),"tomorrow_afternoon":Vector2(12.,17.),"tomorrow_evening":Vector2(17.,22.)}
# Optional, local test observer. Absent in normal play. No value
# history or model text is retained in a routine or checkpoint.
var observe:Callable
var completed_blocks:={}
var call_markers:={}
var recoveries:=0
# Tool inputs and results have different contracts. Bindings only carry
# typed values. An effect or receipt is never a handle.
const RETURNS_LIST := ["find_seats","find_surfaces"]
const RETURNS_HANDLE := ["find_place","find_door","find_stove","find_book","find_copy",
	"find_wheel","find_item","find_instrument","sit","inspect"]
var _results := {}
var dependencies := {}
var code: Dictionary = {}
var last_reason := ""
# A failed last candidate is an outcome. Falling off the end of a loop
# must not publish a "working" routine until something else succeeds.
var _deferred_failure := ""
var successes := 0
var _stack: Array[Dictionary] = []
var _pending: Dictionary = {}
## Set by an explicit done(). The author ended the errand on purpose.
var released:=false
var _end := "invalid_decision"
var _tools: Dictionary
var _facts: Array
var _known: Dictionary
var _handles: Array
var _nodes := 0
var _instructions := 0
var _work := 0
var _calls := 0

static func identifier(value: Variant) -> bool:
	if not value is String or value.length() < 1 or value.length() > 40: return false
	for c in value:
		if c not in "abcdefghijklmnopqrstuvwxyz0123456789_": return false
	return true

static func fields(data: Dictionary, allowed: Array) -> bool:
	for key in data:
		if key not in allowed: return false
	return true

static func number(value: Variant, low: float, high: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= low and value <= high

# Tool domains are Vector2 (single precision on the standard build),
# while the language reads double precision. Recover the displayed
# decimal only if it encodes exactly the same endpoint. No epsilon.
static func endpoint(value:float)->float:
	if value==floorf(value):return value
	var decimal:=roundf(value*1000000.)/1000000.
	return decimal if Vector2(decimal,0.).x==value else value


static func interval(value:Variant,rule:Vector2)->bool:
	return number(value,endpoint(rule.x),endpoint(rule.y))


static func decode(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES: return {}
	var trimmed:=text.strip_edges()
	if trimmed.begins_with("HS") or trimmed.begins_with("hs"):
		return preload("res://world/companions/syntax.gd").new().compile(trimmed)
	# Malformed model text is an ordinary refusal, not an engine error.
	var parser:=preload("res://world/companions/authoring/json_field.gd").new()
	var record:Variant=parser.decode(trimmed)
	if parser.error!="" or not record is Dictionary:return {}
	if record.size()==1 and record.get("hs") is String:
		var code_text: String = record.hs.strip_edges()
		if not code_text.begins_with("HS ") and not code_text.begins_with("hs "): code_text="HS "+code_text
		return preload("res://world/companions/syntax.gd").new().compile(code_text)
	return record

func start(candidate: Variant, tools: Dictionary, predicates: Array, routines: Dictionary, handles: Array, extra_results := {}) -> String:
	_end = "invalid_decision"
	code = {}
	_stack.clear()
	_pending.clear()
	completed_blocks.clear()
	call_markers.clear()
	recoveries=0
	_nodes = 0
	_instructions = 0
	_work = 0
	_calls = 0
	last_reason = ""
	_deferred_failure = ""
	successes = 0
	dependencies.clear()
	_results = extra_results
	_tools = tools
	_facts = predicates
	_known = routines
	_handles = handles
	if not candidate is Dictionary or JSON.stringify(candidate).to_utf8_buffer().size() > MAX_BYTES: return "invalid_decision"
	var error := _check(candidate, [], 0)
	if not error.is_empty(): return error
	code = candidate.duplicate(true)
	_end = ""
	_push(code.steps, {})
	return ""

## A dry type check for reusable definitions. Parameters are symbolic
## locals. This path never pushes an execution frame or accepts handles.
func validate_body(body:Array,tools:Dictionary,facts:Array,results:Dictionary,types:Dictionary,kinds:Dictionary)->String:
	if not code.is_empty() or not _stack.is_empty() or _nodes!=0:return "already_started"
	if JSON.stringify(body).to_utf8_buffer().size()>MAX_BYTES:return "source_limit"
	_tools=tools
	_facts=facts
	_results=results
	_known={}
	_handles=[]
	return _check_block(body,types.duplicate(),0,0,[],kinds.duplicate())


func _check(data: Dictionary, chain: Array, depth: int) -> String:
	if data.get("version") != VERSION or not fields(data, HEADER): return "invalid_decision"
	if not data.get("preview", false) is bool: return "invalid_decision"
	for field in ["goal","save"]:
		if data.has(field) and not identifier(data[field]): return "bad_name"
	if data.has("on") and (not data.has("save") or data.on not in EVENTS): return "bad_event"
	if data.has("once"):
		if not chain.is_empty() or data.has("save") or data.has("on") or not data.once is String or not WINDOWS.has(data.once):return "bad_event"
		if not data.get("quietly",false) is bool:return "bad_event"
	elif data.has("quietly"):return "bad_event"
	if data.has("save"):
		if data.save in chain: return "cycle"
		dependencies[data.save] = true
		chain = chain + [data.save]
	var issue:=_check_block(data.get("steps"), {}, depth, 0, chain, {})
	if issue=="" and data.get("on","") in INQUIRY_EVENTS and not only_read(data.steps):return "permission_revoked"
	return issue

## Catch provably impossible targets before dispatching even the
## first instruction. Handles supplied by mods and external observations
## still use their registered schema and the ordinary runtime check.
const RETURNS_KIND:={"struck":"person","wielder":"person","everyone":"person","nearby":"person","meeting_partner":"pony","mark_position":"place","survey":"object","agreed_site":"site","choices":"choice","guests":"guest","loan_copy":"copy","watch_event":"event","cook":"batch","find_surface":"surface","find_surfaces":"surface","find_exit":"exit",
	"seat_members":"seat","find_seats":"seat","find_place":"place","find_door":"door","sit":"seat",
	"subject":"person","find_stove":"stove","find_instrument":"instrument","find_item":"item",
	"find_book":"copy","find_copy":"copy","find_wheel":"wheel"}
const EXPECTS:={"fly_to":"place","seat_members":"seat","release":"door","put_copy":"surface","subject":"event","set_out":"batch","sit":"seat","hold_open":"door","lead":"place","place":"surface"}


static func _provenance(value:Variant,kinds:Dictionary)->String:
	if value is String:return kinds.get(value,"")
	if value is Array and value.size()==2 and value[0]=="sequence" and value[1] is Array:
		var origin:=""
		for element:Variant in value[1]:
			var tag:=_provenance(element,kinds)
			if tag=="" or (origin!="" and tag!=origin):return ""
			origin=tag
		return origin
	if value is Array and value.size()>=2 and value[0] in ["at","one","only","copy_list","portion","reversed_list","or_empty"]:
		return _provenance(value[1],kinds)
	return ""


static func _result(tool:String,args:Dictionary,kinds:Dictionary)->String:
	if tool=="inspect":return _provenance(args.get("target"),kinds)
	if tool=="find" and args.get("kind") is String:
		return ROLES.observed(args.kind)
	return RETURNS_KIND.get(tool,"")


func _check_block(block: Variant, vars: Dictionary, depth: int, loops: int, chain: Array, kinds:Dictionary) -> String:
	if depth > MAX_DEPTH or not block is Array or block.is_empty(): return "bad_block"
	var held_target := ""
	for row in block:
		_nodes += 1
		if _nodes > MAX_WITH_VALUES or not row is Dictionary: return "limit"
		if not row.has("let"):
			_instructions += 1
			if _instructions > MAX_NODES: return "limit"
		var error := ""
		# Reject an unconditional conflict before starting any movement.
		# After a branch/call the live door owner resolves the actual path.
		if row.has("if") or row.has("for") or row.has("guard") or row.has("call"): held_target = ""
		if row.has("tool"):
			if not fields(row, ["tool","args","as","fail","pick","optional","anchor","listed"]) or not row.tool is String or not _tools.has(row.tool): return "unknown_tool"
			var args: Variant = row.get("args", {})
			if not args is Dictionary or not valid_args(args, _tools[row.tool], vars, _handles if chain.is_empty() else [],true): return "bad_arguments"
			if row.has("listed"):
				if row.tool!="inspect" or not row.listed is bool or not row.listed or _provenance(args.get("target"),kinds)!="choice":return "bad_arguments"
			if held_target != "" and row.tool in NEEDS_FREE_MOVEMENT:
				# Checking an approach to that exact held door can be
				# satisfied from the approved stance. Any other move
				# needs a release first.
				if row.tool!="approach" or args.get("target")!=held_target:return "release_door_first"
			if row.has("fail") or row.tool=="release" and _provenance(args.get("target"),kinds)!="instrument": held_target = ""
			elif row.tool=="hold_open": held_target = args.target
			if row.has("anchor"):
				if not row.anchor is String or not row.anchor.begins_with("$") or vars.get(row.anchor.substr(1))!="handle":return "bad_anchor"
				if row.tool=="follow":
					if not args.has("to") or _provenance(row.anchor,kinds)!="place":return "bad_anchor"
				elif row.tool not in ["find","find_seats"] or args.get("near")!="player" or _provenance(row.anchor,kinds)!="player":return "bad_anchor"
			if row.has("optional") and (row.optional!=true or not row.has("as") or row.has("fail") or
					not (row.tool=="find" and row.get("pick")=="nearest" or row.tool in ["find_surface","find_door"])):return "bad_selection"
			if row.has("pick") and (row.pick!="nearest" or row.tool!="find"):return "bad_selection"
			if row.tool=="wait_for" and args.get("event") not in ["arrived","crossed"] and ((args.get("event") in TARGET_EVENTS)!=args.has("target")): return "bad_arguments"
			if args.has("target"):
				var expects:String=EXPECTS.get(row.tool,"")
				if row.tool=="wait_for" and args.get("event")=="arrived":expects="place"
				if row.tool=="wait_for" and args.get("event")=="crossed":expects="door"
				var declared:=_provenance(args.target,kinds)
				if row.tool=="release" and declared=="instrument":expects="instrument"
				if row.tool=="send_pony" and not ROLES.admits("person",declared):return "bad_arguments"
				if row.tool=="circle_over" and not ROLES.spatial(declared):return "bad_arguments"
				if declared=="event" and row.tool not in ["inspect","subject"]:return "bad_arguments"
				if expects!="" and declared!="" and expects!=declared:return "bad_arguments"
			if row.tool in ["offer_copy","hand_back"] and _provenance(args.get("item"),kinds)!="copy":return "bad_arguments"
			if row.tool in ["offer_copy","accept_copy","hand_back","collect_return","call_pony","send_pony"] and _provenance(args.get("pony"),kinds)!="pony":return "bad_arguments"
			if row.tool=="find" and (not args.has("called") if args.get("kind")=="thing" else args.has("called") and args.get("kind") not in ROLES.NAMED):return "bad_arguments"
			if row.tool=="find" and args.get("where")=="trigger" and args.kind!="event":return "bad_arguments"
			if row.tool=="find" and args.has("side"):
				if args.get("kind") in ["event","person"] or args.get("where") in ["left","right","ahead","behind"]:return "bad_arguments"
			if row.tool=="find" and args.has("site"):
				if _provenance(args.site,kinds)!="site" or args.get("kind") not in ["plant","water_source","watering_can","station"]:return "bad_arguments"
			if row.tool=="use":
				var declared:=_provenance(args.target,kinds)
				var method:String=args.get("action","")
				if declared!="" and not ROLES.interaction(declared):return "bad_arguments"
				if method=="" and declared!="choice":return "ambiguous_action"
				# A verb read from the object's own list is checked at run time.
				var chosen:=method.begins_with("$")
				if not chosen and (method=="buy")!=(args.has("amount") and args.has("price")):return "bad_arguments"
				if not chosen and method!="buy" and (args.has("amount") or args.has("price") or args.has("item")):return "bad_arguments"
				if method in ["water","fill"] and not args.has("with_item"):return "bad_arguments"
				if method in ["borrow","return_tool","buy"] and args.has("with_item"):return "bad_arguments"
				if method in ["water","fill","borrow","return_tool"]:
					var expected:="plant" if method=="water" else "watering_can"
					if declared not in ["",expected,"choice","station","thing","object"]:return "bad_arguments"
					if args.has("with_item") and _provenance(args.with_item,kinds) not in ["","watering_can" if method=="water" else "water_source","station","thing","object"]:return "bad_arguments"
				for k:String in ["amount","price"]:
					if args.get(k) is float and floorf(args[k])!=args[k]:return "bad_arguments"
			if row.tool in ["cook","offer_portion"] and args.has("group") and _provenance(args.group,kinds)!="guest":return "bad_arguments"
			if row.tool in ["offer_portion","eligible"] and _provenance(args.get("guest"),kinds)!="guest":return "bad_arguments"
			if row.tool=="offer_portion" and _provenance(args.get("batch"),kinds)!="batch":return "bad_arguments"
			if row.tool in ["put_copy","take_copy"] and _provenance(args.get("item"),kinds)!="copy":return "bad_arguments"
			if row.tool=="cook" and args.get("servings") is float and args.servings!=floorf(args.servings):return "bad_arguments"
			if row.tool=="find_surface" and args.has("item") and args.has("fit"): return "bad_arguments"
			if row.has("fail"):
				if row.fail is Array: error = _check_block(row.fail, vars.duplicate(), depth+1, loops, chain,kinds.duplicate())
				elif row.fail != "next" or loops == 0: return "bad_fallback"
			if row.has("as"):
				if not identifier(row["as"]) or vars.has(row["as"]): return "bad_binding"
				var kind: String = _results.get(row.tool,"list" if row.tool in RETURNS_LIST else "handle" if row.tool in RETURNS_HANDLE else "")
				if row.tool=="inspect": kind="report"
				if row.tool=="wait_for": kind="bool"
				elif kind not in ["list","handle","report","pantry","number","bool"]: return "bad_binding"
				if row.has("pick"):kind="handle"
				vars[row["as"]] = kind
				kinds["$"+str(row["as"])]=_result(row.tool,args,kinds)
		elif row.has("sequence"):
			if not fields(row,["sequence","method","value","as"]) or not identifier(row.sequence):return "bad_collection"
			var target:String=vars.get(row.sequence,"")
			var inner_type:=EXPR.SEQ.element(target)
			var method:Variant=row.get("method")
			if inner_type.is_empty() or method not in ["append","extend","remove","pop","reverse","clear","sort"]:return "bad_collection"
			if method=="sort" and inner_type not in ["name","number","recipe"]:return "bad_collection"
			if row.has("value")!=(method in ["append","extend","pop","remove"]):return "bad_collection"
			if row.has("value"):
				var wanted_type:String="number" if method=="pop" else target if method=="extend" else inner_type
				if _expr.check(row.value,vars,_facts)!=wanted_type:return "bad_collection"
				if method=="pop" and (row.value is float or row.value is int) and not EXPR.SEQ.integer(row.value):return "bad_index"
				if method!="pop" and inner_type=="handle":
					var origin:=_provenance(row.value,kinds)
					if origin=="" or origin!=kinds.get("$"+row.sequence):return "bad_collection"
			if row.has("as"):
				if method!="pop" or not identifier(row["as"]) or vars.has(row["as"]):return "bad_binding"
				vars[row["as"]]=inner_type
				kinds["$"+row["as"]]=kinds.get("$"+row.sequence,"")
		elif row.has("local"):
			if not fields(row,["local","type","origin","empty"]) or not identifier(row.local) or vars.has(row.local):return "bad_binding"
			var token:Variant=row.get("type")
			if not token is String:return "bad_binding"
			if token not in ["nil","bool","number","name","handle","list","report","pantry","recipe"]:
				if not token.begins_with("seq_") or EXPR.SEQ.element(token) not in EXPR.SEQ.SCALARS:return "bad_binding"
			if row.has("empty") and (not row.empty is bool or row.empty!=true or not EXPR.SEQ.valid(token)):return "bad_binding"
			if token in ["handle","list"]:
				if not identifier(row.get("origin")):return "bad_binding"
				kinds["$"+row.local]=row.origin
			elif row.has("origin"):return "bad_binding"
			vars[row.local]=token
			kinds["&"+row.local]=token
			kinds["?"+row.local]=true
		elif row.has("let"):
			if not fields(row,["let","value","nullable"]) or not identifier(row.let) or vars.has(row.let): return "bad_binding"
			var scalar := _expr.check(row.get("value"),vars,_facts)
			if scalar.is_empty(): return "bad_expression"
			if row.has("nullable"):
				if not row.nullable is bool or not row.nullable or not row.value is String or not row.value.begins_with("$"):return "bad_expression"
				# A captured optional result can still be absent when it crosses
				# a function boundary. Only declared locals and other proven
				# optional copies qualify. Preserve the original target kind.
				var original:String=row.value.get_slice(".",0).substr(1)
				if row.value.contains("."):
					if vars.get(original) not in ["report","pantry"]:return "bad_expression"
				elif not kinds.has("?"+original) and not kinds.has("optional:"+original):return "bad_expression"
				kinds["optional:"+row.let]=true
			vars[row.let]=scalar
			kinds["$"+str(row.let)]=_provenance(row.value,kinds)
			if scalar in ["bool","number"]:kinds["&"+str(row.let)]=scalar
		elif row.has("update"):
			# Ordinary result slots and parameters remain immutable.
			if not identifier(row.update):return "bad_binding"
			var local_type:String=kinds.get("&"+str(row.update),"")
			if local_type=="" or vars.get(row.update)!=local_type:return "bad_binding"
			if row.has("clear"):
				if row.size()!=2 or not row.clear is bool or row.clear!=true or not kinds.get("?"+row.update,false):return "bad_binding"
			else:
				# An empty literal creates a new list. It has no entries that
				# could weaken the existing element type or handle provenance.
				if fields(row,["update","value"]) and EXPR.SEQ.valid(local_type) and row.get("value") is Array and row.value==["sequence",[]]:continue
				if not fields(row,["update","value"]) or _expr.check(row.get("value"),vars,_facts)!=local_type:return "bad_binding"
				if local_type in ["handle","list"]:
					var wanted:String=kinds.get("$"+row.update,"")
					var actual:=_provenance(row.value,kinds)
					if not ROLES.admits(wanted,actual):return "bad_binding"
		elif row.has("guard"):
			if not fields(row,["guard","do","fail","then"]) or not row.guard is bool or row.guard!=true or not row.get("fail") is Array:return "bad_guard"
			# Only a normal exit from the protected body can see its
			# results. Check the handler against the original bindings.
			var succeeded:=vars.duplicate()
			var origins:=kinds.duplicate()
			error=_check_block(row.get("do"),succeeded,depth+1,loops,chain,origins)
			if error.is_empty() and row.has("then"):
				error=_check_block(row["then"],succeeded,depth+1,loops,chain,origins)
			if error.is_empty() and not row.fail.is_empty():
				error=_check_block(row.fail,vars.duplicate(),depth+1,loops,chain,kinds.duplicate())
		elif row.has("for"):
			var source: Variant = row.get("in")
			var name: Variant = row["for"]
			if not fields(row, ["for","in","do"]) or not identifier(name) or vars.has(name): return "bad_loop"
			var inner := vars.duplicate()
			if source is Dictionary and source.size()==1 and source.get("recipes") is Array:
				if source.recipes.is_empty() or source.recipes.size()>MAX_OPTIONS:return "bad_loop"
				var allowed:Variant=_tools.get("capacity",_tools.get("cook",{})).get("recipe")
				if not allowed is Array:return "unknown_tool"
				for dish:Variant in source.recipes:
					if not identifier(dish) or dish not in allowed:return "bad_arguments"
				inner[name]="recipe"
			elif source is Dictionary and source.size()==1 and source.has("times"):
				if _expr.check(source.times,vars,_facts)!="number":return "bad_loop"
				if source.times is float or source.times is int:
					if not number(source.times,0,MAX_OPTIONS) or int(source.times)!=source.times:return "bad_loop"
				inner[name]="number"
			elif source is String and source.begins_with("$") and EXPR.SEQ.valid(vars.get(source.substr(1),"")):
				inner[name]=EXPR.SEQ.element(vars[source.substr(1)])
			else:return "bad_binding"
			var local:=kinds.duplicate()
			local["$"+str(name)]=_provenance(source,kinds)
			error = _check_block(row.get("do"), inner, depth+1, loops+1, chain,local)
		elif row.has("if"):
			if not fields(row, ["if","then","else"]): return "bad_condition"
			if row["if"] is String and row["if"] in _facts: pass
			elif _expr.check(row["if"],vars,_facts)!="bool": return "bad_condition"
			error = _check_block(row.get("then"), vars.duplicate(), depth+1, loops, chain,kinds.duplicate())
			if error.is_empty() and row.has("else"): error = _check_block(row["else"], vars.duplicate(), depth+1, loops, chain,kinds.duplicate())
		elif row.has("call"):
			if row.size() != 1 or not identifier(row.call) or not _known.has(row.call) or row.call in chain: return "unknown_routine"
			var routine: Variant = _known[row.call]
			if not routine is Dictionary or routine.get("save") != row.call: return "unknown_routine"
			error = _check(routine, chain, depth+1)
		elif row.has("return"):
			if row.size() != 1 or row["return"] not in RETURNS: return "bad_return"
		elif row.size()!=1 or loops==0 or not (row.get("continue")==true or row.get("break")==true): return "invalid_decision"
		if not error.is_empty(): return error
	return ""

## Rules are a short enum, a numeric interval, or an observation handle.
## Variables only stand for handles. The runner checks their kinds and
## current authority at dispatch. No string interpolation or property access.
static func valid_args(args: Dictionary, specs: Dictionary, vars: Dictionary, handles: Array,check_source:=false) -> bool:
	for key in specs:
		if not str(key).begins_with("?") and not args.has(key): return false
	for key in args:
		# Dot assignment by trusted local callers creates StringName keys.
		# Apply the same exact schema used by JSON strings to those keys.
		if not (key is String or key is StringName) or not identifier(str(key)): return false
		var value: Variant = args[key]
		var rule: Variant = specs.get(key, specs.get("?"+str(key)))
		if rule is Array:
			if check_source and key=="recipe" and value is String and value.begins_with("$") and vars.get(value.substr(1))=="recipe":continue
			# JSON numbers arrive as floats. Match integral numeric enums
			# exactly without converting text, booleans or fractions.
			if value is float and is_finite(value) and value==floor(value) and absf(value)<=2147483647.:
				if value not in rule and int(value) not in rule: return false
			elif value not in rule: return false
		elif rule is Dictionary and rule.has("open"):
			# Any plain name. The live object decides whether it knows it.
			if check_source and value is String and value.begins_with("$"):
				if EXPR.new().check(value,vars,[])!="name":return false
			elif not identifier(value):return false
		elif rule is Dictionary and rule.has("series"):
			if check_source and value is String and value.begins_with("$") and vars.get(value.substr(1))=="seq_name":continue
			if not rule.series is Array or not value is Array or value.is_empty() or value.size()>mini(MAX_OPTIONS,int(rule.limit)):return false
			for item:Variant in value:
				if not item is String or item not in rule.series:return false
		elif rule is Dictionary:
			if not rule.get("notes") is Array or not value is Array or value.is_empty() or value.size()>16: return false
			for note in value:
				if not note is String or note not in rule.notes: return false
		elif rule is Vector2:
			if check_source and (value is Array or value is String and value.begins_with("$")):
				if EXPR.new().check(value,vars,[])!="number":return false
				continue
			if not interval(value,rule): return false
		elif rule=="group":
			if check_source:
				if not value is String or not value.begins_with("$") or vars.get(value.substr(1))!="list":return false
			else:
				if not value is Array or value.is_empty() or value.size()>MAX_OPTIONS:return false
				for ref:Variant in value:
					if not ref is String or ref not in handles or value.count(ref)!=1:return false
		elif rule == "handle":
			if not value is String: return false
			if value.begins_with("$"):
				if vars.get(value.substr(1)) not in ["handle","report"]: return false
			elif value not in handles: return false
		else: return false
	return true

func _push(rows: Array, vars: Dictionary, kind := "block") -> void:
	_stack.append({"rows":rows, "index":0, "vars":vars, "kind":kind})

func _stop(reason: String) -> Dictionary:
	_end = reason
	_stack.clear()
	_pending.clear()
	return {"return":reason}

func _skip(kind: String) -> void:
	while not _stack.is_empty():
		var top: Dictionary = _stack.pop_back()
		if top.kind == kind: return

func next(facts: Dictionary) -> Dictionary:
	if not _end.is_empty(): return {"return":_end}
	if not _pending.is_empty(): return {"wait":true}
	while not _stack.is_empty():
		_work += 1
		if _work > MAX_WORK: return _stop("limit")
		var frame: Dictionary = _stack.back()
		if frame.index >= frame.rows.size():
			_stack.pop_back()
			# The handler is already out of scope. Failure, break, a
			# cancelled action or a return all unwind through other paths.
			if frame.has("success"):_push(frame.success,frame.vars)
			continue
		var row: Dictionary = frame.rows[frame.index]
		frame.index += 1
		if row.has("sequence"):
			var items:Variant=frame.vars.get(row.sequence)
			if not items is Array:return _stop("missing_value")
			for live:Dictionary in _stack:
				if is_same(live.get("iterating"),items):return _stop("collection_in_use")
			var argument:Variant=null
			if row.has("value"):
				argument=_expr.read(row.value,frame.vars,facts,last_reason)
				if argument==null:return _stop("missing_value")
			var change:=EXPR.SEQ.mutate(items,row.method,argument,MAX_OPTIONS)
			if change.has("reason"):return _stop(change.reason)
			if row.has("as"):frame.vars[row["as"]]=change.result
			if observe.is_valid():observe.call("collection",row.method,items.size())
		elif row.has("local"):
			frame.vars[row.local]=[] if row.get("empty",false) else null
		elif row.has("let"):
			var local: Variant = _expr.read(row.value,frame.vars,facts,last_reason)
			if local==null and not row.get("nullable",false): return _stop("missing_value")
			frame.vars[row.let]=local
			if call_markers.has(row.let):completed_blocks[call_markers[row.let]]=true
			if observe.is_valid():observe.call("value",row.let,local)
		elif row.has("update"):
			var updated:Variant=null
			if not row.has("clear"):
				updated=_expr.read(row.value,frame.vars,facts,last_reason)
				# Only an explicitly declared, absent local or optional
				# lookup may store None. Missing report data stays unknown.
				if updated==null and not (row.value is String and row.value.begins_with("$") and frame.vars.has(row.value.substr(1))):return _stop("missing_value")
			# Iterations have already been stacked with isolated bindings.
			# Propagate only to frames inheriting the same lexical local.
			for i in range(_stack.size()-1,-1,-1):
				var target:Dictionary=_stack[i]
				if target.vars.has(row.update):target.vars[row.update]=updated
				if target.kind=="routine":break
			if observe.is_valid():observe.call("update",row.update,updated)
		elif row.has("guard"):
			_push(row["do"],frame.vars.duplicate(),"guard")
			_stack.back().handler=row.fail
			if row.has("then"):_stack.back().success=row["then"]
		elif row.has("for"):
			var source:Variant=row["in"]
			var choices:Variant
			if source is String:choices=frame.vars.get(source.substr(1))
			elif source.has("recipes"):choices=source.recipes
			else:
				var times:Variant=_expr.read(source.times,frame.vars,facts,last_reason)
				if not number(times,0,MAX_OPTIONS) or int(times)!=times:return _stop("bad_loop")
				choices=range(int(times))
			if not choices is Array or choices.size() > MAX_OPTIONS: return _stop("bad_result")
			if observe.is_valid():observe.call("for",row["for"],choices.size())
			var parent:=_stack.size()
			for i in range(choices.size()-1,-1,-1):
				var inner: Dictionary = frame.vars.duplicate()
				inner[row["for"]] = choices[i]
				_push(row["do"], inner, "iteration")
				_stack.back().parent=parent
				_stack.back().iterating=choices
		elif row.has("if"):
			var test: Variant = facts.get(row["if"]) if row["if"] is String and row["if"] in _facts else _expr.read(row["if"],frame.vars,facts,last_reason)
			# Missing is neither true nor false. A condition cannot
			# license the opposite action when observation failed.
			# Use known(field) to select an explicit recovery.
			if test==null and row.has("else"):return _stop("missing_value")
			if observe.is_valid():observe.call("if",row["if"],test)
			var branch: Array = row.then if test==true else row.get("else",[])
			if not branch.is_empty(): _push(branch, frame.vars.duplicate())
		elif row.has("break"):
			# The parent frame remains on the stack. Exit only this
			# loop, even when both the parent and child are iterations.
			while not _stack.is_empty() and _stack.back().kind!="iteration":_stack.pop_back()
			if _stack.is_empty():return _stop("bad_loop")
			_stack.resize(_stack.back().parent)
		elif row.has("continue"): _skip("iteration")
		elif row.has("call"): _push(_known[row.call].steps, {}, "routine")
		elif row.has("return"):
			if row["return"] != "done": return _stop(row["return"])
			released=true
			_skip("routine")
		else:
			_calls += 1
			if _calls > MAX_CALLS: return _stop("limit")
			var args: Dictionary = row.get("args",{}).duplicate()
			var via_report:=false
			for key in args:
				var spec:Dictionary=_tools[row.tool]
				var rule:Variant=spec.get(key,spec.get("?"+str(key)))
				# Decoding JSON turns an integer enum into a float. Return
				# the declared type to the owner after exact validation.
				if rule is Array and args[key] is float and is_finite(args[key]) and args[key]==floorf(args[key]) and absf(args[key])<=2147483647.:
					for member:Variant in rule:
						if member is int and member==args[key]:
							args[key]=member
							break
				elif rule is Vector2 and (args[key] is Array or args[key] is String):
					if args[key] is Array or str(args[key]).contains("."):
						_work+=1
						if _work>MAX_WORK:return _stop("limit")
					var amount:Variant=_expr.read(args[key],frame.vars,facts,last_reason)
					if amount==null:return _stop("missing_value")
					if not interval(amount,rule):return _stop("bad_arguments")
					if row.tool in ["cook","note"] and int(amount)!=amount:return _stop("bad_arguments")
					args[key]=amount
				elif rule is Dictionary and rule.has("open"):
					if not args[key].begins_with("$"):continue
					var word:Variant=_expr.read(args[key],frame.vars,facts,last_reason)
					if word==null:return _stop("missing_value")
					if not identifier(word):return _stop("bad_arguments")
					args[key]=word
				elif args[key] is String and args[key].begins_with("$"):
					var value: Variant = frame.vars.get(args[key].substr(1))
					if value is Dictionary:
						if key=="target":via_report=true
						value=value.get("ref")
					if rule is Dictionary and rule.has("series"):
						if not valid_args({key:value},{key:rule},{},[]):return _stop("bad_arguments")
						args[key]=value.duplicate()
						continue
					if rule is String and rule=="group" and value is Array:
						args[key]=value.duplicate()
						continue
					if rule is Array and value not in rule:return _stop("bad_arguments")
					if value==null:return _stop("missing_value")
					if not (value is String or value is int or value is float): return _stop("bad_result")
					args[key] = value
			var command:={"tool":row.tool,"args":args}
			if via_report:command.via_report=true
			if row.get("listed",false):command.listed=true
			if row.get("pick")=="nearest":command.nearest=true
			if row.has("fail") or _guarded_here():command.caught=true
			if row.has("anchor"):
				var ref:Variant=frame.vars.get(row.anchor.substr(1))
				if not ref is String:return _stop("missing_value")
				command.anchor=ref
			_pending = row
			return command
	return _stop("done" if _deferred_failure.is_empty() else _deferred_failure)

# Does an enclosing handler in this routine want to hear about a problem?
func _guarded_here()->bool:
	for i in range(_stack.size()-1,-1,-1):
		if _stack[i].kind=="routine":return false
		if _stack[i].kind=="guard":return true
	return false


# Reuse the normal bounded execution stack. Discard only unfinished
# frames inside the nearest guarded block. Earlier effects stay committed.
# Error handling cannot reach across a saved routine or restore a grant.
func _recover_group(tool:String,reason:String)->bool:
	if reason not in UNAVAILABLE:return false
	for i in range(_stack.size()-1,0,-1):
		var layer:Dictionary=_stack[i]
		if layer.kind=="routine":return false
		if layer.kind!="guard":continue
		var handler:Array=layer.handler
		_stack.resize(i)
		_deferred_failure=reason
		if observe.is_valid():observe.call("failure",tool,reason)
		if not handler.is_empty():_push(handler,_stack.back().vars.duplicate())
		return true
	return false


func receive(result: Dictionary) -> void:
	if _pending.is_empty() or _stack.is_empty(): return
	var frame: Dictionary = _stack.back()
	var row := _pending
	_pending = {}
	# Only a query with an explicit fallback treats an empty result as
	# failure. Ordinary loops still observe a perfectly valid empty list.
	if row.tool=="find" and result.get("status")=="ok" and result.get("value") is Array:
		if row.has("pick"):
			if result.value.is_empty():result={"status":"failed","reason":"none_seen"}
			elif result.value.size()>MAX_OPTIONS or not result.value[0] is String:
				_stop("bad_result")
				return
			else:result={"status":"ok","value":result.value[0]}
		elif row.has("fail") and result.value.is_empty():result={"status":"failed","reason":"none_seen"}
	if result.get("status") == "ok":
		successes += 1
		_deferred_failure = ""
		if row.has("as"):
			var value: Variant=result.get("value")
			if row.tool=="wait_for": value=true
			if _results.get(row.tool)=="number" and not number(value,0,EXPR.NUMBER_LIMIT):
				_stop("bad_result")
				return
			if _results.get(row.tool)=="bool" and not value is bool:
				_stop("bad_result")
				return
			if row.tool=="pantry":
				if not value is Dictionary:
					_stop("bad_result")
					return
				var snapshot:={}
				for k in EXPR.SUPPLIES.keys()+["space"]:
					if not number(value.get(k),0.,8. if k=="space" else 32.) or int(value[k])!=value[k]:
						_stop("bad_result")
						return
					snapshot[k]=int(value[k])
				value=snapshot
			if row.tool=="inspect":
				if not value is String: _stop("bad_result"); return
				value=EXPR.project(value,result.get("report"))
			if value is Array:
				if value.size()>MAX_OPTIONS or not value.all(func(x:Variant)->bool:return x is String):
					_stop("bad_result")
					return
				value=value.duplicate()
			frame.vars[row["as"]]=value
			if observe.is_valid():observe.call(row.tool,row["as"],value)
		return
	recoveries+=1
	last_reason = str(result.get("reason","failed"))
	if observe.is_valid() and row.has("fail"):observe.call("failure",row.tool,last_reason)
	# A timeout can be observed. Consent refusal and revocation still end
	# the run, even if a script tried to bind a result or catch the error.
	# Optional lookup is only for a concrete negative observation. Never
	# convert an unavailable capability or revoked permission into false.
	if row.get("optional",false) and last_reason in ["none_seen","no_door","no_space","occupied","too_narrow"]:
		frame.vars[row["as"]]=null
		if observe.is_valid():observe.call("absent",row["as"],last_reason)
		return
	if last_reason=="timeout" and row.tool=="wait_for" and row.has("as") and not row.has("fail"):
		frame.vars[row["as"]]=false
		_deferred_failure=last_reason
	elif row.has("as") and not row.has("fail") and not _guarded_here() and last_reason in NEGATIVE_RESULTS.get(row.tool,[]) and _results.get(row.tool)=="bool":
		frame.vars[row["as"]]=false
		if observe.is_valid():observe.call(row.tool,row["as"],false)
		_deferred_failure=last_reason
	elif last_reason in TERMINAL:
		_stop(last_reason)
	elif not row.has("fail"):
		if not _recover_group(row.tool,last_reason):_stop(last_reason)
	elif row.fail is Array:
		_deferred_failure = last_reason
		_push(row.fail, frame.vars.duplicate())
	else:
		_deferred_failure = last_reason
		_skip("iteration")

## A look with no other effects can run beside one actual activity.
## No general second executor, calls into saved routines, leases or
## mutation tools. Checking the entire block includes the unused arms.
const SENSE:=["check_pantry","find_book","find_copy","find_instrument","departure","find_stove","find_wheel","mark_position","seat_members","find_seats","guests","eligible","pantry","capacity","choices","survey","find","find_door","find_exit","find_place","find_surface","inspect","subject","watch_event","loan_copy"]


static func only_read(rows:Array)->bool:
	var seen:=[false,false]
	return _view(rows,seen) and seen[1] and not seen[0]


## A deliberate glance at an observed subject is compatible with an
## information request. Every branch must still be observation or gaze.
## Autonomous investigations retain the separate pure read constraint.
static func inquiry_steps(rows:Array)->bool:
	var seen:=[false,false]
	return _view(rows,seen) and seen[1]


static func only_gaze(rows:Array)->bool:
	var seen:=[false]
	return _view(rows,seen) and seen[0]


static func _view(rows:Array,seen:Array)->bool:
	for item:Dictionary in rows:
		if item.has("tool"):
			if item.tool=="face":seen[0]=true
			elif item.tool not in SENSE:return false
			elif seen.size()>1:seen[1]=true
		elif item.has("call"):return false
		for key in ["then","else","do","fail"]:
			if item.get(key) is Array and not _view(item[key],seen):return false
	return true

