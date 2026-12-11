extends RefCounted
## Merges an update pack INTO the game's own packs, the way launchers update game files in place
## (dev 2026-12-04: "updates of any kind ... just a patch"; "the game has to restart for the update
## to happen, pretty standard"). After a merge the main pack simply IS the new release: project
## settings, the global class list, extensions, early scripts and removed files all take effect at
## the next start, with nothing layered over an old base.
##
## An update pack holds every change since a full release (the base): files that differ from it and
## removal entries for files it no longer has. So each merge builds the pack's file table from the
## BASE table, not from the pack's current one: a file a later update put back the way the base had
## it points at the base's bytes again (a merge from the current table left the older update's copy).
## The base table is saved beside the pack at its first merge (<pack>.base), together with the table
## offset this merger last wrote; a pack whose offset differs was replaced by a full install, and its
## own table becomes the new base.
##
## Pack format 3 (Godot 4.5, core/io/pck_packer.cpp): the file table's offset is a u64 at byte 32,
## so a merge appends new bytes at the end, writes the new table after them, and only then rewrites
## that one offset. Until that last 8-byte write the old table is live, so a merge cut short leaves
## a pack that opens exactly as before (the appended bytes are just unused).
##
## Bytes are content-addressed: a file whose md5 and size are already stored anywhere in the pack
## (the base, an earlier merge) points at those bytes and nothing is written, so a nightly repeating
## yesterday's changes does not grow the pack. Each file goes to the pack whose base holds it (the
## data pack for raw data, which mounts after the main pack), else to the main pack.
##
## Runs where no pack is open: the merge helper (tools/update_merger/merge_main.gd) started by the
## install script after the game quit. merge() returns "" or what went wrong.

const MAGIC := 0x43504447
const DIR_OFFSET_AT := 32
const ALIGN := 32
const CHUNK := 8 << 20
const REMOVAL := 2
const SIDECAR := ".base"
## A STEP update (tools/build/make_delta.py; dev 2026-12-04: "just have the updater detect what
## patches you have, and install the correct ones") holds only the changes from one release to the
## next. It applies to the live table, and only when the game's own patch_version.json names the
## release in its delta_from.json; the updater installs the missing steps in order.
const DELTA_MARK := "world/update/delta_from.json"
const VERSION_FILE := "world/update/patch_version.json"


