extends Node
## The ground's look, worked out once and kept. The ground shader needs up to thirty picture reads and long sums for each pixel
## of each frame, though nearly all of it depends only on the place, the season and the weather. Here the same shader text runs
## once for each spot of ground and its answer goes into pictures around the eye: LEVELS squares of SIDE texels, each twice as
## wide and half as fine as the one before (2.5 mm, 5 mm, ... 2.6 m a texel). The ground then reads four texels in place of the sums.
## Walking on works out only the new tiles; a picture wraps around, so nothing is copied or moved. What moves by itself stays
## live, after the read: haze, cloud shadows, daylight. The full sums still run where nothing is stored yet, on steep slopes
## (a picture from above is too coarse there), on Cantertown's lit limestone, near the eye on snow (prints, trails), and
## everywhere while the ground is wet (ripples, reflections). `--try=no_ground_store` starts the game without it.
## Order: world_terrain.gd puts it on after the ground shader is finished and before Better Clouds makes its own copy of that
## shader; every line that mod looks for still stands in the text exactly once.
const TRY := preload("res://world/perf/try_switch.gd")
const QUEST := preload("res://world/performance/quest_profile.gd")
const LEVELS := 11
const FINEST := .0025    # metres a texel in the first square: stones at your feet stay sharp
const TILE := 256        # texels of a tile; the form picture has half as many
const SHEET := Vector2i(4, 2)   # tiles worked out in one go
const SNOW_LIVE := 40.0  # metres round the eye that keep the full shader while snow lies
const HEAD := "varying vec3 v_vertex;"
const AIR := "\t// The grass probe reads the ground from 1.5 km overhead."
const END := "\n\tROUGHNESS = roughness;"
const GLOW := "if (CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS) EMISSION += duff * cover * (.05 + .13*sky_daylight) * (1.-season_snow_cover*.78);"
const STONE := "if (ct_mix>.0) {"
# These change all the time and do not enter the store: the eye, hoofprints near it, and rain (the store is off while it is wet).
const SKIP := [&"_camera_pos", &"imprint_map", &"imprint_window", &"season_rain", &"season_puddles", &"season_wet_surfaces"]
const LOOSE := ["season_wetness", "season_blossom", "season_ice", "season_rain", "season_flowers", "season_leaf", "season_leaf_drop"]   # the ground does not show these
## Nominal size, Very Low .. Ultra. Keep the same texel pitch and all eleven levels.
## High and Ultra store seven tiles across (202.125 MiB) instead of eight (264 MiB).
const SIDES: Array[int] = [1024, 1024, 1024, 2048, 2048]

