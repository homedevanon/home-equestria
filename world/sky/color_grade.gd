extends RefCounted
## Storybook colour grade (dev 2026-09-30: "the game in general just needs some post processing
## and touch ups to really make everything shine"). A small 3D lookup table on the Environment's
## colour correction, after tonemapping: warm highlights and faintly cool shadows by day, honey
## highlights and violet shadows at golden hour, moonlit blue at night. Split toning only, so
## it never clips or shifts exposure; the sky controller's saturation and contrast stay as they
## were. Night -> day -> golden is baked once as STEPS tables on a worker thread at startup and
## the controller picks the nearest, so no frame builds a table. Setting video/color_grade.
const SIZE := 17
## Show look (v0.5.1): the picture keeps painted colours exactly as they are up to KNEE; anything brighter
## (lamps, sun glints, magic) rolls off softly up to HEAD times white, in its own hue. The engine's straight tone
## curve feeds the table colour / HEAD. Realism Style has its own tables (_real), without that headroom.
const HEAD := 3.0
const KNEE := 0.86
const FINE := 33
const STEPS := 9
## Show look: depth at night and at golden hour, none by day. An S-curve inside the table: black and white stay where they are. The
## Environment's own contrast cannot do it here: it works on the picture divided by HEAD, where 1.07 turns every dark colour black.
const CONTRAST_NIGHT := 0.14
const CONTRAST_GOLDEN := 0.16
## [shadow tint, highlight tint, strength] per mood; tints are RGB offsets at full weight.
## Shadow tints stay small: at dusk and night the shadows are most of the frame, and a
## bigger lift read as muddy violet and washed-out blue in the first review renders.
const NIGHT := [Vector3(-0.012, -0.004, 0.018), Vector3(-0.006, 0.0, 0.02), 1.0]
const DAY := [Vector3(-0.006, 0.0, 0.011), Vector3(0.012, 0.006, -0.007), 1.0]
const GOLDEN := [Vector3(0.004, -0.005, 0.018), Vector3(0.070, 0.028, -0.045), 1.0]
const REAL_DAY := [Vector3(-0.012, 0.0, 0.022), Vector3(0.03, 0.016, -0.018), 1.0]
const REAL_GOLDEN := [Vector3(0.008, -0.006, 0.012), Vector3(0.08, 0.035, -0.05), 1.0]
static var _tables: Array[ImageTexture3D] = []
static var _real: Array[ImageTexture3D] = []
static var _task := -1

static func start() -> void:
	if _task >= 0 or not _tables.is_empty(): return
	_task = WorkerThreadPool.add_task(_build_all, false, "color grade tables")

## Leaving the world: join the table build so no worker still holds it at quit.
static func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

static func ready() -> bool:
	if _tables.is_empty() and _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	return not _tables.is_empty()

## Table for daylight 0..1 and golden 0..1 (sky_controller's daylight() and golden_amount()).
static func table(daylight: float, golden: float, show := true) -> Texture3D:
	if not ready(): return null
	if show:
		# 0..4 night -> golden, 4..8 golden -> day: the sun always sets through golden hour, so no step is skipped.
		return _tables[roundi(maxf(daylight, 0.0) * 8.0) if daylight < 0.5 else 8 - roundi(clampf(golden, 0.0, 1.0) * 4.0)]
	# Tables 0..4 run night -> day, 5..8 day -> golden.
	var index := roundi(clampf(daylight, 0.0, 1.0) * 4.0)
	if golden > 0.05 and daylight > 0.25: index = 4 + roundi(clampf(golden, 0.0, 1.0) * 4.0)
	return _real[clampi(index, 0, STEPS - 1)]

## How far above white the tables of a style reach.
static func head(show: bool) -> float: return HEAD if show else 1.0

