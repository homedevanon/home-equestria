extends Node
## Apple Crates. Open crates of apples stand at Sweet Apple Acres and the Ponyville market, beside
## the game's own banana crates' kind (world/props/ponyville/banana_boxes.json). Each is the game's
## open crate (world/props/food/banana_boxes/crate_small_01.scn) with its bananas taken out and a heap
## of the game's apple (world/inventory/assets/apple.tscn) in their place. Anon takes an apple the
## way he takes a banana: look at the crate and click / press E with an empty hand, or reach into it
## in VR and squeeze the grip. The crates never run out, like the banana crates.
## Nothing is placed until the game has finished loading (no reaching into the town while it is
## built: the pantyhose mod crashed the exported game that way, 2026-11-16).

const CRATE := "res://world/props/food/banana_boxes/crate_small_01.scn"
const APPLE_MODEL := "res://world/inventory/assets/apple.tscn"
const APPLE := "apple"
## Where the crates stand (x, z; on the ground there) and which way they face (degrees).
const SPOTS := [
	{"name": "FarmyardWell", "at": Vector2(74.6, -386.2), "yaw": 20.0},      # Sweet Apple Acres, by the barrels at the well
	{"name": "HarvestBuckets", "at": Vector2(52.3, -397.6), "yaw": -15.0},   # Sweet Apple Acres, by the apple buckets
	{"name": "Market", "at": Vector2(196.2, -215.8), "yaw": 10.0},          # the market, beside the apple wagon's bucket, clear of the tent
]
## The crate's open top, in its own frame (the banana crate's own banana_opening).
const OPENING := AABB(Vector3(-0.413, 0.88, -0.395), Vector3(0.826, 0.34, 0.791))
## The heap: apples this far apart, two layers, the top one smaller toward the rim.
const APPLE_STEP := 0.088
const HEAP_FLOOR := 0.905
const SHOW_DISTANCE := 90.0

const REACH := 2.6              # desktop, camera to the crate's top
const VR_MARGIN := 0.06         # VR, how far around the opening a hand counts as in it

const HAND_OVER := preload("res://world/mechanics/hand_over.gd")

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _root: Node3D
var _crates: Array[Node3D] = []
var _retry := 0.0


func _ready() -> void:
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	set_physics_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	if is_instance_valid(_root): _root.queue_free()
	_root = null
	_crates.clear()


## Once a second until the crates stand: after loading, where the terrain answers.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	if is_instance_valid(_root) or _game.get_node_or_null("LoadingCover") != null: return
	_place()


func _ground(at: Vector2) -> Variant:
	var height := WorldTerrain.instance.height_at(Vector3(at.x, 0.0, at.y)) if is_instance_valid(WorldTerrain.instance) else NAN
	return height if is_finite(height) else null


func _place() -> void:
	for spot: Dictionary in SPOTS:
		if _ground(spot.at) == null: return
	var crate_scene := load(CRATE) as PackedScene
	var apple_scene := load(APPLE_MODEL) as PackedScene
	if crate_scene == null or apple_scene == null:
		push_warning("[apple_crates] the game's crate or apple model is missing")
		set_physics_process(false)
		return
	var heap := _heap(apple_scene)
	_root = Node3D.new()
	_root.name = "AppleCrates"
	add_child(_root)
	for spot: Dictionary in SPOTS:
		var crate: Node3D = crate_scene.instantiate()
		crate.name = "AppleCrate_" + str(spot.name)
		# It is no banana crate: out of the game's banana group, its bananas gone.
		if crate.is_in_group("banana_boxes"): crate.remove_from_group("banana_boxes")
		for key: StringName in [&"banana_opening", &"banana_stock_count"]:
			if crate.has_meta(key): crate.remove_meta(key)
		var bananas := crate.get_node_or_null("BananaStock")
		if bananas != null: bananas.free()
		for part: MultiMeshInstance3D in heap:
			var copy := part.duplicate() as MultiMeshInstance3D
			crate.add_child(copy)
		for mesh: GeometryInstance3D in crate.find_children("*", "GeometryInstance3D", true, false):
			mesh.visibility_range_end = SHOW_DISTANCE
			_hide_label(mesh)
		_root.add_child(crate)
		var at: Vector2 = spot.at
		crate.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(spot.yaw))), Vector3(at.x, float(_ground(at)), at.y))
		crate.add_to_group("apple_crates")
		_crates.append(crate)
	for part: MultiMeshInstance3D in heap: part.free()
	print("[apple_crates] %d apple crates placed" % _crates.size())


## The crate's "Celestia hugging a banana" label (its own surface, material rnl_ponyville_crate_logo_01,
## laid over the wood) is not drawn on an apple crate: plain wood instead (user 2026-11-16).
static var _no_label: StandardMaterial3D

static func _hide_label(node: GeometryInstance3D) -> void:
	var view := node as MeshInstance3D
	if view == null or view.mesh == null: return
	for i in view.mesh.get_surface_count():
		var material := view.mesh.surface_get_material(i)
		if material == null or not "logo" in material.resource_name: continue
		if _no_label == null:
			_no_label = StandardMaterial3D.new()
			_no_label.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			_no_label.albedo_color = Color(1, 1, 1, 0)
		view.set_surface_override_material(i, _no_label)


