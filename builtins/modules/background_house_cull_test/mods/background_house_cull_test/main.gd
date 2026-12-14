extends Node

const SCENE := "res://world/towns/ponyville/background/house_e_bg.scn"
const TYPE_A_SCENE := "res://world/towns/ponyville/background/house_a_bg.scn"
const TYPE_A_DETAIL_SIGNATURE := "ac7d48bc5b505269a4c866391f4e23c12cb40a5b35ef4a5c242545f3ef1684d6"
const OTHER_MODELS := {
	"res://world/towns/ponyville/background/house_b_bg.scn": {
		"shell": 8, "vertices": 7033, "indices": 21429, "surfaces": 9,
		"materials": [[1, 864, "door"], [2, 90, "door artwork"], [5, 1386, "windows"]],
		"detail": [3, 4, 5], "signature": "a59d56b5ba7375fdd55ad4a5abb145448c65b680c29fe0d476ad2f6b96ab6b05"},
	"res://world/towns/ponyville/background/house_c_bg.scn": {
		"shell": 1, "vertices": 13243, "indices": 32115, "surfaces": 9,
		"materials": [[2, 528, "door"], [6, 708, "windows"]],
		"detail": [4, 5, 6], "signature": "2f7f12fb2bc693c7977183adb13b7abb4dc28fb7fff407cc330aeaf9e99eaed0"},
	"res://world/towns/ponyville/background/house_f_bg.scn": {
		"shell": 8, "vertices": 9748, "indices": 20049, "surfaces": 9, "merged_shell": true,
		"materials": [[2, 1404, "door"], [3, 201, "door artwork"], [6, 582, "windows"]],
		"detail": [4, 5, 6], "signature": "607d3551f630561a5c7b0dc9cb478c24e4a60a7110066cc40fb31224cb1ca2e7"},
	"res://world/towns/ponyville/background/house_g_bg.scn": {
		"shell": 7, "vertices": 11507, "indices": 24147, "surfaces": 8,
		"shell_signature": "a05e3a2298912aec0ecf341499644a3dab7ecd653c5b930210a8b6b20bdff50f",
		"materials": [[1, 372, "door"], [2, 468, "door artwork"], [5, 588, "windows"]],
		"detail": [3, 4, 5], "signature": "c66178d8d12be2c0ab3f81f339a3efd426a32d55462ba5ee4edeab4b31793193"},
	"res://world/towns/ponyville/background/house_h_bg.scn": {
		"shell": 1, "vertices": 16808, "indices": 34146, "surfaces": 10,
		"materials": [[2, 672, "door"], [7, 1500, "windows"]],
		"detail": [4, 6, 7], "signature": "fe7377f8acd6250a43681a51b13c13ec833af9496caa22a33ceb374efa4f2d37"},
}
const VERTICES := 17896
const INDICES := 38931
const DETAIL_SIGNATURE := "68513a209b9993d667278a90cbbb4e1889597178fb21154cdf4dc9c6ffc4ecc6"

var _reduced: ArrayMesh
var _mesh_cache := {}
var _door_materials := {}
var _entries: Array[Dictionary] = []
var _by_exterior := {}

func _ready() -> void:
	Mods.on_node(_is_candidate, _apply)

func _is_candidate(node: Node) -> bool:
	return (node.scene_file_path == SCENE or node.scene_file_path == TYPE_A_SCENE \
		or OTHER_MODELS.has(node.scene_file_path)) \
		and node.get_parent() != null and node.get_parent().name == "BackgroundHouses"