static func _build_all() -> void:
	var built: Array[ImageTexture3D] = []
	var real: Array[ImageTexture3D] = []
	for i in STEPS:
		var t := float(i) / 4.0 if i <= 4 else float(i - 4) / 4.0
		built.append(_build_open(_mix(NIGHT, GOLDEN, t) if i <= 4 else _mix(GOLDEN, DAY, t), lerpf(CONTRAST_NIGHT, CONTRAST_GOLDEN, t) if i <= 4 else lerpf(CONTRAST_GOLDEN, 0.0, t)))
		real.append(_build(_mix(NIGHT, REAL_DAY, t) if i <= 4 else _mix(REAL_DAY, REAL_GOLDEN, t)))
	_real = real
	_tables = built

static func _mix(a: Array, b: Array, t: float) -> Array:
	return [(a[0] as Vector3).lerp(b[0], t), (a[1] as Vector3).lerp(b[1], t), lerpf(a[2], b[2], t)]

static func _build(mood: Array) -> ImageTexture3D:
	var shadow: Vector3 = mood[0]; var highlight: Vector3 = mood[1]; var strength: float = mood[2]
	var layers: Array[Image] = []
	for b in SIZE:
		var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
		for g in SIZE:
			for r in SIZE:
				var c := Vector3(r, g, b) / float(SIZE - 1)
				var luma := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var low := (1.0 - luma) * (1.0 - luma)
				var high := luma * luma
				var out := c + (shadow * low + highlight * high) * strength
				image.set_pixel(r, g, Color(clampf(out.x, 0.0, 1.0), clampf(out.y, 0.0, 1.0), clampf(out.z, 0.0, 1.0)))
		layers.append(image)
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_RGB8, SIZE, SIZE, SIZE, false, layers)
	return texture

## The table with headroom: entry = what the screen shows for light = HEAD * entry colour.
static func _build_open(mood: Array, contrast: float) -> ImageTexture3D:
	var shadow: Vector3 = mood[0] * mood[2]; var highlight: Vector3 = mood[1] * mood[2]
	var axis := PackedFloat32Array()
	# The engine reads the table at texel centres. The first entry stands for black, or black would be grey.
	for i in FINE: axis.append(0.0 if i == 0 else Color((float(i) + 0.5) / float(FINE), 0.0, 0.0).srgb_to_linear().r * HEAD)
	var layers: Array[Image] = []
	for b in FINE:
		var data := PackedFloat32Array()
		data.resize(FINE * FINE * 4)
		var at := 0
		for g in FINE:
			for r in FINE:
				var c := Vector3(axis[r], axis[g], axis[b])
				var peak := maxf(c.x, maxf(c.y, c.z))
				if peak > KNEE:
					# Soft end: 0.86 stays 0.86, everything above closes in on white and pales a little.
					var over := peak - KNEE
					var top := KNEE + (1.0 - KNEE) * over / (over + (1.0 - KNEE)) * (1.0 + (1.0 - KNEE) / (HEAD - KNEE))
					c = (c * (top / peak)).lerp(Vector3(top, top, top), smoothstep(1.0, HEAD, peak) * 0.5)
				var e := Color(clampf(c.x, 0.0, 1.0), clampf(c.y, 0.0, 1.0), clampf(c.z, 0.0, 1.0)).linear_to_srgb()
				e = e.lerp(Color(smoothstep(0.0, 1.0, e.r), smoothstep(0.0, 1.0, e.g), smoothstep(0.0, 1.0, e.b)), contrast)
				var luma := e.r * 0.2126 + e.g * 0.7152 + e.b * 0.0722
				var add := shadow * ((1.0 - luma) * (1.0 - luma)) + highlight * (luma * luma)
				data[at] = clampf(e.r + add.x, 0.0, 1.0)
				data[at + 1] = clampf(e.g + add.y, 0.0, 1.0)
				data[at + 2] = clampf(e.b + add.z, 0.0, 1.0)
				data[at + 3] = 1.0
				at += 4
		var image := Image.create_from_data(FINE, FINE, false, Image.FORMAT_RGBAF, data.to_byte_array())
		image.convert(Image.FORMAT_RGBAH)
		layers.append(image)
	var texture := ImageTexture3D.new()
	texture.create(Image.FORMAT_RGBAH, FINE, FINE, FINE, false, layers)
	return texture
