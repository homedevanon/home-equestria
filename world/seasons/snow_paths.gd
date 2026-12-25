extends RefCounted
## Persist substantial surface changes in sparse eight-metre tiles. Red is
## cleared depth and green is the lip beside a push. Neither alters the
## ground collider or navigation. Individual hoof marks live in SnowTrail.
const SIZE := 32
const PITCH := .25
const TILES := 8
const SPAN := SIZE * PITCH * TILES
const CAP := 96
const KEY := "snow_paths"
const ZERO := "res://world/seasons/baked/black_1x1.tres"
const REFILL_STEP := .03125
var cells := {}
var _packed := {}
var _covered := {}
var _traffic := {}
var _refill := 0.0
var _changed := false
var _origin := Vector2i.MAX
var _dirty := true
var _texture: ImageTexture
var _last_edit := Vector2i.MAX

func _tile(p: Vector2) -> Vector2i:
	return Vector2i((p / (SIZE * PITCH)).floor())

func _image(key: Vector2i) -> Image:
	if not cells.has(key):
		if cells.size() >= CAP:
			var old: Vector2i = cells.keys()[0]
			cells.erase(old)
			_packed.erase(old)
			_covered.erase(old)
		cells[key] = Image.create(SIZE, SIZE, false, Image.FORMAT_RG8)
	return cells[key]

func _read(point: Vector2) -> Color:
	var k := _tile(point)
	if not cells.has(k): return Color.BLACK
	var pos := Vector2i((point / PITCH).floor()) - k * SIZE
	return cells[k].get_pixelv(pos)

func cleared(at: Vector3) -> float:
	return _read(Vector2(at.x, at.z)).r if not cells.is_empty() and at.is_finite() else 0.

func depth(at: Vector3, snow: float) -> float:
	if cells.is_empty() or not at.is_finite(): return snow
	var g := _read(Vector2(at.x, at.z))
	var cut := lerpf(g.r, smoothstep(.52, .87, g.r), smoothstep(.38, .77, g.r))
	return clampf(snow * (1. - cut) + g.g, 0., 1.)

func _pixel(p: Vector2i, dig: float, bank: float) -> bool:
	var key := Vector2i((Vector2(p) / float(SIZE)).floor())
	var img := _image(key)
	var pos := p - key * SIZE
	var c := img.get_pixelv(pos)
	var cut := maxf(c.r, dig)
	# Passes only bank loose snow. Sweeping the same bare patch cannot
	# generate a new heap and a second pass can cut through the first lip.
	var rim := maxf(0., c.g - dig) if dig > .0 else maxf(c.g, bank * (1. - c.r))
	var ink := Color(cut, rim, 0)
	if absf(c.r - cut) < .004 and absf(c.g - rim) < .004: return false
	img.set_pixelv(pos, ink)
	if _last_edit != key:
		# Keep frequently travelled tiles when a distant new stretch opens.
		_last_edit = key
		cells.erase(key)
		cells[key] = img
	_packed.erase(key)
	_covered[key] = 0
	_changed = true
	_dirty = true
	return true

## A continuous swath, even if a held shovel moved between input ticks.
## Refuse a warp or an invalid coordinate instead of clearing the intervening map.
func scrape(a: Vector3, b: Vector3, available: float) -> bool:
	if not a.is_finite() or not b.is_finite() or not is_finite(available) or available < .08: return false
	if a.distance_squared_to(b) > 2.25 or a.length_squared() > 4.0e8: return false
	var start := Vector2(a.x, a.z)
	var end := Vector2(b.x, b.z)
	var lo := Vector2i(((start.min(end) - Vector2.ONE * .761) / PITCH).floor())
	var hi := Vector2i(((start.max(end) + Vector2.ONE * .761) / PITCH).floor())
	var dug := false
	var edge: Array[Vector2i] = []
	for j in range(lo.y, hi.y + 1):
		for i in range(lo.x, hi.x + 1):
			var px := Vector2i(i, j)
			var at := (Vector2(px) + Vector2(.5, .5)) * PITCH
			var foot := start if start == end else Geometry2D.get_closest_point_to_segment(at, start, end)
			var radius := at.distance_to(foot)
			if radius < .485:
				var dig := 1.0 - smoothstep(.272, .485, radius)
				dug = _pixel(px, dig, 0.) or dug
			elif radius < .688: edge.append(px)
	if dug:
		for px in edge: _pixel(px, 0., clampf(available, 0., 1.) * .24)
	return dug