const READ := "
uniform sampler2DArray gs_look : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray gs_form : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 gs_window[%d];
uniform int gs_levels = 0;
uniform float gs_side = 20.48;
uniform float gs_reach = .4258;
uniform float gs_live = 0.0;
// The stored ground at this place, or false: then the full sums run.
bool gs_read(vec2 xz, vec2 dx, vec2 dy, float dist, out vec4 look, out vec4 form) {
	if (gs_levels == 0 || dist < gs_live) return false;
	// The level whose texel is as fine as the pixel is narrow; the card's own filter covers the long side.
	float a = dot(dx, dx); float b = dot(dy, dy);
	float wide = sqrt(max(a, b));
	float narrow = max(abs(dx.x * dy.y - dx.y * dy.x) / max(wide, 1e-9), wide / 16.0);
	float lod = max(log2(max(narrow, 1e-9) / %s), 0.0);
	// The finest level that reaches this far, giving way to the next one before its edge.
	vec2 off = abs(xz - _camera_pos.xz);
	float reach = max(off.x, off.y) / (gs_side * gs_reach);
	float ring = max(ceil(log2(max(reach, 1e-9))), 0.0);
	lod = max(lod, ring + smoothstep(.8, 1.0, reach * exp2(-ring)));
	int k = int(lod);
	float part = lod - float(k);
	for (int tries = 0; tries < 3; tries++) {
		if (k >= gs_levels) return false;
		vec4 w = gs_window[k];
		float rim = 16.0 * %s * exp2(float(k));
		if (all(greaterThan(xz, w.xy + rim)) && all(lessThan(xz, w.zw - rim))) break;
		k++; part = 0.0;
		if (tries == 2) return false;
	}
	vec4 up = gs_window[min(k + 1, gs_levels - 1)];
	if (k + 1 >= gs_levels || any(lessThan(xz, up.xy)) || any(greaterThan(xz, up.zw))) part = 0.0;
	float s = exp2(-float(k)) / gs_side;
	form = textureGrad(gs_form, vec3(xz * s, float(k)), dx * s, dy * s);
	look = textureGrad(gs_look, vec3(xz * s, float(k)), dx * s, dy * s);
	if (part > .004) {
		s *= .5;
		form = mix(form, textureGrad(gs_form, vec3(xz * s, float(k + 1)), dx * s, dy * s), part);
		look = mix(look, textureGrad(gs_look, vec3(xz * s, float(k + 1)), dx * s, dy * s), part);
	}
	return form.z > -.5 && dot(form.xy, form.xy) < .75;
}
"
const USE := "
	vec4 gs_a; vec4 gs_b;
	if (CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS && gs_read(v_vertex.xz, dFdxCoarse(v_vertex.xz), dFdyCoarse(v_vertex.xz), v_vertex_xz_dist, gs_a, gs_b)) {
		ALBEDO = gs_a.rgb;
		EMISSION = gs_a.rgb * gs_b.w * (.05 + .13*sky_daylight) * (1.-season_snow_cover*.78);
		ROUGHNESS = gs_a.a;
		SPECULAR = max(gs_b.z, 0.0);
		NORMAL = mat3(VIEW_MATRIX) * normalize(vec3(gs_b.x, sqrt(max(1.0 - dot(gs_b.xy, gs_b.xy), .01)), gs_b.y));
		NORMAL_MAP = vec3(.5, .5, 1.0);
		NORMAL_MAP_DEPTH = 0.0;
	} else {"
const BAKE := "
varying vec3 v_vertex;
uniform vec4 gs_jobs[%d];   // corner x, corner z, metres a texel of the look, distance it is seen from
uniform float gs_cell = 256.0;
uniform bool gs_form_pass = false;
"
const START := "
	vec2 b_at = FRAGCOORD.xy;
	vec2 b_cell = floor(b_at / gs_cell);
	vec4 b_job = gs_jobs[int(b_cell.y) * %d + int(b_cell.x)];
	vec2 b_xz = b_job.xy + (b_at - b_cell * gs_cell) * b_job.z * (gs_form_pass ? 2.0 : 1.0);
	float b_far = b_job.w;
	vec2 b_uv = b_xz * _vertex_density;
	vec2 b_uv2 = fma(b_uv, vec2(_region_texel_size), vec2(0.5 * _region_texel_size));
	vec2 b_low = floor(b_uv); vec2 b_part = b_uv - b_low;
	ivec3 b_i00 = get_index_coord(b_low, FRAGMENT_PASS); ivec3 b_i10 = get_index_coord(b_low + vec2(1.0, 0.0), FRAGMENT_PASS);
	ivec3 b_i01 = get_index_coord(b_low + vec2(0.0, 1.0), FRAGMENT_PASS); ivec3 b_i11 = get_index_coord(b_low + vec2(1.0), FRAGMENT_PASS);
	v_vertex = vec3(b_xz.x, mix(mix(texelFetch(_height_maps, b_i00, 0).r, texelFetch(_height_maps, b_i10, 0).r, b_part.x),
		mix(texelFetch(_height_maps, b_i01, 0).r, texelFetch(_height_maps, b_i11, 0).r, b_part.x), b_part.y), b_xz.y);
	const mat4 b_one = mat4(1.0); const mat4 b_none = mat4(0.0);
	vec3 b_albedo = vec3(0.0); vec3 b_normal = vec3(0.0, 1.0, 0.0); vec3 b_tangent = vec3(1.0, 0.0, 0.0); vec3 b_binormal = vec3(0.0, 0.0, 1.0);
	vec3 b_emission = vec3(0.0); vec3 b_map = vec3(.5, .5, 1.0); float b_depth = 0.0; float b_rough = 1.0; float b_spec = .5;
	float b_ao = 1.0; float b_ao_light = 0.0; float b_glow = 0.0; bool b_stone = false;
"
const FINISH := "
	if (gs_form_pass) {
		vec2 b_m = b_map.xy * 2.0 - 1.0;
		vec3 b_n = normalize(mix(b_normal, b_tangent * b_m.x + b_binormal * b_m.y + b_normal * sqrt(max(0.0, 1.0 - dot(b_m, b_m))), b_depth));
		COLOR = vec4(b_n.x, b_n.z, b_stone || b_i00.z < 0 ? -40.0 : b_spec,
			min(b_glow / max(dot(b_albedo, vec3(.2126, .7152, .0722)), .001), 6.0));   // as bright as the floor's own glow, in the colour of the ground
	} else {
		COLOR = vec4(clamp(b_albedo, 0.0, 1.0), clamp(b_rough, 0.0, 1.0));
	}
"
# 2D drawing only turns painted colours into light in a high-range view. So the sums run there, and this packs them.
const PACK := "shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D sums : filter_nearest;
void fragment() {
	vec4 v = texelFetch(sums, ivec2(FRAGCOORD.xy), 0);
	vec3 c = clamp(v.rgb, 0.0, 1.0);
	COLOR = vec4(mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - .055, step(vec3(.0031308), c)), v.a);
}
"
const NAMES := {"VERTEX": "v_vertex", "UV": "b_uv", "UV2": "b_uv2", "ALBEDO": "b_albedo", "NORMAL": "b_normal", "TANGENT": "b_tangent", "BINORMAL": "b_binormal",
	"EMISSION": "b_emission", "NORMAL_MAP": "b_map", "NORMAL_MAP_DEPTH": "b_depth", "ROUGHNESS": "b_rough", "SPECULAR": "b_spec", "AO": "b_ao",
	"AO_LIGHT_AFFECT": "b_ao_light", "INV_VIEW_MATRIX": "b_one", "VIEW_MATRIX": "b_one", "PROJECTION_MATRIX": "b_none", "CAMERA_VISIBLE_LAYERS": "1u",
	"v_vertex_xz_dist": "b_far"}

