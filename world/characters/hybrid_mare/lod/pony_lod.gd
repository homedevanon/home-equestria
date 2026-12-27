extends RefCounted
## Offline triangle lists for the exact imported pony surfaces. The tables contain
## only indices. The live mesh supplies ALL vertices, including its fitted UVs,
## palette, tail anchors, shape data and four or eight skin influences.
## A replacement mesh, unavailable table or unsupported stream keeps its old path.
## The lookup is immutable after script initialization. Each worker owns its output.

const CATALOG := "res://world/characters/hybrid_mare/lod/indices.json"
const REVISION := "a422f7333d62121ea4b658dfd4aa25c0f807771f5e8df19f595608421aa64741"
static var enabled := not OS.has_feature("android") and "--full-pony-geometry" not in OS.get_cmdline_user_args()
static var _maps: Dictionary = _load_maps()


static func _load_maps() -> Dictionary:
	if not enabled or not FileAccess.file_exists(CATALOG): return {}
	var raw := FileAccess.get_file_as_bytes(CATALOG)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(raw)
	if digest.finish().hex_encode() != REVISION: return {}
	var parsed: Variant = JSON.parse_string(raw.get_string_from_utf8())
	return parsed if parsed is Dictionary else {}


static func stamp() -> String:
	return REVISION if enabled and not _maps.is_empty() else "full"


## Hash both streams. Matching counts or just the triangle layout isn't enough:
## the mare, filly and re-fitted manes can have different vertex positions.
static func _find(arrays: Array, tier: int, reference: PackedVector3Array) -> PackedInt32Array:
	if not enabled or _maps.is_empty() or tier < 1 or tier > 2 or arrays.size() != Mesh.ARRAY_MAX:
		return PackedInt32Array()
	if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or not arrays[Mesh.ARRAY_INDEX] is PackedInt32Array:
		return PackedInt32Array()
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if positions.is_empty() or indices.is_empty(): return PackedInt32Array()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	if not reference.is_empty():
		if reference.size() != positions.size(): return PackedInt32Array()
		digest.update(reference.to_byte_array())
	else:
		digest.update(positions.to_byte_array())
	digest.update(indices.to_byte_array())
	var row: Array = _maps.get(digest.finish().hex_encode(), [])
	if row.is_empty() or row[tier - 1] == "": return PackedInt32Array()
	# Each zstd packet is [number of retained vertices, original IDs..., new indices...].
	# The checked catalogue limits both the packet contents and their declared size.
	var raw := Marshalls.base64_to_raw(row[tier - 1])
	var size := raw.decode_u32(0)
	if size < 20 or size > (positions.size() + indices.size() + 1) * 4:
		return PackedInt32Array()
	var packet := raw.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD).to_int32_array()
	if packet.size() * 4 != size or packet[0] <= 0 or packet[0] > positions.size() or (packet.size() - 1 - packet[0]) % 3 != 0:
		return PackedInt32Array()
	return packet


## Main thread. A fitted dock carries its source points, even after a per-actor
## translation and base-ring adjustment. Only the hash sees these reference
## points. The compacted mesh always takes the live fitted vertices.
static func fit_source(mi: MeshInstance3D) -> PackedVector3Array:
	if mi.name != &"OpenPonyDock" or mi.mesh == null or not mi.mesh.has_meta(&"source_vertices"):
		return PackedVector3Array()
	var source: Variant = mi.mesh.get_meta(&"source_vertices")
	return source if source is PackedVector3Array else PackedVector3Array()


## Mutate only the caller's shallow copy of the outer arrays. No source packed
## array or nested shape is modified. Either all channels validate or none change.
static func reduce(arrays: Array, tier: int, shapes: Array = [],
		reference: PackedVector3Array = PackedVector3Array()) -> bool:
	var packet := _find(arrays, tier, reference)
	if packet.is_empty(): return false
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	if not _valid(arrays, count): return false
	for shape: Array in shapes:
		if not _valid(shape, count): return false
	var ids := packet.slice(1, packet[0] + 1)
	_compact(arrays, ids, count)
	arrays[Mesh.ARRAY_INDEX] = packet.slice(packet[0] + 1)
	for i in shapes.size():
		var copy: Array = shapes[i].duplicate()
		_compact(copy, ids, count)
		shapes[i] = copy
	return true


static func _valid(streams: Array, count: int) -> bool:
	if streams.size() != Mesh.ARRAY_MAX: return false
	for slot in Mesh.ARRAY_INDEX:
		var source: Variant = streams[slot]
		if source == null: continue
		match typeof(source):
			TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_COLOR_ARRAY:
				if source.size() != count: return false
			TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_BYTE_ARRAY:
				if source.size() == 0 or source.size() % count != 0: return false
			_: return false
	return true


static func _compact(streams: Array, ids: PackedInt32Array, count: int) -> void:
	for slot in Mesh.ARRAY_INDEX:
		var source: Variant = streams[slot]
		if source == null: continue
		# The face has many shape channels. Keep the common loops typed.
		if source is PackedVector3Array:
			var vectors: PackedVector3Array = source
			var dst := PackedVector3Array()
			dst.resize(ids.size())
			for i in ids.size(): dst[i] = vectors[ids[i]]
			streams[slot] = dst
		elif source is PackedFloat32Array:
			var values: PackedFloat32Array = source
			var stride := values.size() / count
			var dst := PackedFloat32Array()
			dst.resize(ids.size() * stride)
			for i in ids.size():
				var src := ids[i] * stride
				var at := i * stride
				for k in stride: dst[at + k] = values[src + k]
			streams[slot] = dst
		else:
			var stride: int = source.size() / count
			var dst: Variant = source.slice(0, ids.size() * stride)
			for i in ids.size():
				var src := ids[i] * stride
				var at := i * stride
				for k in stride: dst[at + k] = source[src + k]
			streams[slot] = dst
