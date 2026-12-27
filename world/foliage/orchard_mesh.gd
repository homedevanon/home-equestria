extends RefCounted
## The farm and potted saplings use the same species geometry and cache.
const CATALOGUE := preload("res://world/foliage/grassy_catalogue.gd")

## One kind of orchard tree: its full-detail mesh with continuous LODs, the mesh's transform in
## the tree scene, and the tree's bounds (for hanging apples).
static var kinds := {}

## A replacement farm may choose its own species meshes for a planted tree.
static func sapling(entry: Dictionary) -> Dictionary:
	var farm := preload("res://world/modding/mod_loader.gd").replacement_script("res://world/props/horseville/farm_dressing.gd")
	return farm._species(entry) if farm != null else species(entry)

static func species(entry: Dictionary) -> Dictionary:
	var id := str(entry.id)
	if kinds.has(id): return kinds[id]
	var result := {}
	var packed: PackedScene = CATALOGUE.scene(entry)
	if packed != null:
		var tree: Node3D = packed.instantiate()
		var level: Node = tree.get_node_or_null("LOD0")
		if level == null:
			for child in tree.get_children():
				if str(child.name).begins_with("LOD0"): level = child; break
		if level == null: level = tree
		var source: MeshInstance3D = level if level is MeshInstance3D else null
		if source == null:
			for mi: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false): source = mi; break
		var box := AABB(); var first := true
		for mi: MeshInstance3D in tree.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null: continue
			var b := _relative(tree, mi) * mi.get_aabb()
			box = b if first else box.merge(b); first = false
		if source != null:
			result = {"mesh": _with_lods(source.mesh, source), "local": _relative(tree, source), "box": box}
		tree.free()
	kinds[id] = result
	return result

static func _relative(root: Node, node: Node) -> Transform3D:
	var t := Transform3D.IDENTITY
	var at := node
	while at != null and at != root:
		if at is Node3D: t = (at as Node3D).transform * t
		at = at.get_parent()
	return t

## The mesh with its materials baked in and continuous index LODs generated.
static func _with_lods(mesh: Mesh, node: MeshInstance3D) -> Mesh:
	var importer := ImporterMesh.new()
	for s in mesh.get_surface_count():
		importer.add_surface(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s), [], {}, node.get_active_material(s),
			"", _keep_flags(mesh, s))
	importer.generate_lods(60.0, 25.0, [])
	return importer.get_mesh()

## The custom-channel formats and 8-weight flag of a surface: the Grassy Fields trees carry wind
## data in CUSTOM0, whose arrays are rejected unless the format says what they hold.
static func _keep_flags(mesh: Mesh, surface: int) -> int:
	var custom := 0
	for shift in [Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT, Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT]:
		custom |= Mesh.ARRAY_FORMAT_CUSTOM_MASK << shift
	var format := (mesh as ArrayMesh).surface_get_format(surface) if mesh is ArrayMesh else 0
	return format & (custom | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
