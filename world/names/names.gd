extends Node
## Display labels and character recognition. The base table provides labels,
## the active mods may override them, and the player's own edits win.
## The dialogue model chooses what to call each person in spoken words.
## Respect explicit edits when speaking.
signal changed(key: String)

const IDS := preload("res://world/names/id_alias.gd")
const PREVIOUS := preload("res://world/names/import_previous.gd")
const TABLE := "res://world/names/names.json"
const USER_FILE := "user://names.json"
## Names of ponies the table does not list (loaded when needed: no preload cycle, no early compile).
const ROSTER_SCRIPT := "res://world/names/name_roster.gd"
const WORD := "A-Za-z0-9_"
const WORLD_TOKEN := "{{NAMES_WORLD}}"
const CAST_TOKEN := "{{NAMES_CAST}}"
## Tags whose arguments are free words, not ids (pony_action_schema.gd feelings and thoughts).
const FREE_TAGS := ["thought", "mood", "face", "friendship", "romance", "emotion"]
## Results for short texts are kept (main thread only): UI text repeats.
const CACHE_TEXT := 400
const CACHE_SIZE := 4096
const REAL_NAME := "Name the player chose"

static var _loaded := false
static var _game: Dictionary = {}
static var _user: Dictionary = {}
## Internal labels and accepted input forms to shown labels.
static var _to_shown: Dictionary = {}
## Shown label to internal label.
static var _from_shown: Dictionary = {}
## any shown or original name, lower case, one space between words -> key
static var _to_key: Dictionary = {}
## show title, lower case -> replacement
static var _title_map: Dictionary = {}
static var _out: RegEx
static var _back: RegEx
static var _titles: RegEx
static var _string: RegEx
static var _tag: RegEx
static var _token: RegEx
static var _cache: Dictionary = {}
static var _to_own: Dictionary = {}
static var _own: RegEx
static var _speech_cache: Dictionary = {}
static var _instance: Node
var _translation: Translation


func _enter_tree() -> void:
	_instance = self
	reload_table()
	_translation = (load("res://world/names/shown_names.gd") as GDScript).new()
	_translation.set("rename", Callable(self, "rename_text"))
	_translation.locale = TranslationServer.get_locale()
	TranslationServer.add_translation(_translation)


func _exit_tree() -> void:
	if _translation != null: TranslationServer.remove_translation(_translation)
	_translation = null
	if _instance == self: _instance = null


# --- the table -----------------------------------------------------------------------------

## Reads the table again (game file with mod merges, then user://names.json).
static func reload_table() -> void:
	_loaded = true
	_game = {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE)) if FileAccess.file_exists(TABLE) else null
	if data is Dictionary: _game = data
	else: push_warning("[names] %s is missing or is not a JSON object" % TABLE)
	_user = {}
	if OS.has_feature("template") and not _game.is_empty() and not FileAccess.file_exists(USER_FILE):
		var pack := OS.get_executable_path().get_basename() + ".pck"
		PREVIOUS.run(USER_FILE, pack, _game)
	if FileAccess.file_exists(USER_FILE):
		var own: Variant = JSON.parse_string(FileAccess.get_file_as_string(USER_FILE))
		if own is Dictionary:
			# Ignore the accidental 0.4.0 snapshot in memory. Loading never
			# rewrites an existing preference file or touches individual edits.
			if PREVIOUS.is_stock_snapshot(own, _game): own = {}
			own = IDS.rekey(own)
			for key: Variant in own:
				var value := str(own[key]).strip_edges()
				if key is String and not (key as String).begins_with("_") and not value.is_empty(): _user[key] = value
		else: push_warning("[names] %s is not a JSON object; it is not used" % USER_FILE)
	_build()


static func _ensure() -> void:
	if not _loaded: reload_table()


static func _section(name: String) -> Dictionary:
	var value: Variant = _game.get(name, {})
	return value if value is Dictionary else {}


## Every key that has a name: the table's, then the player's own additions.
static func keys() -> Array[String]:
	_ensure()
	var out: Array[String] = []
	for key: Variant in _section("names"):
		if key is String and not (key as String).begins_with("_"): out.append(key)
	for key: Variant in _user:
		if not key in out: out.append(key)
	return out


## The name shown for a key: the player's, else the table's (with mods), else fallback.
static func display_name(key: String, fallback := "") -> String:
	_ensure()
	if not _section("names").has(key): key = IDS.canon_id(key)
	if _user.has(key): return str(_user[key])
	var value := str(_section("names").get(key, "")).strip_edges()
	return value if not value.is_empty() else fallback


## The table's name for a key (game and mods), without the player's own.
static func default_name(key: String) -> String:
	_ensure()
	return str(_section("names").get(key, "")).strip_edges()


