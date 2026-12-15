extends RefCounted
## Quest profile package: the fixed part of the frame (docs/QUEST3_PERFORMANCE_2026_12_14.md,
## "Frame floor"). What every eye image costs before any object is drawn.
##
## The Mobile renderer (Godot 4.5 render_forward_mobile.cpp, _render_scene) draws opaque, sky,
## transparent and the tonemap in ONE render pass with subpasses ("using_subpass_post_process")
## when nothing asks for more. On a tile GPU the image then stays in tile memory until the
## tonemapped result goes to the swapchain. These make it store the image and run the tonemap as
## a second full-screen pass: glow, auto exposure, depth of field, a canvas background, a 3D scale
## other than 1.0, screen-space AA, a compositor effect, and any VISIBLE material that reads the
## screen or depth texture (that also splits the transparent pass and adds a copy). Adjustments,
## the colour-correction LUT, debanding and every tonemapper (AgX too) run inside the subpass, so
## the look does not have to change for the one-pass path.
##
##   post_single_pass   pins glow off, also against Settings > Glow in VR (the headset preset is
##                      already glow-free; this keeps it so). 30 s after world_ready it logs one
##                      QUEST_POST line: the one-pass blockers, the visible screen/depth readers,
##                      and every SubViewport that rendered in that second.
##   (no subviewports_idle: the PC proxy town has no SubViewport that renders each frame; the
##   head-locked HUD, the only always-on one in XR, already stops when empty: cut hud_idle.
##   The QUEST_POST line lists any that do render on the headset.)
##   The AgX tonemap itself is the largest fixed item that stays: see tonemap.gd (tonemap_lut).
##   no_screen_reads    (trial) the underwater haze uses a fixed 8 m distance in place of a depth
##                      read, so a head under water does not force the two-pass frame.
##   msaa_off           (trial) eye buffers without MSAA. Edges shimmer more; a headset must judge.
const QUEST := preload("res://world/performance/quest_profile.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const REPORT_DELAY_S := 30.0
const UNDERWATER := "res://world/water/underwater_view.gdshader"
const UNDERWATER_EDITS := [
	["uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;",
		"// Quest trial no_screen_reads: no depth read (world/performance/quest/post.gd)."],
	["float depth = texture(depth_texture, SCREEN_UV).r;", "float depth = 0.0;"],
	["float distance_to_scene = length(position_view);", "float distance_to_scene = 8.0;"],
]
## Godot's own shader defines, for the #if evaluation of the reader census.
const RENDERER_DEFINES := {"RENDERER_COMPATIBILITY": 0, "RENDERER_MOBILE": 1, "RENDERER_FORWARD_PLUS": 2, "CURRENT_RENDERER": 1}
const READ_HINTS := ["hint_screen_texture", "hint_depth_texture", "hint_normal_roughness_texture"]

static var _reported := false
static var _msaa_held := false
static var _shader_cache := {}


static func pins() -> Dictionary:
	return {
		"glow": [false, "post_single_pass"],
	}


static func shader_patches() -> Array:
	if not QUEST.trial(&"no_screen_reads"): return []
	return [{"cut": "no_screen_reads", "path": UNDERWATER, "edits": UNDERWATER_EDITS}]


## For tools/quest/check_scripts.gd: every patch text, trial or not.
static func patch_texts() -> Array:
	return [{"cut": "no_screen_reads", "path": UNDERWATER, "edits": UNDERWATER_EDITS}]


static func world_ready(game: Node) -> void:
	var vp := game.get_viewport()
	if QUEST.trial(&"msaa_off"): _hold_msaa_off(vp)
	if QUEST.cut(&"post_single_pass") and not _reported:
		_reported = true
		_report_later(game)


## The Quality autoload puts MSAA 2x back on the eye viewport at every preset change; the check
## before each frame reads one property and writes only when it differs.
static func _hold_msaa_off(vp: Viewport) -> void:
	if vp == null or _msaa_held: return
	_msaa_held = true
	var hold := func() -> void:
		if is_instance_valid(vp) and vp.msaa_3d != Viewport.MSAA_DISABLED: vp.msaa_3d = Viewport.MSAA_DISABLED
	RenderingServer.frame_pre_draw.connect(hold)
	vp.msaa_3d = Viewport.MSAA_DISABLED
	print("[quest] TRIAL msaa_off: eye buffers without MSAA")


static func _report_later(game: Node) -> void:
	if not await SHUTDOWN.seconds(game, REPORT_DELAY_S): return
	var row := single_pass(game.get_viewport())
	var views: Array = await subviewports(game)
	row["subviewports_rendering"] = views
	var line := "QUEST_POST " + JSON.stringify(row)
	print(line)
	QUEST.mark(line)


## Why this viewport's frame cannot use the one-pass path (empty "blockers": it can), and the
## visible materials that read the screen or the depth buffer.
static func single_pass(vp: Viewport) -> Dictionary:
	var blockers := PackedStringArray()
	var camera := vp.get_camera_3d()
	var env: Environment = camera.environment if camera != null and camera.environment != null else null
	var world := vp.find_world_3d()
	if env == null and world != null: env = world.environment
	var attributes: CameraAttributes = camera.attributes if camera != null and camera.attributes != null else null
	if attributes == null and world != null: attributes = world.camera_attributes
	if env != null:
		if env.glow_enabled: blockers.append("glow")
		if env.background_mode == Environment.BG_CANVAS: blockers.append("canvas background")
	if attributes != null:
		if attributes.auto_exposure_enabled: blockers.append("auto exposure")
		if attributes is CameraAttributesPractical and ((attributes as CameraAttributesPractical).dof_blur_far_enabled \
				or (attributes as CameraAttributesPractical).dof_blur_near_enabled): blockers.append("depth of field")
	if camera != null and camera.compositor != null: blockers.append("compositor")
	if not is_equal_approx(vp.scaling_3d_scale, 1.0): blockers.append("3D scale %.2f" % vp.scaling_3d_scale)
	if vp.screen_space_aa != Viewport.SCREEN_SPACE_AA_DISABLED: blockers.append("screen-space AA")
	var readers := {}
	_readers(vp, vp, readers)
	if not readers.is_empty(): blockers.append("screen/depth readers in view")
	return {"blockers": blockers, "readers": readers, "msaa": vp.msaa_3d,
		"tonemap": env.tonemap_mode if env != null else -1, "adjustments": env.adjustment_enabled if env != null else false,
		"lut": env != null and env.adjustment_color_correction != null, "fog": env.fog_enabled if env != null else false,
		"background": env.background_mode if env != null else -1, "debanding": vp.use_debanding, "hdr_2d": vp.use_hdr_2d}


## Visible geometry of this viewport whose material reads SCREEN/DEPTH/NORMAL_ROUGHNESS:
## "shader file or material kind" -> node count.
static func _readers(node: Node, vp: Viewport, out: Dictionary) -> void:
	if node is Viewport and node != vp: return
	if node is GeometryInstance3D and (node as GeometryInstance3D).is_visible_in_tree():
		for material: Material in _materials(node as GeometryInstance3D):
			var hit := _reads(material)
			if not hit.is_empty(): out[hit] = int(out.get(hit, 0)) + 1
	for child: Node in node.get_children(): _readers(child, vp, out)


static func _materials(node: GeometryInstance3D) -> Array[Material]:
	var list: Array[Material] = []
	for first: Material in [node.material_override, node.material_overlay]:
		if first != null: list.append(first)
	var mesh: Mesh = null
	if node is MeshInstance3D: mesh = (node as MeshInstance3D).mesh
	elif node is MultiMeshInstance3D and (node as MultiMeshInstance3D).multimesh != null: mesh = (node as MultiMeshInstance3D).multimesh.mesh
	if node.material_override == null and mesh != null:
		for i in mesh.get_surface_count():
			var surface: Material = (node as MeshInstance3D).get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i)
			if surface != null: list.append(surface)
	var chained: Array[Material] = []
	for material: Material in list:
		var next := material.next_pass
		var guard := 0
		while next != null and guard < 8:
			chained.append(next); next = next.next_pass; guard += 1
	list.append_array(chained)
	return list


