extends "res://world/characters/hybrid_mare/hybrid_mare.gd"
## Painted coat and goldwork on the standard body, face and hair rigs.

@export var body_pattern: Texture2D
@export var head_pattern: Texture2D
@export var jewelry_scene: PackedScene

const SIZE := 1.035
const EYE_TINT := preload("res://world/characters/zecora/zecora_tint.res")
const EYE_INK := preload("res://world/characters/zecora/zecora_ink.res")
const MUZZLE := Color("656572")
const GOLD_LINE := Color("874619")
const JEWELRY := [&"ZecoraEarrings", &"ZecoraNeckRings", &"ZecoraLegRings"]
const SLEEP_FIT := preload("res://world/characters/zecora/zecora_sleep.gd")
var _earrings: MeshInstance3D
var _sleep_fit: SLEEP_FIT


func _ready() -> void:
	set_meta(&"species", identity.species)
	set_meta(&"geometry_variant", _coat_variant())
	super._ready()
	if skeleton == null or head == null or head.skeleton == null: return
	set_body_scale(1.0)
	# The stock dock borrows MareBody's material at startup. Its UVs are unrelated.
	var dock := _model.find_child("OpenPonyDock", true, false) as MeshInstance3D
	if dock != null and show_shading: _apply_show_shading(dock)
	_attach_jewelry()


func set_body_scale(value: float) -> void:
	super.set_body_scale(value * SIZE)


func set_sim_tier(tier: int, phase: int = 0) -> void:
	var before := sim_tier
	super.set_sim_tier(tier, phase)
	if before != sim_tier and _rest_frozen and _sleep_fit != null and not _far_mesh_shown and tail_motion != null:
		tail_motion.active = true
		_sleep_fit.resume_hair()


func _hybrid_physics(delta: float) -> void:
	super._hybrid_physics(delta)
	# Leave the ordinary rig eligible for idle parking and native batching.
	if posture != null and posture.active() and (sim_tier == SimTier.FAR or _shadow_proxy \
			or (posture.kind == "lie_down" and posture._sleep_blend > 0.0 and posture._sleep_style in ["head_down", "side"])):
		if _sleep_fit == null:
			_sleep_fit = SLEEP_FIT.new()
			_sleep_fit.bind(self)
	elif _sleep_fit != null:
		_sleep_fit.queue_free()
		_sleep_fit = null
	# An uncached FAR model cannot be built from a resting pose. While the
	# visible fallback still wears the live hair, it needs its floor contacts.
	if sim_tier == SimTier.FAR and tail_motion != null:
		var live := _sleep_fit != null and not _far_mesh_shown
		if live != tail_motion.active:
			tail_motion.active = live
			if live: tail_motion.reset_history()


func _coat_variant() -> String:
	return "zecora-portrait-v2-shading-%d" % shading_version


func _redress() -> void:
	# FAR and impostors bake the material colours. A new preset needs its own bake.
	if get_meta(&"geometry_variant", "") != _coat_variant():
		if _impostor_shown: _set_impostor(false, {})
		refresh_geometry_variant(_coat_variant())
	super._redress()


func _dress_head() -> void:
	super._dress_head()
	if _earrings != null: _apply_show_shading(_earrings)
	# Drawn lids normally sample the head's fill uniform. On a painted head it is white.
	if head.show_eyes_enabled:
		if not head._lid_coat_ready: head._ready_show_lid()
		var shade := coat_shade() if SHADING_VERSIONS[shading_version].two_tone else Color.TRANSPARENT
		for iris: ShaderMaterial in head._iris_materials():
			# Mirror the coloured fan and keep the same light reflection on both eyes.
			var side: float = iris.get_shader_parameter("nose_sign")
			iris.set_shader_parameter("tint_mask", EYE_TINT)
			iris.set_shader_parameter("shine_ink", EYE_INK)
			iris.set_shader_parameter("tint_source", Vector4(.5, .5, side, 1.0))
			iris.set_shader_parameter("iris_axis", Vector2(.6624, .694))
			iris.set_shader_parameter("iris_scale", .62)
			iris.set_shader_parameter("pupil_metric", Vector3(11.45, 0.0, 8.55))
			iris.set_shader_parameter("lid_coat", coat_fill())
			iris.set_shader_parameter("lid_coat_shade", shade)


