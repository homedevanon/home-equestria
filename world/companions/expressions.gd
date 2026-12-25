extends RefCounted
## Closed, typed expressions for HoofScript. Input is validated program data,
## never a source string evaluated by the engine. A missing observation
## propagates unknown, even under negation. It cannot become permission.
const SEQ:=preload("res://world/companions/sequence_values.gd")
const FOOD:=preload("res://world/food/food_catalog.gd")
const FIELDS := {
	"action":"name","available":"bool","allowed":"bool","thirsty":"bool","raining":"bool","stock":"number","need":"number","item":"name",
	"kind":"name","type":"name","name":"name","owner":"name","state":"name","side":"name","near":"name",
	"who":"name","holding":"name","holder":"name","using":"name","left_hand":"name","right_hand":"name",
	"outer":"name","top":"name","trousers":"bool","headwear":"name","footwear":"name",
	"affords":"name","changed":"bool","previous":"name","change":"name","hand":"name",
	"source":"name","activity":"name","area":"name","age":"number","expected":"bool",
	"recognized":"bool","witnessed":"bool","heard":"bool",
	"visible":"bool","reachable":"bool","free":"bool","fits":"bool","usable":"bool","supported":"bool",
	"locked":"bool","open":"bool","empty":"bool","occupied":"bool","paired":"bool",
	"borrowed":"bool","ready":"bool","held":"bool","mine":"bool","for_sale":"bool","edible":"bool",
	"drink":"bool","cold":"bool","hot":"bool","clean":"bool","wet":"bool","awake":"bool",
	"distance":"number","width":"number","depth":"number","height":"number",
	"capacity":"number","price":"number","count":"number","bites":"number","page":"number"}
# Raw counts, not a table of meals chosen by the interpreter.
# A pantry snapshot is a value with no actionable object reference.
const SUPPLIES:={"apple":"apple","carrot":"carrot","pear":"food:orchard-pear",
	"apricot":"food:apricot","strawberry":"food:strawberry","banana":"food:banana",
	"mushroom":"food:mushroom","butter":"food:butter","bread":"food:bread-loaf",
	"egg":"food:egg","flour":"food:flour","oats":"food:oats","spices":"food:spices"}
const MAX_DEPTH := 6
const MAX_TERMS := 32
const NUMBER_LIMIT := 1000000.
var _terms := 0


