extends MeshInstance3D
## The nursery kit already includes its pillow, moving-frame supports and mobile
## in one authored mesh. The shop and the saved home item share that resource.
const KIT := preload("res://world/interiors/horseville/kit.res")
const PALETTE := preload("res://world/interiors/horseville/palette.gd")
const SIZE := 1.34

func _ready() -> void:
	mesh = KIT.get_meta(&"models").cradle.body
	material_override = PALETTE.furniture("cornflower")

static func bounds() -> AABB:
	var shape: AABB = KIT.get_meta(&"models").cradle.body.get_aabb()
	var size := shape.size * (SIZE / shape.size[shape.size.max_axis_index()])
	return AABB(Vector3(-size.x * 0.5, 0.0, -size.z * 0.5), size)

