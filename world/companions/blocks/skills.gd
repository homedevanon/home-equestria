extends RefCounted
## Installed compositions supply code, never a grant. Trusted game/mod
## registration is outside the model channel. Only the existing parser
## and checked VM lower or execute these sources.
const PARSER:=preload("res://world/companions/blocks/parser.gd")
const C:=preload("res://world/companions/blocks/catalogue.gd")
const SOURCE:=preload("res://world/companions/blocks/source.gd")
const MAX_KNOWN:=32
const MAX_VISIBLE:=4
const MAX_BYTES:=2560
var entries:={}
var _continuations:={}
var _facts:Array=[]
var _results:Dictionary={}
var problem:=""

# This definition is intentionally editable as ordinary HoofScript.
# Every station choice is looked up and rechecked by the gameplay owner.
const TEND:="""BLOCKS
DEFINE tend_garden(plot:site) -> bool {
  WALK TO plot
  INSPECT plot AS before
  FIND ALL plant AT plot AS beds
  IF COUNT beds != before.count THEN ASK END
  IF before.thirsty AND NOT before.raining THEN
    FIND NEAREST watering_can WHERE available AT plot AS can OTHERWISE ASK
    USE can FOR borrow OTHERWISE ASK
    INSPECT can AS supply
    IF supply.count < before.need THEN
      FIND NEAREST water_source AT plot AS pump OTHERWISE ASK
      INSPECT pump AS source
      IF source.available THEN
        USE can FOR fill WITH pump OTHERWISE ASK
      ELSE
        USE can FOR return_tool
        ASK
      END
    END
    FOR EACH bed IN beds DO
      INSPECT bed AS plant_state
      IF plant_state.raining THEN BREAK END
      IF plant_state.thirsty THEN
        USE bed FOR water WITH can OTHERWISE NEXT
      END
    END
    USE can FOR return_tool
  END
  INSPECT plot AS after
  RETURN after.need == 0 OR after.raining
}"""


# One chosen recipe. The caller still owns when, how many, for whom,
# what to try next and whether to proceed when a batch comes up short.
const SHARE:="""BLOCKS
DEFINE share_batch(dish:recipe, limit:number, diners:list[guest]) -> number {
  IF limit < 0 OR limit > COUNT diners OR limit % 1 != 0 THEN ASK END
  SET amount TO min(limit,CAPACITY FOR dish)
  IF amount > 0 THEN
    TRY {
      COOK dish FOR amount GROUP diners MODE shared AS portions
    } ELSE { SET amount TO 0 } THEN { SET OUT portions }
  END
  RETURN amount
}"""


# A carried book and a displayed book require different steps. Each
# reference is reacquired after changing hands or support.
const RETURN_LOAN:="""BLOCKS
DEFINE return_loan(person:pony) -> bool {
  FIND BORROWED BOOK AS initial
  INSPECT initial AS report
  IF NOT report.held THEN
    PICK UP initial
  END
  FIND BORROWED BOOK AS current
  HAND BACK current TO person
  RETURN true
}"""


func setup(schema:Dictionary,facts:Array=[],results:Dictionary={})->bool:
	_facts=facts
	_results=results
	if schema.has("hand_back") and not register("game","return_loan",1,"Retrieve a reachable copy and give it back to its original lender.",RETURN_LOAN,schema):return false
	if not register("game","tend_garden",2,"Visit the plot, inspect, water only thirsty plants in dry weather and return the can.",TEND,schema):return false
	if schema.has("capacity") and schema.capacity.has("?mode"):
		if not register("game","share_batch",1,"Cook and set out up to limit portions for a guests() group. Returns count offered or zero when unavailable.",SHARE,schema):return false
	# A pending v1 visit already contains the approach and the checked,
	# expanded old body. Let it finish unchanged. A replacement, an
	# unregistered skill or a new invocation cannot use this exception.
	_continuations.tend_garden={"current":entries.tend_garden.duplicate(true),"versions":[1]}
	return true


