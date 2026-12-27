extends RefCounted
## Terrain3D owns height, clipmap LOD, normals, controls and collision. This optional
## material extension replaces only natural-surface albedo in the authored coverage.
const DATA := "res://world/terrain/gaea/"
const HELPERS := "res://world/terrain/gaea_surface.gdshaderinc"
static var _bank: Resource
static var _array: Texture2DArray
static var _field: ImageTexture
static var _field_image: Image
static var _config: Dictionary
static var _grass_region := Vector4.ZERO
static var _grass_slot := 0
static var _original_grass := false
const SAND_TO_STONE := """	{
		vec3 r_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		if (r_world.y > 160.0 + 40.0 * sin(r_world.x * .006 + sin(r_world.z * .004) * 2.0)) {
			for (int ri = 0; ri < 4; ri++) {
				if (t_id[0][ri] == 8) t_id[0][ri] = 21;
				if (t_id[1][ri] == 8) t_id[1][ri] = 21;
			}
		}
	}
"""
## Rollback switch (perf 0.1.0 GPU pass): near the camera Terrain3D blends the four control
## corners of each pixel, and each corner fetches its albedo+normal (anisotropic) for up to two
## texture ids. Neighbouring corners usually ask for the very same fetch (same id, same detile
## cell, so the same uv and gradients). The fetch is reused when its inputs are bit-identical,
## so it returns exactly what a new fetch would: the image cannot change. Measured on desktop
## Forward+ only (the Quest's mobile GPU keeps the stock shader).
const SAMPLE_REUSE := true
const FETCH_HELPER := """
// perf 0.1.0 (gaea_material.gd SAMPLE_REUSE): reuse an albedo+normal fetch whose inputs (layer,
// uv, gradients) equal one of the last two fetches of this pixel. Same inputs, same texels.
const bool TERRAIN_SAMPLE_REUSE = true;
void terrain_fetch(const vec2 uv, const int id, const vec4 dd, const int slot, out vec4 alb, out vec4 nrm, inout material mat) {
	vec3 key = vec3(uv, float(id));
	if (TERRAIN_SAMPLE_REUSE && all(equal(mat.fetch_key0, key)) && all(equal(mat.fetch_dd0, dd))) {
		alb = mat.fetch_alb0; nrm = mat.fetch_nrm0;
	} else if (TERRAIN_SAMPLE_REUSE && all(equal(mat.fetch_key1, key)) && all(equal(mat.fetch_dd1, dd))) {
		alb = mat.fetch_alb1; nrm = mat.fetch_nrm1;
	} else {
		alb = textureGrad(_texture_array_albedo, vec3(uv, float(id)), dd.xy, dd.zw);
		nrm = textureGrad(_texture_array_normal, vec3(uv, float(id)), dd.xy, dd.zw);
		if (slot == 0) { mat.fetch_key0 = key; mat.fetch_dd0 = dd; mat.fetch_alb0 = alb; mat.fetch_nrm0 = nrm; }
		else { mat.fetch_key1 = key; mat.fetch_dd1 = dd; mat.fetch_alb1 = alb; mat.fetch_nrm1 = nrm; }
	}
}
"""
const FETCH_FIELDS := """	float total_weight;
	vec3 fetch_key0; vec4 fetch_dd0; vec4 fetch_alb0; vec4 fetch_nrm0;
	vec3 fetch_key1; vec4 fetch_dd1; vec4 fetch_alb1; vec4 fetch_nrm1;
};"""
const FETCH_ORIGINAL := """		vec4 alb = textureGrad(_texture_array_albedo, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
		vec4 nrm = textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);"""
const MAT_INIT := "\tmaterial mat = material(vec4(0.0), vec4(0.0), 0., 0., 0.);"
const MAT_INIT_FETCH := "\tmaterial mat = material(vec4(0.0), vec4(0.0), 0., 0., 0., vec3(-1.0), vec4(0.0), vec4(0.0), vec4(0.0), vec3(-1.0), vec4(0.0), vec4(0.0), vec4(0.0));"

