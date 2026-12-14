extends RefCounted
## Golden Feather's body: an ordinary pegasus mare, not Celestia's alicorn model. Made the way the Queen Chrysalis mod
## makes a disguise (its main.gd _disguise_packed / _named): a template pegasus's own scene, with an identity of hers,
## packed once. The template's id stays while the body readies (its mark, tail and mane fits are read by id), then
## `named()` gives it Celestia's id before the game wires it up: to the game it is Celestia (one character: her bond with
## Anon, her history and her journal are one), to every model it is Golden Feather (llm_ext.gd).
##
## Her mane, tail and earrings are her own (0.5.0, from the user's reference pictures; made in Blender by
## golden_feather_v1/hair/build_gf_hair.py + export_gf_hair.py, turned into hair/golden_feather_hair.scn by
## tools/check/make_gf_hair.gd): a devkit-style hair scene on the template's hair rig, one surface per colour, painted
## by `dress()` / `keep()` from PALETTE. The earrings hang from her ear bones, a pair in each ear since 0.6.1 (they follow the ears' twitches).
## Without the hair scene the template's mane and tail are painted gold instead (as before 0.5.0).

const TEMPLATE := "fluttershy"
const PROFILE := "res://mods/golden_feather/character/golden_feather.json"
const MARK_PNG := "res://mods/golden_feather/textures/cutie_mark.png"
const CELESTIA_ID := "res://world/characters/princesses/celestia.tres"
const CEL_SHADER := "res://addons/cel-shader/cel-shader-base.gdshader"
const IDENTITY := preload("res://world/characters/hybrid_mare/pony_identity.gd")
const CONFIG := preload("res://world/population/pony_population_config.gd")

const ID := "celestia"
const NAME := "Golden Feather"
const MADE_AS := "golden_feather_made_as"
## The game keeps a body's merged meshes and impostor by id: her own variant keeps Celestia's and hers apart.
const VARIANT := "golden_feather"
const TINT_META := "golden_feather_tint"

## Her palette. The eyes keep Celestia's own iris colour; shade and outline follow the template's own ratios.
const COAT_COLOR := Color("f7eecb")
const MANE_COLOR := Color("f3d139")
const MANE_SHADE := Color("e8b434")   ## 0.6.5: golden (the game paints the shade as her base out of direct sun; 0.5.0-0.6.4 d98f2c made her orange)
const MANE_LINE := Color("977f0e")

const HAIR_SCENE := "res://mods/golden_feather/hair/golden_feather_hair.scn"
const HAIR_PREFIX := "GoldenFeather"
const EARRINGS := "res://mods/golden_feather/hair/earrings.res"
const EARRINGS_NODE := "GoldenFeatherEarrings"
const EARRINGS_RIGHT := "res://mods/golden_feather/hair/earrings_right.res"
const EARRINGS_RIGHT_NODE := "GoldenFeatherEarringsRight"
## [mesh, node name, ear bone if the mesh doesn't say] per ear.
const EAR_PAIRS := [[EARRINGS, EARRINGS_NODE, "mFaceEar2Left"], [EARRINGS_RIGHT, EARRINGS_RIGHT_NODE, "mFaceEar2Right"]]
## Fill, shadow and outline per hair surface (the surface's material name in the hair scene).
const PALETTE := {
	"GF_Gold": [MANE_COLOR, MANE_SHADE, MANE_LINE],
	"GF_Blue": [Color("5a86c8"), Color("3f62a6"), Color("2a3f73")],
	"GF_BlueDark": [Color("3a4c9c"), Color("2a3878"), Color("1c2650")],
	"GF_Band": [Color("9b4f96"), Color("733870"), Color("4a2047")],
	"GF_Gem": [Color("a24bb0"), Color("7a3388"), Color("4a2050")],
}
const NEAR_MESH_SKIP := &"near_mesh"   ## hybrid_near_mesh leaves meshes with this meta out of its merge
const TAIL_ANCHOR := preload("res://world/characters/hybrid_mare/hybrid_tail_anchor.gd")
const MARK_FIT := preload("res://world/characters/hybrid_mare/hybrid_mark_fit.gd")
## 0.6.6: the mark fit lays a picture on her flank a quarter turn clockwise, so hers is turned back first (user: her
## picture upright on both sides) ...
const MARK_TURN := COUNTERCLOCKWISE
## ... and the template's fit rule mirrors the right flank (Fluttershy's butterflies face forward on both sides): hers
## shows the same way round on both sides, so the right flank's fitted UVs are flipped back once (meta on the new mesh).
const MARK_UNMIRRORED := "golden_feather_mark_unmirrored"