func _apply(house: Node) -> void:
	if house.is_in_group("house_interiors"):
		push_warning("[background_house_cull_test] Candidate is an interior; unchanged")
		return
	for node: Node in house.find_children("*", "", true, false):
		if node.is_in_group("house_interiors"):
			push_warning("[background_house_cull_test] Candidate contains an interior; unchanged")
			return
	if house.scene_file_path == TYPE_A_SCENE:
		_apply_type_a(house)
		return
	if OTHER_MODELS.has(house.scene_file_path):
		_apply_other(house, OTHER_MODELS[house.scene_file_path])
		return
	var exterior := house.get_node_or_null("Exterior") as MeshInstance3D
	if exterior == null or not exterior.mesh is ArrayMesh or exterior.material_override != null:
		push_warning("[background_house_cull_test] Candidate exterior is incompatible; unchanged")
		return
	var exterior_id := exterior.get_instance_id()
	if _by_exterior.has(exterior_id):
		return
	var mesh := exterior.mesh as ArrayMesh
	if mesh.get_surface_count() != 8 or mesh.get_blend_shape_count() != 0:
		push_warning("[background_house_cull_test] Candidate mesh has changed; unchanged")
		return
	for i in mesh.get_surface_count():
		if exterior.get_surface_override_material(i) != null:
			push_warning("[background_house_cull_test] Candidate has surface overrides; unchanged")
			return
	if not _mesh_cache.has(mesh):
		var outside := exterior.get_active_material(0) as BaseMaterial3D
		var inside := exterior.get_active_material(1) as BaseMaterial3D
		if outside == null or inside == null or outside.cull_mode != BaseMaterial3D.CULL_BACK \
				or inside.cull_mode != BaseMaterial3D.CULL_FRONT \
				or mesh.surface_get_array_len(0) != VERTICES or mesh.surface_get_array_index_len(0) != INDICES \
				or mesh.surface_get_arrays(0) != mesh.surface_get_arrays(1):
			push_warning("[background_house_cull_test] Expected paired shell surfaces not found; unchanged")
			return
		_reduced = mesh.duplicate() as ArrayMesh
		_reduced.surface_remove(1)
		_cull_surface(exterior, mesh, 2, 1, 420, "door")
		_cull_surface(exterior, mesh, 6, 5, 2040, "windows")
		_reduce_detail(mesh)
		_mesh_cache[mesh] = _reduced
	_reduced = _mesh_cache[mesh]
	exterior.mesh = _reduced
	var door := _cull_door_backing(house)
	_entries.append({"exterior": weakref(exterior), "original": mesh, "reduced": _reduced, "door": door})
	_by_exterior[exterior_id] = true
	print("[background_house_cull_test] Applied to %s" % house.name)

func _apply_type_a(house: Node) -> void:
	var exterior := house.get_node_or_null("Exterior") as MeshInstance3D
	if exterior == null or not exterior.mesh is ArrayMesh or exterior.material_override != null:
		push_warning("[background_house_cull_test] Type A exterior is incompatible; unchanged")
		return
	var exterior_id := exterior.get_instance_id()
	if _by_exterior.has(exterior_id):
		return
	var mesh := exterior.mesh as ArrayMesh
	if mesh.get_surface_count() != 9 or mesh.get_blend_shape_count() != 0:
		push_warning("[background_house_cull_test] Type A mesh has changed; unchanged")
		return
	for i in mesh.get_surface_count():
		if exterior.get_surface_override_material(i) != null:
			push_warning("[background_house_cull_test] Type A has surface overrides; unchanged")
			return
	if not _mesh_cache.has(mesh):
		var outside := exterior.get_active_material(0) as BaseMaterial3D
		var inside := exterior.get_active_material(8) as BaseMaterial3D
		if outside == null or inside == null or outside.cull_mode != BaseMaterial3D.CULL_BACK \
				or inside.cull_mode != BaseMaterial3D.CULL_FRONT \
				or mesh.surface_get_array_len(0) != 5613 or mesh.surface_get_array_index_len(0) != 19800 \
				or mesh.surface_get_arrays(0) != mesh.surface_get_arrays(8):
			push_warning("[background_house_cull_test] Type A paired shell not found; unchanged")
			return
		_reduced = mesh.duplicate() as ArrayMesh
		_reduced.surface_remove(8)
		_cull_surface(exterior, mesh, 1, 1, 540, "type A door")
		_cull_surface(exterior, mesh, 2, 2, 141, "type A door artwork")
		_cull_surface(exterior, mesh, 5, 5, 1260, "type A windows")
		_reduce_type_a_detail(mesh)
		_mesh_cache[mesh] = _reduced
	_reduced = _mesh_cache[mesh]
	exterior.mesh = _reduced
	var door := _cull_door_backing(house)
	_entries.append({"exterior": weakref(exterior), "original": mesh, "reduced": _reduced, "door": door})
	_by_exterior[exterior_id] = true
	print("[background_house_cull_test] Applied type A to %s" % house.name)