## The label used by the game's own scripts, before applying mods.
static func original_name(key: String) -> String:
	var list := _originals(key)
	return list[0] if not list.is_empty() else ""


## "character", "place" or "term".
static func kind(key: String) -> String:
	_ensure()
	var value := str(_section("kinds").get(key, "character"))
	return value if value in ["place", "term"] else "character"


## Short version of the label, if present.
static func short_name(key: String) -> String:
	_ensure()
	if _user.has(key):
		var forms := IDS.input_forms(key)
		if forms.size() > 1 and str(_user[key]) == forms[0]: return forms[1]
		return str(_user[key])
	var value := str(_section("short").get(key, "")).strip_edges()
	return value if not value.is_empty() else display_name(key)


## Leave distinct custom or duplicated residents alone.
static func identity_name(id: String, stored: String) -> String:
	var key := IDS.canon_id(id)
	var shown := display_name(key)
	if shown.is_empty(): return rename_text(stored)
	if stored.is_empty() or stored in _originals(key) or stored == default_name(key): return shown
	return rename_text(stored)


static func has_user_name(key: String) -> bool:
	_ensure()
	return _user.has(key)


## No notification or visible edit until the file is safely in place.
static func set_display_name(key: String, value: String) -> bool:
	_ensure()
	key = IDS.canon_id(key)
	value = value.strip_edges()
	var edited := _user.duplicate()
	if value.is_empty() or value == default_name(key): edited.erase(key)
	else: edited[key] = value
	if edited == _user: return true
	return _save_user(edited, key)


static func reset_display_name(key: String) -> bool:
	return set_display_name(key, "")


static func reset_all() -> bool:
	_ensure()
	return _user.is_empty() or _save_user({}, "")


static func _save_user(edited: Dictionary, key: String) -> bool:
	var temp := USER_FILE + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null: return false
	# A player can deliberately enter all the original game labels while a pack
	# is active. Distinguish that choice from the old automatic import.
	var saved := edited
	if PREVIOUS.is_stock_snapshot(edited, _game):
		saved = edited.duplicate()
		saved["_explicit"] = true
	var body := JSON.stringify(saved, "\t")
	var written := file.store_string(body)
	file.flush()
	var ok := written and file.get_error() == OK
	file.close()
	if not ok or DirAccess.rename_absolute(temp, USER_FILE) != OK: return false
	_user = edited
	_changed(key)
	return true


## Labels a player might remember even when a mod replaces a default.
static func aliases(key: String) -> Array[String]:
	_ensure()
	var out: Array[String] = []
	var labels: Variant = _section("aliases").get(key, [])
	if labels is Array:
		for label: Variant in labels:
			if label is String and not label.strip_edges().is_empty(): out.append(label)
	return out


static func _changed(key: String) -> void:
	_build()
	if is_instance_valid(_instance): _instance.call("_refresh", key)


## Shown text everywhere follows a change at once: labels translate their text again.
func _refresh(key: String) -> void:
	if is_inside_tree(): get_tree().root.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)
	changed.emit(key)


static func _originals(key: String) -> Array[String]:
	var forms := aliases(key)
	if forms.is_empty() and _user.has(key):
		forms = (load(ROSTER_SCRIPT) as GDScript).call("originals", key)
	if forms.is_empty() and not default_name(key).is_empty(): forms.append(default_name(key))
	return forms


static func _build() -> void:
	_to_shown.clear()
	_from_shown.clear()
	_to_key.clear()
	_title_map.clear()
	_cache.clear()
	_to_own.clear()
	_speech_cache.clear()
	var current: Array[String] = []
	for key: String in keys():
		var shown := display_name(key)
		if shown.is_empty(): continue
		var short := short_name(key)
		var term := kind(key) == "term"
		var forms := _originals(key)
		var base := original_name(key)
		var base_short := forms[1] if forms.size() > 1 else base
		var before := default_name(key)
		var short_before := str(_section("short").get(key, before))
		var edits := _user.has(key)
		var modded := before != base and not before.is_empty()
		for label: String in [shown, short, before, short_before, key]:
			if not label.is_empty(): _to_key[_spoken(label)] = key
		for i in forms.size():
			var label := forms[i]
			var target := shown if i == 0 else short
			_pair(_to_shown, label, target, term)
			_to_key[_spoken(label)] = key
			if edits or modded: _pair(_to_own, label, target, term)
		# Accept names in older saves, typed input and previous utterances.
		# No reverse lookup supplies dialogue or character instructions.
		var previous := IDS.input_forms(key)
		for i in previous.size():
			var label := previous[i]
			var target := shown if i == 0 else short
			_pair(_to_shown, label, target, term)
			_to_key[_spoken(label)] = key
			if edits: _pair(_to_own, label, target, term)
			if not base.is_empty(): _pair(_from_shown, label, base if i == 0 else base_short, term)
		if edits:
			_pair(_to_shown, before, shown, term)
			_pair(_to_shown, short_before, short, term)
			_pair(_to_own, before, shown, term)
			_pair(_to_own, short_before, short, term)
		_pair(_from_shown, shown, base, term)
		_pair(_from_shown, short, base_short, term)
		current.append(shown)
		current.append(short)
	for label: String in current:
		_to_shown[label] = label
		if not _to_own.is_empty(): _to_own[label] = label
	var keep: Variant = _game.get("keep", [])
	if keep is Array:
		for phrase: Variant in keep + IDS.credit_phrases():
			var text := str(phrase).strip_edges()
			if text.is_empty(): continue
			_pair(_to_shown, text, text, false)
			_pair(_from_shown, text, text, false)
			if not _to_own.is_empty(): _pair(_to_own, text, text, false)
	var titles := _section("titles")
	for title: Variant in titles: _title_map[str(title).to_lower()] = str(titles[title])
	_own = _alternation(_to_own.keys(), false)
	_out = _alternation(_to_shown.keys(), false)
	_back = _alternation(_from_shown.keys(), false)
	_titles = _alternation(_title_map.keys(), true)


