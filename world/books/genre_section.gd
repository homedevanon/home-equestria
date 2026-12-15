extends RefCounted
## The optional sorting favour reserves the middle of the third shelf for
## its fifty symbol-coded objects. On an ordinary day those positions hold
## the reader's actual catalogue, even with the bundled mod enabled.
## The mod owns the signs, the quest, and its saved prizes throughout.
const RESERVED_Y := 1.11
const HALF := .34

static func watch(bay: Node3D) -> void:
	bay.child_entered_tree.connect(_added.bind(bay))

static func _added(node: Node, bay: Node3D) -> void:
	if not str(node.name).begins_with("TwilightSection_") or not node is Node3D: return
	var reserved: Array[Node3D] = []
	for slot: Node in bay.get_children():
		if slot.has_meta("stock_batch"):
			slot.set_meta(&"twilight_cleared",true)
		elif slot is Node3D and slot.has_meta("shelf_floor"):
			if absf(float(slot.get_meta("shelf_floor"))-RESERVED_Y)>.02 or absf(slot.position.x)>HALF: continue
			# Use the pack's "handled" marker to avoid a second clearing pass.
			slot.set_meta(&"twilight_cleared",true)
			reserved.append(slot)
	bay.set_meta("genre_display", reserved)
	var id := node.get_instance_id()
	node.tree_exiting.connect(_restore.bind(bay),CONNECT_ONE_SHOT)
	_connect.call_deferred(id)

static func _connect(id: int) -> void:
	var section := instance_from_id(id) as Node3D
	if section == null or not section.is_inside_tree(): return
	var holder := section.get_node_or_null("Books") as Node3D
	if holder == null: return
	# The mod replaces the display children at the start of a favour and
	# for each sorted book. React to those changes, never scan on idle.
	holder.child_order_changed.connect(_queue.bind(id))
	_sync(id)

static func _queue(id: int) -> void:
	var section := instance_from_id(id) as Node3D
	if section == null or section.has_meta("genre_pending"): return
	section.set_meta("genre_pending",true)
	_sync.call_deferred(id)

static func _sync(id: int) -> void:
	var section := instance_from_id(id) as Node3D
	if section == null or not section.is_inside_tree(): return
	if section.has_meta("genre_pending"): section.remove_meta("genre_pending")
	var bay := section.get_parent() as Node3D
	if not bay.has_meta("genre_display"): return
	var holder := section.get_node_or_null("Books") as Node3D
	if holder == null: return
	var floor_books := bay.get_parent().get_node_or_null("TwilightFloorBooks") as Node3D
	if floor_books != null:
		var wake := _queue.bind(id)
		if not floor_books.visibility_changed.is_connected(wake):
			floor_books.visibility_changed.connect(wake)
	var mods := section.get_node_or_null("/root/Mods")
	var sorting := false
	if mods != null and mods.has_node("twilight_library"):
		sorting = bool(mods.state("twilight_library").get("active",false))
	holder.visible = sorting
	_reserve(bay,sorting)

static func _reserve(bay: Node3D, sorting: bool) -> void:
	for slot: Node3D in bay.get_meta("genre_display",[]):
		if not is_instance_valid(slot): continue
		if sorting and not slot.has_meta("before_sorting"):
			slot.set_meta("before_sorting",slot.visible)
			slot.remove_from_group("shelf_slots")
			if slot.is_in_group("shelf_books"): slot.remove_from_group("shelf_books")
			slot.hide()
			slot.collision_layer = 0
		elif not sorting and slot.has_meta("before_sorting"):
			slot.add_to_group("shelf_slots")
			if slot.get_meta("before_sorting"):
				slot.add_to_group("shelf_books")
				slot.collision_layer = 1 << 17
				slot.show()
			slot.remove_meta("before_sorting")

static func _restore(bay: Node3D) -> void:
	if not is_instance_valid(bay) or not bay.has_meta("genre_display"): return
	_reserve(bay,false)
	bay.remove_meta("genre_display")
