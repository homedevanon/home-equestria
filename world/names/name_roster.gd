extends RefCounted
## Ponies by id: her own name in the game's text, her coat colour and her identity resource.
## Used by Settings → Names (world/ui/names_settings.gd) for colours and duplicate
## checks, and by world/names/names.gd. When a player renamed a pony that the names
## table does not list, her names come from here, so text that holds her name follows the new name
## too. Sources, read once: the background roster (names and aliases) and the map icon index (names,
## coat colours, identity paths). Data files only: no game script, so names.gd gets no load cycle.

const ROSTER := "res://world/characters/background/roster.json"
const ICONS := "res://world/ui/pony_map_icons.json"

static var _loaded := false
## id -> the names her text uses: the full name first, then short forms.
static var _names: Dictionary = {}
## id -> the map icon row (name, coat, identity).
static var _icons: Dictionary = {}


static func _load() -> void:
	if _loaded: return
	_loaded = true
	var icons: Variant = JSON.parse_string(FileAccess.get_file_as_string(ICONS)) if FileAccess.file_exists(ICONS) else null
	if icons is Dictionary and (icons as Dictionary).get("icons") is Dictionary: _icons = icons.icons
	for id: Variant in _icons:
		var row: Variant = _icons[id]
		if row is Dictionary: _put(str(id), str((row as Dictionary).get("name", "")), [])
	var roster: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROSTER)) if FileAccess.file_exists(ROSTER) else null
	if roster is Array:
		for row: Variant in roster:
			if row is Dictionary: _put(str(row.get("id", "")), str(row.get("display_name", "")), row.get("aliases", []))


static func _put(id: String, full: String, aliases: Variant) -> void:
	full = full.strip_edges()
	if id.is_empty() or full.is_empty(): return
	var list: Array[String] = [full]
	if aliases is Array:
		for alias: Variant in aliases:
			var text := str(alias).strip_edges()
			if not text.is_empty() and not text in list: list.append(text)
	# "Princess Luna" is often just "Luna".
	if full.begins_with("Princess ") and not full.trim_prefix("Princess ") in list: list.append(full.trim_prefix("Princess "))
	_names[id] = list


## The names a pony's text uses, full name first: the roster's, else the icon index's, else her
## id as words ("spike" -> "Spike").
static func originals(id: String) -> Array[String]:
	_load()
	var list: Array[String] = []
	if _names.has(id): list.assign(_names[id])
	elif not id.is_empty(): list.append(id.replace("_", " ").capitalize())
	return list


## A hidden, unedited resident still owns her name.
static func in_use(wanted: String, exclude: String) -> bool:
	_load()
	for key: String in _names:
		if key == exclude: continue
		for value: String in _names[key]:
			if value.nocasecmp_to(wanted) == 0: return true
	return false


## The coat colour of the map icon index, or a clear colour (alpha 0) when it has none.
static func coat(id: String) -> Color:
	_load()
	var row: Dictionary = _icons.get(id, {})
	var value: Variant = row.get("coat", [])
	if value is Array and (value as Array).size() >= 3: return Color(float(value[0]), float(value[1]), float(value[2]))
	return Color(0, 0, 0, 0)


## Her identity resource's path (pony_identity.gd: coat_fill, mane_line), or "".
static func identity_path(id: String) -> String:
	_load()
	var path := str((_icons.get(id, {}) as Dictionary).get("identity", ""))
	if not path.is_empty() and ResourceLoader.exists(path): return path
	for candidate: String in ["res://world/characters/background/%s.tres" % id, "res://world/characters/%s/%s.tres" % [id, id]]:
		if ResourceLoader.exists(candidate): return candidate
	return ""