## from -> to in a table, with the ALL-CAPS copies; a term also capitalised, title case and
## plural. The first entry for a phrase stays.
static func _pair(table: Dictionary, from: String, to: String, term: bool) -> void:
	if from.is_empty() or to.is_empty(): return
	var pairs: Array = [[from, to]]
	if term:
		pairs.append([_first_upper(from), _first_upper(to)])
		pairs.append([from.capitalize(), to.capitalize()])
		for pair: Array in pairs.duplicate(): pairs.append([str(pair[0]) + "s", str(pair[1]) + "s"])
	for pair: Array in pairs.duplicate(): pairs.append([str(pair[0]).to_upper(), str(pair[1]).to_upper()])
	for pair: Array in pairs:
		if not table.has(pair[0]): table[pair[0]] = pair[1]


static func _first_upper(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1) if not text.is_empty() else text


static func _spoken(text: String) -> String:
	return " ".join(text.to_lower().replace("_", " ").split(" ", false))


# --- text ----------------------------------------------------------------------------------

## The text with every original name replaced by its shown name.
static func rename_text(text: String) -> String:
	if text.length() < 3: return text
	_ensure()
	if _out == null: return text
	var cached := text.length() <= CACHE_TEXT and OS.get_thread_caller_id() == OS.get_main_thread_id()
	if cached and _cache.has(text): return str(_cache[text])
	var out := _replace(text, _out, _to_shown, false)
	if cached:
		if _cache.size() >= CACHE_SIZE: _cache.clear()
		_cache[text] = out
	return out


## Normalise a label for matching against local data.
static func canonical(text: String) -> String:
	if text.length() < 3: return text
	_ensure()
	if _back == null: return text
	return _replace(text, _back, _from_shown, false)


## Speech is the actual reply. Respect explicit edits even when the
## model uses an earlier name.
static func speech_text(text: String) -> String:
	if text.length() < 3: return text
	_ensure()
	if _own == null: return text
	var cached := text.length() <= CACHE_TEXT and OS.get_thread_caller_id() == OS.get_main_thread_id()
	if cached and _speech_cache.has(text): return str(_speech_cache[text])
	var out := _replace(text, _own, _to_own, false)
	if cached:
		if _speech_cache.size() >= CACHE_SIZE: _speech_cache.clear()
		_speech_cache[text] = out
	return out


static func show_speech(label: Node, text: String) -> void:
	if label.auto_translate_mode != Node.AUTO_TRANSLATE_MODE_DISABLED:
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.set("text", speech_text(text))


## The key a whole name means, shown or original, any case, "_" or " " between words; else "".
static func key_for(name: String) -> String:
	_ensure()
	return str(_to_key.get(_spoken(name), ""))


## {key} -> that key's shown name ("{horseville}" -> "Horseville").
static func expand(text: String) -> String:
	if not "{" in text: return text
	_ensure()
	if _token == null: _token = RegEx.create_from_string("\\{([a-z0-9_]+)\\}")
	var out := PackedStringArray()
	var at := 0
	for m: RegExMatch in _token.search_all(text):
		out.append(text.substr(at, m.get_start() - at))
		out.append(display_name(m.get_string(1), m.get_string()))
		at = m.get_end()
	out.append(text.substr(at))
	return "".join(out)


# --- the AI --------------------------------------------------------------------------------

static func world_text() -> String:
	_ensure()
	return expand(str(_game.get("world", "")))


