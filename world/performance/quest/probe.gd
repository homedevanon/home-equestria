extends RefCounted
## Quest profile package: on-device GPU cost probe (trial cut "probe").
## DELAY_S after world_ready, the probe hides one kind of content at a time for about STEP_S and
## logs the mean viewport GPU time as QUEST_PROBE lines (game log and quest_perf.log). Then it
## puts back every value it changed. The player must hold the head still while it runs: a turn
## of the head changes the frame more than most of the steps.
## "saved_ms" = base GPU ms - GPU ms with the step applied. Base is measured at the start and at
## the end; a large difference between the two means the numbers are not reliable.
## Does not use tools/: the group walk is a copy of the idea in tools/profile/quest_proxy.gd.
const QUEST := preload("res://world/performance/quest_profile.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const DELAY_S := 25.0
const STEP_S := 2.0
const SETTLE_S := 0.5
## Shader groups measured: the named ones always, then the largest others up to this count.
const MAX_GROUPS := 12
const NAMED := ["leaves", "terrain_contact", "toon_water", "impostor", "pony"]

static var _started := false


static func world_ready(game: Node) -> void:
	if _started or not QUEST.trial(&"probe"): return
	_started = true
	_run(game)


## Every wait ends early when the world leaves the tree (SHUTDOWN): the step in progress puts its
## value back and the probe stops.
static func _run(owner: Node) -> void:
	var delay := DELAY_S
	# PC proxy lab only: a shorter wait, so the lab run is still alive when the probe ends.
	if not OS.has_feature("android") and OS.get_environment("QUEST_PROBE_DELAY").is_valid_float():
		delay = OS.get_environment("QUEST_PROBE_DELAY").to_float()
	if not await SHUTDOWN.seconds(owner, delay): return
	var tree := owner.get_tree()
	var vp := tree.root
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var groups := {}
	_walk(tree.root, groups)
	var keys: Array = groups.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return groups[a].size() > groups[b].size())
	var chosen: Array[String] = []
	for key: String in keys:
		for word: String in NAMED:
			if key.contains(word) and not chosen.has(key): chosen.append(key)
	for key: String in keys:
		if chosen.size() >= MAX_GROUPS: break
		if not chosen.has(key): chosen.append(key)
	var steps := 7 + chosen.size()
	_log("start", {"steps": steps, "seconds": snappedf(steps * (STEP_S + SETTLE_S), 1.0),
		"groups": groups.size(), "note": "hold the head still"})

	var base: Dictionary = await _cost(owner)
	if base.is_empty(): return
	_row("base", base, base, 0)

	var terrain_owner := tree.get_first_node_in_group("world_terrain")
	var ground: Variant = terrain_owner.get("terrain") if terrain_owner != null else null
	if ground is Node3D:
		if not await _hide_step(owner, "Terrain3D ground", [ground], base): return

	if not await _hide_step(owner, "FarLandscape", tree.get_nodes_in_group("landscape"), base): return

	var env := _environment(tree)
	if env != null:
		var mode := env.background_mode
		env.background_mode = Environment.BG_COLOR
		var plain: Dictionary = await _cost(owner)
		env.background_mode = mode
		if plain.is_empty(): return
		_row("sky (background to clear colour; the fog-only sky pass stays)", plain, base, 1)

	var multimeshes: Array = []
	for key: String in groups:
		if key.begins_with("MultiMesh:"): multimeshes.append_array(groups[key])
	if not await _hide_step(owner, "all MultiMeshes", multimeshes, base): return

	for key: String in chosen:
		if not await _hide_step(owner, "shader " + key, groups[key], base): return

	var msaa := vp.msaa_3d
	if msaa != Viewport.MSAA_DISABLED:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		var no_msaa: Dictionary = await _cost(owner)
		vp.msaa_3d = msaa
		if no_msaa.is_empty(): return
		_row("MSAA off", no_msaa, base, 1)

	# All 3D off: the camera draws no layer, the sky is a clear colour and the depth fog is off
	# (with fog on, the engine still draws a full-screen fog-only sky over a clear colour). What
	# is left is the floor of the frame: clear, MSAA resolve, tonemap and the compositor hand-off.
	var camera := vp.get_camera_3d()
	if camera != null:
		var mask := camera.cull_mask
		var mode := env.background_mode if env != null else Environment.BG_CLEAR_COLOR
		var fog := env.fog_enabled if env != null else false
		camera.cull_mask = 0
		if env != null:
			env.background_mode = Environment.BG_COLOR
			env.fog_enabled = false
		var empty: Dictionary = await _cost(owner)
		if is_instance_valid(camera): camera.cull_mask = mask
		if env != null:
			env.background_mode = mode
			env.fog_enabled = fog
		if empty.is_empty(): return
		_row("all 3D off", empty, base, 1)

	var again: Dictionary = await _cost(owner)
	if again.is_empty(): return
	_row("base again", again, base, 0)
	_log("done", {"fps": Engine.get_frames_per_second()})


