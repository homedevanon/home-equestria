extends RefCounted
## Blender-authored facial shape channels, shared by skin, sclera and lash ring.
## Expressions supply named weights, not vertex edits. Add matching shape keys to the
## authored meshes to extend the vocabulary; L/R channels also support asymmetry.
## Head and sclera preserve the original topology. Liner and brow assets retain
## native skin binds; each runtime instance owns only expression weights.

const MESHES := {
	"Head": preload("res://world/characters/openpony/eye_styles/face_sculpt-head.res"),
	"Eyelashes": preload("res://world/characters/openpony/eye_styles/face_sculpt-eyelashes.res"),
	"Eye": preload("res://world/characters/openpony/eye_styles/face_sculpt-eye.res"),
	"Eyebrows": preload("res://world/characters/openpony/face_sculpt/eyebrows.res"),
}
const ORIGINAL := {
	"Head": "res://world/characters/openpony/face_sculpt/head.res",
	"Eye": "res://world/characters/openpony/face_sculpt/eye.res",
	"Eyelashes": "res://world/characters/openpony/face_sculpt/eyelashes.res",
}
var _meshes: Array[MeshInstance3D] = []
var _weights: Dictionary = {}
var _closure := 0.0
var _lid_materials: Array[ShaderMaterial] = []
var _permanent_eyeshadow := false
var _lid_projection := Transform3D.IDENTITY
var _lid_projection_active := false
## Paired cuts on the Blender-authored meshes. Ordinary actors share the
## base opening. Only the current pair is driven on any given resident.
const PORTRAITS := ["purple_smart", "applesack", "blue_fast", "charity", "flustershy", "ponka_po"]
const CORNERS := ["rise_L", "rise_R", "spur_L", "spur_R"]
# A sculpted neutral basis carries into the static distance mesh. Loading it
# only on its owner avoids extra blend channels across the whole population.
const INDIVIDUAL := {
	"zecora": {
		"Head":"res://world/characters/openpony/eye_styles/zecora-head.res",
		"Eyelashes":"res://world/characters/openpony/eye_styles/zecora-eyelashes.res",
		"Eye":"res://world/characters/openpony/eye_styles/zecora-eye.res",
	},
	"maud_pie": {
		"Head":"res://world/characters/openpony/eye_styles/slate-head.res",
		"Eyelashes":"res://world/characters/openpony/eye_styles/slate-eyelashes.res",
		"Eye":"res://world/characters/openpony/eye_styles/slate-eye.res",
	},
}
var style := ""
var portrait := ""
var _portrait_channels := {}


func select_eyes(who: String) -> void:
	portrait = who if who in PORTRAITS or (who == style and INDIVIDUAL.has(who)) else ""
	rebind_eyes()
	_apply()


func frame() -> Vector2:
	match portrait:
		"purple_smart": return Vector2(1.22,.029)
		"applesack": return Vector2(1.21,.026)
		"blue_fast": return Vector2(1.26,.039)
		"charity": return Vector2(1.31,.04)
		"flustershy": return Vector2(1.16,.022)
		"ponka_po": return Vector2(1.29,.028)
		"maud_pie": return Vector2(.92,.0)
		"zecora": return Vector2(1.15,.016)
	return Vector2.ZERO


func rebind_eyes() -> void:
	_portrait_channels.clear()
	for mi: MeshInstance3D in _meshes: _register_eyes(mi)


func _register_eyes(mi: MeshInstance3D) -> PackedInt32Array:
	var asset := mi.mesh
	# The renderer combines the head and keeps the shape names in order.
	# It does not copy metadata. Stop the ordinary expression clear before
	# the portrait channels on both the original and the combined copy.
	var limit := int(asset.get_meta("expression_channels", -1))
	if limit < 0:
		limit = mi.find_blend_shape_by_name("cut_purple_smart_L")
		if limit < 0: limit = asset.get_blend_shape_count()
	var indices := PackedInt32Array([limit])
	for key: String in CORNERS:
		indices.append(mi.find_blend_shape_by_name(key))
	for stem in ["cut_", "fan_"]:
		for side in ["_L","_R"]:
			indices.append(mi.find_blend_shape_by_name(stem+portrait+side) if portrait!="" else -1)
	_portrait_channels[asset] = indices
	return indices


## Ease the portrait into the existing closed-eye contact pose. The fan
## keeps its own corner root through a squint and yields to the full blink.
func _feature_mix(suffix: String, visible: float) -> Vector2:
	var flat := maxf(float(_weights.get("lid_flat"+suffix,0.)),float(_weights.get("lid_angry"+suffix,0.)))
	flat = maxf(flat,float(_weights.get("lid_sad"+suffix,0.))*.8)
	var smile := float(_weights.get("eye_smile"+suffix,0.))
	var cheek := float(_weights.get("cheek_raise"+suffix,0.))
	var opening := 1.0-smoothstep(.08,.9,maxf(maxf(flat,smile),cheek*.73))
	var fan := 1.0-smoothstep(.44,.94,maxf(smile,flat*.46))
	return Vector2(opening,fan)*visible


func _set_pair(mi: MeshInstance3D, indices: PackedInt32Array, start: int, left: float, right: float) -> void:
	if indices[start] >= 0: mi.set_blend_shape_value(indices[start],left)
	if indices[start+1] >= 0: mi.set_blend_shape_value(indices[start+1],right)


