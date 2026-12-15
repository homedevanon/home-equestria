extends RefCounted
## Quest profile package: the AgX tonemap moved into the colour-correction table (cut tonemap_lut).
##
## PC proxy floor (Radeon, empty eye image, 3360 x 1760, 2026-12-14): the AgX tonemap is 1.6 ms of
## every frame, more than MSAA 2x on an empty image (1.1 ms). It is per-pixel arithmetic (log2,
## a 6th-order curve, pow, two 3x3 matrices), so a tile GPU pays it too. The table look-up that
## already runs after it (the storybook grade, world/sky/color_grade.gd) costs 0.25 ms together
## with the saturation and contrast step.
##
## The Mobile renderer's eye buffer is UNORM with a luminance multiplier of 2 (Godot 4.5
## RenderForwardMobile::_render_buffers_get_luminance_multiplier): the tonemap never sees a value
## over 2.0 x exposure. So, with the Linear tonemapper and an exposure of e / (2 * MAX_EXPOSURE),
## the value that reaches the table, sRGB(e * x / (2 * MAX_EXPOSURE)), maps one-to-one to the AgX
## input e * x. The table is then made to hold, for that input: AgX, sRGB encoding, the
## environment's brightness, contrast and saturation, and the grade table the sky controller chose.
## The engine's own steps after the table are the same as before. The exposure stays live.
## Python model of the 33^3 table, sampled the engine's way, against the shader maths: mean error
## 0.23 of 255, 99 % of colours within 1.9 of 255, worst 4 (deep shadows).
##
## The sky controller keeps writing its values (exposure, saturation, contrast, grade table). The
## check before each frame takes every value that is not the one written here as the controller's
## new value, makes a new table on a worker thread when the inputs moved, and writes its own values
## back. Until the first table is ready the engine's AgX runs as before.
const QUEST := preload("res://world/performance/quest_profile.gd")
const COLOR_GRADE := preload("res://world/sky/color_grade.gd")
const SIZE := 33
const MAX_EXPOSURE := 1.25
const META := &"quest_tonemap_lut"
## AgX constants of Godot 4.5 servers/rendering/renderer_rd/shaders/effects/tonemap.glsl (the mat3
## literals there are column-major: these rows are its columns).
const INSET := [Vector3(0.54490813676363087053, 0.14044005884001287035, 0.088827411851915368603),
	Vector3(0.37377945959812267119, 0.75410959864013760045, 0.17887712465043811023),
	Vector3(0.081384976686407536266, 0.10543358536857773485, 0.73224999956948382528)]
const OUTSET := [Vector3(1.9645509602733325934, -0.29932243390911083839, -0.16436833806080403409),
	Vector3(-0.85585845117807513559, 1.3264510741502356555, -0.23822464068860595117),
	Vector3(-0.10886710826831608324, -0.027084020983874825605, 1.402665347143271889)]
const MIN_EV := -12.4739311883324
const MAX_EV := 4.02606881166759

static var _hooked := false
## Per environment instance id: {"src": the controller's values, "own": what was written here}.
static var _states := {}
## Built tables by key, and the key being built.
static var _tables := {}
static var _building := ""
static var _task := -1
static var _result: ImageTexture3D
static var _logged := false
## Labs only (tools/profile/quest_proxy.gd --tonemap-check): true hands the engine's own AgX back
## for an A/B picture of the same frame.
static var lab_engine_agx := false


static func world_ready(_game: Node) -> void:
	if _hooked or not QUEST.cut(&"tonemap_lut"): return
	_hooked = true
	RenderingServer.frame_pre_draw.connect(_before_frame)


