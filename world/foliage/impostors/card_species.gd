extends RefCounted
## Each set shares the existing textures. No atlas readback, resampling or
## second texture allocation. All visible sources still select their own
## view, shape, branch mask and season in the original shader.
const HORIZON := preload("res://world/foliage/impostors/tree_impostors.gd")
const PLANTS := preload("res://world/foliage/foliage_impostors.gd")
const BROADLEAF := ["sm_tree1", "sm_tree2", "sm_tree2v2", "sm_tree3", "sm_tree4", "sm_sakuratreetileable"]
const EVERFREE := ["everfree_twisted", "everfree_rootfoot", "everfree_tall", "everfree_twisted_medium",
		"everfree_rootfoot_small", "everfree_tall_medium", "everfree_snag"]
const HORIZON_PARAMS := [&"frames", &"grid", &"max_lod", &"ground_hue_strength", &"alpha_cutoff", &"spring_sprays"]
const COMMON_PARAMS := [&"evergreen", &"thin_cells", &"twig_cells", &"twig_color"]
const SLOT_COUNT := 7

class Bank:
	var mesh: Mesh
	var material: ShaderMaterial
	var copse := false
	var sources := {}
	var common := {}
	var color: Array[Texture2D] = []
	var normal: Array[Texture2D] = []
	var bare: Array[Texture2D] = []
	var shape := PackedVector4Array()
	var finish := PackedVector4Array()

static var _banks := {}

## The 24-view copse cards, the 16-view broadleaves and the 16-view
## Everfree each have a different shader or handover. Never mix them.
static func bank(id: String, source: Mesh, copse: bool) -> Bank:
	var wild := id.begins_with("everfree_")
	var slot := EVERFREE.find(id) if wild else BROADLEAF.find(id)
	if slot < 0 or (copse and wild) or source == null: return null
	if copse:
		if not source is QuadMesh or not PLANTS._parts.has(id): return null
		if HORIZON._fading.get(PLANTS._parts[id][0][0]) != source: return null
	elif HORIZON._meshes.get(id) != source:
		return null
	var key := 2 if copse else (1 if wild else 0)
	var result: Bank = _banks.get(key)
	if result != null and result.sources.has(source): return result
	var art := source.surface_get_material(0) as ShaderMaterial
	if art == null or art.shader == null or art.next_pass != null or art.render_priority != 0: return null
	if copse:
		if art.shader != HORIZON._fade_shaders.get(PLANTS.SHADER): return null
	elif art.shader != HORIZON.SHADER: return null
	var shader := PLANTS.SHADER if copse else HORIZON.SHADER
	if not shader.code.contains("FOREST_CARDS"): return null
	var color := art.get_shader_parameter(&"atlas" if copse else &"albedo_atlas") as Texture2D
	var normal: Texture2D = null if copse else art.get_shader_parameter(&"normal_atlas") as Texture2D
	var bare := art.get_shader_parameter(&"branch_silhouette") as Texture2D
	if color == null or (not copse and normal == null): return null
	if wild == (art.get_shader_parameter(&"has_silhouette") == true) or (not wild and bare == null): return null
	var flowering: Variant = art.get_shader_parameter(&"blossom_tree")
	if flowering != null and flowering != 0. and flowering != 1.: return null
	var light := Vector4(0., 0., 0., 1. if flowering == 1. else 0.)
	var shape: Vector4
	if copse:
		var quad := source as QuadMesh
		if quad.size.x != quad.size.y or quad.center_offset != Vector3.ZERO: return null
		var centre: Vector3 = art.get_shader_parameter(&"picture_centre")
		shape = Vector4(centre.x, centre.y, centre.z, quad.size.x)
		light.x = art.get_shader_parameter(&"leaf_light")
		light.y = art.get_shader_parameter(&"foot_from")
		light.z = art.get_shader_parameter(&"root_light")
	else:
		shape = Vector4(0., art.get_shader_parameter(&"quad_centre_y"), 0., art.get_shader_parameter(&"quad_size"))
	var common := {}
	for param: StringName in COMMON_PARAMS: common[param] = art.get_shader_parameter(param)
	if not copse:
		for param: StringName in HORIZON_PARAMS: common[param] = art.get_shader_parameter(param)
	if result != null:
		if common != result.common or color.get_size() != result.color[0].get_size(): return null
	else:
		result = Bank.new()
		result.copse = copse
		result.common = common
		var variant := Shader.new()
		var mode := "FOREST_COPSE" if copse else ("FOREST_EVERFREE" if wild else "FOREST_BROADLEAF")
		variant.code = "#define FOREST_CARDS\n#define " + mode + "\n" + shader.code
		result.material = ShaderMaterial.new()
		result.material.shader = variant
		for param: StringName in common:
			if common[param] != null: result.material.set_shader_parameter(param, common[param])
		# vegetation_blossom_on() reads the material flag. The shaders also
		# gate that function by the per-species 0/1 flag in forest_finish.
		result.material.set_shader_parameter(&"blossom_tree", 1.)
		result.material.set_shader_parameter(&"has_silhouette", not wild)
		HORIZON._register(result.material, id)
		result.mesh = source
		if copse:
			var unit := QuadMesh.new()
			unit.size = Vector2.ONE
			result.mesh = unit
		result.shape.resize(SLOT_COUNT)
		result.finish.resize(SLOT_COUNT)
		# Fill unreferenced descriptor slots with an already resident texture.
		# Empty slots have zero instances until their own source binds below.
		result.color.resize(SLOT_COUNT)
		result.color.fill(color)
		if not copse:
			result.normal.resize(SLOT_COUNT)
			result.normal.fill(normal)
		if not wild:
			result.bare.resize(BROADLEAF.size())
			result.bare.fill(bare)
		_banks[key] = result
	result.shape[slot] = shape
	result.finish[slot] = light
	result.color[slot] = color
	result.material.set_shader_parameter(&"forest_shape", result.shape)
	result.material.set_shader_parameter(&"forest_finish", result.finish)
	result.material.set_shader_parameter(&"forest_color", result.color)
	if not copse:
		result.normal[slot] = normal
		result.material.set_shader_parameter(&"forest_normal", result.normal)
	if not wild:
		result.bare[slot] = bare
		result.material.set_shader_parameter(&"forest_bare", result.bare)
	result.sources[source] = slot
	return result
