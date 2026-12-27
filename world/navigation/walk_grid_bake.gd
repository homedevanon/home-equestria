extends RefCounted
## Baked walk-grid chunks shipped with the game (perf overhaul 2026-11-21, lane walk_grid).
##
## tools/navigation/bake_walk_grid.gd samples a town's chunks offline through the run-time sampler
## and writes res://world/navigation/baked/<zone>.wgb. WalkGridService uses a baked chunk only
## when its key (walk_grid_keys.gd) equals the key the player's own world gives that chunk, so a
## placed house, a mod's building or a sculpted hill makes exactly those chunks sample as before.
##
## File: "WGB1", u32 format, u32 key version, u32 index length, index (var_to_bytes of
## {coords: PackedInt32Array x,z pairs, keys: PackedStringArray, derive_keys: PackedStringArray,
## offsets: PackedInt64Array, sizes: PackedInt32Array}), then one zstd blob per chunk: floor_y,
## slope_deg, water_depth, headroom, flags, paint_cost, trail_weight back to back.
## Format 2 stores each chunk painted (as WalkGridService publishes it) with the key of that paint
## (derive_keys); a player whose map paint or trail textures differ gets the sampled arrays back
## by strip_paint() and paints them. Format 1 (sampled, no derive keys) is still read.
const MAGIC := "WGB1"
const FORMAT := 2
## Optional set of per-density indexes over a single deduplicated pool.
## The baker still writes individual grids in format 2.
const LAYOUT_FORMAT := 3
const DIR := "res://world/navigation/baked"
## The optional furnished street file has the same directory as format 2.
## One coordinate may have several geometry keys. Each packet stores the
## changes to the ordinary street underneath it and a digest of the result.
const ROOM_MAGIC := "WGR1"
const ROOMS := DIR + "/cantertown_rooms.wgb"
const SLOTS := WalkGrid.CHUNK_CELLS * WalkGrid.CHUNK_CELLS * WalkGrid.SPANS
const COLUMNS := WalkGrid.CHUNK_CELLS * WalkGrid.CHUNK_CELLS
## Raw size of one chunk: three float arrays, three byte arrays per slot, one byte per column.
const RAW_SIZE := SLOTS * 4 * 3 + SLOTS * 3 + COLUMNS


static func path_for(zone_id: String, half := false) -> String:
	if zone_id == "horseville" and FileAccess.file_exists("res://world/towns/horseville/density/houses.json"):
		# Separate the two ground resolutions. Edited houses and other
		# densities still have to pass the ordinary per-chunk key check.
		return DIR.path_join("ponyville_overhaul_half.wgb" if half else "ponyville_overhaul.wgb")
	return DIR.path_join(zone_id + ".wgb")


static func pack(chunk: WalkChunk) -> PackedByteArray:
	return _raw(chunk).compress(FileAccess.COMPRESSION_ZSTD)


static func _raw(chunk: WalkChunk) -> PackedByteArray:
	var raw := PackedByteArray()
	raw.append_array(chunk.floor_y.to_byte_array())
	raw.append_array(chunk.slope_deg)
	raw.append_array(chunk.water_depth.to_byte_array())
	raw.append_array(chunk.headroom.to_byte_array())
	raw.append_array(chunk.flags)
	raw.append_array(chunk.paint_cost)
	var trail := chunk.trail_weight
	if trail.size() != SLOTS:
		trail = PackedByteArray(); trail.resize(SLOTS)
	raw.append_array(trail)
	return raw


static func unpack(coord: Vector2i, blob: PackedByteArray) -> WalkChunk:
	if blob.is_empty(): return null
	return _chunk(coord, blob.decompress(RAW_SIZE, FileAccess.COMPRESSION_ZSTD))


static func _chunk(coord: Vector2i, raw: PackedByteArray) -> WalkChunk:
	if raw.size() != RAW_SIZE: return null
	var chunk := WalkChunk.new()
	chunk.coord = coord
	var at := 0
	chunk.floor_y = raw.slice(at, at + SLOTS * 4).to_float32_array(); at += SLOTS * 4
	chunk.slope_deg = raw.slice(at, at + SLOTS); at += SLOTS
	chunk.water_depth = raw.slice(at, at + SLOTS * 4).to_float32_array(); at += SLOTS * 4
	chunk.headroom = raw.slice(at, at + SLOTS * 4).to_float32_array(); at += SLOTS * 4
	chunk.flags = raw.slice(at, at + SLOTS); at += SLOTS
	chunk.paint_cost = raw.slice(at, at + COLUMNS); at += COLUMNS
	chunk.trail_weight = raw.slice(at, at + SLOTS)
	return chunk


## The sampled arrays of a painted chunk: painting only sets the PAINT_* flag bits, the trail
## weights and the paint costs, which sampling leaves clear, empty and at PAINT_SCALE.
static func strip_paint(chunk: WalkChunk) -> void:
	var flags := chunk.flags
	for slot in flags.size():
		flags[slot] = flags[slot] & ~(WalkGrid.PAINT_BLOCK | WalkGrid.PAINT_TRAIL | WalkGrid.PAINT_FORD)
	chunk.flags = flags
	chunk.trail_weight.fill(0)
	chunk.paint_cost.fill(int(WalkGrid.PAINT_SCALE))