## Every file of the pack at `path`: {"base", "dir", "files": [{name, offset (absolute), size, md5,
## flags}]}, or {"error": why}.
static func read_table(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {"error": "cannot open %s" % path}
	if f.get_32() != MAGIC: return {"error": "%s is not a Godot pack" % path}
	var format := f.get_32()
	f.get_32(); f.get_32(); f.get_32()
	var flags := f.get_32()
	if format != 3: return {"error": "%s uses pack format %d (needs 3)" % [path, format]}
	if flags & 1: return {"error": "%s has an encrypted file table" % path}
	var base := f.get_64()
	var dir := f.get_64()
	if dir <= 0 or dir >= f.get_length(): return {"error": "%s has a broken table offset" % path}
	f.seek(dir)
	var count := f.get_32()
	var files: Array[Dictionary] = []
	for i in count:
		var length := f.get_32()
		var name := f.get_buffer(length).get_string_from_utf8()
		var offset := f.get_64()
		var size := f.get_64()
		var md5 := f.get_buffer(16)
		var file_flags := f.get_32()
		if f.eof_reached(): return {"error": "%s: its file table ends early" % path}
		files.append({"name": name, "offset": base + offset, "size": size, "md5": md5, "flags": file_flags})
	return {"base": base, "dir": dir, "files": files}


## The base table of the pack at `path`: the saved one when this merger wrote the pack's live table,
## else the live table itself (a fresh full install). {"base", "files"} or {"error"}.
static func base_table(path: String, live: Dictionary) -> Dictionary:
	var side := FileAccess.open(path + SIDECAR, FileAccess.READ)
	if side != null:
		var saved: Variant = side.get_var()
		# written_dir: the table this merger switched to; prev_dir: the one live before it (a merge cut
		# short between saving this file and the switch leaves that one live).
		if saved is Dictionary and saved.get("files") is Array and int(live.dir) in [int(saved.get("written_dir", -1)), int(saved.get("prev_dir", -1))]:
			return {"base": int(saved.base), "files": saved.files}
	return {"base": int(live.base), "files": live.files}


## Merges `update_path` into `main_path` (and `data_path`, the raw data pack, when it exists).
## Returns "" when done, else why not (the packs then open as before).
static func merge(main_path: String, update_path: String, data_path := "", delta := false) -> String:
	var update := read_table(update_path)
	if update.has("error"): return update.error
	var mark := _find(update.files, DELTA_MARK)
	if delta != not mark.is_empty():
		return "%s is %s update" % [update_path, "not a delta" if delta else "a delta"]
	var targets: Array[String] = [main_path]
	if data_path != "" and FileAccess.file_exists(data_path): targets.append(data_path)
	var live := {}
	var bases := {}
	var owner := {}  # file name -> the pack whose base holds it (the data pack wins: it mounts later)
	for path in targets:
		var table := read_table(path)
		if table.has("error"): return table.error
		live[path] = table
		bases[path] = base_table(path, table)
		for entry: Dictionary in bases[path].files: owner[entry.name] = path
	if delta:
		var marked: Variant = JSON.parse_string(_bytes(update_path, mark))
		var want := str((marked as Dictionary).get("from", "")) if marked is Dictionary else ""
		var have := game_version(main_path, live[main_path])
		if want == "" or have != want:
			return "this step is for %s; the game is %s" % [want, have if have != "" else "a full release"]
	var changes := {}  # pack -> {name: update entry, or null for a removal}
	for path in targets: changes[path] = {}
	for entry: Dictionary in update.files:
		if _name(entry.name) == DELTA_MARK: continue
		if entry.flags & 1: return "%s: %s is encrypted" % [update_path, entry.name]
		var holder: String = owner.get(entry.name, main_path)
		changes[holder][entry.name] = null if entry.flags & REMOVAL else entry
	for path in targets:
		var why := _apply(path, live[path], bases[path], changes[path], update_path, live[path] if delta else bases[path])
		if why != "": return why
	return ""


## The release the pack at `path` holds (its patch_version.json), "" for a full release.
static func game_version(path: String, live: Dictionary = {}) -> String:
	if live.is_empty(): live = read_table(path)
	if live.has("error"): return ""
	var stamp: Variant = JSON.parse_string(_bytes(path, _find(live.files, VERSION_FILE)))
	return str((stamp as Dictionary).get("version", "")) if stamp is Dictionary else ""


static func _name(name: String) -> String:
	return name.trim_prefix("res://")


static func _find(files: Array, name: String) -> Dictionary:
	for entry: Dictionary in files:
		if _name(entry.name) == name and not (int(entry.flags) & REMOVAL): return entry
	return {}


## One entry's bytes (absolute offset), as text.
static func _bytes(path: String, entry: Dictionary) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or entry.is_empty(): return ""
	f.seek(int(entry.offset))
	return f.get_buffer(int(entry.size)).get_string_from_utf8()


## Puts the packs back to their full release (the saved base table goes live again): leaving the
## nightly channel (world/update/updater.gd leave_nightly()). "" when done or nothing to undo.
static func revert(main_path: String, data_path := "") -> String:
	for path in [main_path, data_path]:
		if path == "" or not FileAccess.file_exists(path): continue
		var live := read_table(path)
		if live.has("error"): return live.error
		var base := base_table(path, live)
		var why := _apply(path, live, base, {}, "", base)
		if why != "": return why
	return ""


## The pack at `path` gets the table start + changes (start: the base for a whole update, the live
## table for a step); bytes it does not hold yet are appended. The saved base stays the base.
static func _apply(path: String, live: Dictionary, base: Dictionary, changes: Dictionary, update_path: String, start: Dictionary) -> String:
	# Content already in the pack: md5+size -> absolute offset (base table and live table).
	var stored := {}
	for table: Dictionary in [base, live]:
		for entry: Dictionary in table.files:
			if not (int(entry.flags) & REMOVAL): stored[_key(entry)] = int(entry.offset)
	var files: Array[Dictionary] = []
	for entry: Dictionary in start.files:
		if not changes.has(entry.name): files.append(entry)
	var needs: Array[Dictionary] = []
	for name: String in changes:
		var entry: Variant = changes[name]
		if entry == null: continue
		if stored.has(_key(entry)):
			files.append({"name": name, "offset": stored[_key(entry)], "size": entry.size, "md5": entry.md5, "flags": 0})
		else:
			needs.append(entry)
	# Nothing to change: the live table already says exactly this.
	if needs.is_empty() and _same(files, live.files): return ""
	var out := FileAccess.open(path, FileAccess.READ_WRITE)
	if out == null: return "cannot open %s for writing" % path
	var src := FileAccess.open(update_path, FileAccess.READ) if not needs.is_empty() else null
	if not needs.is_empty() and src == null: return "cannot read %s" % update_path
	out.seek_end()
	for entry: Dictionary in needs:
		_pad(out)
		var at := out.get_position()
		src.seek(int(entry.offset))
		var left := int(entry.size)
		while left > 0:
			var piece := src.get_buffer(mini(left, CHUNK))
			if piece.is_empty(): return "%s ends inside %s" % [update_path, entry.name]
			out.store_buffer(piece)
			left -= piece.size()
		files.append({"name": entry.name, "offset": at, "size": entry.size, "md5": entry.md5, "flags": 0})
	var pack_base := int(live.base)
	_pad(out)
	var dir := out.get_position()
	out.store_32(files.size())
	for entry: Dictionary in files:
		var name: PackedByteArray = (entry.name as String).to_utf8_buffer()
		var pad := (4 - name.size() % 4) % 4
		out.store_32(name.size() + pad)
		out.store_buffer(name)
		for i in pad: out.store_8(0)
		out.store_64(int(entry.offset) - pack_base)
		out.store_64(int(entry.size))
		out.store_buffer(entry.md5)
		out.store_32(0)
	out.flush()
	if out.get_error() != OK: return "writing %s failed (disk full?)" % path
	# The base table goes beside the pack BEFORE the switch, tagged with the table it belongs to.
	var side := FileAccess.open(path + SIDECAR, FileAccess.WRITE)
	if side == null: return "cannot write %s" % (path + SIDECAR)
	side.store_var({"base": int(base.base), "files": base.files, "written_dir": dir, "prev_dir": int(live.dir)})
	side.flush()
	if side.get_error() != OK: return "writing %s failed" % (path + SIDECAR)
	side = null
	# The switch: the new table goes live with this one 8-byte write.
	out.seek(DIR_OFFSET_AT)
	out.store_64(dir)
	out.flush()
	return "" if out.get_error() == OK else "could not switch %s to its new table" % path


static func _key(entry: Dictionary) -> String:
	return (entry.md5 as PackedByteArray).hex_encode() + ":" + str(int(entry.size))


static func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size(): return false
	var seen := {}
	for entry: Dictionary in b: seen[entry.name] = int(entry.offset)
	for entry: Dictionary in a:
		if int(seen.get(entry.name, -1)) != int(entry.offset): return false
	return true


static func _pad(f: FileAccess) -> void:
	var pad := (ALIGN - f.get_position() % ALIGN) % ALIGN
	for i in pad: f.store_8(0)
