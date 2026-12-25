extends RefCounted
## Preserve labels on the first launch after an in-place update. The earlier
## packs had character profiles and a world layout, but no separate preferences.
## Read only selected JSON from the preceding table. Never mount older scripts.
const IDS := preload("res://world/names/id_alias.gd")
const MERGER := preload("res://world/update/pck_merge.gd")
const PROFILES := ["world/ai/characters/", "world/characters/princesses/", "world/characters/background/ai/"]
const LAYOUT := "world/world_layout.json"
const TABLE := "world/names/names.json"
const ROSTER := "user://population/roster.json"
const MAX_INDEX := 32 << 20
const MAX_VALUE := 2 << 20
## The first maintenance update copied this entire stock table to the preferences
## file. Match only that exact snapshot. A partial or edited map may be deliberate.
const STOCK_040 := [
	"purple_smart", "ponka_po", "blue_fast", "applesack", "flustershy", "charity",
	"celeste", "squeaky_belle", "skataloo", "teacherlee", "horseville", "cantertown", "flank_mark",
]


static func is_stock_snapshot(saved: Dictionary, table: Dictionary) -> bool:
	if saved.size() != STOCK_040.size() or not saved.has_all(STOCK_040): return false
	var aliases: Variant = table.get("aliases")
	if not aliases is Dictionary: return false
	for key: String in STOCK_040:
		var forms: Variant = aliases.get(key)
		if not forms is Array or forms.is_empty() or saved[key] != forms[0]: return false
	return true


static func _valid_name(value: Variant) -> String:
	if not value is String: return ""
	var text := str(value).strip_edges()
	if text.is_empty() or text.length() > 64: return ""
	for c: String in text:
		if c.unicode_at(0) < 32 or c in "[]{}<>|\\\"": return ""
	return text


static func _prior(pack: String) -> Dictionary:
	# A clean full install either has no sidecar or has a tiny, empty marker.
	if not FileAccess.file_exists(pack + MERGER.SIDECAR): return {}
	var side := FileAccess.open(pack + MERGER.SIDECAR, FileAccess.READ)
	if not side or side.get_length() < 32 or side.get_length() > MAX_INDEX: return {}
	if side.get_32() != side.get_length() - 4: return {}
	var record: Variant = bytes_to_var(side.get_buffer(side.get_length() - 4))
	if not record is Dictionary: return {}
	var reader := FileAccess.open(pack, FileAccess.READ)
	if not reader or reader.get_length() < 128 or reader.get_32() != MERGER.MAGIC or reader.get_32() != 3: return {}
	reader.seek(20)
	if reader.get_32() & 1: return {}
	var base := reader.get_64()
	var live := reader.get_64()
	var prior := int(record.get("prev_dir", -1))
	if live != int(record.get("written_dir", -1)) or prior < 40 or prior >= live or live >= reader.get_length(): return {}
	var wanted := {MERGER.VERSION_FILE:true, LAYOUT:true, TABLE:true}
	for id: String in IDS.pony_ids():
		for folder: String in PROFILES: wanted[folder + id + ".json"] = true
	reader.seek(prior)
	var count := reader.get_32()
	if count == 0 or count > 100000 or count * 40 > live - prior: return {}
	var entries := {}
	for i in count:
		var length := reader.get_32()
		if length < 1 or length > 4096 or reader.get_position() + length + 36 > live: return {}
		var path := reader.get_buffer(length).get_string_from_utf8().trim_prefix("res://")
		var start := base + reader.get_64()
		var size := reader.get_64()
		reader.seek(reader.get_position() + 16)
		var flags := reader.get_32()
		if not wanted.has(path) or flags & 3: continue
		if size < 2 or size > MAX_VALUE or start < base or start > live - size: return {}
		entries[path] = [start, size]
	var docs := {}
	for path: String in entries:
		reader.seek(entries[path][0])
		var json := JSON.new()
		if json.parse(reader.get_buffer(entries[path][1]).get_string_from_utf8()) == OK and json.data is Dictionary:
			docs[path] = json.data
	return docs


static func _older_roster(path: String) -> bool:
	# A mobile update or a full replacement can keep the profile but have
	# no desktop merger. Require actual earlier roster IDs, never just settings.
	if not FileAccess.file_exists(path): return false
	var input := FileAccess.open(path, FileAccess.READ)
	if not input or input.get_length() > MAX_VALUE: return false
	var parser := JSON.new()
	if parser.parse(input.get_as_text()) != OK or not parser.data is Dictionary: return false
	var residents: Variant = parser.data.get("assignments")
	if not residents is Dictionary: return false
	var found := 0
	for id: String in IDS.pony_ids():
		if residents.has(id): found += 1
	return found >= 2


static func collect(pack: String, table: Dictionary, roster := ROSTER) -> Dictionary:
	var docs := _prior(pack) if not pack.is_empty() else {}
	var version := str(docs.get(MERGER.VERSION_FILE, {}).get("version", ""))
	var old_table: Dictionary = docs.get(TABLE, {})
	var labels: Dictionary = {}
	if old_table.get("names") is Dictionary:
		var previous := IDS.rekey(old_table.names)
		for key: String in table.get("names", {}):
			var label := _valid_name(previous.get(key))
			if not label.is_empty(): labels[key] = label
		return labels
	var legacy := version.begins_with("0.3.") or version.begins_with("0.2.")
	if not legacy and (not version.is_empty() or not _older_roster(roster)): return {}
	var ids := IDS.pony_ids()
	for old: String in ids:
		var key: String = ids[old]
		if not table.get("names", {}).has(key): continue
		for folder: String in PROFILES:
			var profile: Dictionary = docs.get(folder + old + ".json", {})
			if profile.get("id", "") != old: continue
			var label := _valid_name(profile.get("name"))
			if not label.is_empty():
				labels[key] = label
				break
	var regions: Variant = docs.get(LAYOUT, {}).get("regions", [])
	if regions is Array:
		for region: Variant in regions:
			if not region is Dictionary: continue
			var id := IDS.canon_id(str(region.get("id", "")))
			if table.get("kinds", {}).get(id) != "place": continue
			var label := _valid_name(region.get("name"))
			if not label.is_empty(): labels[id] = label
	# The old term was a key, not a profile. Only fall back to a previous
	# spelling for confirmed older installs and built-in keys.
	for key: String in table.get("names", {}):
		if labels.has(key): continue
		var known := IDS.input_forms(key)
		if not known.is_empty(): labels[key] = known[0]
	return labels


static func run(path: String, pack: String, table: Dictionary, roster := ROSTER) -> bool:
	# An empty file written by Reset All is a deliberate choice too.
	if FileAccess.file_exists(path): return false
	var names := collect(pack, table, roster)
	if names.is_empty(): return false
	# An unchanged factory label is not a player preference. An already active
	# pack also wins over imported defaults. An empty file marks a finished import.
	for key: String in names.keys():
		var current: String = str(table.get("names", {}).get(key, ""))
		var aliases: Array = table.get("aliases", {}).get(key, [])
		if names[key] == current or (not aliases.is_empty() and current != aliases[0]):
			names.erase(key)
	var temp := path + ".import-%d" % OS.get_process_id()
	var output := FileAccess.open(temp,FileAccess.WRITE)
	if not output: return false
	var ok := output.store_string(JSON.stringify(names,"\t"))
	output.flush()
	ok = ok and output.get_error() == OK
	output.close()
	if not ok or FileAccess.file_exists(path) or DirAccess.rename_absolute(temp, path) != OK:
		push_warning("[names] Could not persist earlier display preferences")
		return false
	print("[names] Carried forward %d display preferences" % names.size())
	return true
