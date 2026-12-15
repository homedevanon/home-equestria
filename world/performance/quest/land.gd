extends RefCounted
## Quest profile package: the far landscape (the mountains and plains past the near ground,
## world/terrain/far_landscape.gdshader). The near ground's own cuts are in
## world/terrain/gaea_material.gd (_quest_edits), because that shader is built at run time.
##
## The far landscape starts at 0.85 of the resident terrain window (1.36 km on Very Low). There
## every pixel is more than a kilometre away, so detail finer than some metres is below a pixel.
##
## far_lite: each far ground layer of the auto material is one texture read (was two scales, and
## three sides on slopes: up to six). The game does not turn the auto material on today, so this
## cut does nothing until it does.
##
## far_normal3: the slope comes from three height reads (this point, +x, +z), not four around
## the point plus one. The normal moves by half a height texel (4 m): not visible from 1.4 km.
##
## far_stone_lite and far_rock_lite (fewer stone and strata reads in the far landscape) were
## measured and left out: in the open view the whole far landscape costs 1.6 ms on the PC proxy,
## and its shading is a small part of that (QUEST_FAR_PROBE, 2026-12-14). Cheaper far shading
## does not pay for a change of look.
const FAR := "res://world/terrain/far_landscape.gdshader"

static func shader_patches() -> Array:
	return [
		{"cut": "far_lite", "path": FAR, "edits": [
			["	for (int k = 0; k < 2; k++) {", "	for (int k = 0; k < 1; k++) {"],
			["		if (tri) {", "		if (false) {"],
			["		col += c * .5;", "		col += c;"],
			["uniform sampler2DArray auto_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;", "uniform sampler2DArray auto_tex : source_color, filter_linear_mipmap, repeat_enable;"],
		]},
		{"cut": "far_normal3", "path": FAR, "edits": [
			["	float hx = far_h(xz + vec2(e, 0.0)) - far_h(xz - vec2(e, 0.0));\n	float hz = far_h(xz + vec2(0.0, e)) - far_h(xz - vec2(0.0, e));\n	vec3 n = normalize(vec3(-hx, 2.0 * e, -hz));\n	float h = far_h(xz);",
				"	float h = far_h(xz);  // Quest far_normal3: three height reads\n	float hx = far_h(xz + vec2(e, 0.0)) - h;\n	float hz = far_h(xz + vec2(0.0, e)) - h;\n	vec3 n = normalize(vec3(-hx, e, -hz));"],
		]},
	]


## Trial cut far_probe (lab and headset): what each part of the far landscape shader costs. When
## the camera has been still for STILL_S, the far shader is swapped for one variant at a time and
## the viewport GPU time logged as QUEST_FAR_PROBE lines. A camera move starts it again. The
## shader the game uses comes back at the end.
const STILL_S := 2.5
const PROBE_VARIANTS := [
	["no far land", [["	if (length(xz - CAMERA_POSITION_WORLD.xz) < inner_radius) discard;", "	discard;"]]],
	["no land cover", [["	if (land_cover_amount > 0.0) col = far_land_cover", "	if (false) col = far_land_cover"]]],
	["no highland", [["	if (highland_active) highland_belt", "	if (false) highland_belt"], ["	if (highland_active && h > 125.0) {", "	if (false) {"], ["	if (highland_active) highland_air", "	if (false) highland_air"]]],
	["no limestone", [["	ct_limestone(vec3(xz.x,h,xz.y),n,ct_skin,ct_facing,ct_mix);", "	ct_mix = 0.0; ct_skin = vec3(0.0); ct_facing = n;"]]],
	["no seasons", [["	col = mix(col, season_ground_turn(col, world_pos), green);", ""], ["	col = season_snow_albedo(col, season_snow_on(n, world_pos) * (1.0 - green));", ""]]],
	["no snow maps", [["	float snow = has_snow_map ?", "	float snow = false ?"]]],
]
static var _probing := false


static func world_ready(game: Node) -> void:
	if _probing or not preload("res://world/performance/quest_profile.gd").trial(&"far_probe"): return
	_probing = true
	_probe(game.get_tree())


static func _probe(tree: SceneTree) -> void:
	var far := tree.get_first_node_in_group("landscape")
	var material: ShaderMaterial = far.get("_material") if far != null else null
	if material == null:
		print("QUEST_FAR_PROBE {\"skip\": \"no far landscape\"}"); return
	var original: Shader = material.shader
	RenderingServer.viewport_set_measure_render_time(tree.root.get_viewport_rid(), true)
	var done := 0
	for attempt in 8:
		if done >= 2: break
		if not await _still(tree, STILL_S): continue
		var eye := _eye(tree)
		var rows: Array = []
		var moved := false
		for variant: Array in [["as used", []]] + PROBE_VARIANTS:
			var code := original.code
			for edit: Array in variant[1]:
				code = code.replace(str(edit[0]), str(edit[1])) if code.count(str(edit[0])) == 1 else "MISS"
			if code == "MISS":
				rows.append({"what": variant[0], "skip": "text not found"}); continue
			var shader := Shader.new()
			shader.code = code
			material.shader = shader
			await tree.create_timer(0.8).timeout
			var gpu := await _gpu(tree, 0.8)
			if _eye(tree).distance_to(eye) > 0.5: moved = true; break
			rows.append({"what": variant[0], "gpu": snappedf(gpu, 0.01)})
		material.shader = original
		if moved: continue
		var base := float((rows[0] as Dictionary).gpu)
		for row: Dictionary in rows:
			if row.has("gpu"): row["saved"] = snappedf(base - float(row.gpu), 0.01)
			row["eye"] = "%.0f %.0f %.0f" % [eye.x, eye.y, eye.z]
			print("QUEST_FAR_PROBE ", JSON.stringify(row))
		done += 1
	if done == 0: print("QUEST_FAR_PROBE {\"skip\": \"camera never still\"}")


static func _eye(tree: SceneTree) -> Vector3:
	var camera := tree.root.get_camera_3d()
	return camera.global_position if camera != null else Vector3.ZERO


static func _still(tree: SceneTree, seconds: float) -> bool:
	var eye := _eye(tree)
	var since := Time.get_ticks_msec()
	while Time.get_ticks_msec() - since < int(seconds * 1000.0):
		await tree.process_frame
		if _eye(tree).distance_to(eye) > 0.5:
			eye = _eye(tree); since = Time.get_ticks_msec()
			if not is_instance_valid(tree.root): return false
	return true


static func _gpu(tree: SceneTree, seconds: float) -> float:
	var rid := tree.root.get_viewport_rid()
	var total := 0.0
	var frames := 0
	var until := Time.get_ticks_usec() + int(seconds * 1e6)
	while Time.get_ticks_usec() < until or frames < 4:
		await RenderingServer.frame_post_draw
		total += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		frames += 1
	return total / frames