## The apple heap as MultiMeshes (the apple's body, stem and leaf share the poses): a full bottom
## layer over the crate's stock bed and a smaller, offset layer on top, each apple turned and nudged.
func _heap(apple_scene: PackedScene) -> Array:
	var apple: Node3D = apple_scene.instantiate()
	var poses: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("apple_crates:heap")
	var half := Vector2(OPENING.size.x, OPENING.size.z) * 0.5 - Vector2.ONE * 0.05
	for layer in 2:
		var inset := 0.0 if layer == 0 else APPLE_STEP * 0.9
		var offset := 0.0 if layer == 0 else APPLE_STEP * 0.5
		var x := -half.x + inset + offset
		while x <= half.x - inset + 0.001:
			var z := -half.y + inset + offset
			while z <= half.y - inset + 0.001:
				if layer == 1 and rng.randf() < 0.25:
					z += APPLE_STEP
					continue
				var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.5, 0.5))
				var at := Vector3(x + rng.randf_range(-0.01, 0.01), HEAP_FLOOR + 0.04 + layer * 0.06 + rng.randf_range(0.0, 0.012), z + rng.randf_range(-0.01, 0.01))
				poses.append(Transform3D(basis, at))
				z += APPLE_STEP
			x += APPLE_STEP
	var parts: Array = []
	for mesh: MeshInstance3D in apple.find_children("*", "MeshInstance3D", true, false):
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh.mesh
		mm.instance_count = poses.size()
		for i in poses.size(): mm.set_instance_transform(i, poses[i] * mesh.transform)
		var view := MultiMeshInstance3D.new()
		view.name = "Apples" + str(mesh.name)
		view.multimesh = mm
		view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mesh.material_override != null: view.material_override = mesh.material_override
		parts.append(view)
	apple.free()
	return parts


# --- taking an apple --------------------------------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


func _hand_free(side: String) -> bool:
	return is_instance_valid(inventory) and inventory.has_method("hand_busy") and not bool(inventory.call("hand_busy", side))


## An apple into that hand (the game's own hand-over: it lands in the hand, or in the briefcase
## when the hand cannot take it). True when Anon got one.
func _take(side: String) -> bool:
	if not _hand_free(side): return false
	var where := HAND_OVER.give_to_anon(inventory, APPLE, side)
	if where.is_empty(): return false
	if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	return true


## The crate whose open top Anon looks at (desktop), or null.
func _looked_crate() -> Node3D:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null: return null
	var from := camera.global_position
	var direction := -camera.global_basis.z
	var best: Node3D = null
	var nearest := REACH
	for crate: Node3D in _crates:
		if not is_instance_valid(crate): continue
		var local_from := crate.to_local(from)
		var local_dir := crate.global_basis.inverse() * direction
		var hit: Variant = OPENING.intersects_ray(local_from, local_dir)
		if hit == null: continue
		var distance := from.distance_to(crate.to_global(hit as Vector3))
		if distance < nearest:
			nearest = distance
			best = crate
	return best


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")) or not _available() or not _hand_free("desktop"): return {}
	var crate := _looked_crate()
	if crate == null: return {}
	return {"target": crate, "point": crate.to_global(OPENING.get_center()), "text": "Click / E · Take apple", "outline": null}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here: an apple from the crate looked at. True when Anon got one.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press() -> bool:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")) or not _available(): return false
	if _looked_crate() == null: return false
	return _take("desktop")


# --- VR: reach into a crate and squeeze the grip ------------------------------------------------------

func _crate_around(point: Vector3) -> Node3D:
	for crate: Node3D in _crates:
		if is_instance_valid(crate) and OPENING.grow(VR_MARGIN).has_point(crate.to_local(point)): return crate
	return null


func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _available() or bool(inventory.get("_desktop")) or not _hand_free(side): return {}
	if not bool(sample.get("active", false)): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var crate := _crate_around(from)
	if crate == null: return {}
	var point := crate.to_global(OPENING.get_center())
	return {"target": crate, "point": point, "distance": from.distance_to(point), "text": side.capitalize() + " grip · Take apple"}


func grab_take(side: String, _offer: Dictionary, _sample: Dictionary) -> bool:
	return _take(side)


# --- testing ----------------------------------------------------------------------------------------

## Where the crates stand, for the playtest bridge.
func debug_where() -> Dictionary:
	var out := {}
	for crate: Node3D in _crates:
		if is_instance_valid(crate): out[str(crate.name)] = crate.global_position
	return out


## Aims the desktop camera into crate `index` and presses, as a player would (playtest bridge).
func debug_take(index: int) -> Dictionary:
	if index < 0 or index >= _crates.size(): return {"error": "no crate %d" % index}
	var camera: Camera3D = inventory.get("camera") as Camera3D
	var crate := _crates[index]
	var target := crate.to_global(OPENING.get_center())
	var from := target + Vector3(0.0, 0.8, 0.0) + crate.global_basis.z * 1.0
	camera.global_transform = Transform3D(Basis.looking_at(target - from), from)
	var store: Variant = inventory.get("inventory")
	var before := _count_apples(store)
	var looked := _looked_crate()
	var took := _hand_free("desktop") and looked != null and _take("desktop")
	return {"looked": str(looked.name) if looked != null else "", "took": took, "apples_before": before, "apples_after": _count_apples(store)}


func _count_apples(store: Variant) -> int:
	if store == null: return -1
	var count := 0
	for slot: Variant in store.get("slots"):
		if slot is Dictionary and str((slot as Dictionary).get("id", "")) == APPLE: count += int(slot.get("count", 0))
	for loan: Variant in (store.get("loans") as Dictionary).values():
		if loan is Dictionary and str(loan.get("id", "")) == APPLE and not bool(loan.get("equipped", false)): count += 1
	return count
