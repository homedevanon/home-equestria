extends RefCounted

## Rooms publish themselves to the scene tree. Their owners implement the local
## bounds test. Looking up a room never needs to load a house or its furnisher.
const HOME := "res://world/buildings/house_interior.gd"
const LOADER := preload("res://world/modding/mod_loader.gd")


static func at(tree: SceneTree, point: Vector3) -> Node3D:
	# Replacements and extensions can provide rooms outside the normal group.
	var replacement := LOADER.replacement_script(HOME)
	if replacement != null: return replacement.at(tree, point)
	return registered_at(tree, point)


## Also serves HouseInterior.at(), including callers in authored buildings.
static func registered_at(tree: SceneTree, point: Vector3) -> Node3D:
	for home: Node3D in tree.get_nodes_in_group(&"house_interiors"):
		if (home.global_position - point).length_squared() > home._reach_squared(): continue
		if home.contains(point): return home
	return null