static func identifier(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length()>40: return false
	for c in value:
		if c not in "abcdefghijklmnopqrstuvwxyz0123456789_": return false
	return true


## An item can have a stock id and a shop label, such as apple and red_apple.
## Both are the same item. Nothing else is ever equal by resemblance.
static func same(a:Variant,b:Variant)->bool:
	return a==b or a is String and b is String and _label(a)==_label(b)


static func _label(word:String)->String:
	return FOOD.slug(word).replace("-","_") if FOOD.has(word) else word


static func _numeric(x: Variant) -> bool:
	return (x is int or x is float) and is_finite(x) and absf(x)<=NUMBER_LIMIT


func check(input: Variant, names: Dictionary, facts: Array, depth:=0) -> String:
	if depth==0: _terms=0
	_terms+=1
	if depth>MAX_DEPTH or _terms>MAX_TERMS: return ""
	if input is bool: return "bool"
	if _numeric(input): return "number"
	if input is String:
		if not input.begins_with("$"): return "name" if identifier(input) else ""
		var parts: PackedStringArray=input.substr(1).split(".")
		var kind: String=names.get(parts[0],"")
		if parts.size()==1: return kind
		if parts.size()==2 and kind=="pantry":
			return "number" if parts[1]=="space" or SUPPLIES.has(parts[1]) else ""
		if parts.size()!=2 or kind!="report": return ""
		return FIELDS.get(parts[1],"")
	if not input is Array or input.size()<2 or input.size()>3 or not input[0] is String: return ""
	if input[0]=="sequence":
		if input.size()!=2 or not input[1] is Array or input[1].size()>8:return ""
		var scalar_type:=""
		for part:Variant in input[1]:
			var t:=check(part,names,facts,depth+1)
			if t=="" or (scalar_type!="" and scalar_type!=t):return ""
			scalar_type=t
		return SEQ.container(scalar_type if scalar_type!="" else "nil")
	if input[0]=="fact":
		return "bool" if input.size()==2 and input[1] in facts else ""
	if input[0]=="failed":
		return "bool" if input.size()==2 and identifier(input[1]) else ""
	var a:=check(input[1],names,facts,depth+1)
	if a.is_empty(): return ""
	if input.size()==2:
		if input[0]=="lower" and a=="name":return "name"
		if input[0]=="or_empty" and SEQ.valid(a):return a
		if input[0]=="not" and a=="bool": return "bool"
		if input[0]=="one" and a=="handle": return "list"
		if input[0]=="count" and SEQ.valid(a): return "number"
		if input[0] in ["copy_list","reversed_list"] and SEQ.valid(a):return a
		if input[0] in ["total","lowest","highest"] and a=="seq_number":return "number"
		if input[0] in ["any_true","all_true"] and a=="seq_bool":return "bool"
		if input[0]=="only" and a=="list": return "handle"
		if input[0]=="known": return "bool"
		return ""
	if input[0]=="portion":
		if not SEQ.valid(a) or not input[2] is Array or input[2].size()!=3:return ""
		for v:Variant in input[2]:
			if v==null:continue
			if check(v,names,facts,depth+1)!="number" or (_numeric(v) and not SEQ.integer(v)):return ""
		if input[2][2]!=null and _numeric(input[2][2]) and input[2][2]==0:return ""
		return a
	var b:=check(input[2],names,facts,depth+1)
	if b.is_empty(): return ""
	match input[0]:
		"default":
			# Only an exposed field can have a type-matched display
			# default. Missing permission is never supplied by a script.
			if not input[1] is String or not input[1].begins_with("$") or not input[1].contains("."):return ""
			if input[1].get_slice(".",1) in ["allowed","available","visible","reachable","mine","owned","free","usable"]:return ""
			return a if a==b and a in ["name","bool","number"] else ""
		"==","!=": return "bool" if a==b and a in ["number","name","bool","handle"] else ""
		"and","or": return "bool" if a=="bool" and b==a else ""
		"<","<=",">",">=": return "bool" if a=="number" and b==a else ""
		"/","//","%":
			if a!="number" or b!="number" or _numeric(input[2]) and float(input[2])==0.0:return ""
			return "number"
		"+","-","*","min","max": return "number" if a=="number" and b==a else ""
		"at":
			if not SEQ.valid(a) or b!="number" or (_numeric(input[2]) and not SEQ.integer(input[2])):return ""
			return SEQ.element(a)
		"in":return "bool" if a==SEQ.element(b) or a=="name" and b=="name" else ""
		"position","occurrences":return "number" if b==SEQ.element(a) else ""
	return ""


static func project(handle: String, observed: Variant) -> Dictionary:
	var safe: Dictionary={"ref":handle}
	if not observed is Dictionary: return safe
	for name in observed:
		if not FIELDS.has(name): continue
		if name=="name" and observed.get("kind")!="animal":continue
		var value: Variant=observed[name]
		match FIELDS[name]:
			"bool":
				if value is bool: safe[name]=value
			"name":
				if identifier(value): safe[name]=value
			"number":
				if _numeric(value): safe[name]=value
	return safe


## Evaluated only for checked nodes. The local value table contains no nodes.
func read(input: Variant, names: Dictionary, facts: Dictionary, failure: String) -> Variant:
	if input is String and input.begins_with("$"):
		var parts: PackedStringArray=input.substr(1).split(".")
		var row: Variant=names.get(parts[0])
		if parts.size()==1: return row
		return row.get(parts[1]) if row is Dictionary and (FIELDS.has(parts[1]) or parts[1]=="space" or SUPPLIES.has(parts[1])) else null
	if not input is Array: return input
	var op: String=input[0]
	if op=="sequence":
		var values:=[]
		for entry:Variant in input[1]:
			var item:Variant=read(entry,names,facts,failure)
			if item==null:return null
			values.append(item)
		return values
	if op=="fact": return facts.get(input[1])
	if op=="failed": return failure==input[1]
	var a: Variant=read(input[1],names,facts,failure)
	if op=="known": return a!=null
	if op=="default":
		if a!=null:return a
		if not names.get(input[1].get_slice(".",0).substr(1)) is Dictionary:return null
		return read(input[2],names,facts,failure)
	if op=="or_empty":
		if a is Array:return [] if a.is_empty() else a
		if a==null and input[1] is String and input[1].begins_with("$") and names.has(input[1].substr(1)):return []
		return null
	if a==null: return null
	if op=="lower":return a.to_lower() if a is String and identifier(a) else null
	if op=="not": return not a if a is bool else null
	if op=="one": return [a] if a is String else null
	if op=="count": return a.size() if a is Array else null
	if op in ["copy_list","reversed_list"]:
		if not a is Array:return null
		var clone:Array=a.duplicate()
		if op=="reversed_list":clone.reverse()
		return clone
	if op in ["any_true","all_true","total","lowest","highest"]:
		if not a is Array or a.size()>8:return null
		if op in ["any_true","all_true"]:
			if not a.all(func(test:Variant)->bool:return test is bool):return null
			return true in a if op=="any_true" else false not in a
		var total:=0.
		for v:Variant in a:
			if not _numeric(v):return null
			total+=float(v)
			if not _numeric(total):return null
		if op=="total":return total
		if a.is_empty():return null
		return a.min() if op=="lowest" else a.max()
	if op=="portion":
		if not a is Array:return null
		var offsets:=[]
		for part:Variant in input[2]:
			if part==null:offsets.append(null);continue
			var v:Variant=read(part,names,facts,failure)
			if v==null:return null
			offsets.append(v)
		return SEQ.portion(a,offsets)
	if op=="only": return a[0] if a is Array and a.size()==1 and a[0] is String else null
	if op=="and" and a==false: return false
	if op=="or" and a==true: return true
	var b: Variant=read(input[2],names,facts,failure)
	if b==null: return null
	if op=="at":
		if not a is Array:return null
		var point:=SEQ.index(a.size(),b)
		return a[point] if point>=0 else null
	if op=="in":
		if b is String:return a in b
		return b.any(func(x:Variant)->bool:return same(a,x)) if b is Array else null
	if op=="occurrences":return a.count(b) if a is Array else null
	if op=="position":return a.find(b) if a is Array and b in a else null
	if op=="==": return same(a,b)
	if op=="!=": return not same(a,b)
	if op in ["and","or"]: return b if a is bool and b is bool else null
	if not _numeric(a) or not _numeric(b): return null
	var number := 0.
	match op:
		"<": return float(a)<float(b)
		"<=": return float(a)<=float(b)
		">": return float(a)>float(b)
		">=": return float(a)>=float(b)
		"+": number=float(a)+float(b)
		"-": number=float(a)-float(b)
		"*": number=float(a)*float(b)
		"/","//","%":
			if float(b)==0.:return null
			if op=="%":number=fposmod(float(a),float(b))
			elif op=="//":number=floorf(float(a)/float(b))
			else:number=float(a)/float(b)
		"min": number=minf(a,b)
		"max": number=maxf(a,b)
		_: return null
	return number if _numeric(number) else null