# The painted grass blend below replaces the full albedo on solid turf. Avoid
# shading eight material slots just to discard them. Keep a normal and the painted
# roughness, and let the usual seasonal, footprint and mountain passes run next.
const TURF := """
	bool turf_only = !highland_fine && gaea_grass_id >= 0 && gaea_grass_share > .99999;
	if (turf_only) {
		float g_scale = _texture_uv_scale_array[0];
		vec2 g_coord = v_vertex.xz * g_scale - .5;
		vec4 g_n = textureGrad(_texture_array_normal, vec3(g_coord,0.), base_ddx.xz*g_scale, base_ddy.xz*g_scale);
		mat.normal_rough = vec4(g_n.xzy * 2. - 1., clamp(g_n.a + _texture_roughness_mod_array[0], 0., 1.));
		mat.normal_map_depth = _texture_normal_depth_array[0];
		mat.albedo_height = vec4(1.,1.,1.,.5);
		mat.ao_strength = _texture_ao_strength_array[0];
	} else {
"""

static func _turf_edits(source: String) -> String:
	# Older paint packs still shade grass with Terrain3D. There is no solid
	# painted layer to take the place of the original albedo in those packs.
	if not source.contains("float gaea_grass_share") or not source.contains("int gaea_grass_id") \
			or not source.contains("t3d_untiled(0,guv"):
		return source
	const START := "\t// 2 - 4 lookups, 2 - 6 if dual scale texture"
	const END := "\tmat.ao_strength *= weight_inv;"
	const IDS := "\t// Texture weights"
	if source.count(START) != 1 or source.count(END) != 1 or source.count(IDS) != 1:
		push_warning("Terrain3D shader changed, keeping standard material blends")
		return source
	# Normals and tint have already been interpolated. A single painted surface
	# needs one control record. Retain all four when they differ, e.g. path edges.
	source = source.replace(IDS, "\tif (!highland_fine && all(equal(control,control.wwww))) bilerp = false;\n" + IDS)
	return source.replace(START, TURF + START).replace(END, END + "\n\t}")

## Optional perf rewrites of the generated native shader (rollback switch above).
static func _perf_edits(source: String) -> String:
	# Not for the standalone Quest profile: on the Mobile renderer (PC proxy, Radeon integrated GPU,
	# 2026-12-14) the reuse made the ground slower, 35.7 ms against 28.2 ms. Its own merge of equal
	# paint records is in _quest_edits.
	var desktop := RenderingServer.get_current_rendering_method() == "forward_plus"
	if SAMPLE_REUSE and desktop and source.count(FETCH_ORIGINAL) == 2 and source.count("\tfloat total_weight;\n};") == 1 \
			and source.count(MAT_INIT) == 1 and source.count("void accumulate_material(") == 1:
		source = source.replace("\tfloat total_weight;\n};", FETCH_FIELDS)
		source = source.replace("void accumulate_material(", FETCH_HELPER + "\nvoid accumulate_material(")
		var first := source.find(FETCH_ORIGINAL)
		source = source.substr(0, first) + "\t\tvec4 alb; vec4 nrm;\n\t\tterrain_fetch(id_uv, id, id_dd, 0, alb, nrm, mat);" + source.substr(first + FETCH_ORIGINAL.length())
		source = source.replace(FETCH_ORIGINAL, "\t\tvec4 alb; vec4 nrm;\n\t\tterrain_fetch(id_uv, id, id_dd, 1, alb, nrm, mat);")
		source = source.replace(MAT_INIT, MAT_INIT_FETCH)
	elif SAMPLE_REUSE and desktop:
		push_warning("Terrain3D shader layout changed: terrain fetch reuse not applied")
	return source

static func load_grass_palette() -> void:
	var selection: Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://world/terrain/grass_palette.json"))
	var area:=WorldLayout.footprint(WorldLayout.region(selection.region))
	var center:=area.get_center();var radius:=area.size.length()*.5
	# "everywhere" (Anon 2026-11-30: "horseville is the only place with the horseville grass"): the
	# town's own grass on the whole island; the shader varies it (gaea_fragment, grass variety).
	if bool(selection.get("everywhere",false)):radius=1.0e7
	_grass_region=Vector4(center.x,center.y,radius,radius+float(selection.edge_blend_m))
	_grass_slot=int(selection.surface_slot)
	_original_grass=bool(selection.get("original_grass",false))

static func favorite_weight(point: Vector3) -> float:
	if _grass_region.w<=_grass_region.z:return 0.0
	return 1.0-smoothstep(_grass_region.z,_grass_region.w,Vector2(point.x-_grass_region.x,point.z-_grass_region.y).length())