## entries: Array of [coord: Vector2i, key: String, blob: PackedByteArray, derive_key: String].
## Returns bytes written.
static func write(path: String, key_version: int, entries: Array, rooms := false) -> int:
	var coords := PackedInt32Array()
	var keys := PackedStringArray()
	var derive_keys := PackedStringArray()
	var offsets := PackedInt64Array()
	var sizes := PackedInt32Array()
	var offset := 0
	for entry: Array in entries:
		var c: Vector2i = entry[0]
		coords.append(c.x); coords.append(c.y)
		keys.append(str(entry[1]))
		derive_keys.append(str(entry[3]) if entry.size() > 3 else "")
		offsets.append(offset)
		sizes.append((entry[2] as PackedByteArray).size())
		offset += (entry[2] as PackedByteArray).size()
	var index := var_to_bytes({"coords": coords, "keys": keys, "derive_keys": derive_keys, "offsets": offsets, "sizes": sizes})
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null: return -1
	f.store_buffer((ROOM_MAGIC if rooms else MAGIC).to_ascii_buffer())
	f.store_32(FORMAT); f.store_32(key_version); f.store_32(index.size())
	f.store_buffer(index)
	for entry: Array in entries: f.store_buffer(entry[2])
	var total := f.get_length()
	f.close()
	return total


## {coord: [key, absolute offset, size, derive key ("" in format 1)]} or {} when the file is
## missing, foreign or of another key version.
static func read_index(path: String, key_version: int, layout := "", streets: Dictionary = {}) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return {}
	var rooms := not streets.is_empty()
	if f.get_buffer(4).get_string_from_ascii() != (ROOM_MAGIC if rooms else MAGIC): return {}
	var format := f.get_32()
	if rooms and format != FORMAT: return {}
	if format < 1 or format > LAYOUT_FORMAT or f.get_32() != key_version: return {}
	var length := f.get_32()
	var base := 16 + length
	if length <= 0 or base > f.get_length(): return {}
	var parsed: Variant = bytes_to_var(f.get_buffer(length))
	f.close()
	if not parsed is Dictionary: return {}
	if format == LAYOUT_FORMAT:
		# The town sets this before its zones start. Decode only the chosen
		# index. A missing layout simply leaves the ordinary live sampler on.
		if layout.is_empty(): layout = str(Engine.get_meta("horseville_town_density", "high"))
		var directory: Variant = parsed.get(layout)
		if not directory is PackedByteArray: return {}
		parsed = bytes_to_var(directory)
		if not parsed is Dictionary: return {}
	var index: Dictionary = parsed
	var coords: PackedInt32Array = index.get("coords", PackedInt32Array())
	var keys: PackedStringArray = index.get("keys", PackedStringArray())
	var offsets: PackedInt64Array = index.get("offsets", PackedInt64Array())
	var sizes: PackedInt32Array = index.get("sizes", PackedInt32Array())
	var derive_keys: PackedStringArray = index.get("derive_keys", PackedStringArray())
	if coords.size() != keys.size() * 2 or offsets.size() != keys.size() or sizes.size() != keys.size(): return {}
	if not derive_keys.is_empty() and derive_keys.size() != keys.size(): return {}
	var out := {}
	for i in keys.size():
		var cell := Vector2i(coords[i * 2], coords[i * 2 + 1])
		var row := [keys[i], base + offsets[i], sizes[i], derive_keys[i] if i < derive_keys.size() else ""]
		if rooms:
			if not streets.has(cell): continue
			row.append(streets[cell])
			if not out.has(cell): out[cell] = {}
			out[cell][keys[i]] = row
		else:
			out[cell] = row
	return out


## Unchanged words compress to zero. Keep the original float bits,
## including empty spans. Reconstruction runs only in cache I/O or tooling.
static func _difference(data: PackedByteArray, street: PackedByteArray) -> PackedByteArray:
	if data.size() != RAW_SIZE or street.size() != RAW_SIZE: return PackedByteArray()
	var result := data.to_int64_array()
	var source := street.to_int64_array()
	for i in result.size(): result[i] ^= source[i]
	return result.to_byte_array()


static func _digest(data: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(data)
	return context.finish()


static func pack_room(chunk: WalkChunk, street: Array) -> PackedByteArray:
	var raw := _raw(chunk)
	var changes := _difference(raw, _base(street))
	if changes.is_empty(): return PackedByteArray()
	return _digest(raw) + changes.compress(FileAccess.COMPRESSION_ZSTD)


static func _blob(path: String, entry: Array) -> PackedByteArray:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return PackedByteArray()
	var offset := int(entry[1])
	var length := int(entry[2])
	if offset < 16 or length < 1 or offset + length > f.get_length(): return PackedByteArray()
	f.seek(offset)
	return f.get_buffer(length)


static func _base(entry: Array) -> PackedByteArray:
	var data := _blob(path_for("cantertown"), entry)
	if data.is_empty(): return data
	return data.decompress(RAW_SIZE, FileAccess.COMPRESSION_ZSTD)


## One chunk by its index entry (any thread). If the installed street
## has changed, reject the reconstructed packet and use the live survey.
static func load_chunk(path: String, coord: Vector2i, entry: Array) -> WalkChunk:
	var data := _blob(path, entry)
	if entry.size() == 4: return unpack(coord, data)
	if entry.size() != 5 or data.size() <= 32: return null
	var changes := data.slice(32).decompress(RAW_SIZE, FileAccess.COMPRESSION_ZSTD)
	var raw := _difference(changes, _base(entry[4]))
	if raw.is_empty() or _digest(raw) != data.slice(0, 32): return null
	return _chunk(coord, raw)