var terrain: Object            # the Terrain3D node
var side := 2048               # nominal size, also controls the baking distance
var wanted := true             # the switch
var passes := 0                # sheets worked out since the start
var _tiles := 8                # tiles along a square
var _texture_look: RID
var _texture_form: RID
var _shown_look: Texture2DArrayRD
var _shown_form: Texture2DArrayRD
var _views: Array[SubViewport] = []
var _sums: SubViewport
var _paints: Array[ShaderMaterial] = []
var _names: Array[StringName] = []
var _last: Dictionary = {}     # the ground's own values at the last look
var _held: Array = []          # level -> slot -> [tile, version]
var _centre: Array[Vector2i] = []
var _version := 1
var _todo: Array = []          # [level, tile]
var _jobs: Array = []
var _looked := 0.0
var _season: Dictionary = {}
var _seasons: Node
var _windows := PackedVector4Array()
var _stale: Array[int] = []    # levels whose list of missing tiles is out of date
var _worn: Shader              # the ground shader at the last look: another one gets all values again
var _shown_levels := -1        # what the shader was told last
var _shown_live := -1.0

# ------------------------------------------------------------------ the two shaders

## Both shaders from the ground shader's finished text, or an empty list when it is not the text this was written for.
static func edit(full: String) -> PackedStringArray:
	var none := PackedStringArray()
	for mark: String in [HEAD, AIR, END, GLOW, STONE]:
		if full.count(mark) != 1: return none
	var head := full.find("void fragment()")
	var open := full.find("{", head) + 1
	var end := _close(full, open - 1)
	var vertex := full.find("void vertex()")
	if head < 0 or vertex < 0 or vertex > head or end < 0: return none
	var body := full.substr(open, end - open)
	var air := body.substr(body.find(AIR), body.find(END) - body.find(AIR))
	var kept := 'if (ct_fine_bank(v_vertex.xz)) discard;'
	if body.count(kept) != 1 or air.is_empty(): return none
	# The ground itself: read, or the full sums.
	var declare := full.left(head).replace(HEAD, HEAD + READ % [LEVELS, FINEST, FINEST])
	var ground := declare + full.substr(head, open - head) + "\n\t" + kept + USE + body.replace(kept, "").replace(air, "") + "\t}\n" + air + full.substr(end)
	# The same sums on a flat sheet.
	var first := full.left(vertex) + full.substr(_close(full, full.find("{", vertex)) + 1, head - _close(full, full.find("{", vertex)) - 1)
	var line := full.find("render_mode"); var stop := full.find(";", line)
	first = first.replace(full.substr(line, stop - line + 1), "render_mode unshaded, blend_disabled;").replace("shader_type spatial;", "shader_type canvas_item;")
	first = first.replace(HEAD, BAKE % (SHEET.x * SHEET.y)).replace("varying float v_vertex_xz_dist;", "")
	var sums := body.replace(kept, "").replace(air, "").replace(GLOW, "b_glow = cover * dot(duff, vec3(.2126, .7152, .0722));").replace(STONE, "b_stone = ct_mix > .0;\n\t" + STONE)
	for name: String in NAMES: sums = RegEx.create_from_string("(?<![\\w.])" + name + "\\b").sub(sums, NAMES[name], true)
	return PackedStringArray([ground, first + "void fragment() {" + START % SHEET.x + sums + FINISH + "}\n"])

