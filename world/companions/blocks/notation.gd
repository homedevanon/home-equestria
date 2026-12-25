extends RefCounted
## Local token repairs for a program that has already passed the channel
## boundary. No free-text search, object selection or world-state reads.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const START:=["","hb","blocks","hs","hoofscript",";","{","}","then","else","do"]
const TAIL:=["",";",")",",","}","]","else","otherwise","end","as","then","near","side","where","within","for","mode","->"]
const SHOW:=["exit","go","check","face","use","choices","hold","hover","follow","wait","delay","step","one","all","surface","seats","until","cross","survey","watch","cook"]
const TIME:=["hover","wait","delay","until","cross","watch"]
const DISTANCE:=["one","all","survey","step"]
var edits:=PackedStringArray()
var output:=PackedStringArray()
var quotes:={}
var _words:=PackedStringArray()
var _marks:={}
var _declared:={}
var _ops:={}
var _skip:={}
var _owner:={}
var _phrase:={}
var _places:=[]
var _replace:={}
var _links:={}


func _at(i:int)->String:
	return _words[i] if i>=0 and i<_words.size() else ""


func _note(label:String)->void:
	if not edits.has(label):edits.append(label)


func _context(menu:Dictionary)->void:
	var leads:={}
	for op:String in SHOW:
		var row:=C.describe(op,menu)
		if row.is_empty():continue
		_ops[op]=row
		var lead:String=row.words[0]
		if not leads.has(lead):leads[lead]=[]
		leads[lead].append(op)
	_places=menu.get("find_place",{}).get("place",[])
	var stack:=[]
	var verb:=""
	for i in _words.size():
		var prev:=_at(i-1)
		var word:=_at(i)
		if prev in START:
			verb=""
			if word in leads:
				var best:=0
				for op:String in leads[word]:
					var parts:PackedStringArray=_ops[op].words
					if parts.size()<=best or _words.slice(i,i+parts.size())!=parts:continue
					best=parts.size()
					verb=op
			if word=="follow" and _at(i+1)!="(" and _ops.has("follow"):verb=word
		if not verb.is_empty():_phrase[i]=verb
		if not stack.is_empty():_owner[i]=stack.back()
		if word in ["(","["]:
			stack.append(prev if word=="(" else "")
		elif word in [")","]"] and not stack.is_empty():stack.pop_back()


## Explicit object labels in target positions are searches. An
## unbound variable is not a label. Actions require a unique match
## unless the author supplied a selector such as find_nearest.
func named_target(owner:String,label:String)->String:
	if owner not in ["go","check","face","use","choices","hold"] or owner not in _ops:return ""
	var subtype:String=_ops[owner].slots.get("target",{}).get("type","")
	var query:=preload("res://world/companions/blocks/query_terms.gd").target(label,subtype,_ops,_places)
	if query.is_empty():return ""
	match query.op:
		"exit":return "exit()"
		"surface":
			if owner=="check":return "surface("+label+",mode=measure)"
		"one":
			if owner=="check":return "one("+label+")"
			if "all" in _ops:return "only(all("+label+"))"
	return ""


func _brackets(i:int)->void:
	# Accept documentation brackets only around a supplied slot, never
	# a list expression, index, melody, arbitrary program or omitted value.
	var compact:=_at(i-1) in ["(",","]
	var owner:String=_owner.get(i,"") if compact else _phrase.get(i,"")
	if not _ops.has(owner) or owner in _declared:return
	var end:=i+1
	while end<i+6 and end<_words.size() and _at(end)!="]":end+=1
	if _at(end)!="]" or end==i+1:return
	if compact and _at(end+1) not in [",",")"]:return
	var slots:Dictionary=_ops[owner].slots
	var label:=_at(i+1)
	var val:=_at(i+2)
	var keep:=false
	if compact:
		if end==i+4 and val in ["=",":"] and label in slots:
			keep=not slots[label].required and (C.VM.identifier(_at(i+3)) or _at(i+3).is_valid_float())
		elif end==i+2:
			keep=owner=="follow" and label in ["player","left","right","behind","loose","air","ground"]
			if owner in ["one","all","seats","survey","surface","step","wait","delay","until","cross","cook"]:
				for field:Dictionary in slots.values():
					if field.domain is Array and label in field.domain or field.domain is Vector2 and label.is_valid_float():keep=true
	else:
		# The word before the bracket must be part of this instruction.
		# A bracket after a bound name can also be an array access.
		if _at(i-1) in _declared or _at(i-2)=="as":return
		for field:Dictionary in slots.values():
			if field.prefix!=label or label=="" or field.required:continue
			if end==i+3 and (C.VM.identifier(val) or val.is_valid_float()):keep=true
			if end==i+4 and val.is_valid_float() and _at(i+3) in ["s","seconds","second","metres","meters","metre","meter","m"]:keep=true
			if end==i+5 and label=="where" and _at(i+3) in ["=","=="] and _at(i+4)=="true":keep=true
	if keep:
		_skip[i]=true
		_skip[end]=true
		_note("filled slot in optional brackets")


