extends Node3D
## Pinkie's pedal copter as a briefcase item ("food:pinkie-copter"), on the item's world body (the
## RigidBody3D the briefcase makes: briefcase_drops.gd _make_item). In the briefcase and in hand it is
## the pocket copter
## (items/pinkie_copter.scn). Set down, once it has rested a moment where there is room, it grows
## into the full copter (copter.gd) where it lies: upright on the ground, side-on to the player so he
## sees all of it (put back from the save, it keeps the heading it was saved with). The game keeps
## its spot as a dropped item: this saves it when it grows and when it lands, and in flight the
## ground under it. The game's own keys put it away (E on it away from its seat; near the seat E
## rides: copter.gd) or pick it up (a click: the pocket copter in his hand). While it is ridden it
## cannot be picked up.

const COPTER := preload("res://mods/pinkie_copter/copter.gd")
const STORE := preload("res://world/inventory/inventory_store.gd")
## Rested this long (s) before it grows; somewhere too tight it tries again as often.
const SETTLE := 0.4
## The item's pick shapes stand this far (m) proud of the copter's solid ones, so the briefcase's
## look ray meets the item (what a click takes) before the copter.
const PROUD := 0.03
## Ground it grows on: no rougher than this (m) under its ski.
const ROUGH := 0.35
## What it must not grow into: the world, ponies, the player, solid clouds.
const ROOM_MASK := 1 | 2 | 2048 | (1 << 18)
## In flight the spot kept is the ground under it: one off by more than this is put right (_follow).
const SAVED_OFF := 0.5

var item: RigidBody3D
var mod: Node
## The grown copter (copter.gd), or null while it is the pocket copter.
var copter: Node3D
## Set down and at rest, but somewhere too tight (or too rough) to grow.
var cramped := false
var _rest := 0.0
## The item's own box (the pocket copter's), off while it is grown.
var _small: CollisionShape3D
var _shapes: Array[CollisionShape3D] = []
var _shapes_size := 0.0
## How far the item's centre sits over the ground (the pocket copter's half height).
var _half := 0.12
var _layer := 1 << 17


func _ready() -> void:
	process_physics_priority = -79   # just after the copter (-80): the item goes where it went
	for child in item.get_children():
		if child is CollisionShape3D:
			_small = child
			break
	var bounds: Variant = item.get_meta("food_bounds", null)
	if bounds is AABB: _half = -(bounds as AABB).position.y
	_layer = item.collision_layer
	add_to_group("interaction_hint_sources")


func _physics_process(delta: float) -> void:
	if not is_instance_valid(item): return
	if copter == null:
		if not _placed():
			_rest = 0.0
			cramped = false
			return
		_rest += delta
		if _rest >= SETTLE:
			_rest = 0.0
			_grow()
		return
	if not _loan().has("world_transform"):
		_shrink()   # picked up: the pocket copter in his hand
		return
	_follow()


func _loan() -> Dictionary:
	var store: Object = mod.call("inventory_store") if is_instance_valid(mod) else null
	if store == null: return {}
	return store.get("loans").get(str(item.get_meta("token", "")), {})


## Out of the briefcase, lying in the world, at rest (not furnishing a home).
func _placed() -> bool:
	var loan := _loan()
	return loan.has("world_transform") and not loan.has("furnishing_home") and item.linear_velocity.length() < 0.05


func _grow() -> void:
	var started := Time.get_ticks_usec()
	var size := COPTER.form_size(get_tree())
	# Put back from the save (or streamed in) the item comes frozen, standing as it was saved; just
	# set down or thrown it is a falling body.
	var where: Variant = _stand(size, item.freeze)
	cramped = not where is Transform3D
	if cramped: return
	item.freeze = true
	item.linear_velocity = Vector3.ZERO
	item.angular_velocity = Vector3.ZERO
	copter = COPTER.new()
	copter.name = "Copter"
	copter.set("game", mod.get("game"))
	copter.set("item", item)
	copter.top_level = true
	copter.transform = where as Transform3D
	add_child(copter)
	copter.moved.connect(_save)
	var small: Node3D = item.get_meta("food_visual", null)
	if small != null: small.visible = false
	item.global_transform = _pose()
	item.reset_physics_interpolation()
	_fit_shapes()
	_save()
	print("[pinkie copter] grown at %s (%.1f ms)" % [copter.global_position.snapped(Vector3.ONE * 0.01), (Time.get_ticks_usec() - started) / 1000.0])


