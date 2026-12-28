extends RefCounted
## Show look (v0.5.1): gives Cantertown's streets, walls and trims flat show colours in place of tinted photo textures. The
## meshes, their batches and the walking surface stay as they are. One material per colour for the whole city.
## Rollback: ON = false.
const ON := true
const FLAT := preload("res://world/look/show_flat.gdshader")
const STREET := preload("res://world/cantertown/street.gdshader")
const GROUND := {"Cobbles": 0, "Pavers": 1, "Turf": 2, "Bank": 2}
const PAINT := {
	"Alabaster": "f6effa", "Lilac": "cdbaf0", "Gold": "f9d161", "Gilt": "fbdc7a", "Brass": "eab54f", "Ivory": "fdecce",
	"Chalk": "fff6e2", "Dusk": "8d7fc0", "Slate": "6f78ad", "Shadow": "5d5a92", "Blueset": "a3b8ea", "Inlay": "f9d874",
	"Quay": "9a8cc4", "Periwinkle": "a5b4f0", "Marble": "fdf3e4", "Azure": "6fb6e0", "Indigo": "5b4c96", "Laurel": "3f8f4a",
	"Verdant": "57a54b", "Leaf": "7cbf4c", "Stone": "9aa3bd", "Flint": "b0b5c9", "Iron": "4a4a8a",
}
const GOLD := ["Gold", "Gilt", "Brass", "Inlay"]
static var _made: Dictionary = {}

static func apply(scene: Node3D) -> void:
	if not ON: return
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if piece.mesh == null: continue
		var court := String(piece.name).begins_with("SunMosaics")   # the Sun Court keeps its pale marble
		for i in piece.mesh.get_surface_count():
			var old := piece.mesh.surface_get_material(i) as BaseMaterial3D
			if old == null: continue
			var look := _look(old.resource_name.trim_prefix("MV_"), court)
			if look != null: piece.set_surface_override_material(i, look)

static func _look(key: String, court: bool) -> ShaderMaterial:
	if court and key == "Pavers": key = "Alabaster"
	if _made.has(key): return _made[key]
	var out: ShaderMaterial = null
	if GROUND.has(key):
		out = ShaderMaterial.new()
		out.shader = STREET
		out.set_shader_parameter("kind", GROUND[key])
	elif PAINT.has(key):
		out = ShaderMaterial.new()
		out.shader = FLAT
		out.set_shader_parameter("paint", Color(str(PAINT[key])))
		out.set_shader_parameter("gleam", 0.14 if key in GOLD else 0.0)
	_made[key] = out
	return out