## Hides the visible nodes in the list, measures, shows them again. False: shutdown, stop.
static func _hide_step(owner: Node, what: String, nodes: Array, base: Dictionary) -> bool:
	var hidden: Array[Node3D] = []
	for node: Variant in nodes:
		if is_instance_valid(node) and node is Node3D and (node as Node3D).visible:
			(node as Node3D).visible = false
			hidden.append(node as Node3D)
	if hidden.is_empty():
		_log("skip", {"what": what, "why": "nothing visible"})
		return true
	var without: Dictionary = await _cost(owner)
	for node: Node3D in hidden:
		if is_instance_valid(node): node.visible = true
	if without.is_empty(): return false
	_row(what, without, base, hidden.size())
	return true


## Mean viewport GPU and CPU time over STEP_S, after SETTLE_S for the change to take effect.
## Empty at shutdown.
static func _cost(owner: Node) -> Dictionary:
	if not await SHUTDOWN.seconds(owner, SETTLE_S): return {}
	var rid := owner.get_tree().root.get_viewport_rid()
	var gpu := 0.0
	var cpu := 0.0
	var frames := 0
	var until := Time.get_ticks_usec() + int(STEP_S * 1e6)
	while Time.get_ticks_usec() < until or frames < 4:
		if not await SHUTDOWN.frame(owner): return {}
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		frames += 1
	return {"gpu": gpu / frames, "cpu": cpu / frames, "frames": frames}


static func _row(what: String, cost: Dictionary, base: Dictionary, nodes: int) -> void:
	_log("step", {"what": what, "nodes": nodes, "gpu_ms": snappedf(float(cost.gpu), 0.01),
		"saved_ms": snappedf(float(base.gpu) - float(cost.gpu), 0.01),
		"cpu_ms": snappedf(float(cost.cpu), 0.01), "frames": int(cost.frames)})


static func _log(kind: String, data: Dictionary) -> void:
	data["kind"] = kind
	var line := "QUEST_PROBE " + JSON.stringify(data)
	print(line)
	QUEST.mark(line)


## The Environment that draws: the camera's, else the root viewport's world. (Until 2026-12-14
## this took the node named "WorldEnvironment", else the last WorldEnvironment in the tree. In the
## town that name is the sky controller, so the sky step was right on the PC proxy, but a camera
## environment or another node of that name would have made the sky steps switch nothing.)
static func _environment(tree: SceneTree) -> Environment:
	var camera := tree.root.get_camera_3d()
	if camera != null and camera.environment != null: return camera.environment
	var world := tree.root.find_world_3d()
	return world.environment if world != null else null


## Visible geometry grouped by node kind and the shader file of its first material.
static func _walk(node: Node, groups: Dictionary) -> void:
	if node is GeometryInstance3D and (node as GeometryInstance3D).is_visible_in_tree():
		var key := _shader_key(node as GeometryInstance3D)
		if not groups.has(key): groups[key] = []
		groups[key].append(node)
	for child: Node in node.get_children(): _walk(child, groups)


static func _shader_key(node: GeometryInstance3D) -> String:
	var mat: Material = node.material_override
	if mat == null and node is MeshInstance3D and (node as MeshInstance3D).mesh != null \
			and (node as MeshInstance3D).mesh.get_surface_count() > 0:
		mat = (node as MeshInstance3D).get_active_material(0)
	elif mat == null and node is MultiMeshInstance3D:
		var mm := (node as MultiMeshInstance3D).multimesh
		if mm != null and mm.mesh != null and mm.mesh.get_surface_count() > 0: mat = mm.mesh.surface_get_material(0)
	var kind := node.get_class().replace("Instance3D", "")
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
		var path: String = (mat as ShaderMaterial).shader.resource_path
		return kind + ":" + (path.get_file() if not path.is_empty() and not "::" in path else "inline_shader")
	if mat is BaseMaterial3D:
		return kind + ":standard" + (":alpha" if (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else "")
	return kind + ":no_material"