## Identity cues refer to relationships, roles and places. Character voice
## belongs in each character's own prompt.
static func cast_text() -> String:
	_ensure()
	var clues := _section("clues")
	var lines := PackedStringArray([str(_game.get("dialogue", ""))])
	for key: String in keys():
		var clue := expand(str(clues.get(key, ""))).strip_edges()
		if clue.is_empty() and not _user.has(key): continue
		var label := display_name(key)
		var role := REAL_NAME if _user.has(key) else "Label"
		if clue.is_empty():
			var who := original_name(key)
			if not who.is_empty(): clue = "Previously known here as " + who + "."
		lines.append("- %s “%s” — %s" % [role, label, clue])
	return "\n".join(lines)


## Text for the AI: the world and cast blocks filled in, show titles out, names renamed.
static func prompt_text(text: String) -> String:
	if text.is_empty(): return text
	_ensure()
	if WORLD_TOKEN in text: text = text.replace(WORLD_TOKEN, world_text())
	if CAST_TOKEN in text: text = text.replace(CAST_TOKEN, cast_text())
	if _titles != null: text = _replace(text, _titles, _title_map, true)
	return rename_text(text)


## A JSON request body with prompt_text() applied to each string value. Each string is decoded,
## changed and encoded again, so "\n" escapes do not hide a name and numbers keep their exact
## form. Long strings without a space (pictures as base64) are left as they are.
static func prompt_json(json: String) -> String:
	if json.is_empty(): return json
	_ensure()
	if _string == null: _string = RegEx.create_from_string("\"(?:[^\"\\\\]|\\\\.)*\"")
	var out := PackedStringArray()
	var at := 0
	for m: RegExMatch in _string.search_all(json):
		var literal := m.get_string()
		if literal.length() > 256 and not " " in literal: continue
		var value: Variant = JSON.parse_string(literal)
		if not value is String: continue
		var changed_text := prompt_text(value)
		if changed_text == value: continue
		out.append(json.substr(at, m.get_start() - at))
		out.append(JSON.stringify(changed_text))
		at = m.get_end()
	out.append(json.substr(at))
	return "".join(out)


## Only action targets change on receipt. Keep dialogue as spoken.
static func reply_text(text: String) -> String:
	if text.is_empty(): return text
	if not "[" in text: return text
	if _tag == null: _tag = RegEx.create_from_string("\\[[^\\[\\]\\n]*\\]")
	var out := PackedStringArray()
	var at := 0
	for m: RegExMatch in _tag.search_all(text):
		out.append(text.substr(at, m.get_start() - at))
		out.append(_tag_ids(m.get_string()))
		at = m.get_end()
	out.append(text.substr(at))
	return "".join(out)


static func _tag_ids(tag: String) -> String:
	var inner := tag.substr(1, tag.length() - 2)
	var colon := inner.find(":")
	if colon < 0: return tag
	var head := inner.left(colon)
	if head.strip_edges().to_lower() in FREE_TAGS: return "[" + head + ":" + canonical(inner.substr(colon + 1)) + "]"
	var args := inner.substr(colon + 1).split(",")
	for i in args.size():
		var key := key_for(args[i].strip_edges())
		if key.is_empty():
			var token := args[i].strip_edges()
			var id := IDS.canon_id(token)
			if id != token: args[i] = " " + id
			continue
		var value := key if kind(key) == "character" else original_name(key)
		if not value.is_empty(): args[i] = " " + value
	return "[" + head + ":" + ",".join(args) + "]"


# --- matching ------------------------------------------------------------------------------

static func _replace(text: String, regex: RegEx, table: Dictionary, lower_keys: bool) -> String:
	var found := regex.search_all(text)
	if found.is_empty(): return text
	var out := PackedStringArray()
	var at := 0
	for m: RegExMatch in found:
		out.append(text.substr(at, m.get_start() - at))
		var said := m.get_string()
		out.append(str(table.get(said.to_lower() if lower_keys else said, said)))
		at = m.get_end()
	out.append(text.substr(at))
	return "".join(out)


## One regex for a list of phrases: whole words, longest phrase first. loose: any case, and "_"
## or " " between words.
static func _alternation(phrases: Array, loose: bool) -> RegEx:
	if phrases.is_empty(): return null
	var sorted := phrases.duplicate()
	sorted.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a).length() > str(b).length())
	var parts := PackedStringArray()
	for phrase: Variant in sorted:
		var escaped := _escape(str(phrase))
		if loose: escaped = escaped.replace(" ", "[ _]+")
		parts.append(escaped)
	var regex := RegEx.new()
	if regex.compile("%s(?<![%s])(?:%s)(?![%s])" % ["(?i)" if loose else "", WORD, "|".join(parts), WORD]) != OK:
		push_warning("[names] the name table did not compile")
		return null
	return regex


static func _escape(text: String) -> String:
	var out := ""
	for c: String in text:
		out += ("\\" + c) if c in "\\.^$|?*+()[]{}/-#" else c
	return out