static var _packed: PackedScene
static var _celestia: PackedScene
static var _mark: Texture2D
static var _mark_meshes := {}
static var _earrings := {}
## hybrid_tail_anchor.gd caches each pony's anchored tail by id, and while her body readies her id is still the template's:
## its entries are set aside from her body's entering the tree to its ready, hers kept apart (before_ready / after_ready).
static var _template_tails := {}
static var _her_tails := {}


## Her scene, made once a session from the template's (null when the template can't be found).
static func packed(population: Object) -> PackedScene:
	if _packed != null: return _packed
	var available: Variant = population.get("available") if population != null else null
	var path := str((available as Dictionary).get(TEMPLATE, "")) if available is Dictionary else ""
	var scene := load(path) as PackedScene if path != "" and ResourceLoader.exists(path) else null
	if scene == null:
		push_warning("[golden_feather] no %s scene to make Golden Feather from" % TEMPLATE)
		return null
	var rig: Node = scene.instantiate()
	var source := rig.get("identity") as Resource
	if source == null:
		rig.free()
		return null
	var identity := identity_for(source, load(CELESTIA_ID) as Resource)
	rig.set("identity", identity)
	rig.set("ai_profile", PROFILE)
	rig.set_meta(MADE_AS, ID)
	rig.set_meta(&"geometry_variant", VARIANT)
	_packed = PackedScene.new()
	var ok := _packed.pack(rig) == OK
	rig.free()
	if not ok: _packed = null
	return _packed


## Celestia's own scene (the game's princess), loaded once.
static func celestia_packed() -> PackedScene:
	if _celestia == null:
		var path: String = CONFIG.PRINCESSES.get(ID, "")
		_celestia = load(path) as PackedScene if path != "" and ResourceLoader.exists(path) else null
	return _celestia


## Her identity over the template's: her name, palette, mark and profile, Celestia's eyes; the template's id for now.
static func identity_for(template: Resource, celestia: Resource) -> Resource:
	var identity := template.duplicate() as Resource
	var fill: Color = template.get("coat_fill")
	identity.set("display_name", NAME)
	identity.set("race", IDENTITY.Race.PEGASUS)
	identity.set("can_fly", true)
	identity.set("stallion", false)
	identity.set("filly", false)
	identity.set("coat_fill", COAT_COLOR)
	identity.set("coat_shade", _scaled(COAT_COLOR, fill, template.get("coat_shade")))
	identity.set("coat_line", _scaled(COAT_COLOR, fill, template.get("coat_line")))
	identity.set("mane_line", MANE_LINE)
	identity.set("lash_style", IDENTITY.LashStyle.STANDARD)
	identity.set("eyeshadow_color", Color(0, 0, 0, 0))
	identity.set("freckle_color", Color(0, 0, 0, 0))
	identity.set("accessories", [] as Array[String])
	identity.set("ai_profile", PROFILE)
	if ResourceLoader.exists(HAIR_SCENE):
		identity.set("hair_scene", HAIR_SCENE)
		identity.set("hair_prefix", HAIR_PREFIX)
	if celestia != null: identity.set("iris_color", celestia.get("iris_color"))
	var mark := mark_texture()
	if mark != null: identity.set("cutie_mark", mark)
	return identity


static func _scaled(base: Color, original: Color, sample: Color) -> Color:
	return Color(minf(base.r * sample.r / maxf(original.r, 0.001), 1.0), minf(base.g * sample.g / maxf(original.g, 0.001), 1.0),
		minf(base.b * sample.b / maxf(original.b, 0.001), 1.0), 1.0)


## A raw PNG in a mod pack is not an imported resource, so decode its bytes once and keep the texture.
static func mark_texture() -> Texture2D:
	if _mark == null:
		var bytes := FileAccess.get_file_as_bytes(MARK_PNG)
		var image := Image.new()
		if not bytes.is_empty() and image.load_png_from_buffer(bytes) == OK:
			image.rotate_90(MARK_TURN)
			_mark = ImageTexture.create_from_image(image)
	return _mark