func _apply_other(house: Node, spec: Dictionary) -> void:
	var exterior := house.get_node_or_null("Exterior") as MeshInstance3D
	if exterior == null or not exterior.mesh is ArrayMesh or exterior.material_override != null:
		push_warning("[background_house_cull_test] Background exterior is incompatible; unchanged")
		return
	var exterior_id := exterior.get_instance_id()
	if _by_exterior.has(exterior_id):
		return
	var mesh := exterior.mesh as ArrayMesh
	if mesh.get_surface_count() != spec.surfaces or mesh.get_blend_shape_count() != 0:
		push_warning("[background_house_cull_test] Background mesh has changed; unchanged")
		return
	for i in mesh.get_surface_count():
		if exterior.get_surface_override_material(i) != null:
			push_warning("[background_house_cull_test] Background has surface overrides; unchanged")
			return
	if not _mesh_cache.has(mesh):
		var outside := exterior.get_active_material(0) as BaseMaterial3D
		var inside := exterior.get_active_material(spec.shell) as BaseMaterial3D
		if outside == null or inside == null or outside.cull_mode != BaseMaterial3D.CULL_BACK \
				or inside.cull_mode != BaseMaterial3D.CULL_FRONT \
				or mesh.surface_get_array_len(0) != spec.vertices or mesh.surface_get_array_index_len(0) != spec.indices \
				or not _same_shell(mesh, spec):
			push_warning("[background_house_cull_test] Expected paired background shell not found; unchanged")
			return
		_reduced = mesh.duplicate() as ArrayMesh
		_reduced.surface_remove(spec.shell)
		if spec.has("shell_signature") and not _retain_g_roof(mesh, spec):
			return
		for material_spec: Array in spec.materials:
			var original: int = material_spec[0]
			var reduced_index := original - int(original > int(spec.shell))
			_cull_surface(exterior, mesh, original, reduced_index, material_spec[1], material_spec[2])
		_reduce_other_detail(mesh, spec)
		_mesh_cache[mesh] = _reduced
	_reduced = _mesh_cache[mesh]
	exterior.mesh = _reduced
	var door := _cull_door_backing(house)
	_entries.append({"exterior": weakref(exterior), "original": mesh, "reduced": _reduced, "door": door})
	_by_exterior[exterior_id] = true
	print("[background_house_cull_test] Applied to %s (%s)" % [house.name, house.scene_file_path])

func _same_shell(mesh: ArrayMesh, spec: Dictionary) -> bool:
	var first := mesh.surface_get_arrays(0)
	var inside := mesh.surface_get_arrays(spec.shell)
	if not spec.get("merged_shell", false):
		return first == inside
	var second_material := mesh.surface_get_material(1) as BaseMaterial3D
	if second_material == null or second_material.cull_mode != BaseMaterial3D.CULL_BACK:
		return false
	var second := mesh.surface_get_arrays(1)
	for slot in Mesh.ARRAY_MAX:
		var a: Variant = first[slot]
		var b: Variant = second[slot]
		var c: Variant = inside[slot]
		if a == null or b == null or c == null:
			if a != null or b != null or c != null:
				return false
			continue
		var merged: Variant = a.duplicate()
		if slot == Mesh.ARRAY_INDEX:
			for index: int in b:
				merged.append(index + first[Mesh.ARRAY_VERTEX].size())
		else:
			merged.append_array(b)
		if merged != c:
			return false
	return true

func _retain_g_roof(source: ArrayMesh, spec: Dictionary) -> bool:
	var arrays := source.surface_get_arrays(spec.shell)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(var_to_bytes(vertices))
	hashing.update(var_to_bytes(indices))
	if hashing.finish().hex_encode() != spec.shell_signature:
		push_warning("[background_house_cull_test] Type G shell changed; house left unchanged")
		return false
	var retained := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		# Upper backfaces close gaps visible around the roof from outside.
		if maxf(vertices[indices[i]].y, maxf(vertices[indices[i + 1]].y, vertices[indices[i + 2]].y)) >= 0.32:
			retained.append_array([indices[i], indices[i + 1], indices[i + 2]])
	arrays[Mesh.ARRAY_INDEX] = retained
	var index := _reduced.get_surface_count()
	_reduced.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _reduced.get_surface_count() != index + 1:
		push_warning("[background_house_cull_test] Could not retain type G roof; house left unchanged")
		return false
	_reduced.surface_set_material(index, source.surface_get_material(spec.shell))
	_reduced.surface_set_name(index, source.surface_get_name(spec.shell))
	return true

