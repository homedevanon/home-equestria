extends RefCounted
## Compact a position-only, already simplified shadow cell on its LOD worker.
## Never merge nearby positions. Every level retains its exact vertex values.
## UV-bearing cutouts use compact_cutout, which preserves their corner data.

static func compact(arrays: Array, lods: Dictionary, two_sided: bool, may_simplify: bool, weld := false) -> Dictionary:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var first: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	for i in first: remap[i] = 0
	# A coarser level can reference a position missing from the new first level.
	for level: PackedInt32Array in lods.values():
		for i in level: remap[i] = 0
	var kept := PackedVector3Array()
	# Exact keys only. A hard normal seam can have several identical
	# positions, but this buffer has no normals, UVs or vertex IDs to read.
	var positions := {}
	for i in remap.size():
		if remap[i] == -1: continue
		if weld:
			var prior: int = positions.get(vertices[i], -1)
			if prior >= 0:
				remap[i] = prior
				continue
			positions[vertices[i]] = kept.size()
		remap[i] = kept.size()
		kept.append(vertices[i])
	if kept.size() == vertices.size(): return {}
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = kept
	# Cells with no more levels can still feed the town's later LOD pass.
	# Preserve the input triangle sequence, multiplicity and winding there.
	var indices := _indices(first, remap, two_sided, may_simplify)
	out[Mesh.ARRAY_INDEX] = indices
	var reduced := {}
	var lengths: Array = lods.keys()
	lengths.sort()
	var previous := indices.size()
	for key: float in lengths:
		var level := _indices(lods[key], remap, two_sided, false)
		# Avoid changing which level the renderer selects at any distance.
		if level.size() >= previous: return {}
		previous = level.size()
		reduced[key] = level
	return {"arrays":out, "lods":reduced}

static func _indices(source: PackedInt32Array, remap: PackedInt32Array, two_sided: bool, keep_all: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(source.size())
	if keep_all:
		for i in source.size(): out[i] = remap[source[i]]
		return out
	var seen := {}
	var end := 0
	for i in range(0, source.size(), 3):
		var a := remap[source[i]]
		var b := remap[source[i+1]]
		var c := remap[source[i+2]]
		# Rotate to the smallest index for comparison only. Opposite winding
		# is equivalent exclusively for the two-sided depth material.
		var face := Vector3i(a,b,c)
		if b < a and b < c: face = Vector3i(b,c,a)
		elif c < a and c < b: face = Vector3i(c,a,b)
		if two_sided and face.z < face.y: face = Vector3i(face.x,face.z,face.y)
		if seen.has(face): continue
		seen[face] = true
		out[end] = a
		out[end+1] = b
		out[end+2] = c
		end += 3
	out.resize(end)
	return out

## Static BaseMaterial3D cutouts only. Keep the full set of source corners
## referenced at every retained distance, in the original triangle order.
## In particular, equal positions at a texture seam can have different UVs.
static func compact_cutout(arrays: Array, lods: Dictionary) -> Dictionary:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if vertices.size() != uv.size(): return {}
	var first: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var remap := PackedInt32Array()
	remap.resize(vertices.size())
	remap.fill(-1)
	for i in first: remap[i] = 0
	for level: PackedInt32Array in lods.values():
		for i in level: remap[i] = 0
	var kept := PackedVector3Array()
	var coords := PackedVector2Array()
	var positions := {}
	for i in remap.size():
		if remap[i] == -1: continue
		var prior: int = positions.get(vertices[i], -1)
		if prior >= 0 and coords[prior] == uv[i]:
			remap[i] = prior
			continue
		positions[vertices[i]] = kept.size()
		remap[i] = kept.size()
		kept.append(vertices[i])
		coords.append(uv[i])
	if kept.size() == vertices.size(): return {}
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = kept
	out[Mesh.ARRAY_TEX_UV] = coords
	out[Mesh.ARRAY_INDEX] = _indices(first, remap, false, true)
	var reduced := {}
	for key: float in lods:
		reduced[key] = _indices(lods[key], remap, false, true)
	return {"arrays":out, "lods":reduced}
