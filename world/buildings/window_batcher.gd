extends RefCounted
## dev 2026-09-26 (docs/PERF_REPORT_2026_09_26.md, item 2): every house drew its window pieces
## (reveal, sash, glass and their room faces, ~90 per house) as separate draw calls, 1,620 draws
## in one view of Horseville. When a house has been set up (house_interior.gd), its visible, static
## window and door-frame pieces are merged into one mesh per material and render setting: about
## five draws per house. The door leaf (it opens) and skinned meshes stay as they are. Pieces with a
## collider child keep their node and collision and lose only their mesh. The glass boxes are kept in the house's `window_glass_boxes` meta for the furnisher.

## Window and door-frame pieces by name ("FrontWindow3Sash", "BackWindow1Glass", "DoorReveal", …).
static func _is_window_part(node: Node) -> bool:
	var n := str(node.name)
	return ("Window" in n or n.begins_with("DoorReveal")) and not n.begins_with("FrontDoor")

## Same as town_render_budget.gd SMALL_CASTER (not preloaded: that script preloads house_interior).
const SMALL_CASTER := 1.6

## Trial shared_window_meshes (2026-11-24, --try=shared_window_meshes; off by default): houses of one
## design get the same merged window mesh object per group, so the renderer can send equal windows of
## several houses as one draw. Key (group id, material, every piece's mesh, surface and snapped
## house-local transform) -> WeakRef to the ArrayMesh, so meshes still free when the world reloads.
const TRY := preload("res://world/perf/try_switch.gd")
static var _shared := {}
static var _shared_built := 0
static var _shared_reused := 0

static func merge(house: Node3D) -> int:
	var shared := TRY.on("shared_window_meshes")
	var groups := {}
	var frames := house.get_node_or_null("Casements/MergedFrames") as MeshInstance3D
	var order: Array = []
	var boxes: Array = []
	# Movable cottage windows share two baked draws. Keep the entire clear
	# opening reserved for furniture even when a leaf is swung out.
	var bank := house.get_node_or_null("Casements") as Node3D
	if bank != null and bank.has_meta(&"closed_boxes"):
		for box: AABB in bank.get_meta(&"closed_boxes"):
			boxes.append(bank.global_transform * box)
	var merged := 0
	var to_house := house.global_transform.affine_inverse()
	for node: MeshInstance3D in house.find_children("*", "MeshInstance3D", true, false):
		if not _is_window_part(node) or node.mesh == null: continue
		# (MeshInstance3D.skeleton defaults to "..", so the skin is the only sign of a skinned mesh.)
		if node.skin != null: continue
		if _inside_door(node, house): continue
		if "Glass" in str(node.name):
			boxes.append(node.global_transform * node.get_aabb())
		if not node.is_visible_in_tree(): continue
		var local := to_house * node.global_transform
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface)
			# town_render_budget.gd turns sun shadows off for pieces under 1.6 m; a merged mesh
			# spans the house, so apply that per piece here, before the pieces are gone.
			var cast := node.cast_shadow
			if (node.global_transform * node.get_aabb()).get_longest_axis_size() < SMALL_CASTER:
				cast = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var key := [material, node.material_overlay, node.layers, cast, node.visibility_range_begin,
				node.visibility_range_end, node.visibility_range_end_margin, node.visibility_range_fade_mode, node.gi_mode]
			# The movable cottage's doorway is a complete, single piece. Share the
			# same street paint sheet as its frames. Only this entry uses that sheet.
			if not shared and not TRY.off("cottage_sheet") and _shared_inset(house, node, frames, material):
				var inset_id := "@cottage_door_inset"
				groups[inset_id] = {"key": key, "count": 1, "inset": _inset_mesh(house, node),
					"material": frames.material_override, "row": frames.get_instance_shader_parameter(&"cottage_offset")}
				order.append(inset_id)
				continue
			# The house scenes carry one copy of the sash material per window; equal copies share a batch.
			var id := str(key.map(func(v): return _signature(v) if v is Material else v))
			if not groups.has(id):
				var tool := SurfaceTool.new(); tool.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[id] = {"key": key, "tool": tool, "count": 0}
				order.append(id)
			var entry: Dictionary = groups[id]
			if node.mesh.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES: continue
			if shared: (entry.get_or_add("pieces", []) as Array).append([node.mesh, surface, local])
			else: (entry.tool as SurfaceTool).append_from(node.mesh, surface, local)
			entry.count += 1
		# Most pieces carry their collider (a "<name>_col" StaticBody3D child): keep the node and
		# its collision, drop only its drawing.
		if node.get_child_count() > 0: node.mesh = null
		else: node.queue_free()
		merged += 1
	var index := 0
	for id in order:
		var entry: Dictionary = groups[id]
		if int(entry.count) == 0: continue
		var key: Array = entry.key
		var mi := MeshInstance3D.new(); mi.name = "MergedWindows%d" % index; index += 1
		if entry.has("inset"):
			mi.mesh = entry.inset
			mi.material_override = entry.material
			mi.set_instance_shader_parameter(&"cottage_offset", entry.row)
		else:
			var tool: SurfaceTool = entry.tool
			if key[0] != null: tool.set_material(key[0])
			mi.mesh = _shared_commit(id, key, entry.pieces, tool) if shared else tool.commit()
		mi.material_overlay = key[1]; mi.layers = key[2]; mi.cast_shadow = key[3]
		mi.visibility_range_begin = key[4]; mi.visibility_range_end = key[5]
		mi.visibility_range_end_margin = key[6]; mi.visibility_range_fade_mode = key[7]; mi.gi_mode = key[8]
		house.add_child(mi)
	house.set_meta("window_glass_boxes", boxes)
	return merged

