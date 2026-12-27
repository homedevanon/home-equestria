extends RefCounted
## Match a survey without ever asking the renderer for a buffer. The packed
## channels, vertex/index counts, surface order and exact local bounds all
## matter, even if the enclosing scene or mesh path did not change.
static func digest(value: Variant) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(value))
	return ctx.finish().hex_encode()

static func shape(mesh: ArrayMesh) -> String:
	var base := [mesh.get_aabb(), mesh.custom_aabb, mesh.resource_name]
	for s in mesh.get_surface_count():
		base.append([mesh.surface_get_name(s), mesh.surface_get_primitive_type(s),
			mesh.surface_get_format(s), mesh.surface_get_array_len(s), mesh.surface_get_array_index_len(s)])
	return digest(base)

static func provenance(town: Node, draw: Node) -> Array:
	var files := PackedStringArray()
	var parent := draw
	while parent != null:
		if not parent.scene_file_path.is_empty(): files.append(parent.scene_file_path)
		var origin := parent.get_script() as Script
		if origin != null and not origin.resource_path.is_empty(): files.append(origin.resource_path)
		if parent == town: break
		parent = parent.get_parent()
	return [str(town.get_path_to(draw)), files]

## The stored pair for a level is (importer's edge, measured edge with no
## pixel floor). Reinstating the scale/quality floor is a max recurrence,
## so already measured errors and spacing from earlier levels still apply.
static func set_edges(levels: Array, pairs: PackedFloat64Array, edge: float) -> bool:
	if pairs.size() != levels.size() or (pairs.size() & 1) != 0: return false
	var previous := 0.0
	for k in range(0, pairs.size(), 2):
		var measured := pairs[k + 1]
		var raw := pairs[k]
		var size := maxf(maxf(measured, edge + raw * 0.5), previous * 1.02 + 0.0001)
		if not is_finite(size) or size <= previous: return false
		levels[k] = size
		previous = size
	return true