static func shader_prelude() -> String:
	return FileAccess.get_file_as_string(HELPERS)+'\n#include "res://world/terrain/highlands/highlands.gdshaderinc"\n#include "res://world/cantertown/limestone.gdshaderinc"\nvoid fragment() {'

## The horizon and nearby terrain read the same 8 m field. Keep one texture
## and the original CPU sampler, including when the horizon loads first.
static func paint_texture(config: Dictionary) -> ImageTexture:
	var w := int(config.w)
	var h := int(config.h)
	if _field != null and _field.get_width() == w and _field.get_height() == h:
		return _field
	var bytes := FileAccess.get_file_as_bytes(DATA + "materials.f32")
	if w <= 0 or h <= 0 or bytes.size() != w * h * 16: return null
	var image := Image.create_from_data(w, h, false, Image.FORMAT_RGBAF, bytes)
	image.convert(Image.FORMAT_RGBA8)
	preload("res://world/terrain/stream_ground.gd").horizon(image, "paint")
	_config = config
	_field_image = image
	_field = ImageTexture.create_from_image(image)
	return _field

## The installed layers all use the terrain loader's single flat normal.
## Read its actual compressed texel to keep the same tiny bias and roughness.
## Paint packs with any other normal must keep the original filtered samples.
## Standalone Quest ground (cut "terrain_lite", world/performance/quest_profile.gd). The ground
## fills half of each eye and its fragment code was the largest GPU cost of the frame (PC proxy,
## docs/QUEST3_PERFORMANCE_2026_12_14.md). Left out on the headset:
##   - the broad grass variation (two more grass textures mixed in by noise, dry tint by height
##     and slope): the grass is one green per biome;
##   - cloud shadows drifting over the ground;
##   - specular light and the Burley diffuse term (Lambert: the ground is matte);
##   - anisotropic filtering of every map but the ground textures themselves.
## Paint, paths, seasons, snow, land cover, the mountains and the town's stone stay as they are.
const QUEST := preload("res://world/performance/quest_profile.gd")
const QUEST_GROUND := preload("res://world/performance/quest/ground.gd")
const QUEST_EDITS := [
	["terrain_lite", "if (gv_on > .01) {", "if (false) {  // Quest: no broad grass variation"],
	["terrain_lite", "if (look_cloud_shadow > .005) {", "if (false) {  // Quest: no cloud shadows on the ground"],
	["terrain_lite", "diffuse_burley,specular_schlick_ggx", "diffuse_lambert,specular_disabled"],
	# The bilinear colour map is one linear read, not four exact reads mixed by hand (same value).
	["terrain_lite", "index[0].z > -1 ? texelFetch(_color_maps, index[0], 0) : COLOR_MAP_DEF", "color_map"],
	["terrain_lite", "index[1].z > -1 ? texelFetch(_color_maps, index[1], 0) : COLOR_MAP_DEF", "color_map"],
	["terrain_lite", "index[2].z > -1 ? texelFetch(_color_maps, index[2], 0) : COLOR_MAP_DEF", "color_map"],
	["terrain_lite", "index[3].z > -1 ? texelFetch(_color_maps, index[3], 0) : COLOR_MAP_DEF", "color_map"],
	# Tried and left out (2026-12-14, PC proxy): reading each different ground texture of the four
	# paint records once, with summed shares. The loops cost more than the reads they saved
	# (+4.5 ms of 53 ms on the Radeon integrated GPU).
	# Cut "grass_plain": the grass texture is read once, not three times with shifted copies.
	# The 12 m repeat of the grass texture can show on wide lawns.
	["grass_plain", "vec3 g=t3d_untiled(0,guv,dFdx(guv),dFdy(guv))*_texture_color_array[0].rgb;",
		"vec3 g=textureGrad(_texture_array_albedo,vec3(guv,0.0),dFdx(guv),dFdy(guv)).rgb*_texture_color_array[0].rgb;"],
]
const QUEST_KEEP_SHARP := "uniform highp sampler2DArray _texture_array_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;"