func _reduce_other_detail(source: ArrayMesh, spec: Dictionary) -> void:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for s: int in spec.detail:
		var arrays := source.surface_get_arrays(s)
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_VERTEX]))
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_INDEX]))
	if hashing.finish().hex_encode() != spec.signature:
		push_warning("[background_house_cull_test] Background detail changed; triangle edit skipped")
		return
	var filtered: Array[Array] = []
	var materials: Array[Material] = []
	var names: Array[String] = []
	var reduced_indices: Array[int] = []
	var removed := 0
	for s: int in spec.detail:
		var arrays := source.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var retained := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var normal := (b - a).cross(c - a).normalized()
			var center := (a + b + c) / 3.0
			var inward := normal.z > 0.7 if s == spec.detail[0] else absf(normal.y) < 0.7 \
				and normal.x * center.x + normal.z * center.z > 0.015
			if inward:
				removed += 1
			else:
				retained.append_array([indices[i], indices[i + 1], indices[i + 2]])
		arrays[Mesh.ARRAY_INDEX] = retained
		var reduced_index := s - int(s > int(spec.shell))
		filtered.append(arrays)
		materials.append(_reduced.surface_get_material(reduced_index))
		names.append(source.surface_get_name(s))
		reduced_indices.append(reduced_index)
	var candidate := _reduced.duplicate() as ArrayMesh
	reduced_indices.sort()
	reduced_indices.reverse()
	for s: int in reduced_indices:
		candidate.surface_remove(s)
	for i in filtered.size():
		var index := candidate.get_surface_count()
		candidate.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, filtered[i])
		if candidate.get_surface_count() != index + 1:
			push_warning("[background_house_cull_test] Could not build background detail mesh; edit skipped")
			return
		candidate.surface_set_material(index, materials[i])
		candidate.surface_set_name(index, names[i])
	_reduced = candidate
	print("[background_house_cull_test] Removed %d background detail triangles" % removed)

func _reduce_type_a_detail(source: ArrayMesh) -> void:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for s in [3, 4, 5]:
		var arrays := source.surface_get_arrays(s)
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_VERTEX]))
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_INDEX]))
	if hashing.finish().hex_encode() != TYPE_A_DETAIL_SIGNATURE:
		push_warning("[background_house_cull_test] Type A detail changed; interior triangle edit skipped")
		return
	var filtered: Array[Array] = []
	var materials: Array[Material] = []
	var names: Array[String] = []
	var removed := 0
	for s in [3, 4, 5]:
		var arrays := source.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var retained := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			var normal := (b - a).cross(c - a).normalized()
			var center := (a + b + c) / 3.0
			var inward := normal.z > 0.7 if s == 3 else absf(normal.y) < 0.7 \
				and normal.x * center.x + normal.z * center.z > 0.015
			if inward:
				removed += 1
			else:
				retained.append_array([indices[i], indices[i + 1], indices[i + 2]])
		arrays[Mesh.ARRAY_INDEX] = retained
		filtered.append(arrays)
		materials.append(_reduced.surface_get_material(s))
		names.append(source.surface_get_name(s))
	var candidate := _reduced.duplicate() as ArrayMesh
	for s in [5, 4, 3]:
		candidate.surface_remove(s)
	for i in filtered.size():
		var index := candidate.get_surface_count()
		candidate.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, filtered[i])
		if candidate.get_surface_count() != index + 1:
			push_warning("[background_house_cull_test] Could not build type A detail mesh; edit skipped")
			return
		candidate.surface_set_material(index, materials[i])
		candidate.surface_set_name(index, names[i])
	_reduced = candidate
	print("[background_house_cull_test] Removed %d type A interior detail triangles" % removed)