static func _reads(material: Material) -> String:
	if material is BaseMaterial3D:
		var base := material as BaseMaterial3D
		if base.proximity_fade_enabled: return "standard:proximity_fade"
		if base.refraction_enabled: return "standard:refraction"
		return ""
	if material is ShaderMaterial and (material as ShaderMaterial).shader != null:
		var shader := (material as ShaderMaterial).shader
		var key := shader.resource_path if not shader.resource_path.is_empty() else "inline:%d" % shader.get_instance_id()
		if not _shader_cache.has(key): _shader_cache[key] = _code_reads(shader.code, key.get_base_dir() if key.begins_with("res://") else "res://")
		return (key.get_file() if not key.begins_with("inline") else key) if bool(_shader_cache[key]) else ""
	return ""


## True when the shader's active code (includes expanded, #if blocks evaluated) samples a
## screen, depth or normal-roughness uniform.
static func _code_reads(code: String, folder: String) -> bool:
	var text := _active(code, RENDERER_DEFINES.duplicate(), folder, 0)
	var names := PackedStringArray()
	# A declaration can run over several lines: "uniform sampler2D name :\n hint_screen_texture, ...;"
	for hit: RegExMatch in RegEx.create_from_string("uniform\\s+sampler2D\\s+(\\w+)\\s*:([^;]*);").search_all(text):
		for hint: String in READ_HINTS:
			if hit.get_string(2).contains(hint) and not names.has(hit.get_string(1)): names.append(hit.get_string(1))
	for name: String in names:
		var uses := 0
		for line: String in text.split("\n"):
			if line.contains("uniform"): continue
			if RegEx.create_from_string("\\b%s\\b" % name).search(line) != null: uses += 1
		if uses > 0: return true
	return false