static func _quest_edits(source: String) -> String:
	if not QUEST.active(): return source
	var done := 0
	for edit: Array in QUEST_EDITS:
		if not QUEST.cut(StringName(str(edit[0]))): continue
		if source.count(str(edit[1])) != 1:
			push_warning("[quest] ground shader changed: left in: %s" % str(edit[1]))
			continue
		source = source.replace(str(edit[1]), str(edit[2]))
		done += 1
	print("[quest] ground shader: %d edit(s)" % done)
	if QUEST.cut(&"terrain_lite") and source.count(QUEST_KEEP_SHARP) == 1:
		source = source.replace(QUEST_KEEP_SHARP, "@@SHARP@@").replace("filter_linear_mipmap_anisotropic", "filter_linear_mipmap").replace("@@SHARP@@", QUEST_KEEP_SHARP)
	# Cut "ground_quest": the whole fragment replaced by a short path, broad values per vertex
	# (world/performance/quest/ground.gd). The edits above stay as the fallback when it is off.
	if QUEST.cut(&"ground_quest"): source = QUEST_GROUND.rewrite(source)
	return source

static func _flat_layer_edits(source: String, assets: Object, flat: Texture2D) -> String:
	if flat == null or assets == null or assets.get_texture_count() == 0: return source
	for i in assets.get_texture_count():
		var layer: Object = assets.get_texture(i)
		if layer == null or layer.normal_texture != flat: return source
	const FETCH := "texelFetch(_texture_array_normal, ivec3(0), 0)"
	const UV := "textureGrad(_texture_array_normal, vec3(uv, float(id)), dd.xy, dd.zw)"
	const ID := "textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw)"
	const TURF_NORMAL := "textureGrad(_texture_array_normal, vec3(g_coord,0.), base_ddx.xz*g_scale, base_ddy.xz*g_scale)"
	return source.replace(UV, FETCH).replace(ID, FETCH).replace(TURF_NORMAL, FETCH)

## The show look (v0.5.1): painted streets, lawns and drawn edges, show_ground.gdshaderinc. false = the ground of v0.5.0.
const SHOW_GROUND := true
const SHOW_BEFORE := "\t// Seasons: green ground turns toward the season's colour (value kept)."
static func _show_edits(source: String) -> String:
	if not SHOW_GROUND or "--show-ground-off" in preload("res://world/dev_tools.gd").user_args(): return source
	if source.count(SHOW_BEFORE) != 1:
		push_warning("[terrain] painted ground not applied: the ground shader changed")
		return source
	source = source.replace("\nvoid fragment() {", "\n#include \"res://world/terrain/show_ground.gdshaderinc\"\nvoid fragment() {")
	source = source.replace(SHOW_BEFORE, "\tif (gaea_enabled && show_look > 0.0) ALBEDO = show_ground(ALBEDO, v_vertex.xz, uv, gaea_grass_share, gaea_style.r, v_vertex_xz_dist, normalize(w_normal));\n\tgaea_woodland *= mix(1.0, show_wild(v_vertex.xz), show_look);   // moss and bark only in the real woods\n" + SHOW_BEFORE)
	# Snow lies on that lawn as well: only the real woods keep their floor free of it.
	source = source.replace("float s_canopy = season_canopy(v_vertex.xz);", "s_forest *= mix(1.0, show_wild(v_vertex.xz), show_look);\n\t\tfloat s_canopy = season_canopy(v_vertex.xz);")
	# Shade of a cloud stays warm and light, as the houses' shade does.
	return source.replace("vec3(.60, .66, .80), c_shade", "mix(vec3(.60, .66, .80), vec3(.78, .84, .88), show_look), c_shade")