static func _close(text: String, from: int) -> int:
	var depth := 0
	for i: int in range(from, text.length()):
		var c := text.unicode_at(i)
		if c == 123: depth += 1
		elif c == 125:
			depth -= 1
			if depth == 0: return i
	return -1

# ------------------------------------------------------------------ start and end

## Puts the store beside this terrain. Null when the renderer or the shader does not fit: then all stays as it was.
static func wear(owner: Node, terrain3d: Object, texels := 0) -> Node:
	if QUEST.active() or RenderingServer.get_current_rendering_method() != "forward_plus" or TRY.off("ground_store"): return null
	if RenderingServer.get_rendering_device() == null or DisplayServer.get_name() == "headless": return null
	var old: Shader = terrain3d.material.shader_override
	if old == null: return null
	var made := edit(old.code)
	if made.is_empty(): return null
	var store: Node = load("res://world/terrain/ground_store.gd").new()
	store.name = "GroundStore"; store.terrain = terrain3d; store.process_mode = Node.PROCESS_MODE_ALWAYS
	var quality := owner.get_node_or_null("/root/Quality")
	store.side = texels if texels > 0 else side_for(int(quality.get("preset")) if quality != null else 3)
	store._build(made)
	owner.add_child(store)
	if texels <= 0 and quality != null: quality.preset_changed.connect(store._preset)
	return store

static func side_for(preset: int) -> int:
	return SIDES[clampi(preset, 0, SIDES.size() - 1)]

func _preset(preset: int) -> void:
	resize(side_for(preset))

## Squares of another size: the pictures are made anew and filled again.
func resize(texels: int) -> void:
	if texels == side: return
	side = texels
	_hide(); _free_pictures(); _make_pictures()

