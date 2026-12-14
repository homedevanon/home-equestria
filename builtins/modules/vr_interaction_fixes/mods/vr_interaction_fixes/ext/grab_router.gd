extends "res://world/inventory/grab_router.gd"

func available() -> bool:
	if is_instance_valid(inventory) and inventory._desktop: return false
	if super(): return true
	if not is_instance_valid(inventory) or not is_instance_valid(inventory.player_body): return false
	return inventory.case.visible and inventory.case.opened and not inventory._desktop \
		and not get_tree().paused and not inventory.player_body.controls_locked \
		and not inventory.customizer.opened and not inventory._map_open() \
		and (inventory.inspector == null or not inventory.inspector.active)

func select(side: String, sample: Dictionary) -> Dictionary:
	if not is_instance_valid(inventory) or not inventory.case.visible: return super(side, sample)
	if not available() or inventory.hand_busy(side) or not sample.get("active", false): return {}
	var pose: Transform3D = sample.pose
	var aim: Transform3D = sample.get("aim", pose)
	pose.origin = palm(sample)
	if not pose.is_finite() or not aim.is_finite() or _at_case(sample): return {}
	var item := TARGETS.pick(inventory, pose, aim)
	if item.is_empty() or _behind_panel(item, aim): return {}
	item.provider = inventory
	item.grab_pose = pose
	return item

func commit(side: String, sample: Dictionary) -> bool:
	if is_instance_valid(inventory) and inventory.case.visible:
		# Recheck at the squeeze. A cached shelf offer must yield if the hand
		# moved to a slot, and sliding off that slot still holding grip can't buy.
		if down[side] or inventory.hand_busy(side) or _at_case(sample): return false
		var item := offer(side)
		if item.get("provider") != inventory or _behind_panel(item, sample.get("aim", sample.pose)): return false
	return super(side, sample)

func _at_case(sample: Dictionary) -> bool:
	var case_node: Node3D = inventory.case
	var pose: Transform3D = sample.pose
	if pose.origin.distance_to(case_node.handle_world()) < 0.11: return true
	var point: Vector3 = case_node.panel_point(sample.get("tip", pose.origin))
	return case_node.amount > 0.95 and point.z >= -0.025 and point.z < 0.12 \
		and Rect2(Vector2.ZERO, case_node.ui.SIZE).has_point(Vector2(point.x, point.y))

func _behind_panel(item: Dictionary, aim: Transform3D) -> bool:
	if not item.get("pointed", false): return false
	var hit: Vector3 = inventory.case.ray_point(aim.origin, -aim.basis.z)
	if not hit.is_finite(): return false
	var panel_hit: Vector3 = inventory.case.world_point(Vector2(hit.x, hit.y))
	return aim.origin.distance_squared_to(panel_hit) <= aim.origin.distance_squared_to(item.target.global_position)
