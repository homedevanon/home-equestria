extends "res://world/shop/shop_item_visual.gd"
## The Changeling Amulet in Anon's hand or on the ground (the game would draw an unknown wear item as a sock).

func _wear() -> void:
	if item_id != "wear:changeling-amulet:0":
		super()
		return
	var piece: MeshInstance3D = preload("res://mods/golden_feather/amulet.gd").display()
	add_child(piece)
	var box := _measure(piece, self)
	piece.position = Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)
	bounds = AABB(Vector3(-box.size.x * 0.5, 0, -box.size.z * 0.5), box.size)
