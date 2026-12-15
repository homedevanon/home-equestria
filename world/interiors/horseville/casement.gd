extends StaticBody3D
## A fixed brass catch on each face operates one or two outward-opening leaves.
## Kept separate from house_doors, which are travel portals and can be knocked on.
const SWING_TIME := .46
const REACH := .23
const SOLIDS := 1 | 2 | 2048 | (1 << 17) | (1 << 18)
var holder: Node
var amount := 0.
var opening := false
var motion: Tween

func _ready() -> void:
	add_to_group(&"cottage_casements")
	$PullHandles.set_meta(&"batched_hidden",true)

func grip_point(from: Vector3) -> Vector3:
	var inside: Vector3 = $InsidePullCollision.global_position
	var outside: Vector3 = $OutsidePullCollision.global_position
	return inside if from.distance_squared_to(inside) < from.distance_squared_to(outside) else outside

func can_grip(point: Vector3) -> bool:
	if is_instance_valid(holder) or not point.is_finite(): return false
	var contact := grip_point(point)
	if point.distance_squared_to(contact) > REACH*REACH: return false
	if contact.is_equal_approx(point): return true
	var query := PhysicsRayQueryParameters3D.create(point,contact,1,[get_rid()])
	query.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func begin_grip(hand: Node, point: Vector3) -> bool:
	if not is_instance_valid(hand) or not can_grip(point): return false
	holder = hand
	toggle_door()
	return true

func begin_offered_grip(hand: Node, point: Vector3) -> bool:
	return begin_grip(hand,point)

# One squeeze turns the catch. Holding it during the swing must not toggle it again.
func drag(_point: Vector3) -> void:
	pass

func end_grip() -> void:
	holder = null

func window_hint() -> String:
	return "Close window" if opening else "Open window"

func toggle_door() -> void:
	if motion != null: motion.kill()
	opening = not opening
	var goal := 1. if opening else 0.
	if opening and amount == 0.: _separate(true)
	if is_equal_approx(goal,amount):
		if not opening: _separate(false)
		return
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = SOLIDS
	var ignore: Array[RID] = [get_rid()]
	for body: Node in get_children():
		if body is AnimatableBody3D: ignore.append(body.get_rid())
	query.exclude = ignore
	motion = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	motion.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_method(_swing.bind(query),amount,goal,SWING_TIME*absf(amount-goal))
	if not opening: motion.tween_callback(_separate.bind(false))

func _swing(value: float, query: PhysicsShapeQueryParameters3D) -> void:
	# Test both halves before moving either. A pony, hand-held prop or wall
	# in the arc stops the latch. Turning it again reverses from that point.
	var space := get_world_3d().direct_space_state
	for leaf: Node in get_children():
		if not leaf is AnimatableBody3D: continue
		query.shape = leaf.get_node("Solid").shape
		query.transform = global_transform * Transform3D(Basis(leaf.axis,leaf.angle*value),leaf.position)
		if not space.intersect_shape(query,1).is_empty():
			motion.kill()
			if amount == 0.:
				opening = false
				_separate(false)
			return
	amount = value
	for leaf: Node in get_children():
		if leaf is AnimatableBody3D: leaf.basis = Basis(leaf.axis,leaf.angle*amount)

func _separate(moving: bool) -> void:
	var bank := get_parent()
	var frames: MeshInstance3D = bank.get_node("MergedFrames")
	for leaf: Node in get_children():
		if leaf is AnimatableBody3D: leaf.display(moving,frames.get_meta(&"moving_leaf_finish",frames.material_override))
	# Several latches can change in one tick. Rebuild at most once for the house.
	if bank.has_meta(&"changing"): return
	bank.set_meta(&"changing",true)
	_rebatch.call_deferred()

func _rebatch() -> void:
	var bank := get_parent()
	bank.remove_meta(&"changing")
	var all_closed := true
	for latch: Node in bank.get_children():
		if latch is StaticBody3D and latch.get_node("A").visible:
			all_closed = false
			break
	for key: String in ["MergedFrames","MergedGlass"]:
		var batch: MeshInstance3D = bank.get_node(key)
		batch.mesh = batch.get_meta(&"shut") if all_closed else combine(bank,key=="MergedFrames")

# Baked once for a shut house. All the source meshes use the same Blender
# coordinate system, material and UV channels, including the fixed catches.
static func combine(bank: Node3D, frames: bool) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var source: ArrayMesh
	for latch: Node in bank.get_children():
		if not latch is StaticBody3D: continue
		if frames:
			source = latch.get_node("PullHandles").mesh
			tool.append_from(source,0,Transform3D.IDENTITY)
		for leaf: Node in latch.get_children():
			if not leaf is AnimatableBody3D or leaf.visible: continue
			source = leaf.timber if frames else leaf.glass
			tool.append_from(source,0,Transform3D.IDENTITY)
	if source == null: return null
	tool.set_material(source.surface_get_material(0))
	return tool.commit()