## Where the grown copter stands, or null: upright on the ground under the item, no rougher there
## than ROUGH, with room for all of it. Its nose to the player's right, so he sees it side-on with
## its seat towards him; put back from the save (`restored`) it keeps the item's heading.
func _stand(size: float, restored: bool) -> Variant:
	var at := item.global_position
	var nose := -item.global_basis.z
	var camera := get_viewport().get_camera_3d()
	if not restored and camera != null:
		var toward := at - camera.global_position
		toward.y = 0.0
		if toward.length() < 0.2: toward = -camera.global_basis.z
		nose = toward.cross(Vector3.UP)
	nose.y = 0.0
	if nose.length() < 0.01: nose = Vector3.FORWARD
	var facing := Basis.looking_at(nose.normalized(), Vector3.UP)
	var space := get_world_3d().direct_space_state
	var low := INF
	var high := -INF
	for along: float in [-1.1, -0.2, 0.7]:   # under the ski: its nose, middle and back (model metres)
		var point := at + facing * Vector3(0.0, 0.0, along * size)
		var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.3, point + Vector3.DOWN * 3.0, 1 | (1 << 18))
		var hit := space.intersect_ray(query)
		if hit.is_empty(): return null
		low = minf(low, (hit.position as Vector3).y)
		high = maxf(high, (hit.position as Vector3).y)
	if high - low > ROUGH: return null
	var where := Transform3D(facing, Vector3(at.x, high, at.z))
	return where if _room(where, size) else null


## Nothing in the way of its shapes at `size`, lifted a little off the ground: walls, trees, props,
## ponies, the player.
func _room(where: Transform3D, size: float) -> bool:
	return room(get_world_3d().direct_space_state, where, size)


## The same for any spot, against `mask`, past the bodies in `skip` (copter_home.gd looks for its spot
## outside Sugarcube Corner with it: the world only, past the copter standing there).
static func room(space: PhysicsDirectSpaceState3D, where: Transform3D, size: float, mask := ROOM_MASK, skip: Array[RID] = []) -> bool:
	var parts: Array = COPTER.BOXES.duplicate()
	var disc := float(COPTER.ROTOR[1]) * 2.0
	parts.append([COPTER.ROTOR[0], Vector3(disc, float(COPTER.ROTOR[2]), disc)])
	for part: Array in parts:
		var box := BoxShape3D.new()
		box.size = (part[1] as Vector3) * size
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = box
		query.collision_mask = mask
		query.exclude = skip
		query.transform = Transform3D(where.basis, where * ((part[0] as Vector3) * size + Vector3.UP * 0.06))
		if not space.intersect_shape(query, 1).is_empty(): return false
	return true


## The item's place on the grown copter: upright, its centre over the copter's base.
func _pose() -> Transform3D:
	return Transform3D(copter.global_basis, copter.global_position + Vector3.UP * _half)


## Every tick after the copter has moved: the item goes along (the briefcase reads it, and saves it
## while it stands on something); nobody picks it up while it is ridden; its pick shapes keep the
## copter's size; and in flight its saved spot stays the ground under it. The game's own checkpoint
## (briefcase_drops.gd checkpoint_drops, every second) finds the copter's ski under the item and writes
## its pose in the air over that spot, which a load would then not make again (no ground within 4 m):
## whenever the spot kept is not the ground under it, it is put back.
func _follow() -> void:
	var pose := _pose()
	if not item.global_transform.is_equal_approx(pose): item.global_transform = pose
	var layer := 0 if copter.get("rider") != null else _layer
	if item.collision_layer != layer: item.collision_layer = layer
	if float(copter.get("size")) != _shapes_size: _fit_shapes()
	if bool(copter.get("landed")): return
	var loan := _loan()
	var ground := float(copter.get("_ground"))
	if loan.has("world_transform") and is_finite(ground) and absf(STORE.decode_pose(loan.world_transform).origin.y - (ground + _half)) > SAVED_OFF: _save()


