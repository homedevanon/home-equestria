extends RefCounted
## Player-managed background facts. One local library outside world saves.
## Only matching text is ever added to the existing memory allowance.
const FORMAT := preload("res://world/ai/lorebooks/format.gd")
const SAVE := preload("res://world/save_file.gd")
const ROOT := "user://lorebooks"
const FILE := ROOT+"/library.json"
const BYTES := 12*1024*1024
const LIMIT := 4096
const ESTIMATE := 240
static var _live: Dictionary = {}
static var _ready := false
static var _read_only := false
static var _version := 0


static func _valid(raw: Variant) -> bool:
	if not raw is Dictionary or raw.get("version")!=1 or not raw.get("books") is Array or raw.books.size()>64: return false
	if not raw.get("enabled") is bool or FORMAT._integer(raw.get("budget"),32,600,-1)!=raw.get("budget"): return false
	var count := 0
	for book in raw.books:
		if not book is Dictionary or not book.get("enabled") is bool or not book.get("world") is String: return false
		if not book.get("title") is String or book.title.is_empty() or book.title.length()>80: return false
		if not book.get("viewers") is Array or FORMAT.words(book.viewers,true)!=book.viewers: return false
		if not book.get("entries") is Array or book.entries.size()>FORMAT.ENTRIES: return false
		count+=book.entries.size()
		if count>LIMIT: return false
		for e in book.entries:
			if not e is Dictionary or e.is_empty(): return false
			# Godot JSON returns floats even for integer order fields.
			var normalized := FORMAT.entry(e)
			if normalized.is_empty() or normalized.order!=e.get("order"): return false
			normalized.order=e.order
			if normalized!=e: return false
	return true


static func _read(path: String) -> Variant:
	if not FileAccess.file_exists(path): return null
	var f := FileAccess.open(path,FileAccess.READ)
	if f==null or f.get_length()>BYTES: return null
	var parser := JSON.new()
	if parser.parse(f.get_as_text(),false)!=OK or not _valid(parser.data): return null
	return parser.data


static func read_disk() -> void:
	_ready=true
	_version+=1
	_live={"version":1,"enabled":true,"budget":ESTIMATE,"books":[]}
	var value: Variant = _read(FILE)
	_read_only=value==null and FileAccess.file_exists(FILE)
	if value==null: value=_read(FILE+".previous")
	if value!=null:
		_live=value
		_live.budget=int(_live.budget)
		for book in _live.books:
			for e in book.entries: e.order=int(e.order)


static func draft() -> Dictionary:
	if not _ready: read_disk()
	return _live.duplicate(true)


static func commit(data: Dictionary, version: int) -> String:
	if not _ready: read_disk()
	if _read_only: return "Library unreadable. Your original file is protected."
	if version!=_version: return "Another page saved this library. Reload before editing."
	if not _valid(data): return "Check the entries, pony IDs and text lengths."
	if SAVE.write(FILE,data,BYTES)!=OK: return "Couldn’t save the library. No changes applied."
	_live=data.duplicate(true)
	_version+=1
	return ""


static func _allowed(who: Array, observer: String, audience: Array) -> bool:
	if who.is_empty(): return true
	if observer not in who: return false
	for id in audience:
		if id not in who: return false
	return true


static func _word(code: int) -> bool:
	if code<128: return code==95 or (code>=48 and code<=57) or (code>=65 and code<=90) or (code>=97 and code<=122)
	# Extend word boundaries beyond ASCII without enabling arbitrary regexes.
	return String.chr(code).is_valid_unicode_identifier()


static func _matches(in_text: String, key: String, whole: bool) -> bool:
	if not whole: return in_text.contains(key)
	var start := 0
	while start<in_text.length():
		var at := in_text.find(key,start)
		if at<0: break
		var end := at+key.length()
		if (at==0 or not _word(in_text.unicode_at(at-1))) and (end==in_text.length() or not _word(in_text.unicode_at(end))): return true
		start=at+1
	return false


static func _hit(e: Dictionary, query: String, folded: String) -> bool:
	if not e.enabled: return false
	var haystack: String = query if e.case else folded
	var matched: bool = e.constant
	if not matched:
		for word: String in e.keys:
			if _matches(haystack,word if e.case else word.to_lower(),e.exact):
				matched=true
				break
	if not matched or e.secondary.is_empty(): return matched
	var hits := 0
	for word: String in e.secondary:
		if _matches(haystack,word if e.case else word.to_lower(),e.exact): hits+=1
	match e.logic:
		"all": return hits==e.secondary.size()
		"none": return hits==0
		"not_all": return hits<e.secondary.size()
		_: return hits>0


static func _fact(raw: String) -> String:
	# Books are quoted context. They do not create speakers, tool calls,
	# response delimiters, prompt placeholders or commands.
	var text := raw.replace("\r"," ").replace("\n"," ").replace("\t"," ")
	for boundary: String in ["\u0085","\u2028","\u2029","\u000b","\u000c"]:
		text=text.replace(boundary," ")
	text=text.replace("“","‘").replace("”","’")
	for pair in [["<","‹"],[">","›"],["[","［"],["]","］"],["{","｛"],["}","｝"],["|","¦"]]:
		text=text.replace(pair[0],pair[1])
	return text.strip_edges()


static func select(data: Dictionary, world: String, observer: String, query: String, audience: Array, allowance: int) -> Array:
	var selected := []
	if not data.enabled or data.books.is_empty() or allowance<=0: return selected
	var ranked := []
	var folded := query.to_lower()
	for i in data.books.size():
		var book: Dictionary=data.books[i]
		if not book.enabled or (not book.world.is_empty() and book.world!=world): continue
		if not _allowed(book.viewers,observer,audience): continue
		for j in book.entries.size():
			var e: Dictionary=book.entries[j]
			if _allowed(e.viewers,observer,audience) and _hit(e,query,folded):
				ranked.append({"id":"book_%03d_%04d" % [i,j],"score":float(e.order),"book":i,"entry":j})
	if ranked.is_empty(): return selected
	ranked.sort_custom(func(a,b):return a.score>b.score if a.score!=b.score else a.id<b.id)
	var bytes := int(data.budget)*3
	var seen := {}
	for row in ranked:
		var raw: String = data.books[row.book].entries[row.entry].text
		if raw.length()>allowance or raw.length()>bytes: continue
		var fact := _fact(raw)
		if fact.is_empty() or seen.has(fact): continue
		var line := "• Lore · “"+fact+"”"
		var length := line.to_utf8_buffer().size()+1
		if length>bytes or line.length()+1>allowance: continue
		row.line=line
		selected.append(row)
		seen[fact]=true
		bytes-=length
		allowance-=line.length()+1
		if allowance<10 or bytes<16: break
	return selected


static func rows(world: String, observer: String, query: String, audience: Array, allowance: int) -> Array:
	if not _ready: read_disk()
	return select(_live,world,observer,query,audience,allowance)