## Only repeated traffic leaves a durable compacted route. Do not turn
## a single hoofprint into a save edit. Bound even the temporary counters.
func pass_over(point: Vector2) -> bool:
	var key := Vector2i((point * 2.).floor())
	if not _traffic.has(key) and _traffic.size() >= 1024: _traffic.erase(_traffic.keys()[0])
	var n := int(_traffic.get(key, 0)) + 1
	_traffic[key] = n
	if n < 5: return false
	_traffic.erase(key)
	var changed := false
	for i in 2:
		for j in 2:
			changed = _pixel(key * 2 + Vector2i(i, j), .36, 0.) or changed
	return changed

## Use integrated new snowfall. It can fill a path even while the general
## snow cover is at its ceiling. Freshness alone never refills a path.
func weather(snow: float, cover: float) -> void:
	if cover <= .001:
		if not cells.is_empty():
			reset()
			_changed = true
		elif not _traffic.is_empty(): _traffic.clear()
		return
	if snow <= .0 or cells.is_empty() and _traffic.is_empty(): return
	_refill += snow
	if _refill < REFILL_STEP: return
	var steps := floori(_refill / REFILL_STEP)
	_refill -= steps * REFILL_STEP
	_traffic.clear()
	if cells.is_empty(): return
	if steps >= 19:
		reset()
	else:
		for key: Vector2i in cells.keys():
			_covered[key] = int(_covered.get(key, 0)) + steps
			if _covered[key] >= 19:
				cells.erase(key)
				_covered.erase(key)
			else:
				var img: Image = cells[key]
				img.adjust_bcs(pow(.84, steps), 1., 1.)
		_packed.clear()
	_dirty = true
	_changed = true
	if cells.is_empty() and _texture != null:
		RenderingServer.global_shader_parameter_set("winter_paths_rect", Vector4.ZERO)

func save_into(block: Dictionary) -> bool:
	if not _changed: return false
	if cells.is_empty():
		block.erase(KEY)
	else:
		var rows := []
		for k: Vector2i in cells:
			if not _packed.has(k):
				_packed[k] = Marshalls.raw_to_base64(cells[k].get_data())
			rows.append([k.x, k.y, _packed[k], int(_covered.get(k, 0))])
		block[KEY] = rows
	_changed = false
	return true

func reset() -> void:
	cells.clear()
	_last_edit = Vector2i.MAX
	_covered.clear()
	_packed.clear()
	_traffic.clear()
	_refill = 0.
	_dirty = true
	_changed = false
	_origin = Vector2i.MAX
	if _texture != null:
		RenderingServer.global_shader_parameter_set("winter_paths_rect", Vector4.ZERO)
		RenderingServer.global_shader_parameter_set("winter_paths_map", load(ZERO))
		_texture = null

func restore(block: Dictionary) -> void:
	reset()
	var rows: Variant = block.get(KEY)
	if not rows is Array: return
	for row: Variant in rows.slice(0, CAP):
		if not row is Array or row.size() != 4 or not row[2] is String: continue
		if typeof(row[0]) not in [TYPE_INT, TYPE_FLOAT] or typeof(row[1]) not in [TYPE_INT, TYPE_FLOAT]: continue
		var t := Vector2(row[0], row[1])
		if not t.is_finite() or t.floor() != t or t.length_squared() > 7.0e6: continue
		if row[2].length() != 2732: continue
		var bytes := Marshalls.base64_to_raw(row[2])
		if bytes.size() != SIZE * SIZE * 2: continue
		var k := Vector2i(t)
		cells[k] = Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RG8, bytes)
		_packed[k] = row[2]
		if typeof(row[3]) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(row[3])):
			_covered[k] = clampi(int(row[3]),0,18)

## The texture only exists in a world where someone has moved snow.
## Moving the window requires at most 64 tile copies and no world queries.
func focus(eye: Vector3) -> void:
	if cells.is_empty() or not eye.is_finite(): return
	var origin := _tile(Vector2(eye.x, eye.z)) - Vector2i.ONE * (TILES / 2)
	if not _dirty and origin == _origin: return
	_origin = origin
	_dirty = false
	var picture := Image.create(TILES * SIZE, TILES * SIZE, false, Image.FORMAT_RG8)
	var rect := Rect2i(0, 0, SIZE, SIZE)
	var any := false
	for i in TILES:
		for j in TILES:
			var ofs := Vector2i(i, j)
			if cells.has(origin + ofs):
				picture.blit_rect(cells[origin + ofs], rect, ofs * SIZE)
				any = true
	if not any:
		RenderingServer.global_shader_parameter_set("winter_paths_rect", Vector4.ZERO)
		return
	if _texture == null:
		_texture = ImageTexture.create_from_image(picture)
		RenderingServer.global_shader_parameter_set("winter_paths_map", _texture)
	else: _texture.update(picture)
	var p := Vector2(origin) * SIZE * PITCH
	RenderingServer.global_shader_parameter_set("winter_paths_rect", Vector4(p.x, p.y, SPAN, SPAN))