static func _before_frame() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return
	var camera := tree.root.get_camera_3d()
	var env: Environment = camera.environment if camera != null and camera.environment != null else null
	if env == null and tree.root.world_3d != null: env = tree.root.world_3d.environment
	if env == null: return
	_collect_build()
	var id := env.get_instance_id()
	if not _states.has(id):
		# Only an AgX environment, or a copy of one this package already runs (the dream copies it).
		if env.tonemap_mode != Environment.TONE_MAPPER_AGX and not env.has_meta(META): return
		_states[id] = {"src": _read(env), "own": {}}
		if env.has_meta(META): (_states[id].src as Dictionary)["tonemap"] = Environment.TONE_MAPPER_AGX
		env.set_meta(META, true)
	var state: Dictionary = _states[id]
	var src: Dictionary = state.src
	var own: Dictionary = state.own
	var now := _read(env)
	for key: String in now:
		if not own.has(key) or now[key] != own[key]: src[key] = now[key]
	# Linear is this package's own tonemapper: a write of it (a lab putting back what it read) is
	# not a new choice. The game itself only ever writes AgX (sky controller) or nothing.
	if int(src.tonemap) == Environment.TONE_MAPPER_LINEAR: src["tonemap"] = Environment.TONE_MAPPER_AGX
	# A table the grade does not know (another writer) or a tonemapper other than AgX: hand back.
	var grade := _grade_index(src.lut as Texture3D)
	if lab_engine_agx or int(src.tonemap) != Environment.TONE_MAPPER_AGX or grade == -2 or not bool(src.adjust):
		_write(env, src, own, src)
		return
	# Steps of 0.01 (under 1 of 255): dawn and dusk move saturation and contrast every frame, and
	# a table takes about 40 ms of a worker thread on the PC.
	var bcs := Vector3(snappedf(float(src.brightness), 0.01), snappedf(float(src.contrast), 0.01), snappedf(float(src.saturation), 0.01))
	var key := "%d|%.2f|%.2f|%.2f" % [grade, bcs.x, bcs.y, bcs.z]
	if not _tables.has(key) and _building.is_empty(): _start_build(key, grade, bcs)
	var table: ImageTexture3D = _tables.get(key, _tables.get(state.get("last", ""), null))
	if table == null:
		_write(env, src, own, src)
		return
	if _tables.has(key): state["last"] = key
	_write(env, {"tonemap": Environment.TONE_MAPPER_LINEAR, "exposure": float(src.exposure) / (2.0 * MAX_EXPOSURE),
		"brightness": 1.0, "contrast": 1.0, "saturation": 1.0, "lut": table, "adjust": true}, own, src)
	if not _logged:
		_logged = true
		print("[quest] tonemap_lut: AgX, adjustments and grade now in a %d^3 table (key %s)" % [SIZE, key])


static func _read(env: Environment) -> Dictionary:
	return {"tonemap": env.tonemap_mode, "exposure": env.tonemap_exposure, "brightness": env.adjustment_brightness,
		"contrast": env.adjustment_contrast, "saturation": env.adjustment_saturation, "lut": env.adjustment_color_correction,
		"adjust": env.adjustment_enabled}


## Writes only what differs, and remembers it as this package's own value.
static func _write(env: Environment, want: Dictionary, own: Dictionary, _src: Dictionary) -> void:
	if env.tonemap_mode != int(want.tonemap): env.tonemap_mode = int(want.tonemap) as Environment.ToneMapper
	if env.tonemap_exposure != float(want.exposure): env.tonemap_exposure = float(want.exposure)
	if env.adjustment_brightness != float(want.brightness): env.adjustment_brightness = float(want.brightness)
	if env.adjustment_contrast != float(want.contrast): env.adjustment_contrast = float(want.contrast)
	if env.adjustment_saturation != float(want.saturation): env.adjustment_saturation = float(want.saturation)
	if env.adjustment_color_correction != want.lut: env.adjustment_color_correction = want.lut as Texture
	if env.adjustment_enabled != bool(want.adjust): env.adjustment_enabled = bool(want.adjust)
	# Read back: the Environment keeps 32-bit floats, so a written double does not compare equal.
	var back := _read(env)
	for key: String in back: own[key] = back[key]


## -1: no grade table; 0..8: COLOR_GRADE's table; -2: a table from somewhere else.
static func _grade_index(table: Texture3D) -> int:
	if table == null: return -1
	var index := COLOR_GRADE._tables.find(table)
	return index if index >= 0 else -2


static func _start_build(key: String, grade: int, bcs: Vector3) -> void:
	_building = key
	_task = WorkerThreadPool.add_task(_build_task.bind(grade, bcs), false, "quest tonemap table")


static func _collect_build() -> void:
	if _task < 0 or not WorkerThreadPool.is_task_completed(_task): return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	if _result != null:
		# Few tables live at once: the grade steps through 9 moods and the adjustments move slowly.
		if _tables.size() >= 6: _tables.erase(_tables.keys()[0])
		_tables[_building] = _result
	_result = null
	_building = ""


static func _build_task(grade: int, bcs: Vector3) -> void:
	_result = build(grade, bcs)


