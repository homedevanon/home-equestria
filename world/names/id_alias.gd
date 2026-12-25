extends RefCounted
## Import pre-0.4 keys from checkpoints and mod sources. Legacy wire ids
## live in a small read-only compatibility resource. They never choose
## dialogue or the display labels. Normal gameplay uses the new keys.
const INDEX := "res://world/names/previous.res"

static var _loaded := false
static var _tokens: Dictionary = {}
static var _paths: Dictionary = {}
static var _old: Dictionary = {}
static var _roles: Dictionary = {}
static var _voice: Dictionary = {}
static var _forms: Dictionary = {}
static var _external: Dictionary = {}
static var _protected: Dictionary = {}
static var _aliases: RegEx
static var _redirects: Dictionary = {}
static var _old_ids: RegEx
static var _literals: RegEx
static var _special: Dictionary = {}
static var _lookup: Dictionary = {}
static var _new_paths: Dictionary = {}


## Called during boot before user packs are mounted or save worker threads run.
static func load_index() -> void:
	if _loaded: return
	var index := load(INDEX) as Resource
	if index == null:
		push_error("Cannot load the save compatibility index")
		return
	var previous: Dictionary = index.get_meta("previous")
	_tokens = previous.keys_map
	_paths = previous.paths
	_roles = previous.roles
	_voice = previous.voices
	_external = previous.public_ids
	_protected = previous.protected
	_forms = previous.input
	_special = previous.exceptions
	var forward := PackedStringArray()
	var back := PackedStringArray()
	for pair: Array in previous.rules:
		var old := str(pair[0])
		var fresh := str(pair[1])
		forward.append(old.replace("_", "[ _-]?"))
		back.append(fresh.replace("_", "[ _-]?"))
		_lookup[old.replace("_", "")] = fresh
		_old[fresh] = old
		_tokens[old] = fresh
	for path: String in _paths:
		_new_paths[_paths[path]] = path
	_aliases = RegEx.create_from_string("(?i)(?:" + "|".join(forward) + ")")
	_old_ids = RegEx.create_from_string("(?i)(?:" + "|".join(back) + ")")
	_redirects = previous.redirect
	# Keep voice keys opaque when translating JSON profiles and literal assignments
	# in older mods. A provider may use an old id as part of a longer custom key.
	var provider_value := "\\b(?:tts_character_id|openai_voice)\\b[\"']?\\s*\\]?\\s*[:=]\\s*(?:\"(?:[^\"\\\\]|\\\\.)*\"|'(?:[^'\\\\]|\\\\.)*')"
	_literals = RegEx.create_from_string("https?://[^\\s\"'<>]+|(?:res|user)://[A-Za-z0-9_./%+@-]+" + "|" + provider_value)
	_loaded = true


static func redirects() -> Dictionary:
	if not _loaded: load_index()
	return _redirects


static func model_part(key: String) -> String:
	if not _loaded: load_index()
	return str(_special.models.get(key, key))


static func credit_phrases() -> Array:
	if not _loaded: load_index()
	return _special.exempt_phrases


## Keys are only converted on import. A native key takes priority if a
## document contains both spellings. Values (including custom names) stay put.
static func rekey(doc: Dictionary) -> Dictionary:
	var result := {}
	for key: Variant in doc:
		var renamed: Variant = canon_id(key) if key is String else key
		if renamed != key and doc.has(renamed): continue
		result[renamed] = doc[key]
	return result


static func canon_id(id: String) -> String:
	if not _loaded: load_index()
	if _tokens.has(id): return _tokens[id]
	if id.length() < 4 or _aliases == null or _aliases.search(id) == null: return id
	if id.begins_with("res://"): return canon_path(id)
	return _convert(id, false, false)


static func canon_path(path: String) -> String:
	if not _loaded: load_index()
	if _paths.has(path): return _paths[path]
	if path.begins_with("res://mods/") and "/merge/" not in path: return path
	if _aliases == null or not _aliases.search(path): return path
	if _special.has(path) or path.begins_with("res://world/props/rnl/") or path.begins_with("res://world/ui/fonts/"): return path
	return _convert(path, false, true)


static func legacy_path(path: String) -> String:
	if not _loaded: load_index()
	return _new_paths.get(path, path)


static func legacy_id(id: String) -> String:
	if not _loaded: load_index()
	if _old.has(id): return _old[id]
	if _old_ids == null or not _old_ids.search(id): return id
	return _convert(id, true, false)


static func pony_ids() -> Dictionary:
	if not _loaded: load_index()
	return _roles.duplicate()


## Only whole character ids belong here. Mod ids and server keys can contain a pony's name.
static func pony_id(id: String) -> String:
	if not _loaded: load_index()
	return str(_roles.get(id, id))


## Only the external speech protocol uses the older identifiers.
static func external_voice_id(id: String) -> String:
	if not _loaded: load_index()
	var before := str(_old.get(id, id))
	return before if _roles.has(before) else id


static func speaker_label(id: int) -> String:
	if not _loaded: load_index()
	return str(_voice.get(str(id), _voice.get("31", "")))