func _build(made: PackedStringArray) -> void:
	var shader := Shader.new()
	shader.code = made[0]
	terrain.material.shader_override = shader
	var paint := Shader.new(); paint.code = made[1]
	for form: bool in [false, true]:
		var view := SubViewport.new()
		view.name = "Form" if form else "Look"
		view.size = SHEET * (TILE / 2 if form else TILE)
		view.disable_3d = true; view.transparent_bg = true; view.use_hdr_2d = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		view.gui_disable_input = true
		var mat := ShaderMaterial.new(); mat.shader = paint
		mat.set_shader_parameter("gs_cell", float(TILE / 2 if form else TILE)); mat.set_shader_parameter("gs_form_pass", form)
		var sheet := ColorRect.new(); sheet.size = Vector2(view.size); sheet.material = mat
		view.add_child(sheet)
		_paints.append(mat)
		if form: add_child(view); _views.append(view); continue
		# A view inside another one is drawn first.
		var packed := SubViewport.new()
		packed.name = "Packed"; packed.size = view.size; packed.disable_3d = true; packed.transparent_bg = true; packed.gui_disable_input = true
		packed.render_target_update_mode = SubViewport.UPDATE_DISABLED
		packed.add_child(view); add_child(packed)
		var pack := ShaderMaterial.new(); pack.shader = Shader.new(); pack.shader.code = PACK
		pack.set_shader_parameter("sums", view.get_texture())
		var page := ColorRect.new(); page.size = Vector2(view.size); page.material = pack
		packed.add_child(page)
		_views.append(packed); _sums = view
	for u: Dictionary in shader.get_shader_uniform_list():
		var name := StringName(u.name)
		if not str(name).begins_with("gs_") and name not in SKIP: _names.append(name)
	_make_pictures()
	# Ground that was dug, painted or loaded into the same pictures: their names do not change then, only this tells it.
	for told: StringName in [&"height_maps_changed", &"control_maps_changed", &"color_maps_changed", &"region_map_changed"]:
		if terrain.data != null and terrain.data.has_signal(told): terrain.data.connect(told, refresh)

func _make_pictures() -> void:
	_tiles = side / TILE
	if side == 2048 and not TRY.off("compact_ground_store"): _tiles -= 1
	var texels := _tiles * TILE
	var device := RenderingServer.get_rendering_device()
	for form: bool in [false, true]:
		var f := RDTextureFormat.new()
		f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
		f.width = texels / 2 if form else texels; f.height = f.width; f.array_layers = LEVELS
		f.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
		f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT if form else RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB
		if not form:
			f.add_shareable_format(RenderingDevice.DATA_FORMAT_R8G8B8A8_SRGB); f.add_shareable_format(RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
		var id := device.texture_create(f, RDTextureView.new())
		var shown := Texture2DArrayRD.new(); shown.texture_rd_rid = id
		if form: _texture_form = id; _shown_form = shown
		else: _texture_look = id; _shown_look = shown
	_held.clear(); _centre.clear(); _windows.clear(); _todo.clear(); _jobs.clear(); _stale.clear()
	for k: int in LEVELS:
		var slots: Array = []; slots.resize(_tiles * _tiles)
		_held.append(slots); _centre.append(Vector2i(1 << 30, 1 << 30)); _windows.append(Vector4.ZERO)
	_introduce()

## All of the store's own values, for a shader that does not have them yet.
func _introduce() -> void:
	_worn = terrain.material.shader_override
	var texels := _tiles * TILE
	_give(&"gs_look", _shown_look); _give(&"gs_form", _shown_form); _give(&"gs_side", texels * FINEST); _give(&"gs_window", _windows)
	_give(&"gs_reach", (_tiles * .5 - .5) / _tiles - 24.0 / texels)
	_shown_levels = -1; _shown_live = -1.0

func _hide() -> void:
	_shown_levels = 0
	if is_instance_valid(terrain) and terrain.material != null: _give(&"gs_levels", 0)

func _free_pictures() -> void:
	if _shown_look != null: _shown_look.texture_rd_rid = RID(); _shown_form.texture_rd_rid = RID()
	var device := RenderingServer.get_rendering_device()
	for id: RID in [_texture_look, _texture_form]: if device != null and id.is_valid(): device.free_rid(id)
	_texture_look = RID(); _texture_form = RID()

func _exit_tree() -> void:
	_hide(); _free_pictures()
	set_process(false)

func _give(name: StringName, value: Variant) -> void:
	RenderingServer.material_set_param(terrain.material.get_material_rid(), name, value.get_rid() if value is Texture else value)

# ------------------------------------------------------------------ what is stored

static func metres(level: int) -> float:
	return FINEST * TILE * float(1 << level)

func _slot(tile: Vector2i) -> int:
	return posmod(tile.y, _tiles) * _tiles + posmod(tile.x, _tiles)

func _good(level: int, tile: Vector2i) -> bool:
	var held: Variant = _held[level][_slot(tile)]
	return held != null and held[0] == tile

## All stored ground is out of date (season, weather, new paint). It stays in view until it is worked out again.
func refresh() -> void:
	_version += 1
	_stale.assign(range(LEVELS))

## This part of the ground changed.
func refresh_area(area: Rect2) -> void:
	if not area.has_area(): refresh(); return
	_stale.assign(range(LEVELS))
	for k: int in LEVELS:
		for held: Variant in _held[k]:
			if held != null and area.intersects(Rect2(Vector2(held[0]) * metres(k), Vector2.ONE * metres(k)).grow(4.0)): held[1] = 0

## How much is still to do, for tests.
func waiting() -> int:
	return _todo.size() + _jobs.size() + _stale.size()

func _list(eye: Vector2) -> void:
	_todo = _todo.filter(func(row: Array) -> bool: return row[0] not in _stale)
	for k: int in _stale:
		for y: int in _tiles:
			for x: int in _tiles:
				var tile := _centre[k] + Vector2i(x - _tiles / 2, y - _tiles / 2)
				var held: Variant = _held[k][_slot(tile)]
				if held == null or held[0] != tile or held[1] != _version:
					var off := (Vector2(tile) + Vector2(.5, .5)) - eye / metres(k)
					# Missing ground first, then what is only out of date; from the eye outward.
					_todo.append([k, tile, maxf(absf(off.x), absf(off.y)) + k * .5 + (0.0 if held == null or held[0] != tile else 100.0)])
	_todo.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2])   # taken from the back
	_stale.clear()

