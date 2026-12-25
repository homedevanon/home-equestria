extends RefCounted
## Project on the spines in the bookcase's own frame. A slot is 36 mm wide, a row
## is a much easier target. Resolve the row before looking for a free position.
## Never transfer to a different case behind it, or through a wall.

const REACH := 2.5
const HAND_REACH := .48
const NEAR := preload("res://world/inventory/near_things.gd")

static func record(anchor: Node3D, slot: Node3D, floor_y: float, clear: float) -> void:
	if not anchor.has_meta("book_rows"): anchor.set_meta("book_rows", {})
	var rows: Dictionary = anchor.get_meta("book_rows")
	if not rows.has(floor_y):
		rows[floor_y] = {"bottom":floor_y, "top":floor_y + clear, "slots":[]}
	rows[floor_y].slots.append(slot)

static func _near(shelf: Node3D, point: Vector3, reach: float) -> bool:
	if not shelf.is_visible_in_tree() or not shelf.has_meta("book_rows"): return false
	var scale := shelf.global_basis.get_scale().abs()
	var limit := reach + float(shelf.get_meta("shelf_radius", 2.0)) * maxf(scale.x, maxf(scale.y, scale.z))
	return shelf.global_position.distance_squared_to(point) <= limit * limit

static func _face(slot: Node3D) -> Vector3:
	var size: Vector3 = slot.get_meta("shelf_size")
	return slot.global_transform * (Vector3.UP * size.y * .5 if slot.has_meta("book_stack") else Vector3.LEFT * size.x * .5)

## The case may use one solid collision box across the opening. Only the last
## few centimetres in this case may be inside the cabinet. Keep other walls solid.
static func _visible(slot: Node3D, origin: Vector3, front: Vector3) -> bool:
	if origin.distance_squared_to(front) < .000001: return true
	var space := slot.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(origin, front, 1)
	var hit := space.intersect_ray(ray)
	if hit.is_empty(): return true
	var shelf := slot.get_parent() as Node3D
	if front.distance_to(hit.position) > .115 or shelf.has_meta("book_stack"): return false
	# Only a case's solid box can enclose the projected spine. Adjacent
	# wall panels, the moulding around a recess and other furniture cannot.
	var collider := hit.collider as StaticBody3D
	if collider == null or (not shelf.is_ancestor_of(collider) and collider.get_parent() != shelf.get_parent()): return false
	var shape_owner := collider.shape_find_owner(hit.shape)
	var shape := collider.shape_owner_get_owner(shape_owner) as CollisionShape3D
	if shape == null or not shape.shape is BoxShape3D: return false
	var half := (shape.shape as BoxShape3D).size * .5
	var p := shape.to_local(front).abs()
	if p.x > half.x or p.z > half.z or p.y > half.y or half[half.min_axis_index()] < .085: return false
	# A second, distinct obstruction must still block the action.
	ray.exclude = [hit.rid]
	return space.intersect_ray(ray).is_empty()

