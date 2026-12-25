extends RefCounted
## Resolve a descriptive noun against the capabilities on this ticket.
## Exact registered names win. The parser never queries the scene or
## turns observations into an action. Ambiguity leaves the call invalid.
## Which person she means is hers to say. A bare noun never picks one.
const PEOPLE:=["pony","person","player","event","thing"]
const ROLES:=preload("res://world/companions/target_roles.gd")
## Conditions an inspection can show. A recent event is not one of them.
const STATES:=["free","open","occupied","reachable","mine","for_sale","edible","empty","awake","available","thirsty","wet","ready"]
## Words that say which one. A plain search can't honour them.
const WHICH:=["it","them","him","her","nearest","closest","other","another","next","last","first","second","same","my","your","this","that","unknown"]

static func _bits(words:PackedStringArray,slots:Dictionary)->Dictionary:
	if words.size()<2 or words.size()>3 or words[0] not in slots.kind.domain:return {}
	var fields:={"kind":words[0]}
	var options:Array=slots.get("where",{}).get("domain",[])
	var sides:Array=slots.get("side",{}).get("domain",[])
	for label:String in words.slice(1):
		if label.is_empty() or label not in options:return {}
		var field:="side" if label in sides else "where"
		if fields.has(field):return {}
		fields[field]=label
	return fields


static func resolve(phrase:String,slots:Dictionary)->Dictionary:
	if phrase in slots.kind.domain or not slots.has("where"):return {}
	if "__" in phrase:
		var pieces:=phrase.split("__")
		return _bits(pieces,slots)
	# Word boundaries must give exactly one registered kind and one
	# filter. Compound names such as held_item and for_sale stay whole.
	var words:=phrase.split("_")
	var found:={}
	for i in range(1,words.size()):
		var left:="_".join(words.slice(0,i))
		var right:="_".join(words.slice(i))
		for pair:PackedStringArray in [PackedStringArray([left,right]),PackedStringArray([right,left])]:
			var choice:=_bits(pair,slots)
			if choice.is_empty():continue
			if not found.is_empty() and found!=choice:return {}
			found=choice
	return found


## An object's own name, such as bell. An unknown word beside a known one
## is a condition the game can't check, so it isn't a name.
static func named(word:String,slots:Dictionary)->bool:
	if word.length()<3 or "thing" not in slots.kind.domain or word in slots.kind.domain:return false
	for part:String in word.split("_"):
		if part in WHICH or RegEx.create_from_string("[0-9]").search(part)!=null:return false
		for key:String in ["kind","where","side"]:
			if part in slots.get(key,{}).get("domain",[]):return false
	return true


## One registered condition or side beside an object's own name, such as
## awake dog. Any other describing word leaves the call invalid.
static func described(phrase:String,slots:Dictionary)->Dictionary:
	var found:={}
	for field:String in ["where","side"]:
		for label:String in slots.get(field,{}).get("domain",[]):
			if field=="where" and label not in STATES:continue
			for rest:String in [phrase.trim_prefix(label+"_"),phrase.trim_suffix("_"+label)]:
				if rest==phrase or not named(rest,slots):continue
				if not found.is_empty():return {}
				found={"kind":"thing","called":rest,field:label}
	return found


## The search a quoted object label stands for. Empty means it is
## no direction the game can follow, or it has more than one meaning.
static func target(word:String,type:String,ops:Dictionary,places:Array)->Dictionary:
	if type not in ["physical","object","door"] or word in places or "one" not in ops:return {}
	if type!="door" and word in ["outside","exit"]:return {"op":"exit","args":{}} if "exit" in ops else {}
	var slots:Dictionary=ops.one.slots
	var args:={"kind":word}
	if word in slots.kind.domain:
		return {} if word in PEOPLE or type=="door" and word!="door" else {"op":"one","args":args}
	if type=="door":return {}
	var ledge:Dictionary=ops.get("surface",{}).get("slots",{})
	if word!="any" and word in ledge.get("kind",{}).get("domain",[]):
		if ledge.has("mode"):args.mode="measure"
		return {"op":"surface","args":args}
	var phrase:=resolve(word,slots)
	if not phrase.is_empty():return {} if phrase.kind in PEOPLE else {"op":"one","args":phrase}
	return {"op":"one","args":args} if named(word,slots) or not described(word,slots).is_empty() else {}