## The largest part of a square that can be read: rows and columns with a hole are left out.
func _window(k: int, holes: Array) -> Vector4:
	var a := _centre[k] - Vector2i.ONE * (_tiles / 2); var b := a + Vector2i.ONE * _tiles
	while b.x > a.x and b.y > a.y:
		var count := [0, 0, 0, 0]; var any := false
		for y: int in range(a.y, b.y):
			for x: int in range(a.x, b.x):
				var tile := Vector2i(x, y)
				if _good(k, tile) and not (tile in holes): continue
				any = true
				if x == a.x: count[0] += 1
				if x == b.x - 1: count[1] += 1
				if y == a.y: count[2] += 1
				if y == b.y - 1: count[3] += 1
		if not any: break
		var most: int = count.max()
		if count[0] == most: a.x += 1
		elif count[1] == most: b.x -= 1
		elif count[2] == most: a.y += 1
		else: b.y -= 1
	var m := metres(k)
	return Vector4(a.x * m, a.y * m, b.x * m, b.y * m) if b.x > a.x and b.y > a.y else Vector4.ZERO

func _publish(levels: Array, holes: Dictionary) -> void:
	for k: int in levels: _windows[k] = _window(k, holes.get(k, []))
	_give(&"gs_window", _windows)

# ------------------------------------------------------------------ each frame

