extends RefCounted
## Private recipes for behaviour. Only the definition travels across a
## reload. A reference, permission, timer or subscription never does.
const C:=preload("res://world/companions/blocks/catalogue.gd")
const LANG:=preload("res://world/companions/blocks/parser.gd")
const MAX_COUNT:=8
const MAX_SIZE:=2048
var books:={}


func current(id:String)->Dictionary:
	var entries:Dictionary=books.get(id,{}).duplicate(true)
	for name:String in entries.keys():
		if entries[name].get("retired",false):entries.erase(name)
	return entries


## Old and retired names both shadow newly added builtins for this
## speaker. Keep an invalid or retired definition unavailable.
func reserve_names(id:String,menu:Dictionary)->void:
	for name:String in books.get(id,{}):
		if name in C.ADDITIONS:menu.erase(C.ACTIONS[name][1])


func generation(id:String,name:String)->int:
	return int(books.get(id,{}).get(name,{}).get("generation",0))


static func _valid(r:Variant)->bool:
	if not r is Dictionary or r.get("version")!=1 or not r.get("source") is String:return false
	if r.source.to_utf8_buffer().size()>MAX_SIZE or not r.get("params") is Dictionary or r.params.size()>5:return false
	if r.get("out")!="" and not C.signature_type(r.get("out")):return false
	if not r.get("needs") is Array or not r.get("effects") is Array:return false
	if r.needs.size()>C.VM.MAX_NODES or r.effects.size()>C.CONTRACTS.size():return false
	for p:Variant in r.params:
		if not p is String or not LANG.name_ok(p) or not C.signature_type(r.params[p]):return false
	for verb:Variant in r.needs:
		if not C.VM.identifier(verb):return false
	for effect:Variant in r.effects:
		if not effect is String or effect.length()>80:return false
	return true


func publish(id:String,entries:Dictionary)->bool:
	var next:Dictionary=books.get(id,{}).duplicate(true)
	for name:String in entries:
		var row:Dictionary=entries[name].duplicate(true)
		if not LANG.name_ok(name) or not _valid(row):return false
		if next.has(name):
			if next[name].get("retired")==true:return false
			var old:Dictionary=next[name].duplicate(true)
			if old.source==row.source:continue
			old.erase("previous")
			row.previous=old
		elif next.size()>=MAX_COUNT:return false
		row.generation=generation(id,name)+1
		next[name]=row
	if not next.is_empty():books[id]=next
	return true


func restore(raw:Variant)->void:
	books.clear()
	if not raw is Dictionary:return
	var aliases:=preload("res://world/names/id_alias.gd")
	for key:Variant in raw:
		if not key is String or key.length()>96 or not raw[key] is Dictionary:continue
		var id:=aliases.canon_id(key)
		for name:Variant in raw[key]:
			if not name is String or not LANG.name_ok(name) or (name in C.ACTIONS and name not in C.ADDITIONS):continue
			var row:Variant=raw[key][name]
			if not _valid(row) or not C.VM.number(row.get("generation"),1,1000000):continue
			if not books.has(id):books[id]={}
			if books[id].size()>=MAX_COUNT:break
			var entry:=_copy(row)
			if row.get("retired")==true:entry.retired=true
			if _valid(row.get("previous")):entry.previous=_copy(row.previous)
			books[id][name]=entry


static func _copy(row:Dictionary)->Dictionary:
	var out:={"version":1,"generation":int(row.get("generation",1)) if C.VM.number(row.get("generation"),1,1000000) else 1}
	for k:String in ["params","out","source","needs","effects"]:out[k]=row[k]
	return out.duplicate(true)


func signatures(id:String,active:Array,menu:Dictionary,terms:=PackedStringArray())->PackedStringArray:
	var lines:=PackedStringArray()
	var exact:=[]
	var related:=[]
	for name:String in books.get(id,{}):
		var row:Dictionary=books[id][name]
		if row.get("retired",false):continue
		if not row.needs.all(func(k:String)->bool:return menu.has(k)):continue
		if preload("res://world/companions/blocks/skills.gd").named(name,terms):exact.append(name)
		elif row.needs.any(func(k:String)->bool:return k in active):related.append(name)
	for name:String in exact+related:
		var row:Dictionary=books[id][name]
		var params:=PackedStringArray()
		for k:String in row.params:params.append(k+":"+C.type_label(row.params[k]))
		var label:=name+"("+",".join(params)+")"
		if row.out!="":label+="->"+C.type_label(row.out)
		lines.append(label)
		if lines.size()>=3:break
	return lines


func manage(id:String,name:String,action:String)->String:
	var current_entry:Dictionary=books.get(id,{}).get(name,{})
	if current_entry.is_empty():return "unknown_block"
	var revision:=generation(id,name)+1
	match action:
		"retire":current_entry.retired=true
		"restore":
			if current_entry.get("retired",false):current_entry.erase("retired")
			elif current_entry.has("previous"):
				var former:=_copy(current_entry)
				current_entry=_copy(current_entry.previous)
				current_entry.previous=former
			else:return "no_previous"
		_:return "invalid_decision"
	current_entry.generation=revision
	books[id][name]=current_entry
	return "ok"
