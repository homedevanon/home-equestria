extends RefCounted
## Quest profile package: memory (2026-12-14).
##
## embedded_mip_drop: the mip loader (autoload/texture_mip_loader.gd) halves the imported .ctex
## textures, but textures stored inside a .scn or .res file (prop and building scenes, the grass
## kit, the tree impostor atlases) load past it at full size. This node halves those too, in
## place: it reads the texture back once, keeps mip 1 and below, and gives the same ImageTexture
## the smaller image, so every material that uses it follows. The same rules as the mip loader:
## 1024 texels or more on both edges, mipmapped, and nothing the player reads or looks in the
## eye (QUEST_KEEP_FULL words in the file name). Textures made at run time have no file and are
## left alone (world/resource_image.gd handles those, cut "runtime_bc").
const QUEST := preload("res://world/performance/quest_profile.gd")
const MIP_LOADER := preload("res://autoload/texture_mip_loader.gd")
const MIN_EDGE := 1024
const NODES_PER_FRAME := 600
const TEXTURES_PER_FRAME := 2


static func world_ready(game: Node) -> void:
	if not QUEST.cut(&"embedded_mip_drop") or game == null: return
	if game.get_node_or_null("QuestMemory") != null: return
	var worker := Worker.new()
	worker.name = "QuestMemory"
	game.add_child(worker)


class Worker extends Node:
	var _nodes: Array = []            # first walk: these and their children (may be freed meanwhile)
	var _added: Array = []            # added later: the node only
	var _textures: Array[ImageTexture] = []
	var _seen := {}            # instance id of every material and texture looked at
	var _words := RegEx.create_from_string("[^a-z]+")
	var _keep := {}
	var saved_mib := 0.0
	var halved := 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		for word: String in MIP_LOADER.QUEST_KEEP_FULL: _keep[word] = true
		_nodes.append(get_tree().root)
		get_tree().node_added.connect(_on_node_added)

	func _exit_tree() -> void:
		if get_tree().node_added.is_connected(_on_node_added): get_tree().node_added.disconnect(_on_node_added)
		print("[quest] embedded_mip_drop: %d texture(s) halved, %.1f MiB less" % [halved, saved_mib])

	func _on_node_added(node: Node) -> void:
		if node is GeometryInstance3D:
			_added.append(node)
			if not is_processing(): set_process(true)

	func _process(_delta: float) -> void:
		var budget := NODES_PER_FRAME
		# The first walk covers what loaded before this node; later nodes come from node_added.
		while budget > 0 and not _nodes.is_empty():
			var item: Variant = _nodes.pop_back()
			budget -= 1
			if not is_instance_valid(item): continue
			var node: Node = item
			if node is GeometryInstance3D: _scan_geometry(node as GeometryInstance3D)
			for child: Node in node.get_children(): _nodes.append(child)
		while budget > 0 and not _added.is_empty():
			var item: Variant = _added.pop_back()
			budget -= 1
			if is_instance_valid(item): _scan_geometry(item as GeometryInstance3D)
		for i in TEXTURES_PER_FRAME:
			if _textures.is_empty(): break
			_halve(_textures.pop_back())
		if _nodes.is_empty() and _added.is_empty() and _textures.is_empty():
			set_process(false)

	func _scan_geometry(node: GeometryInstance3D) -> void:
		_scan_material(node.material_override)
		_scan_material(node.material_overlay)
		var mesh: Mesh = null
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			mesh = mi.mesh
			for s in mi.get_surface_override_material_count(): _scan_material(mi.get_surface_override_material(s))
		elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null:
			mesh = (node as MultiMeshInstance3D).multimesh.mesh
		if mesh != null and not _seen.has(mesh.get_instance_id()):
			_seen[mesh.get_instance_id()] = true
			for s in mesh.get_surface_count(): _scan_material(mesh.surface_get_material(s))

	func _scan_material(material: Material) -> void:
		if material == null or _seen.has(material.get_instance_id()): return
		_seen[material.get_instance_id()] = true
		for prop: Dictionary in material.get_property_list():
			if int(prop.type) != TYPE_OBJECT: continue
			var value: Variant = material.get(str(prop.name))
			if typeof(value) != TYPE_OBJECT or not is_instance_valid(value): continue
			if value is Material: _scan_material(value as Material)
			elif value is ImageTexture: _consider(value as ImageTexture)

	func _consider(texture: ImageTexture) -> void:
		var id := texture.get_instance_id()
		if _seen.has(id): return
		_seen[id] = true
		var path := texture.resource_path
		# A file's own texture only: "res://x.scn::ImageTexture_ab" or "res://x.res".
		if path == "" or not path.begins_with("res://"): return
		if texture.get_width() < MIN_EDGE or texture.get_height() < MIN_EDGE: return
		for word: String in _words.sub(path.get_slice("::", 0).to_lower(), " ", true).split(" ", false):
			if _keep.has(word): return
		_textures.append(texture)

	func _halve(texture: ImageTexture) -> void:
		var image := texture.get_image()
		if image == null or image.is_empty() or not image.has_mipmaps() or image.get_mipmap_count() < 2: return
		var w := maxi(1, image.get_width() >> 1)
		var h := maxi(1, image.get_height() >> 1)
		var offset := image.get_mipmap_offset(1)
		var expected := Image.create_empty(w, h, true, image.get_format())
		if expected == null or expected.get_data_size() != image.get_data_size() - offset: return
		var small := Image.create_from_data(w, h, true, image.get_format(), image.get_data().slice(offset))
		if small == null or small.is_empty(): return
		saved_mib += offset / 1048576.0
		halved += 1
		texture.set_image(small)