func _process(delta: float) -> void:
	if not is_instance_valid(terrain) or terrain.material == null: return
	_looked -= delta
	if _looked <= 0.0: _looked = .5; _compare()
	var on := wanted and not _wet()
	var levels := LEVELS if on else 0
	if levels != _shown_levels: _shown_levels = levels; _give(&"gs_levels", levels)
	if not on: return
	var live := SNOW_LIVE if float(_season.get("season_snow_cover", 0.0)) > .001 else 0.0
	if live != _shown_live: _shown_live = live; _give(&"gs_live", live)
	if not _jobs.is_empty(): return
	var camera: Camera3D = preload("res://world/player_view.gd").camera(self)
	if camera == null or not camera.global_position.is_finite(): return
	var eye := Vector2(camera.global_position.x, camera.global_position.z)
	for k: int in LEVELS:
		# Odd squares centre on a tile, even squares on a tile boundary.
		var at := eye / metres(k)
		var c := Vector2i(at.floor() if _tiles % 2 != 0 else at.round())
		if c != _centre[k]:
			_centre[k] = c
			if k not in _stale: _stale.append(k)
	if not _stale.is_empty(): _list(eye)
	if _todo.is_empty(): return
	var sheet := PackedVector4Array(); var holes: Dictionary = {}
	while sheet.size() < SHEET.x * SHEET.y and not _todo.is_empty():
		var next: Array = _todo.pop_back()
		var k: int = next[0]; var tile: Vector2i = next[1]
		_jobs.append([k, tile])
		sheet.append(Vector4(tile.x * metres(k), tile.y * metres(k), FINEST * float(1 << k), side * .3 * FINEST * float(1 << k)))
		# Its place in the picture still holds other ground: that may not be read once the new tile is there.
		if not _good(k, tile):
			_held[k][_slot(tile)] = null
			if not holes.has(k): holes[k] = []
	if not holes.is_empty(): _publish(holes.keys(), holes)
	while sheet.size() < SHEET.x * SHEET.y: sheet.append(sheet[0])
	for mat: ShaderMaterial in _paints: mat.set_shader_parameter("gs_jobs", sheet)
	for view: SubViewport in [_sums, _views[0], _views[1]]: view.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(_keep, CONNECT_ONE_SHOT)

## The sheet was drawn: put its tiles into the squares.
func _keep() -> void:
	if not _texture_look.is_valid() or _jobs.is_empty(): return
	var device := RenderingServer.get_rendering_device()
	var levels: Array = []
	for form: int in 2:
		var from := RenderingServer.texture_get_rd_texture(_views[form].get_texture().get_rid())
		var size := TILE / (form + 1)
		for i: int in _jobs.size():
			var k: int = _jobs[i][0]; var tile: Vector2i = _jobs[i][1]
			device.texture_copy(from, _texture_form if form == 1 else _texture_look, Vector3(i % SHEET.x, i / SHEET.x, 0) * size,
				Vector3(posmod(tile.x, _tiles), posmod(tile.y, _tiles), 0) * size, Vector3(size, size, 1), 0, 0, 0, k)
			if form == 1: _held[k][_slot(tile)] = [tile, _version]
			if k not in levels: levels.append(k)
	passes += 1
	_jobs.clear()
	_publish(levels, {})

func _wet() -> bool:
	return float(_season.get("season_wetness", 0.0)) > .001 or float(_season.get("season_rain", 0.0)) > .001

## Has anything changed that the stored look depends on? The ground's own values, and the season's.
func _compare() -> void:
	var from: RID = terrain.material.get_material_rid()
	if terrain.material.shader_override != _worn: _introduce()
	var moved := false
	for name: StringName in _names:
		var value: Variant = RenderingServer.material_get_param(from, name)
		if value == null or (_last.has(name) and typeof(_last[name]) == typeof(value) and _last[name] == value): continue
		_last[name] = value.duplicate() if value is Array else value
		for mat: ShaderMaterial in _paints: RenderingServer.material_set_param(mat.get_rid(), name, value)
		moved = true
	if not is_instance_valid(_seasons):
		_seasons = get_tree().get_first_node_in_group("season_state")
	if is_instance_valid(_seasons):
		var now: Dictionary = _seasons.get("_written")
		for key: String in now:
			if key in LOOSE: _season[key] = now[key]; continue
			var was: Variant = _season.get(key)
			if was is float and now[key] is float and absf(now[key] - was) < .01 and (now[key] == 0.0) == (was == 0.0): continue
			if was != null and typeof(was) == typeof(now[key]) and was == now[key]: continue
			_season[key] = now[key]; moved = true
	if moved: refresh()
