extends RefCounted
## Old copies: a pack in the player's mods folder superseded by a newer copy of the same mod (the
## loader mounts only the newer one). Each can be moved to an "old" folder beside it, which the game
## never reads (the loader only lists .pck files directly in a mods folder), so the player can empty
## it themselves. Nothing is deleted. Bundled packs, loose packs beside the game, source mods and
## anything outside the mods folders are never touched. Two presses (ARM_SECONDS), like Install.
## A moved file stays in the loader's list until the game restarts, so `moved` hides it until then.

const LOADER := preload("res://world/modding/mod_loader.gd")
const ARM_SECONDS := 5.0
const OLD_FOLDER := "old"
const ALL := "*"

## Files moved this session (file name -> where it went).
static var moved: Dictionary = {}
## File name (or ALL) -> when it was first pressed.
static var armed: Dictionary = {}


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The exact path the loader recorded for this superseded pack (its row in LOADER.packs), or "" if
## there is none, it isn't directly in one of the mods folders, or the file is gone. Never a search
## by file name, so a same-named file in another mods folder is never the one moved.
static func path_of(file: String) -> String:
	if file.is_empty() or file != file.get_file(): return ""   # bundled/…, (source)…, sub paths
	var dirs: Array = LOADER.mod_dirs().map(func(d: Variant) -> String: return str(d).simplify_path())
	for row: Dictionary in LOADER.packs:
		if str(row.get("file", "")) != file or str(row.get("superseded_by", "")).is_empty() or bool(row.get("bundled", false)): continue
		var path := str(row.get("path", ""))
		if path.get_file() != file or path.get_base_dir().simplify_path() not in dirs: return ""
		return path if FileAccess.file_exists(path) else ""
	return ""


static func movable(row: Dictionary) -> bool:
	if str(row.get("superseded_by", "")).is_empty() or bool(row.get("bundled", false)): return false
	var file := str(row.get("file", ""))
	return not moved.has(file) and not path_of(file).is_empty()


## Old copies still in the mods folders (not moved yet).
static func old_rows() -> Array:
	return LOADER.pack_rows().filter(func(r: Dictionary) -> bool: return movable(r))


static func is_armed(key: String) -> bool:
	return _now() - float(armed.get(key, -100.0)) < ARM_SECONDS


## First press arms (returns false), a second within ARM_SECONDS confirms (returns true).
static func press(key: String) -> bool:
	if is_armed(key):
		armed.erase(key); return true
	armed[key] = _now(); return false


## Moves one old copy into <its mods folder>/old/. "" when done, else why not.
static func move(file: String) -> String:
	var src := path_of(file)
	if src.is_empty(): return "it is not in the mods folder any more"
	var folder := src.get_base_dir().path_join(OLD_FOLDER)
	if DirAccess.make_dir_recursive_absolute(folder) != OK: return "could not make the old folder"
	var dst := folder.path_join(file)
	var n := 2
	while FileAccess.file_exists(dst):   # never overwrite an earlier one
		dst = folder.path_join("%s-%d.%s" % [file.get_basename(), n, file.get_extension()]); n += 1
	if DirAccess.rename_absolute(src, dst) != OK: return "the file could not be moved (is it open elsewhere?)"
	moved[file] = dst
	return ""


## Moves every old copy. Returns [moved count, first error or ""].
static func move_all() -> Array:
	var done := 0
	var why := ""
	for row: Dictionary in old_rows():
		var err := move(str(row.file))
		if err.is_empty(): done += 1
		elif why.is_empty(): why = "%s: %s" % [str(row.file), err]
	return [done, why]
