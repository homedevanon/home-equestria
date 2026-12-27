extends RefCounted
## The show's Carousel Boutique (v0.5.1). Mesh1 is the whole outside in the building's own frame.
## The leaf (own hinge origin) and a plain solid for walking come from the same Blender source,
## art-source/show-look-v051/boutique. The room inside keeps its measured frame.
const LAYOUT := preload("res://world/buildings/boutique/layout.gd")
const DOOR := preload("res://world/buildings/hinged_door.gd")
const LEAF := preload("res://world/props/rnl/rnl_rarityboutique/mesh_0_leaf_door.res")
const SOLID := preload("res://world/props/rnl/rnl_rarityboutique/mesh_0_gate_solid.res")
static func prepare(existing: Node3D) -> Dictionary:
	# The prefab's filled boxes would fill the usable room.
	for old: Node in existing.find_children("*","CollisionObject3D",true,false):
		old.collision_layer=0;old.collision_mask=0
	var frame := Node3D.new();frame.name="BoutiqueRoomFrame"
	var world_frame := Transform3D(existing.global_basis.orthonormalized()*Basis(Vector3.UP,PI),existing.to_global(LAYOUT.ORIGIN))
	frame.transform = existing.global_transform.affine_inverse()*world_frame;existing.add_child(frame)
	# Walls, posts, porch and roofs, open at the doorway. Curls, lace and tassels never catch anypony.
	var body := StaticBody3D.new();body.name="HollowExterior";existing.add_child(body)
	var col := CollisionShape3D.new();var shape := SOLID.create_trimesh_shape();shape.backface_collision=true;col.shape=shape;body.add_child(col)
	var door: AnimatableBody3D = DOOR.new();door.name="BoutiqueDoor"
	door.position=frame.to_local(existing.to_global(Vector3(.698,.053,-4.96)))
	door.swing_direction=1.0
	frame.add_child(door)
	var art:=MeshInstance3D.new();art.name="OriginalDoorArtwork";art.mesh=LEAF;door.add_child(art)
	var collision:=CollisionShape3D.new();collision.name="LeafCollision";var leaf_shape:=BoxShape3D.new();leaf_shape.size=Vector3(1.75,3.62,.18)
	collision.shape=leaf_shape;collision.position=Vector3(.875,1.81,0);door.add_child(collision)
	door.handle=Vector3(1.48,1.05,0);door.navigation_box=AABB(Vector3(-.15,-.1,-1.9),Vector3(2.05,3.9,3.8))
	var layout := LAYOUT.room()
	layout.window_glass = preload("res://world/buildings/boutique/window_reveals.gd").ovals()
	return {"frame":frame,"door":door,"layout":layout}