## Called after the head's normal coat dressing, including a later quality re-dress.
func set_lid_color(color: Color, permanent: bool) -> void:
	_lid_materials.clear()
	_permanent_eyeshadow = permanent
	for mesh in _meshes:
		if mesh.name != "Head" or not mesh.mesh.get_meta("lid_color_mask", false): continue
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(surface) as ShaderMaterial
			if material == null: continue
			material.set_shader_parameter("eyelid_color", color)
			material.set_shader_parameter("eyelid_rest_from_pose", _lid_projection)
			_lid_materials.append(material)
	_apply_lid_color()

## Applesack's six freckles in the sculpted head's UV space (x, y = UV centre, z = radius,
## w = vertical UV stretch there, so they render round).
## The left and right head halves share one mirrored UV layout, so three spots paint three
## freckles under each eye. Placed from rest positions (tools/face_reference/dump_head_uv.gd);
## painted by lid_color.gdshaderinc freckled() (dev 2026-11-03).
const FRECKLE_SPOTS: Array[Vector4] = [
	Vector4(0.5542, 0.8269, 0.0055, 1.8), Vector4(0.5733, 0.8127, 0.0055, 1.8),
	Vector4(0.5762, 0.8304, 0.0055, 1.8), Vector4(0, 0, 0, 0), Vector4(0, 0, 0, 0), Vector4(0, 0, 0, 0),
]

## Called after set_lid_color on the same head materials; alpha 0 clears them.
func set_freckles(color: Color) -> void:
	for material in _lid_materials:
		material.set_shader_parameter("freckle_color", color)
		material.set_shader_parameter("freckle_spots", PackedVector4Array(FRECKLE_SPOTS))

## Share the existing head-motion correction used by the iris projection.
func set_lid_projection(unpose: Transform3D) -> void:
	_lid_projection = unpose
	# colored_lid() returns the untouched surface while both weights are zero.
	if not _lid_projection_active: return
	for material in _lid_materials:
		material.set_shader_parameter(&"eyelid_rest_from_pose", unpose)

func _apply_lid_color() -> void:
	var amount := Vector2.ONE
	if not _permanent_eyeshadow:
		var visible := 1.0 - smoothstep(0.0, .85, _closure)
		for side in 2:
			var suffix := "_L" if side == 0 else "_R"
			var upper := maxf(float(_weights.get("lid_flat" + suffix, 0.0)), float(_weights.get("upper" + suffix, 0.0)))
			upper = maxf(upper, float(_weights.get("eye_smile" + suffix, 0.0)) * .5)
			amount[side] = maxf(clampf(_closure,0.0,1.0), clampf(upper,0.0,1.0) * visible)
	# Restore the latest head pose on every rig and merged material before the first
	# tinted frame, even if the head stopped moving before this blink or expression.
	var waking := not _lid_projection_active and amount != Vector2.ZERO
	_lid_projection_active = amount != Vector2.ZERO
	for material in _lid_materials:
		if waking: material.set_shader_parameter(&"eyelid_rest_from_pose", _lid_projection)
		material.set_shader_parameter(&"eyelid_weights", amount)

func bind(model: Node, stock := true, who := "") -> void:
	style = who if stock and INDIVIDUAL.has(who) else ""
	var personal:Dictionary=INDIVIDUAL.get(style,{})
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if MESHES.has(String(mesh.name)):
			var part:=String(mesh.name)
			if personal.has(part): mesh.mesh = load(personal[part])
			elif stock or not ORIGINAL.has(part): mesh.mesh = MESHES[part]
			else: mesh.mesh = load(ORIGINAL[part])
			_meshes.append(mesh)

func set_weights(weights: Dictionary) -> void:
	if weights == _weights: return
	_weights = weights.duplicate()
	_apply()

func set_closure(closure: float) -> void:
	if is_equal_approx(closure, _closure): return
	_closure = closure
	_apply()

func _apply() -> void:
	_apply_lid_color()
	# Native blinks/boops own full closure. Yield the sculpt as those bones close,
	# avoiding applying a second squint on top of a shut eyelid.
	var visible := 1.0 - smoothstep(0.0, .85, _closure)
	var left := _feature_mix("_L",visible) if portrait != "" else Vector2.ZERO
	var right := _feature_mix("_R",visible) if portrait != "" else Vector2.ZERO
	for mesh: MeshInstance3D in _meshes:
		var keys: PackedInt32Array
		if _portrait_channels.has(mesh.mesh):
			keys = _portrait_channels[mesh.mesh]
		else:
			keys = _register_eyes(mesh)
		if keys[1] >= 0:
			for j in 4:
				var stroke := clampf(float(_weights.get(CORNERS[j],0.)),0.,1.)
				mesh.set_blend_shape_value(keys[j+1], stroke*visible)
		if portrait != "":
			_set_pair(mesh,keys,5,left.x,right.x)
			_set_pair(mesh,keys,7,left.y,right.y)
		for i in keys[0]:
			var channel: StringName = mesh.mesh.get_blend_shape_name(i)
			if channel == &"Lid clearance": continue
			# The fan follows the same closure clock while keeping its authored
			# width. These are motion correctives, independent of expression weights.
			if String(channel).begins_with("blink_follow_"):
				mesh.set_blend_shape_value(i, clampf(_closure, 0.0, 1.0))
				continue
			mesh.set_blend_shape_value(i, clampf(float(_weights.get(channel, 0.0)), 0.0, 1.0) * visible)