## Her right flank's mark the same way round as her left: the template's fit mirrors it (v reflected about the
## picture's centre), so reflect it back. Runs as her body is ready, after the game fitted the mark and before it
## gathers her merged near/far meshes (a few ticks later), which copy these UVs.
static func unmirror_marks(node: Node) -> void:
	var mark := mark_texture()
	if mark == null or not TEMPLATE in MARK_FIT.MIRRORED or not is_instance_valid(node): return
	var image := mark.get_image()
	var used := image.get_used_rect() if image != null else Rect2i()
	if used.size.y == 0: return
	var centre_v := (float(used.position.y) + float(used.size.y) * 0.5) / float(image.get_height())
	for mi: MeshInstance3D in node.find_children("Cutie mark*", "MeshInstance3D", true, false):
		var side := String(mi.name)
		if side.ends_with("_L") or side.ends_with(".L") or mi.mesh == null or mi.mesh.has_meta(MARK_UNMIRRORED): continue
		var key := mi.mesh.get_instance_id()
		if not _mark_meshes.has(key):
			var flipped := ArrayMesh.new()
			for surface in mi.mesh.get_surface_count():
				var arrays := mi.mesh.surface_get_arrays(surface)
				var uv: PackedVector2Array = (arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array).duplicate()
				for i in uv.size(): uv[i].y = 2.0 * centre_v - uv[i].y
				arrays[Mesh.ARRAY_TEX_UV] = uv
				flipped.add_surface_from_arrays(mi.mesh.surface_get_primitive_type(surface), arrays, [], {},
					mi.mesh.surface_get_format(surface) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
				flipped.surface_set_material(surface, mi.mesh.surface_get_material(surface))
			flipped.set_meta(MARK_UNMIRRORED, true)
			_mark_meshes[key] = flipped
		mi.mesh = _mark_meshes[key]


## One of her bodies, ready: Celestia's id now, before the game wires it up (Mods.on_node, on the body's ready).
static func named(node: Node) -> void:
	if not node.has_meta(MADE_AS): return
	after_ready(node)
	unmirror_marks(node)
	var identity: Variant = node.get("identity")
	if identity is Resource: (identity as Resource).set("id", str(node.get_meta(MADE_AS)))
	node.remove_meta(MADE_AS)


static func is_golden(node: Node) -> bool:
	return is_instance_valid(node) and str(node.get_meta(&"geometry_variant", "")) == VARIANT


## Her body is entering the tree (before its _ready attaches the hair): the template's anchored tails out of the
## game's cache, hers in (if made before).
static func before_ready(node: Node) -> void:
	if not node.has_meta(MADE_AS) or not _own_hair(node): return
	for suffix in ["", "LOD1"]:
		var key: String = TEMPLATE + suffix
		if TAIL_ANCHOR.cache.has(key) and not _template_tails.has(key): _template_tails[key] = TAIL_ANCHOR.cache[key]
		TAIL_ANCHOR.cache.erase(key)
		if _her_tails.has(key): TAIL_ANCHOR.cache[key] = _her_tails[key]


## Her body is ready: keep hers, give the template its own back.
static func after_ready(node: Node) -> void:
	if not _own_hair(node): return
	for suffix in ["", "LOD1"]:
		var key: String = TEMPLATE + suffix
		if TAIL_ANCHOR.cache.has(key): _her_tails[key] = TAIL_ANCHOR.cache[key]
		TAIL_ANCHOR.cache.erase(key)
		if _template_tails.has(key): TAIL_ANCHOR.cache[key] = _template_tails[key]
		_template_tails.erase(key)


static func _own_hair(node: Node) -> bool:
	var identity: Variant = node.get("identity") if is_instance_valid(node) else null
	return identity is Resource and str((identity as Resource).get("hair_scene")) == HAIR_SCENE


## Her mane and tail in her palette: the full meshes and their lower-detail copies (<name>LOD1), which the game shows
## from 12 m and builds her far mesh from; and her earrings.
static func dress(node: Node) -> void:
	for mesh: MeshInstance3D in _hair(node): _paint(mesh)
	_wear_earrings(node)


## A geometry refresh can bring back the plain paint: repaint only what lost ours. No new materials while nothing
## has changed.
static func keep(node: Node) -> void:
	for mesh: MeshInstance3D in _hair(node):
		if not _painted(mesh): _paint(mesh)
	for pair: Array in EAR_PAIRS:
		var rings := _earrings_of(node, str(pair[1]))
		if rings != null and not _painted(rings): _paint(rings)


static func _hair(node: Node) -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	var hair: Variant = node.get("hair") if is_instance_valid(node) and "hair" in node else null
	var identity: Variant = node.get("identity") if is_instance_valid(node) else null
	if not (hair is Node) or not is_instance_valid(hair) or not (identity is Resource): return found
	var prefix := str((identity as Resource).get("hair_prefix"))
	for mesh: Node in (hair as Node).find_children("*", "MeshInstance3D", true, false):
		if String(mesh.name).trim_suffix("LOD1") in [prefix + "DevkitMane", prefix + "DevkitTail"]: found.append(mesh as MeshInstance3D)
	return found


## Her earrings on her ear bones (the head skeleton's), made once per body.
static func _wear_earrings(node: Node) -> void:
	if not _own_hair(node): return
	var head: Variant = node.get("head") if "head" in node else null
	var skeleton: Variant = (head as Node).get("skeleton") if head is Node and is_instance_valid(head) else null
	if not skeleton is Skeleton3D: return
	for pair: Array in EAR_PAIRS:
		var path := str(pair[0])
		var node_name := str(pair[1])
		if _earrings_of(node, node_name) != null: continue
		if not _earrings.has(path) and ResourceLoader.exists(path): _earrings[path] = load(path) as Mesh
		var mesh: Mesh = _earrings.get(path)
		if mesh == null: continue
		var bone := str(mesh.get_meta("bone", pair[2]))
		if (skeleton as Skeleton3D).find_bone(bone) < 0: continue
		var holder := BoneAttachment3D.new()
		holder.name = node_name
		holder.bone_name = bone
		(skeleton as Skeleton3D).add_child(holder)
		var rings := MeshInstance3D.new()
		rings.name = node_name
		rings.mesh = mesh
		rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rings.set_meta(NEAR_MESH_SKIP, true)
		holder.add_child(rings)
		if node.has_method("_apply_show_shading") and bool(node.get("show_shading")): node.call("_apply_show_shading", rings)
		_paint(rings)


static func _earrings_of(node: Node, node_name := EARRINGS_NODE) -> MeshInstance3D:
	var head: Variant = node.get("head") if is_instance_valid(node) and "head" in node else null
	var skeleton: Variant = (head as Node).get("skeleton") if head is Node and is_instance_valid(head) else null
	if not skeleton is Node: return null
	var holder := (skeleton as Node).get_node_or_null(node_name)
	return holder.get_node_or_null(node_name) as MeshInstance3D if holder != null else null


static func _painted(mesh: MeshInstance3D) -> bool:
	if mesh.mesh == null: return true
	for si in mesh.mesh.get_surface_count():
		var current := mesh.get_active_material(si)
		if current == null or not current.has_meta(TINT_META): return false
	return true


## The colours for one surface: by its material's name in the hair scene (gold for anything else, e.g. the template's).
static func _colours(mesh: MeshInstance3D, si: int) -> Array:
	var source: Variant = mesh.get_meta("source_material_%d" % si) if mesh.has_meta("source_material_%d" % si) else mesh.mesh.surface_get_material(si)
	var name := (source as Resource).resource_name if source is Resource else ""
	return PALETTE.get(name, PALETTE["GF_Gold"])


## One cloned cel material (and cloned outline) per surface, marked as ours, its texture cleared for the flat colour.
static func _paint(mesh: MeshInstance3D) -> void:
	if mesh.mesh == null: return
	for si in mesh.mesh.get_surface_count():
		var current := mesh.get_active_material(si)
		var colours := _colours(mesh, si)
		var mat: ShaderMaterial
		if current is ShaderMaterial and current.has_meta(TINT_META):
			mat = current as ShaderMaterial
		else:
			mat = (current as ShaderMaterial).duplicate() as ShaderMaterial if current is ShaderMaterial else ShaderMaterial.new()
			if mat.shader == null and ResourceLoader.exists(CEL_SHADER): mat.shader = load(CEL_SHADER) as Shader
			mat.set_meta(TINT_META, true)
			if mat.next_pass is ShaderMaterial: mat.next_pass = mat.next_pass.duplicate() as Material
		mat.set_shader_parameter("base_texture", null)
		mat.set_shader_parameter("replace_texture_palette", false)
		mat.set_shader_parameter("color", colours[0])
		mat.set_shader_parameter("shadow_color", colours[1])
		if mat.next_pass is ShaderMaterial:
			var line := mat.next_pass as ShaderMaterial
			line.set_shader_parameter("color", colours[2])
			line.set_shader_parameter("outline_color", colours[2])
			line.set_shader_parameter("shadow_color", colours[1])
		mesh.set_surface_override_material(si, mat)