## Its spot, as the game keeps a dropped item's: where it stands, or in flight the ground under it
## (what a load or a stream-in puts back).
func _save() -> void:
	var store: Object = mod.call("inventory_store") if is_instance_valid(mod) else null
	var token := str(item.get_meta("token", ""))
	if copter == null or store == null or not store.get("loans").has(token): return
	var pose := _pose()
	if not bool(copter.get("landed")):
		var ground := float(copter.get("_ground"))
		if not is_finite(ground): return
		pose.origin.y = ground + _half
	store.call("update_drops", {token: pose})


## The item's pick shapes: the copter's solid ones, a little proud, on the item (its own box off), so
## a click anywhere on the copter takes it.
func _fit_shapes() -> void:
	for shape in _shapes:
		if is_instance_valid(shape): shape.queue_free()
	_shapes.clear()
	var size := float(copter.get("size"))
	_shapes_size = size
	var lift := Vector3.DOWN * _half   # copter space to item space
	for part: Array in COPTER.BOXES:
		var box := BoxShape3D.new()
		box.size = (part[1] as Vector3) * size + Vector3.ONE * PROUD * 2.0
		_add_shape(box, (part[0] as Vector3) * size + lift)
	var disc := CylinderShape3D.new()
	disc.radius = float(COPTER.ROTOR[1]) * size + PROUD
	disc.height = float(COPTER.ROTOR[2]) * size + PROUD * 2.0
	_add_shape(disc, (COPTER.ROTOR[0] as Vector3) * size + lift)
	if is_instance_valid(_small): _small.disabled = true


func _add_shape(shape: Shape3D, at: Vector3) -> void:
	var node := CollisionShape3D.new()
	node.name = "CopterPick"
	node.shape = shape
	node.position = at
	item.add_child(node)
	_shapes.append(node)


## The pocket copter again (picked up, or the mod switched off): the rider put off, the copter gone,
## the item's own look and box back.
func _shrink() -> void:
	if is_instance_valid(copter):
		copter.call("dismount_now")
		remove_child(copter)
		copter.queue_free()
	copter = null
	for shape in _shapes:
		if is_instance_valid(shape): shape.queue_free()
	_shapes.clear()
	_shapes_size = 0.0
	if is_instance_valid(_small): _small.disabled = false
	if is_instance_valid(item):
		item.collision_layer = _layer
		var small: Node3D = item.get_meta("food_visual", null)
		if small != null: small.visible = true


## The mod is switched off: the pocket copter where the copter stood, or under it if it was flying.
func release() -> void:
	if is_instance_valid(copter) and is_instance_valid(item):
		var pose := _pose()
		var ground := float(copter.get("_ground"))
		if not bool(copter.get("landed")) and is_finite(ground):
			pose.origin.y = ground + _half
			_shrink()
			item.global_transform = pose
			item.reset_physics_interpolation()
			var store: Object = mod.call("inventory_store") if is_instance_valid(mod) else null
			if store != null: store.call("update_drops", {str(item.get_meta("token", "")): pose})
		else:
			_shrink()
	queue_free()


## Set down somewhere too tight to grow: says so where the game would offer to pick it up.
func interaction_hint() -> Dictionary:
	if copter != null or not cramped or not is_instance_valid(mod): return {}
	var game: Node = mod.get("game")
	if not is_instance_valid(game) or game.get("xr_active") == true: return {}
	var ui: Node = game.get("inventory")
	if ui == null or not ui.has_method("desktop_look_target") or (ui.call("desktop_look_target") as Dictionary).get("target") != item: return {}
	return {"target": item, "text": "No room to grow here   Click · Pick up   E · Store", "point": item.global_position, "visible_pick": true}
