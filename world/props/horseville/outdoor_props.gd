extends Node3D
## Register the authored lanterns with the existing dusk/daylight controller.
const LAMP_MESH := "res://world/props/horseville/streetlamp_show.res"
const PAINT := "res://world/look/show_paint.gdshader"

func _ready() -> void:
	_group_lamp_draws()
	preload("res://world/street_lamps.gd").prepare(self)
	# The small things of the show (v0.5.1): benches, carts, flowers, lilies, birds, with their own list of places.
	preload("res://world/props/show_dressing/show_dressing.gd").attach(get_parent())

## Forward+ includes a four-bit depth bucket in its hardware instancing key.
## A sun cascade can split identical posts into many buckets even at one LOD.
## Give just the opaque posts a common bucket. The offset exceeds the post
## range and sun depth, and only affects sorting. Godot still tests each
## original AABB for visibility and distance LOD, including in shadow passes.
func _group_lamp_draws() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus": return
	if preload("res://world/perf/try_switch.gd").off("lamp_instancing"): return
	for lamp in get_children():
		if not str(lamp.name).begins_with("streetlamp_"): continue
		var model := lamp.get_node_or_null(^"model-clean")
		if model == null or model.get_child_count() != 1: continue
		var post := model.get_child(0) as MeshInstance3D
		if post == null or post.mesh == null or post.mesh.resource_path != LAMP_MESH: continue
		if post.sorting_offset != 0.0 or post.transparency != 0.0 or post.material_overlay != null: continue
		if post.visibility_range_fade_mode != GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED: continue
		if not post.visibility_parent.is_empty() or post.material_override != null: continue
		if post.mesh.get_surface_count() == 2 and _painted(post, 0) and _painted(post, 1):
			post.sorting_offset = 2048.0

static func _painted(post: MeshInstance3D, surface: int) -> bool:
	if post.get_surface_override_material(surface) != null: return false
	var paint := post.mesh.surface_get_material(surface) as ShaderMaterial
	return paint != null and paint.next_pass == null and paint.shader != null and paint.shader.resource_path == PAINT