func _reduce_detail(source: ArrayMesh) -> void:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for s in [4, 5, 6]:
		var arrays := source.surface_get_arrays(s)
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_VERTEX]))
		hashing.update(var_to_bytes(arrays[Mesh.ARRAY_INDEX]))
	if hashing.finish().hex_encode() != DETAIL_SIGNATURE:
		push_warning("[background_house_cull_test] Detail mesh changed; interior triangle edit skipped")
		return
	var filtered: Array[Array] = []
	var materials: Array[Material] = []
	var names: Array[String] = []
	var removed := 0
	for s in [4, 5, 6]:
		var arrays := source.surface_get_arrays(s)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var retained := PackedInt32Array()
		for i in range(0, indices.size(), 3):
			var a := vertices[indices[i]]
			var b := vertices[indices[i + 1]]
			var c := vertices[indices[i + 2]]
			# This authored mesh uses clockwise winding, so its geometric normal is reversed.
			var normal := (b - a).cross(c - a).normalized()
			var center := (a + b + c) / 3.0
			var inward := normal.z > 0.7 if s == 4 else absf(normal.y) < 0.7 \
				and normal.x * center.x + normal.z * center.z > 0.015
			if inward:
				removed += 1
			else:
				retained.append_array([indices[i], indices[i + 1], indices[i + 2]])
		arrays[Mesh.ARRAY_INDEX] = retained
		filtered.append(arrays)
		materials.append(_reduced.surface_get_material(s - 1))
		names.append(source.surface_get_name(s))
	var candidate := _reduced.duplicate() as ArrayMesh
	for s in [5, 4, 3]:
		candidate.surface_remove(s)
	for i in filtered.size():
		var index := candidate.get_surface_count()
		candidate.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, filtered[i])
		if candidate.get_surface_count() != index + 1:
			push_warning("[background_house_cull_test] Could not build detail mesh; interior triangle edit skipped")
			return
		candidate.surface_set_material(index, materials[i])
		candidate.surface_set_name(index, names[i])
	_reduced = candidate
	print("[background_house_cull_test] Removed %d inward-facing door and window triangles" % removed)

func _cull_surface(exterior: MeshInstance3D, source: ArrayMesh, original_index: int,
		reduced_index: int, expected_indices: int, label: String) -> void:
	var material := exterior.get_active_material(original_index) as BaseMaterial3D
	if material == null or material.cull_mode != BaseMaterial3D.CULL_DISABLED \
			or source.surface_get_array_index_len(original_index) != expected_indices:
		push_warning("[background_house_cull_test] Unexpected %s surface; left unchanged" % label)
		return
	var copy := material.duplicate() as BaseMaterial3D
	copy.cull_mode = BaseMaterial3D.CULL_BACK
	_reduced.surface_set_material(reduced_index, copy)
	print("[background_house_cull_test] Enabled back-face culling on %s" % label)

func _cull_door_backing(house: Node) -> Dictionary:
	var door := house.get_node_or_null("DoorBacking0") as MeshInstance3D
	if door == null or door.mesh == null or door.mesh.get_surface_count() != 1 \
			or door.material_override != null or door.get_surface_override_material(0) != null \
			or door.mesh.surface_get_array_len(0) != 156:
		push_warning("[background_house_cull_test] Unexpected door backing; left unchanged")
		return {}
	var material := door.get_active_material(0) as BaseMaterial3D
	if material == null or material.cull_mode != BaseMaterial3D.CULL_DISABLED:
		push_warning("[background_house_cull_test] Unexpected door backing material; left unchanged")
		return {}
	if not _door_materials.has(material):
		var copy := material.duplicate() as BaseMaterial3D
		copy.cull_mode = BaseMaterial3D.CULL_BACK
		_door_materials[material] = copy
	var replacement: BaseMaterial3D = _door_materials[material]
	door.set_surface_override_material(0, replacement)
	return {"node": weakref(door), "material": replacement}

func _exit_tree() -> void:
	for entry: Dictionary in _entries:
		var exterior := (entry.exterior as WeakRef).get_ref() as MeshInstance3D
		var reduced: ArrayMesh = entry.reduced
		if is_instance_valid(exterior):
			if exterior.mesh == reduced or _is_generated_copy(exterior.mesh as ArrayMesh, reduced):
				exterior.mesh = entry.original
			else:
				push_warning("[background_house_cull_test] Exterior changed by another system; restart to restore it")
		var door_entry: Dictionary = entry.door
		if door_entry.is_empty(): continue
		var door := (door_entry.node as WeakRef).get_ref() as MeshInstance3D
		if is_instance_valid(door):
			if door.get_surface_override_material(0) == door_entry.material:
				door.set_surface_override_material(0, null)
			else:
				push_warning("[background_house_cull_test] Door backing changed by another system; restart to restore it")

func _is_generated_copy(mesh: ArrayMesh, reduced: ArrayMesh) -> bool:
	if mesh == null or reduced == null or mesh.get_surface_count() != reduced.get_surface_count():
		return false
	for i in mesh.get_surface_count():
		if mesh.surface_get_material(i) != reduced.surface_get_material(i) \
				or mesh.surface_get_arrays(i) != reduced.surface_get_arrays(i):
			return false
	return true