## Shader text with #include files inlined and inactive #if/#ifdef blocks removed.
static func _active(code: String, defines: Dictionary, folder: String, depth: int) -> String:
	var out := PackedStringArray()
	var stack: Array[Array] = []   # [this branch active, some branch taken, parent active]
	for raw: String in code.split("\n"):
		var line := raw.strip_edges()
		var live := stack.is_empty() or bool(stack.back()[0])
		if line.begins_with("#ifdef") or line.begins_with("#ifndef") or line.begins_with("#if"):
			var on: bool
			if line.begins_with("#ifdef"): on = defines.has(line.substr(6).strip_edges())
			elif line.begins_with("#ifndef"): on = not defines.has(line.substr(7).strip_edges())
			else: on = _eval(line.substr(3), defines)
			stack.append([live and on, on, live])
		elif line.begins_with("#elif"):
			if stack.is_empty(): continue
			var top: Array = stack.back()
			var on := not bool(top[1]) and _eval(line.substr(5), defines)
			stack[stack.size() - 1] = [bool(top[2]) and on, bool(top[1]) or on, top[2]]
		elif line.begins_with("#else"):
			if stack.is_empty(): continue
			var top: Array = stack.back()
			stack[stack.size() - 1] = [bool(top[2]) and not bool(top[1]), true, top[2]]
		elif line.begins_with("#endif"):
			if not stack.is_empty(): stack.pop_back()
		elif not live:
			continue
		elif line.begins_with("#define"):
			var parts := line.substr(7).strip_edges().split(" ", false, 1)
			if not parts.is_empty(): defines[parts[0]] = int(parts[1]) if parts.size() > 1 and parts[1].is_valid_int() else 1
		elif line.begins_with("#include") and depth < 6:
			var path := line.substr(8).strip_edges().trim_prefix("\"").trim_suffix("\"")
			if not path.begins_with("res://"): path = folder.path_join(path).simplify_path()
			var include: Resource = load(path) if ResourceLoader.exists(path) else null
			if include != null and "code" in include: out.append(_active(str(include.get("code")), defines, path.get_base_dir(), depth + 1))
		else:
			out.append(raw)
	return "\n".join(out)


static func _eval(text: String, defines: Dictionary) -> bool:
	var source := text.strip_edges()
	var defined := RegEx.create_from_string("defined\\s*\\(?\\s*(\\w+)\\s*\\)?")
	for hit: RegExMatch in defined.search_all(source):
		source = source.replace(hit.get_string(0), "1" if defines.has(hit.get_string(1)) else "0")
	var words := RegEx.create_from_string("[A-Za-z_]\\w*")
	var names := PackedStringArray()
	for hit: RegExMatch in words.search_all(source):
		if not names.has(hit.get_string(0)) and not hit.get_string(0) in ["and", "or", "not"]: names.append(hit.get_string(0))
	var values := []
	for name: String in names: values.append(int(defines.get(name, 0)))
	var expression := Expression.new()
	if expression.parse(source, names) != OK: return false
	var result: Variant = expression.execute(values, null, false)
	return not expression.has_execute_failed() and (bool(result) if not result is int else int(result) != 0)


## SubViewports that rendered during about one second: path, size, update mode, GPU ms.
static func subviewports(owner: Node) -> Array:
	var all: Array[SubViewport] = []
	for node: Node in owner.get_tree().root.find_children("*", "SubViewport", true, false): all.append(node as SubViewport)
	var before := {}
	for view: SubViewport in all:
		RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), true)
		before[view] = RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid())
	var frames := 0
	var gpu := {}
	var drawn := {}
	var until := Time.get_ticks_msec() + 1000
	while Time.get_ticks_msec() < until or frames < 8:
		if not await SHUTDOWN.frame(owner): return []
		frames += 1
		for view: SubViewport in all:
			if not is_instance_valid(view): continue
			var ms := RenderingServer.viewport_get_measured_render_time_gpu(view.get_viewport_rid())
			gpu[view] = float(gpu.get(view, 0.0)) + ms
			# A viewport that did not draw keeps its last value; one that drew changes it.
			if ms > 0.0 and not is_equal_approx(ms, float(before.get(view, -1.0))): drawn[view] = int(drawn.get(view, 0)) + 1
			before[view] = ms
	var rows := []
	for view: SubViewport in all:
		if not is_instance_valid(view) or not drawn.has(view): continue
		rows.append({"path": _short_path(view), "size": "%dx%d" % [view.size.x, view.size.y],
			"mode": view.render_target_update_mode, "3d": not view.disable_3d, "frames_drawn": int(drawn[view]),
			"frames": frames, "gpu_ms": snappedf(float(gpu[view]) / frames, 0.01)})
	for view: SubViewport in all:
		if is_instance_valid(view): RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(), false)
	return rows


static func _short_path(node: Node) -> String:
	var parts := PackedStringArray()
	var at := node
	while at != null and parts.size() < 4:
		parts.insert(0, str(at.name))
		at = at.get_parent()
	return "/".join(parts)
