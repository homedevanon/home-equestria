extends Node3D
## From across the valley, draw one batch per species using that same
## species' existing 16-view canopy. The farm still owns every tree and
## apple, their collision, harvest state, shadow casters and shake poses.
const CARDS := preload("res://world/foliage/impostors/tree_impostors.gd")
const VIEW := preload("res://world/player_view.gd")
var _farm: Node3D
var _quality: Node
var _sources: Array[MultiMeshInstance3D] = []
var _bounds := AABB()
var _far := false

func _ready() -> void:
	visible = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_farm = get_parent() as Node3D
	_quality = get_node_or_null("/root/Quality")
	if not _quality or not RenderingServer.is_on_render_thread() or not CARDS.SHADER.code.contains("INSTANCE_CUSTOM.w == 390.0"): return
	if _farm.get("_built"): _build()
	else: _farm.connect(&"orchard_ready", _build, CONNECT_ONE_SHOT)

func _build() -> void:
	if not is_inside_tree() or _farm.global_basis != Basis.IDENTITY: return
	var kinds: Dictionary = _farm.get("_kinds")
	var sources := {}
	for tree: Dictionary in _farm.get("orchard_trees"):
		var batch_name := str(tree.batch)
		if not batch_name.begins_with("FarmOrchard_"): continue
		var rows: Array = sources.get_or_add(batch_name, [])
		rows.append(tree)
	var grouped := {}
	for label: String in sources:
		var source := _farm.get_node_or_null(label) as MultiMeshInstance3D
		if source == null or not source.visible or source.multimesh == null: continue
		if source.multimesh.instance_count != sources[label].size() or source.layers != 1: continue
		if source.material_override or source.material_overlay: continue
		var id := label.trim_prefix("FarmOrchard_").rsplit("_",true,2)[0]
		if not kinds.has(id) or kinds[id].get("mesh") != source.multimesh.mesh: continue
		var atlas := CARDS.mesh(id)
		if atlas == null: continue
		var local: Transform3D = kinds[id].local
		var rows: Array = grouped.get_or_add(atlas, [])
		for tree: Dictionary in sources[label]:
			# The farm baked the LOD0 node's local transform into the placement.
			# The atlas already includes it, so recover the planted root.
			var pose: Transform3D = tree.render_transform * local.affine_inverse()
			rows.append([pose, source.global_position])
		var box := source.global_transform * source.get_aabb()
		_bounds = box if _sources.is_empty() else _bounds.merge(box)
		_sources.append(source)
	if _sources.is_empty() or not _bounds.is_finite() or not _bounds.has_volume(): return
	for atlas: Mesh in grouped:
		var rows: Array = grouped[atlas]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = atlas
		mm.instance_count = rows.size()
		for i in rows.size():
			var centre: Vector3 = rows[i][1]
			mm.set_instance_transform(i, rows[i][0])
			mm.set_instance_custom_data(i, Color(centre.x,centre.y,centre.z,390.))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(node)
	_quality.preset_changed.connect(_reset)
	RenderingServer.frame_pre_draw.connect(_present)

func _present() -> void:
	var camera := VIEW.camera(self)
	var distant := false
	if camera and not camera.get_viewport().use_xr and _quality.get("preset") in [3,4] and not _farm.is_processing():
		var p := camera.get_camera_transform().origin
		var delta := p - p.clamp(_bounds.position, _bounds.end)
		var d := Vector2(delta.x,delta.z).length()
		distant = d > (180. if _far else 205.) and d < 480. and absf(delta.y) < d*.35
	if _far != distant: _switch(distant)

func _reset(_tier: int) -> void:
	if _far: _switch(false)

func _switch(distant: bool) -> void:
	_far = distant
	visible = distant
	for source: MultiMeshInstance3D in _sources:
		if not is_instance_valid(source): continue
		# Leave the visual nodes fully accessible to the farm and quality
		# controls. Only change their direct appearance on the render server.
		if source.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			RenderingServer.instance_set_layer_mask(source.get_instance(), 0 if distant else source.layers)
		else:
			RenderingServer.instance_geometry_set_cast_shadows_setting(source.get_instance(),
				RenderingServer.SHADOW_CASTING_SETTING_SHADOWS_ONLY if distant else RenderingServer.SHADOW_CASTING_SETTING_ON)

func _exit_tree() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_present):
		RenderingServer.frame_pre_draw.disconnect(_present)
	if _far: _switch(false)
