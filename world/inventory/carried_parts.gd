extends RefCounted
## Shelf goods have the visual first so the price/highlight layer can inspect it.
## A carried item follows the existing briefcase contract. Keep every other child
## (mod behaviour, sounds, seating) where it is and preserve the physical body.
static func adopt(item: RigidBody3D) -> void:
	if item.get_child_count() < 2: return
	var model := item.get_child(0)
	var shape := item.get_child(1)
	if model is Node3D and not model is CollisionShape3D and shape is CollisionShape3D:
		item.move_child(shape, 0)

## Check before committing a foldable tool's deployed state.
static func ready(item: RigidBody3D) -> bool:
	return item.get_child_count() >= 2 and item.get_child(0) is CollisionShape3D and item.get_child(1) is Node3D and not item.get_child(1) is CollisionShape3D