## With no space, 'full' still identifies the selected case for a useful hint.
static func aim(tree: SceneTree, origin: Vector3, direction: Vector3, placing: bool, reach := REACH) -> Dictionary:
	if not origin.is_finite() or not direction.is_finite() or direction.length_squared() < .5: return {}
	var result := {}
	var nearest := reach
	for shelf: Node3D in NEAR.of(tree, &"book_shelves", origin):
		if not _near(shelf, origin, nearest): continue
		var inverse := shelf.global_transform.affine_inverse()
		var local := inverse * origin
		var ray := inverse.basis * direction.normalized()
		if shelf.has_meta("book_stack"):
			var top: Dictionary = _aim_stack(shelf, origin, local, ray, placing, nearest)
			if not top.is_empty():
				nearest = top.depth
				result = top
			continue
		if ray.z > -.001: continue
		var rows: Dictionary = shelf.get_meta("book_rows")
		var first: Node3D = rows.values()[0].slots[0]
		var z := first.position.z + .5 * float(first.get_meta("shelf_size").x)
		var depth := (z - local.z) / ray.z
		if depth < .001 or depth > nearest: continue
		var hit := local + ray * depth
		var bounds: Vector2 = shelf.get_meta("book_width")
		if hit.x < bounds.x - .035 or hit.x > bounds.y + .035: continue
		var row := {}
		var y_gap := .085 if placing else .03
		for band: Dictionary in rows.values():
			var gap := absf(hit.y - clampf(hit.y, band.bottom, band.top))
			if gap < y_gap:
				row = band
				y_gap = gap
		if row.is_empty(): continue
		var choice: Node3D
		var score := INF
		for band: Dictionary in rows.values():
			var on_row: bool = row.bottom == band.bottom
			if not on_row and not placing: continue
			for slot: Node3D in band.slots:
				if slot.visible == placing or not slot.is_in_group("shelf_slots"): continue
				var dx := absf(hit.x - slot.position.x)
				if not placing:
					if dx > .035 or absf(hit.y - slot.position.y) > slot.get_meta("shelf_size").z * .5 + .025: continue
				# First choice is always the intended gap on this row. When full,
				# use the next closest row and show the destination before committing.
				var cost := dx if on_row else 20.0 + absf(hit.y - slot.position.y) * 3.0 + dx
				if cost < score:
					score = cost
					choice = slot
		if choice == null and not placing: continue
		if not _visible(first, origin, shelf.global_transform * hit): continue
		if choice != null and not _visible(choice, origin, _face(choice)): continue
		nearest = depth
		result = {"slot":choice, "full":choice == null, "case":shelf, "depth":depth}
	return result

static func stack_slot(shelf: Node3D, placing: bool) -> Node3D:
	var choice: Node3D
	for slot: Node3D in shelf.get_meta("book_rows")[0.0].slots:
		if slot.visible == placing: continue
		choice = slot
		if placing: break
	return choice

static func _aim_stack(shelf: Node3D, origin: Vector3, local: Vector3, ray: Vector3, placing: bool, reach: float) -> Dictionary:
	if ray.y > -.001: return {}
	var choice := stack_slot(shelf,placing)
	if choice == null and not placing: return {}
	var face := choice if choice != null else shelf.get_meta("book_rows")[0.0].slots[-1] as Node3D
	var size: Vector3 = face.get_meta("shelf_size")
	if face.has_meta("display_open"): size.x *= 2.
	var contact := face.position.y + size.y * (-.5 if placing and choice != null else .5)
	var depth := (contact - local.y) / ray.y
	if depth <= 0.0 or depth > reach: return {}
	var hit: Vector3 = face.transform.affine_inverse() * (local + ray * depth)
	if absf(hit.x) > size.x * .5 + .045 or absf(hit.z) > size.z * .5 + .045: return {}
	if not _visible(face, origin, _face(face)): return {}
	return {"slot":choice, "full":choice == null, "case":shelf, "depth":depth}

## A physical return needs no pointing and works with the volume held at any angle.
## Distance to the visible face is measured in world metres for scaled bookcases.
static func near(tree: SceneTree, point: Vector3, placing: bool, reach := HAND_REACH) -> Dictionary:
	if not point.is_finite(): return {}
	var result := {}
	var limit := reach * reach
	for shelf: Node3D in tree.get_nodes_in_group("book_shelves"):
		if not _near(shelf, point, reach): continue
		var local := shelf.to_local(point)
		var stack := shelf.has_meta("book_stack")
		for row: Dictionary in shelf.get_meta("book_rows").values():
			if not stack and absf(local.y - clampf(local.y, row.bottom, row.top)) > reach / shelf.global_basis.y.length(): continue
			var candidates: Array = [stack_slot(shelf,placing)] if stack else row.slots
			for slot: Node3D in candidates:
				if slot == null or slot.visible == placing or not slot.is_in_group("shelf_slots"): continue
				var size: Vector3 = slot.get_meta("shelf_size")
				if slot.has_meta("display_open"): size.x *= 2.
				var front := _face(slot)
				var normal := slot.global_basis.y.normalized() if stack else -slot.global_basis.x.normalized()
				if (point - front).dot(normal) < -(.035 if stack else .17): continue
				var other := front
				if not placing:
					var offset := slot.to_local(point).clamp(-size * .5, size * .5)
					other = slot.global_transform * offset
				var d := point.distance_squared_to(other)
				if d < limit and _visible(slot, point, front):
					limit = d
					result = {"slot":slot, "distance":sqrt(limit)}
	return result