func _word_units(i:int)->void:
	var owner:String=_owner.get(i,"")
	if owner=="":owner=_phrase.get(i,"")
	var word:=_at(i)
	if not _ops.has(owner) or owner not in TIME+DISTANCE or not _at(i-1).is_valid_float() or _at(i+1) not in TAIL:return
	if i in _marks or word in _declared:return
	var before:=_at(i-2)
	if owner in TIME and word in ["s","sec","secs","second","seconds"]:
		if before not in ["hover","wait","delay","for","(",","] and not (before=="=" and _at(i-3)=="seconds"):return
	elif owner in DISTANCE and word in ["m","meter","meters","metre","metres"]:
		if before not in ["within","for",","] and not (before=="=" and _at(i-3) in ["within","metres"]) and (owner!="step" or before not in _ops.step.slots.direction.domain):return
	else:return
	_skip[i]=true
	_note("explicit unit of measure")


func _location(i:int)->void:
	if _at(i-1) not in ["to","place"] and not (_at(i-1)=="=" and _at(i-2)=="to") and not (_at(i-1)=="(" and _at(i-2) in ["lead","place","find_place"]):return
	if _at(i) in _declared or i in _marks:return
	for label:String in _places:
		var words:=label.split("_")
		if words.size()<2 or _words.slice(i,i+words.size())!=words:continue
		for j in range(1,words.size()):
			if _at(i+j) in _declared or _marks.has(i+j):return
		_replace[i]=label
		for j in range(1,words.size()):_skip[i+j]=true
		_note("exact registered place name")
		return


func _predicate(i:int)->void:
	if i in _marks or _at(i+1) not in ["=","=="] or _at(i+2)!="true":return
	var owner:String=_owner.get(i,"")
	var named:=owner in ["one","all"] and _at(i-1)=="," and _at(i+3) in [",",")","]"]
	if not named:
		owner=_phrase.get(i,"")
		if owner not in ["one","all"] or _at(i-1)!="where":return
	var choices:Variant=_ops.get(owner,{}).get("slots",{}).get("where",{}).get("domain")
	if not choices is Array or _at(i) not in choices:return
	if named:_links[i]=["where","="]
	_skip[i+1]=true
	_skip[i+2]=true
	_note("positive search filter")


func apply(words:PackedStringArray,quoted:Dictionary,declared:Dictionary,menu:Dictionary)->void:
	_words=words
	_marks=quoted
	_declared=declared
	_context(menu)
	for i in words.size():
		if i in _skip:continue
		if words[i]=="[":_brackets(i)
		if words[i] in ["s","sec","secs","second","seconds","metre","meter","metres","meters","m"]:_word_units(i)
		if words[i].is_valid_float() and i in _phrase and i not in _owner:
			var key:String=_phrase[i]
			if key=="wait" and _at(i-1)=="wait" or key=="step" and _at(i-1) in _ops.step.slots.direction.domain:
				_links[i]=["for"]
				_note("explicit duration or distance")
		_location(i)
		_predicate(i)
	for i in words.size():
		if i in _skip:continue
		if i in _links:output.append_array(PackedStringArray(_links[i]))
		if i in _marks:quotes[output.size()]=true
		output.append(_replace.get(i,words[i]))
