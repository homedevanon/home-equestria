extends RefCounted
## Convert text lore, never scripts, links, chat examples or a whole persona.
## Keep only fields whose effect can be reproduced locally.
const NAMES := preload("res://world/names/id_alias.gd")
const FILE_BYTES := 4 * 1024 * 1024
const ENTRIES := 2048
const KEY_LIMIT := 48
const LOGIC := ["any","not_all","none","all"]


static func failure(why: String) -> Dictionary:
	return {"error":why}


static func clean(value: Variant, length: int) -> String:
	if not value is String: return ""
	return value.strip_edges().left(length)


static func words(raw: Variant, viewers := false) -> Array:
	var out := []
	if raw is String: raw = Array(raw.split(",",false))
	if not raw is Array or raw.size()>KEY_LIMIT: return ["!"]
	var restricted: bool = viewers and not raw.is_empty()
	for part in raw:
		if not part is String or part.length()>96: return ["!"]
		var word := str(part).strip_edges()
		if word.is_empty(): continue
		if viewers:
			word = word.to_lower().replace(" ","_")
			if word.length()>64 or not word.is_valid_identifier(): return ["!"]
			word = NAMES.canon_id(word)
			if word.is_empty(): return ["!"]
		elif word=="!" or word.begins_with("/") and word.count("/")>1:
			# Pattern keys are deliberately unsupported. Never turn an
			# exclusion into an unconditionally active entry.
			return ["!"]
		if word not in out: out.append(word)
	if restricted and out.is_empty(): return ["!"]
	return out


static func _integer(value: Variant, low: int, high: int, fallback: int) -> int:
	if value is String and value.is_valid_int(): value = value.to_int()
	if not (value is int or value is float) or not is_finite(value): return fallback
	return clampi(int(value),low,high)


static func blank() -> Dictionary:
	return {"title":"New entry","keys":[],"secondary":[],"logic":"any","enabled":true,
		"constant":false,"exact":true,"case":false,"order":100,"text":"","viewers":[]}


static func entry(raw: Variant) -> Dictionary:
	if not raw is Dictionary: return {}
	var ext: Variant = raw.get("extensions",{})
	if not ext is Dictionary: return {}
	var content: Variant = raw.get("content",raw.get("text",raw.get("value","")))
	if not content is String or content.length()>12000 or content.strip_edges().is_empty(): return {}
	var primary := words(raw.get("key",raw.get("keys",raw.get("triggers",raw.get("keywords",[])))))
	var second := words(raw.get("keysecondary",raw.get("secondary_keys",raw.get("secondary",[]))))
	var viewers := words(raw.get("viewers",[]),true)
	if "!" in primary or "!" in second or "!" in viewers: return {}
	# A missing or empty top-level flag must never mask an extension filter.
	var suppress := false
	for layer: Dictionary in [raw,ext]:
		var restricted: Variant = layer.get("characterFilter")
		if restricted!=null:
			if not restricted is Dictionary: return {}
			for field: String in ["names","tags"]:
				var ids: Variant = restricted.get(field,[])
				if not ids is Array or not ids.is_empty(): return {}
		var randomize: Variant = layer.get("useProbability",false)
		if not randomize is bool: return {}
		if randomize:
			var chance: Variant = layer.get("probability",raw.get("probability",ext.get("probability",100)))
			if chance is String and chance.is_valid_int(): chance=chance.to_int()
			if not (chance is int or chance is float) or chance not in [0,100]:return {}
			if chance==0:suppress=true
		if layer.get("vectorized",false)!=false or layer.get("use_regex",false)!=false: return {}
		if layer.get("outletName","") not in ["",null] or layer.get("position") in [7,"outlet"]: return {}
	for key in ["disable","enabled","constant","selective","case_sensitive","caseSensitive","case","exact","matchWholeWords"]:
		if raw.get(key)!=null and not raw[key] is bool: return {}
	var always: bool = raw.get("constant",false)==true
	if not always and primary.is_empty(): return {}
	var logic: Variant = raw.get("logic",raw.get("selectiveLogic",ext.get("selectiveLogic",0)))
	if logic not in LOGIC:
		if logic is float and logic!=floorf(logic):return {}
		var logic_id := _integer(logic,-1,4,-1)
		if logic_id<0 or logic_id>=LOGIC.size(): return {}
		logic = LOGIC[logic_id]
	if raw.get("selective")==false: second=[]
	var title := clean(raw.get("comment",raw.get("name",raw.get("title",""))),80)
	if title.is_empty(): title="Always active" if primary.is_empty() else str(primary[0]).left(80)
	var exact: Variant = raw.get("exact",raw.get("matchWholeWords",ext.get("match_whole_words",ext.get("matchWholeWords",true))))
	var sensitive: Variant = raw.get("case",raw.get("case_sensitive",raw.get("caseSensitive",ext.get("case_sensitive",false))))
	var priority := _integer(raw.get("order",raw.get("insertion_order",raw.get("priority",100))),-100000,100000,100)
	var active: bool = raw.get("disable",false)!=true and raw.get("enabled",true)==true
	if suppress:active=false
	return {"title":title,"keys":primary,"secondary":second,"logic":logic,"enabled":active,
		"constant":always,"exact":exact!=false,"case":sensitive==true,"order":priority,
		"text":content.strip_edges(),"viewers":viewers}