## A previous player's typed or spoken form may still identify a resident.
## Never translate an outgoing utterance back to an earlier spelling.
static func input_forms(id: String) -> Array[String]:
	if not _loaded: load_index()
	var found: Array[String] = []
	if not _forms.has(id): return found
	for row: Array in _forms[id]:
		var text := str(row[0]).replace("_", " ")
		if row[1]: text = text.capitalize()
		found.append(text)
	return found


static func _case(original: String, next: String) -> String:
	if original == original.to_upper(): return next.to_upper()
	if original[0] == original[0].to_upper(): return next.left(1).to_upper() + next.substr(1)
	return next


static func _replacement(source: String, backwards: bool) -> String:
	var key := source.to_lower().replace("_", "").replace(" ", "").replace("-", "")
	var fresh: String = ""
	if backwards:
		for label: String in _old:
			if label.replace("_", "") == key:
				fresh = _old[label]
				break
	else:
		fresh = _lookup.get(key, "")
	if fresh.is_empty(): return source
	if not "_" in fresh: return _case(source, fresh)
	var sep := ""
	for sign: String in ["_", " ", "-"]:
		if sign in source:
			sep = sign
			break
	var original: String = _old[fresh] if not backwards else str(_lookup.get(fresh.replace("_", ""), ""))
	var first := original.get_slice("_", 0).length()
	return _case(source.left(first), fresh.get_slice("_", 0)) + sep + _case(source.substr(first + sep.length()), fresh.get_slice("_", 1))


static func _lower(c: String) -> bool:
	return c >= "a" and c <= "z"


static func _part(c: String) -> bool:
	return _lower(c) or (c >= "A" and c <= "Z") or c == "_" or (c >= "0" and c <= "9")


static func _convert(text: String, backwards: bool, code: bool) -> String:
	var regex := _old_ids if backwards else _aliases
	if regex == null: return text
	var out := PackedStringArray()
	var cursor := 0
	for m: RegExMatch in regex.search_all(text):
		var start := m.get_start()
		var end := m.get_end()
		var word := m.get_string()
		var before := text[start - 1] if start > 0 else ""
		var after := text[end] if end < text.length() else ""
		if _lower(before) and _lower(word[0]) and not (start >= 2 and text[start-2] == "\\" and before in ["n", "t", "r"]): continue
		if _lower(after) and word.to_lower() in _special.get("stem", []) and not text.substr(end, 8).to_lower().begins_with("boutique"): continue
		var left := start
		var right := end
		while left > 0 and _part(text[left-1]): left -= 1
		while right < text.length() and _part(text[right]): right += 1
		var token := text.substr(left, right-left)
		if not backwards:
			if _protected.has(token): continue
			if code and token.contains("_"):
				var stable := false
				for prefix: String in _external:
					# Dated terrain and surface folders belong to the game.
					# Extension hooks and mod API identifiers keep their spelling.
					if not token.begins_with(prefix + "_"): continue
					var stamp := token.substr(prefix.length()+1,8)
					if stamp.length()==8 and stamp.is_valid_int(): continue
					stable = true
					break
				if stable: continue
			if _external.has(token):
				if not _external[token]: continue
				var lead := text.substr(maxi(0, left - 38), mini(left, 38))
				if "mods/" in lead or "Mods/" in lead or "is_active(" in lead or "has_node(" in lead or "state(" in lead: continue
			if code and token.contains("_") and token in _special.get("members", []): continue
		out.append(text.substr(cursor, start - cursor))
		out.append(_replacement(word, backwards))
		cursor = end
	if cursor == 0: return text
	out.append(text.substr(cursor))
	return "".join(out)


## Rewrite just a copy of old, readable mod source. Pack paths, URLs and the
## mod's own namespace are handled independently from game identifiers.
static func canon_text(text: String) -> String:
	if not _loaded: load_index()
	if _aliases == null or _aliases.search(text) == null: return text
	var result := PackedStringArray()
	var start := 0
	for m: RegExMatch in _literals.search_all(text):
		result.append(_convert(text.substr(start, m.get_start()-start), false, true))
		var literal := m.get_string()
		result.append(canon_path(literal) if literal.begins_with("res://") else literal)
		start = m.get_end()
	result.append(_convert(text.substr(start), false, true))
	return "".join(result)


## Only structured fields and keys are identifiers. Free text, custom labels,
## resource URLs and save names must survive exactly as their author wrote them.
static func canon_value(value: Variant) -> Variant:
	if not _loaded: load_index()
	return _deep(value, "")


static func _deep(value: Variant, field: String) -> Variant:
	if value is String:
		var word: String = value
		if field in ["text", "body", "note", "description", "prompt", "prompt_text", "content", "message",
				"display_name", "title", "nickname", "world_id", "save_name", "player_name", "author", "name", "label",
				"tts_character_id", "openai_voice"]: return value
		if word.length() > 1024 or word.contains(" ") or word.contains("\n"): return word
		if "://" in word and not word.begins_with("res://"): return word
		return canon_id(word)
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			var next_key: Variant = canon_id(key) if key is String and field != "mods" else key
			if next_key != key and value.has(next_key): continue
			out[next_key] = _deep(value[key], str(key))
		return out
	if value is Array and not value.is_typed():
		var list: Array = []
		list.resize(value.size())
		for index in value.size(): list[index] = _deep(value[index], field)
		return list
	return value