## The table: input sRGB(e * x / (2 * MAX_EXPOSURE)) per channel, output what the engine shows for
## AgX(e * x) followed by brightness/contrast/saturation and the grade.
static func build(grade: int, bcs: Vector3) -> ImageTexture3D:
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_RGB8, SIZE, SIZE, SIZE, false, build_layers(grade, bcs))
	return texture


static func build_layers(grade: int, bcs: Vector3) -> Array[Image]:
	var mood: Array = []
	if grade >= 0:
		mood = COLOR_GRADE._mix(COLOR_GRADE.NIGHT, COLOR_GRADE.DAY, float(grade) / 4.0) if grade <= 4 \
			else COLOR_GRADE._mix(COLOR_GRADE.DAY, COLOR_GRADE.GOLDEN, float(grade - 4) / 4.0)
	var scale := 2.0 * MAX_EXPOSURE
	var axis := PackedFloat32Array()
	# The engine samples the table with the colour as a 0..1 texture coordinate, so texel i is hit
	# exactly at (i + 0.5) / SIZE, not at i / (SIZE - 1) (that shift alone was 2.4 of 255 mean
	# error in the Python model; with texel centres it is 0.23).
	for i in SIZE: axis.append(_to_linear((float(i) + 0.5) / float(SIZE)) * scale)
	var layers: Array[Image] = []
	for b in SIZE:
		var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
		for g in SIZE:
			for r in SIZE:
				var c := _agx(Vector3(axis[r], axis[g], axis[b]))
				c = Vector3(_to_srgb(c.x), _to_srgb(c.y), _to_srgb(c.z))
				c = c * bcs.x
				c = Vector3(0.5, 0.5, 0.5) + (c - Vector3(0.5, 0.5, 0.5)) * bcs.y
				var grey := (c.x + c.y + c.z) * 0.33333
				c = Vector3(grey, grey, grey) + (c - Vector3(grey, grey, grey)) * bcs.z
				c = c.clamp(Vector3.ZERO, Vector3.ONE)
				if not mood.is_empty():
					# The engine reads the grade's own 17^3 table at texel centres while that table
					# was made for i / 16: the look the game has today includes that small contrast
					# lift (darks down, lights up, up to 4 of 255). Same input shift here, or the
					# picture comes out flatter (PC proxy run floor-d: luma sd -2, Python model -2.7).
					c = ((c * float(COLOR_GRADE.SIZE) - Vector3(0.5, 0.5, 0.5)) / float(COLOR_GRADE.SIZE - 1)).clamp(Vector3.ZERO, Vector3.ONE)
					var luma := c.dot(Vector3(0.2126, 0.7152, 0.0722))
					c += ((mood[0] as Vector3) * (1.0 - luma) * (1.0 - luma) + (mood[1] as Vector3) * luma * luma) * float(mood[2])
					c = c.clamp(Vector3.ZERO, Vector3.ONE)
				image.set_pixel(r, g, Color(c.x, c.y, c.z))
		layers.append(image)
	return layers


static func _agx(color: Vector3) -> Vector3:
	var c := color.max(Vector3(2e-10, 2e-10, 2e-10))
	c = (INSET[0] as Vector3) * c.x + (INSET[1] as Vector3) * c.y + (INSET[2] as Vector3) * c.z
	c = Vector3(_curve(c.x), _curve(c.y), _curve(c.z))
	return (OUTSET[0] as Vector3) * c.x + (OUTSET[1] as Vector3) * c.y + (OUTSET[2] as Vector3) * c.z


static func _curve(v: float) -> float:
	var x := (clampf(log(v) / log(2.0), MIN_EV, MAX_EV) - MIN_EV) / (MAX_EV - MIN_EV)
	var x2 := x * x
	var x4 := x2 * x2
	var y := 0.021 * x + 4.0111 * x2 - 25.682 * x2 * x + 70.359 * x4 - 74.778 * x4 * x + 27.069 * x4 * x2
	return pow(maxf(y, 0.0), 2.4)


static func _to_srgb(v: float) -> float:
	var c := clampf(v, 0.0, 1.0)
	return 12.92 * c if c < 0.0031308 else 1.055 * pow(c, 1.0 / 2.4) - 0.055


static func _to_linear(s: float) -> float:
	return s / 12.92 if s < 0.04045 else pow((s + 0.055) / 1.055, 2.4)