static func apply(terrain: Node, flat_normal: Texture2D = null) -> void:
	# Land cover (gaea_surface land_cover_albedo) is a global shader value; --land-cover-off for A/B.
	if "--land-cover-off" in preload("res://world/dev_tools.gd").user_args():
		RenderingServer.global_shader_parameter_set("land_cover_amount", 0.0)
	if not FileAccess.file_exists(DATA+"installed.json") or "--gaea-materials-off" in preload("res://world/dev_tools.gd").user_args():return
	var config: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(DATA+"manifest.json"))
	var material: Object=terrain.material
	# Terrain3D documents generating a complete native shader by enabling an empty
	# override. Preserve that exact installed version's vertex/clipmap implementation.
	material.shader_override_enabled=true
	var native: Shader=material.shader_override
	assert(native!=null,"Terrain3D did not generate its native shader")
	var source: String=native.code
	var marker: String="\tALBEDO = mat.albedo_height.rgb * color_map.rgb * macrov;"
	assert(source.count(marker)==1 and source.contains("vec3 w_normal") and source.contains("uvec4 control"),"Terrain3D shader adapter requires review for this version")
	source=source.replace("void fragment() {",shader_prelude())
	source=source.replace("\t// Struct to accumulate all texture data.",FileAccess.get_file_as_string("res://world/terrain/gaea_prepare.gdshaderinc")+"\n\t// Struct to accumulate all texture data.")
	source=source.replace(marker,marker+FileAccess.get_file_as_string("res://world/terrain/gaea_fragment.gdshaderinc"))
	source=_show_edits(source)
	# Sand (8) painted up the mountains reads as rusty brown (dev 2026-09-24): above ~160 m
	# (the line wanders +-40 m) it samples mountain stone (21) instead. Desert below stays sand.
	var ids_marker:="\tivec2 texture_ids[4] = ivec2[4]("
	assert(source.count(ids_marker)==1,"Terrain3D shader adapter requires review for this version")
	source=source.replace(ids_marker,SAND_TO_STONE+ids_marker)
	source=_perf_edits(_turf_edits(source))
	source=_quest_edits(_flat_layer_edits(source,terrain.assets,flat_normal))
	var shader:=Shader.new();shader.code=source;material.shader_override=shader
	if _bank==null:
		_bank=load(DATA+"surfaces.res")
		assert(_bank.images.size()==10)
		_array=Texture2DArray.new()
		var array_error: Error = _array.create_from_images(_bank.images)
		if array_error != OK:
			push_error("Cannot build terrain texture array")
			return
	if paint_texture(config) == null:
		push_error("Invalid terrain paint field")
		return
	material.set_shader_param("surface_tex",_array)
	material.set_shader_param("surface_mean",_bank.means)
	material.set_shader_param("gaea_field",_field)
	material.set_shader_param("gaea_origin",Vector2(config.bounds[0],config.bounds[1]))
	material.set_shader_param("gaea_samples",Vector2(config.w,config.h))
	material.set_shader_param("gaea_cell",float(config.cell))
	material.set_shader_param("gaea_enabled",true)
	preload("res://world/terrain/highlands/surfaces.gd").bind(material)
	preload("res://world/cantertown/stone.gd").bind(material)
	var quality := terrain.get_node_or_null("/root/Quality")
	if quality != null:
		material.set_shader_param("highland_fine", int(quality.get("preset")) >= 2)
		terrain.set_meta(&"gaea_paint", true)
	load_grass_palette()
	material.set_shader_param("gaea_grass_region",_grass_region)
	material.set_shader_param("gaea_grass_slot",_grass_slot)
	material.set_shader_param("gaea_original_grass",_original_grass)
	print("[terrain] accepted Gaea surface palette active; native controls/clipmap retained")

static func grass_mean(point: Vector3, old: Color, coverage: float) -> Color:
	if _field_image==null or _bank==null:return old
	var pixel: Vector2=(Vector2(point.x,point.z)-Vector2(_config.bounds[0],_config.bounds[1]))/float(_config.cell)
	if pixel.x<0 or pixel.y<0 or pixel.x>=_field_image.get_width()-1 or pixel.y>=_field_image.get_height()-1:return old
	var at:=Vector2i(pixel.floor());var f:=pixel-Vector2(at)
	var paint: Color=_field_image.get_pixelv(at).lerp(_field_image.get_pixelv(at+Vector2i.RIGHT),f.x).lerp(
		_field_image.get_pixelv(at+Vector2i.DOWN).lerp(_field_image.get_pixelv(at+Vector2i.ONE),f.x),f.y)
	var choice:=clampf(paint.g*3,0,1);var a:=int(choice)  # grass variants only, as the ground shader
	var mean: Vector3=_bank.means[a].lerp(_bank.means[mini(a+1,3)],smoothstep(0,1,choice-a))
	# Clump-footprint mean of the same linear albedo/tint used on the ground.
	var selected:Vector3=Vector3(old.r,old.g,old.b) if _original_grass else _bank.means[_grass_slot]
	mean=(mean*Vector3(.60,.82,.64)).lerp(selected,favorite_weight(point))
	return old.lerp(Color(mean.x,mean.y,mean.z),paint.a*coverage*(1-paint.r))