func _apply_show_shading(model: Node) -> void:
	super._apply_show_shading(model)
	var meshes: Array = [model] if model is MeshInstance3D else model.find_children("*", "MeshInstance3D", true, false)
	for view: MeshInstance3D in meshes:
		if view.name == &"MareBody":
			_paint(view, body_pattern)
		elif view.name == &"OpenPonyDock":
			# The dark stripe continues across the dock to the painted tail stem.
			_paint(view, null)
		elif view.name == &"Head" or view.name == &"Ears1":
			_paint(view, head_pattern)
		elif view.name in JEWELRY:
			_gild(view)


func _paint(view: MeshInstance3D, texture: Texture2D) -> void:
	for i in view.mesh.get_surface_count():
		var material := view.get_active_material(i) as ShaderMaterial
		if material == null: continue
		# The flat preset shares the body's fill with the dock and folded wings.
		if view.name == &"MareBody" or view.name == &"OpenPonyDock":
			material = material.duplicate() as ShaderMaterial
			view.set_surface_override_material(i, material)
		# Keep lips in the snout's texture palette, so pursed speech can still
		# lighten them on both the individual rig and the combined near face.
		var tint := coat_line() if view.name == &"OpenPonyDock" else Color.WHITE
		var source := view.mesh.surface_get_material(i)
		if source != null and source.resource_name.ends_with(" Lip"):
			tint = (Color("292734").srgb_to_linear() / MUZZLE.srgb_to_linear()).linear_to_srgb()
		elif source != null and source.resource_name.ends_with(" Nostril"):
			tint = (Color("262630").srgb_to_linear() / MUZZLE.srgb_to_linear()).linear_to_srgb()
		if texture != null:
			material.set_shader_parameter("base_texture", texture)
			material.set_meta(&"far_coat", true)
		material.set_shader_parameter("color", tint)
		if SHADING_VERSIONS[shading_version].two_tone:
			material.set_shader_parameter("shadow_color", _shade_of(tint))


func _gild(view: MeshInstance3D) -> void:
	for i in view.mesh.get_surface_count():
		var material := view.get_active_material(i) as ShaderMaterial
		if material == null: continue
		material.set_shader_parameter("specular", Color(0.53, 0.39, 0.18, 0.61))
		material.set_shader_parameter("fresnel", Color(0.28, 0.19, 0.08, 0.27))
		var hull := material.next_pass as ShaderMaterial
		if hull == null: continue
		hull.set_shader_parameter("outline_width", outline_width * 0.32)
		if hull.shader == OUTLINE_TINTED:
			hull.set_shader_parameter("outline_color", GOLD_LINE)
		else:
			hull.set_shader_parameter("color", GOLD_LINE)
			if SHADING_VERSIONS[shading_version].two_tone:
				hull.set_shader_parameter("shadow_color", _shade_of(GOLD_LINE))


## Each exported Skin names the live bones in its own vertex slot order.
## Only the three meshes enter the tree. The export's armatures are discarded.
func _attach_jewelry() -> void:
	var source := jewelry_scene.instantiate()
	for part: StringName in JEWELRY:
		var piece := source.find_child(part, true, false) as MeshInstance3D
		var rig: Skeleton3D = head.skeleton if part == &"ZecoraEarrings" else skeleton
		if piece == null or piece.mesh == null or not _fits(piece.skin, rig):
			push_error("Incompatible Zecora jewelry skin on " + String(part))
			continue
		var view := MeshInstance3D.new()
		view.name = part
		view.mesh = piece.mesh
		view.skin = piece.skin
		view.skeleton = NodePath("..")
		view.set_meta(&"near_own_skin", true)
		if rig == head.skeleton:
			view.set_meta(&"far_head_accessory", true)
			_earrings = view
		rig.add_child(view)
		if show_shading:
			_apply_show_shading(view)
			OUTLINE_EXCLUSION.apply_to(view, outline_width * 0.32)
	source.free()


static func _fits(skin: Skin, rig: Skeleton3D) -> bool:
	if skin == null or skin.get_bind_count() == 0: return false
	for i in skin.get_bind_count():
		var bone := skin.get_bind_name(i)
		if bone == &"" or rig.find_bone(bone) < 0: return false
	return true
