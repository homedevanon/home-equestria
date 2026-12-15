extends RefCounted
## Source-only compatibility for older add-ons. Leave the installed file,
## its switch, dependency IDs, native resources, and its mod directory alone.
## A small process-local overlay shadows just the translated text and paths.
const IDS := preload("res://world/names/id_alias.gd")
const TEXT := ["gd", "json", "md", "tscn", "tres", "gdshader", "gdshaderinc", "cfg", "import", "remap"]
const MAX_TEXT := 8 << 20
static var _layers: Array[FileAccess] = []


static func _path(path: String) -> String:
	if path.begins_with("res://mods/"):
		var boundary := path.find("/merge/")
		if boundary < 0: return path
		var suffix := path.substr(boundary + 7)
		return path.left(boundary + 7) + IDS.canon_path("res://" + suffix).trim_prefix("res://")
	return IDS.canon_path(path)


static func _translated(path: String, text: String) -> String:
	if path.get_file() in ["mod.json", "mod.built.json"]: return text
	# Old name packs supply deliberate custom values. Migrate their keys only.
	if path.ends_with("/merge/world/names/names.json"):
		var data: Variant = JSON.parse_string(text)
		if not data is Dictionary: return text
		for section: String in ["names", "short", "kinds", "clues", "aliases"]:
			if data.get(section) is Dictionary: data[section] = IDS.rekey(data[section])
		return JSON.stringify(data)
	return IDS.canon_text(text)


## Logical paths are visible to the ordinary override and dependency checks.
## When a pack contains both versions the native file has priority.
static func prepare(row: Dictionary, original: Dictionary) -> Dictionary:
	if original.is_empty() or int(row.get("offset",0)) > 0: return original
	var view := {}
	var changed := {}
	var f := FileAccess.open(str(row.path), FileAccess.READ)
	if f == null: return original
	for path: String in original:
		var entry: Array = original[path]
		var destination := _path(path)
		if path != destination and original.has(destination): continue
		view[destination] = entry
		if (int(entry[2]) & 3) != 0: continue
		var offset := int(entry[0])
		var count := int(entry[1])
		if count <= 0 or offset < 0 or count > f.get_length() - offset: continue
		var translate := count <= MAX_TEXT and path.get_extension().to_lower() in TEXT
		if not translate and destination == path: continue
		# Never buffer arbitrarily large binary overrides. Keep the original
		# mounted path when their bytes cannot be copied here.
		if count > 64 << 20: continue
		f.seek(offset)
		var bytes := f.get_buffer(count)
		if bytes.size() != count: continue
		if translate and bytes.find(0) == -1:
			var raw := bytes.get_string_from_utf8()
			var fresh := _translated(destination, raw)
			if fresh != raw:
				changed[destination] = fresh.to_utf8_buffer()
				continue
		if path != destination: changed[destination] = bytes
	if not changed.is_empty(): row.converted = changed
	return view


## Each prepared layer owns private temporary files. PCKPacker reads its
## inputs on flush. Keep the mounted file alive until the process leaves.
static func _mount(changed: Dictionary) -> bool:
	if changed.is_empty(): return true
	var layer := FileAccess.create_temp(FileAccess.READ_WRITE, "eq-compat-", "pck")
	if layer == null: return false
	var target := layer.get_path_absolute()
	var sources: Array[FileAccess] = []
	var packer := PCKPacker.new()
	if packer.pck_start(target) != OK: return false
	for path: String in changed:
		if not path.begins_with("res://") or path.simplify_path() != path or "\\" in path: return false
		var temp := FileAccess.create_temp(FileAccess.READ_WRITE, "eq-input-", "bin")
		if temp == null or not temp.store_buffer(changed[path]): return false
		temp.flush()
		if temp.get_error() != OK: return false
		sources.append(temp)
		if packer.add_file(path, temp.get_path_absolute()) != OK: return false
	if packer.flush() != OK: return false
	if not ProjectSettings.load_resource_pack(target, true): return false
	_layers.append(layer)
	return true


static func apply(row: Dictionary, entries_only := false) -> bool:
	var files: Dictionary = row.get("converted", {})
	if files.is_empty(): return true
	if entries_only:
		# A live switch may not take over a game file.
		files = files.duplicate()
		for path: String in files.keys():
			if not path.begins_with("res://mods/"): files.erase(path)
	if not _mount(files):
		push_error("[mods] Cannot mount the compatibility layer for " + str(row.file))
		return false
	print("[mods] Adapted %d legacy resources from %s" % [files.size(),row.file])
	return true


## A saved binary scene or an old resource-only mod can still load assets by
## their former path. A remap is enough. Real assets are never duplicated.
static func mount_redirects(routes: Dictionary) -> void:
	var changed := {}
	for old: String in routes:
		var target := str(routes[old])
		if target == old or FileAccess.file_exists(old): continue
		if not target.begins_with("res://") or target.simplify_path()!=target: continue
		var path := target
		if FileAccess.file_exists(target + ".import"):
			changed[old + ".import"] = FileAccess.get_file_as_bytes(target + ".import")
			continue
		if FileAccess.file_exists(target + ".remap"):
			changed[old + ".remap"] = FileAccess.get_file_as_bytes(target + ".remap")
			continue
		if not FileAccess.file_exists(target): continue
		changed[old + ".remap"] = ("[remap]\npath=" + JSON.stringify(path) + "\n").to_utf8_buffer()
	if not _mount(changed): push_error("[mods] Cannot register older resource paths")