func accepts_pin(name:String,pin:Dictionary,resuming:bool)->bool:
	var installed:Dictionary=entries.get(name,{})
	if installed.is_empty() or installed.author!=pin.get("author"):return false
	if installed.version==pin.get("version"):
		# First-party legacy saves only carry the known game version.
		# A mod can change its code without changing its version number.
		if installed.author=="game" and not pin.has("source_id"):return true
		return pin.get("source_id")==installed.source_id
	if not resuming or name not in _continuations:return false
	var rule:Dictionary=_continuations[name]
	return pin.get("version") in rule.versions and rule.current==installed


func register(author:String,name:String,version:int,purpose:String,source:String,schema:Dictionary)->bool:
	problem="registration"
	if not C.VM.identifier(author) or not PARSER.name_ok(name) or name in entries or entries.size()>=MAX_KNOWN:return false
	if C.known(name) or name in SOURCE.TASK_NAMES or name in C.VM.RETURNS:return false
	if name in preload("res://world/companions/authoring/operation_names.gd").LONG.values():return false
	if purpose.strip_edges()!=purpose:return false
	for ch in purpose:
		if ch.unicode_at(0)<32 or ch in "<>[]{}":return false
	if version<1 or version>1000000 or source.to_utf8_buffer().size()>MAX_BYTES or purpose.is_empty() or purpose.length()>128:return false
	var clean:=SOURCE.new()
	clean.normalize(source)
	if clean.error!="":return false
	var normalized:=clean.repair(schema)
	if clean.error!="":return false
	var parser:=PARSER.new()
	var ops:=C.list(schema)
	var raw:=parser.parse(normalized+";done",ops,{},name)
	if raw.is_empty() or raw.has("once") or raw.definitions.keys()!=[name] or raw.steps!=[{"op":"done"}]:return false
	var definition:Dictionary=raw.definitions[name]
	var info:={"author":author,"version":version,"name":name,"purpose":purpose,"original":source,
		"source":parser.sources[name],"params":definition.params,"out":definition.out,"needs":[],"effects":[],
		"max_calls":C.VM.MAX_CALLS,"max_work":C.VM.MAX_WORK,"max_items":C.VM.MAX_OPTIONS}
	var compiler:=preload("res://world/companions/blocks/compiler.gd").new()
	problem=compiler.check_definition(name,definition,schema,_facts,_results)
	if problem!="":return false
	info.needs=compiler.requirements.keys()
	info.effects=compiler.effects.keys()
	info.operations=compiler.cost
	info.source_id=info.source.sha256_text()
	entries[name]=info
	return true


func _offered(row:Dictionary,menu:Dictionary,reserved:Dictionary)->bool:
	return row.name not in reserved and row.needs.all(func(k:String)->bool:return menu.has(k))


func available(menu:Dictionary,reserved:Dictionary={})->Dictionary:
	var selected:={}
	for name:String in entries:
		var row:Dictionary=entries[name]
		if _offered(row,menu,reserved):selected[name]=row.duplicate(true)
	return selected


func describe(name:String,menu:Dictionary,reserved:Dictionary={})->Dictionary:
	var row:Dictionary=entries.get(name,{})
	return row.duplicate(true) if not row.is_empty() and _offered(row,menu,reserved) else {}


static func named(name:String,terms:PackedStringArray)->bool:
	if name in terms:return true
	if not "_" in name:return false
	var words:=name.split("_",false)
	if words.is_empty() or not words[0] in terms:return false
	for start in terms.size()-words.size()+1:
		if terms[start]==words[0] and terms.slice(start,start+words.size())==words:return true
	return false


func signatures(terms:PackedStringArray,menu:Dictionary,requested:="",reserved:Dictionary={})->PackedStringArray:
	var result:=PackedStringArray()
	var exact:=[]
	var related:=[]
	for name:String in entries:
		if requested!="" and requested!=name:continue
		if requested!="" or named(name,terms):exact.append(name)
		elif Array(name.split("_")).any(func(word:String)->bool:return word in terms):related.append(name)
	for name:String in exact+related:
		var row:Dictionary=entries[name]
		if not _offered(row,menu,reserved):continue
		var args:=PackedStringArray()
		for p:String in row.params:args.append(p+":"+C.type_label(row.params[p]))
		var signature:=name+"("+",".join(args)+")"
		if row.out!="":signature+="->"+C.type_label(row.out)
		result.append(signature+" v"+str(row.version)+" "+row.purpose)
		if result.size()>=MAX_VISIBLE:break
	return result