## Only the already instanced exterior finish is eligible. Other houses,
## paintings, moving leaves and unsupported rendering methods stay as before.
static func _shared_inset(house: Node3D, node: MeshInstance3D, frames: MeshInstance3D, material: Material) -> bool:
	if node.name != &"DoorRevealInset" or node.get_parent() != house or node.top_level or not house.get_parent(): return false
	if frames == null or not frames.has_meta(&"moving_leaf_finish") or not house.has_meta(&"horseville_cottage"): return false
	if material == null or material != frames.get_meta(&"moving_leaf_finish") or node.material_overlay != null: return false
	if not frames.material_override is ShaderMaterial or not frames.get_instance_shader_parameter(&"cottage_offset") is int: return false
	var sheet := frames.material_override as ShaderMaterial
	if sheet.shader == null or not sheet.shader.code.begins_with("#define COTTAGE_SHEET"): return false
	var mesh := node.mesh as ArrayMesh
	return mesh != null and mesh.get_surface_count() == 1 and mesh.get_blend_shape_count() == 0 and mesh.surface_get_primitive_type(0) == Mesh.PRIMITIVE_TRIANGLES and mesh.surface_get_array_index_len(0) == 1704

## Use the direct parent transform instead of going through kilometre-scale
## world coordinates and back. A different mesh or local pose gets its own
## entry. The town releases the table and its meshes when it leaves.
static func _inset_mesh(house: Node3D, node: MeshInstance3D) -> ArrayMesh:
	var root := house.get_parent()
	if not root.has_meta(&"_cottage_jambs"): root.set_meta(&"_cottage_jambs", {})
	var table: Dictionary = root.get_meta(&"_cottage_jambs")
	var key := [node.mesh, node.transform]
	if not table.has(key):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.append_from(node.mesh, 0, node.transform)
		tool.set_material(null)
		table[key] = tool.commit()
	return table[key]

## Trial shared_window_meshes: the mesh another house built from the same pieces with the same
## material object, or a new one built exactly as merge() builds it (pieces appended in order, then
## the material, then commit).
static func _shared_commit(id: String, key: Array, pieces: Array, tool: SurfaceTool) -> ArrayMesh:
	var texts: PackedStringArray = [id, str(key[0].get_instance_id() if key[0] != null else 0)]
	for piece: Array in pieces:
		var t: Transform3D = piece[2]
		var numbers := PackedStringArray()
		for v: Vector3 in [t.basis.x, t.basis.y, t.basis.z, t.origin]:
			for c in 3: numbers.append(str(snappedf(v[c], 0.0001) + 0.0))  # (+ 0.0 turns -0 into 0)
		texts.append("%d:%d:%s" % [(piece[0] as Mesh).get_instance_id(), int(piece[1]), ",".join(numbers)])
	var text := "|".join(texts)
	var ref: WeakRef = _shared.get(text)
	var found: ArrayMesh = ref.get_ref() as ArrayMesh if ref != null else null
	if found != null and found.get_surface_count() > 0 and found.surface_get_material(0) == key[0]:
		_shared_reused += 1
		return found
	for piece: Array in pieces: tool.append_from(piece[0], int(piece[1]), piece[2])
	if key[0] != null: tool.set_material(key[0])
	var mesh := tool.commit()
	_shared[text] = weakref(mesh)
	_shared_built += 1
	return mesh

## Trial shared_window_meshes: how many group meshes were built and how many were reused.
static func shared_stats() -> Dictionary:
	return {"built": _shared_built, "reused": _shared_reused, "keys": _shared.size()}

## A material's stored settings (textures and other resources by identity), so equal copies match.
static var _signatures := {}
static func _signature(material: Material) -> String:
	var id := material.get_instance_id()
	if _signatures.has(id): return _signatures[id]
	var parts: Array[String] = [material.get_class()]
	for property in material.get_property_list():
		if not (int(property.usage) & PROPERTY_USAGE_STORAGE): continue
		if str(property.name) in ["resource_name", "resource_path", "resource_local_to_scene", "resource_scene_unique_id"]: continue
		var value: Variant = material.get(property.name)
		parts.append(str(property.name) + "=" + (str(value.get_instance_id()) if value is Object else var_to_str(value)))
	var signature := "|".join(parts)
	_signatures[id] = signature
	return signature

static func _inside_door(node: Node, house: Node) -> bool:
	var at := node.get_parent()
	while at != null and at != house:
		if str(at.name).begins_with("FrontDoor") or at.get_script() != null: return true
		at = at.get_parent()
	return false