static func parse(raw: String, suggested := "Imported lore") -> Dictionary:
	if raw.to_utf8_buffer().size()>FILE_BYTES: return failure("Choose a JSON file under 4 MiB.")
	var parser := JSON.new()
	if parser.parse(raw.trim_prefix("\ufeff"),false)!=OK: return failure("Invalid JSON near line %d." % parser.get_error_line())
	var data: Variant = parser.data
	if data is Array: data={"entries":data}
	if not data is Dictionary: return failure("Expected a lorebook object or entry list.")
	var title := clean(data.get("name"),80)
	var layers: Array[Dictionary] = [data]
	if data.get("data") is Dictionary and not data.has("entries"):
		data=data.data
		layers.append(data)
	if title.is_empty(): title=clean(data.get("name"),80)
	for key in ["character_book","lorebook","world_info"]:
		if data.get(key) is Dictionary:
			data=data[key]
			layers.append(data)
			break
	var rows: Variant = data.get("entries",data.get("lore"))
	if rows is Dictionary: rows=rows.values()
	if not rows is Array or rows.is_empty(): return failure("No World Info or character book entries found.")
	if rows.size()>ENTRIES: return failure("Choose a smaller book (up to %d entries)." % ENTRIES)
	var entries := []
	var unsupported := 0
	for row in rows:
		var e := entry(row)
		if e.is_empty(): unsupported+=1
		else: entries.append(e)
	if entries.is_empty(): return failure("No usable text entries. Check the keys, filters and content.")
	var name := clean(data.get("name",data.get("title",title)),80)
	if name.is_empty(): name=suggested.left(80)
	# A card, its data and the embedded book may each narrow the audience.
	# An empty list means public, so disjoint restrictions cannot be flattened.
	var viewers := []
	var world := ""
	var enabled := true
	for layer in layers:
		var bound: Variant = layer.get("world","")
		if not bound is String: return failure("Check the book’s world ID.")
		if not bound.is_empty():
			if not preload("res://world/ai/world_id.gd").valid_id(bound):
				return failure("Check the book’s world ID.")
			if not world.is_empty() and world!=bound: return failure("Conflicting world restrictions.")
			world=bound
		if not layer.get("enabled",true) is bool:return failure("Check the book’s enabled setting.")
		enabled=enabled and layer.get("enabled",true)
		var who := words(layer.get("viewers",[]),true)
		if "!" in who: return failure("Check the book’s pony IDs.")
		if who.is_empty():continue
		if viewers.is_empty():viewers=who
		else:
			viewers=viewers.filter(func(id):return id in who)
			if viewers.is_empty():return failure("The book and card have no eligible readers in common.")
	return {"book":{"title":name,"world":world,"viewers":viewers,
		"entries":entries,"enabled":enabled},"skipped":unsupported}


static func read_book(path: String) -> Dictionary:
	if path.get_extension().to_lower()!="json" or not path.is_absolute_path(): return failure("Choose a local .json book.")
	var source := FileAccess.open(path,FileAccess.READ)
	if source==null: return failure("Couldn’t open this file.")
	if source.get_length()>FILE_BYTES: return failure("Choose a JSON file under 4 MiB.")
	return parse(source.get_as_text(),path.get_file().get_basename())


static func external(book: Dictionary) -> Dictionary:
	var entries := {}
	for i in book.entries.size():
		var e: Dictionary = book.entries[i]
		entries[str(i)]={"uid":i,"comment":e.title,"key":e.keys,"keysecondary":e.secondary,"content":e.text,
			"constant":e.constant,"selective":not e.secondary.is_empty(),"selectiveLogic":LOGIC.find(e.logic),
			"order":e.order,"disable":not e.enabled,"caseSensitive":e.case,"matchWholeWords":e.exact,"viewers":e.viewers}
	return {"name":book.title,"entries":entries,"viewers":book.viewers,"world":book.world,"enabled":book.enabled}
