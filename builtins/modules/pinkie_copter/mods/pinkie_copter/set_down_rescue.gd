extends Node
## A briefcase item set down in the world that the world no longer holds where it lay, after a game update
## or another mod changed the ground there: buried or with its ground gone (the briefcase makes a set-down
## item again only with ground within 4 m under the spot it kept: briefcase_drops.gd
## _sync_dropped_items, so it never shows, yet it is still his and no new one comes), floating with
## nothing under it, or inside something (a building, a rock). Two lines of defence:
## 1. Set down again on open ground nearby: the same spot on the ground's new height first, then rings
##    round it, each on the terrain's own ground (not a roof or a treetop) where the mod says it fits
##    (`fits`).
## 2. Nothing near fits: the mod's own place for it (`fallback`: the copter's spot at Sugarcube Corner),
##    else the briefcase (with the case full, nothing until it has room).
## It is judged only with the player near the spot and the ground's collision there loaded (the game
## keeps the terrain's collision only about 64 m round the camera: world_terrain.gd DYNAMIC_GAME; a
## headless run has all of it), and never while it is held or in use (`busy`). Anything else the item
## stands for (the pool's copies) is the mod's to deal with first (`before_move`). The same file is in
## mirror_pool and pinkie_copter: keep the two the same.

const STORE := preload("res://world/inventory/inventory_store.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
const CHECK_EVERY := 2.0
## Judged only with the camera this near the spot it kept (the briefcase makes one within 80 m of it;
## the terrain's collision reaches about 64 m round the camera).
const NEAR := 50.0
## Not made again this long with him near and the ground's collision there loaded: the briefcase will
## not make it there.
const UNMADE_FOR := 6.0
## A spot's ground: the first thing under a ray from this far above the terrain's height there, and
## only within GROUND_NEAR of that height (the ground itself, not a roof or a treetop).
const LOOK_FROM := 40.0
const GROUND_NEAR := 1.5
## Buried: the terrain this far above it. Floating: nothing under it within FLOAT, of the world or of
## the solid clouds a copter lands on (copter.gd MASK).
const BURIED := 0.6
const FLOAT := 1.5
const FLOAT_MASK := 1 | (1 << 18)
## Inside something: the world's static bodies (layer 1) in a small box this far over where it lies.
const INSIDE_BOX := 0.2
const INSIDE_UP := 0.5
const WORLD_MASK := 1
## Tried in turn: rings this far out from where it lay (the first is that spot itself), AROUND spots
## on each.
const RINGS := [0.0, 2.5, 5.0, 7.5, 10.0, 14.0]
const AROUND := 8

var item_id := ""
var mod_id := ""
## Its name for the player's message line ("The mirror pool").
var label := ""
## func(ground: Transform3D) -> Variant: the pose it would be set down at on this ground point (its
## origin), facing as the basis does, or null when it has no room or no footing there.
var fits := Callable()
## func(token: String) -> Variant: {pose: Transform3D, where: String} for the mod's own place, or null
## for the briefcase.
var fallback := Callable()
## func(token: String) -> bool: in use (ridden, ponies going in, the mod switched off): not judged now.
var busy := Callable()
## func(token: String, body: Node, into_case: bool) -> void: before its body is taken away.
var before_move := Callable()
## A test may change these.
var rings: Array = RINGS
var unmade_for := UNMADE_FOR
var game: Node
var _wait := CHECK_EVERY
var _unmade := 0.0
var _told := false


func _ready() -> void:
	Mods.world_ready.connect(func(world: Node) -> void:
		game = world
		_unmade = 0.0)
	Mods.world_closed.connect(func(_world: Node) -> void: game = null)
	if is_instance_valid(Mods.game): game = Mods.game


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0: return
	_wait = CHECK_EVERY
	if not is_instance_valid(game) or game.get("title_active") == true: return
	check()


## The one set down, judged, and moved if the world no longer holds it. What was wrong ("" if nothing).
func check() -> String:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	var store: Object = briefcase.get("inventory") if briefcase != null else null
	if store == null or not bool(store.get("writable")): return ""
	var token := _set_down(store)
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if token == "" or camera == null:
		_unmade = 0.0
		return ""
	var kept := STORE.decode_pose((store.get("loans") as Dictionary)[token].world_transform)
	if camera.global_position.distance_to(kept.origin) > NEAR or (busy.is_valid() and bool(busy.call(token))):
		_unmade = 0.0
		return ""
	var body: Variant = (briefcase.get("loose") as Dictionary).get(token)
	var why := ""
	if body is Node3D and is_instance_valid(body):
		_unmade = 0.0
		if (briefcase.get("held") as Dictionary).values().has(body): return ""
		if body is RigidBody3D and not (body as RigidBody3D).freeze and (body as RigidBody3D).linear_velocity.length() > 0.05: return ""
		if not _loaded((body as Node3D).global_position, camera): return ""
		why = _wrong(body as Node3D)
	else:
		body = null
		# The briefcase makes it within 80 m once the ground's collision under its spot is loaded.
		if not _loaded(kept.origin, camera):
			_unmade = 0.0
			return ""
		_unmade += CHECK_EVERY
		if _unmade < unmade_for: return ""
		_unmade = 0.0
		why = "not made again where it lay (no ground under it)"
	if why != "": _rescue(briefcase, store, token, kept, body, why)
	return why


## What is wrong with where its body lies ("" if nothing): buried, floating, or inside something.
func _wrong(body: Node3D) -> String:
	var at := body.global_position
	var terrain := _terrain(at)
	if is_finite(terrain) and terrain > at.y + BURIED: return "buried (the ground %.1f m above it)" % (terrain - at.y)
	var space := body.get_world_3d().direct_space_state
	var own := _own(body)
	var down := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.1, at + Vector3.DOWN * FLOAT, FLOAT_MASK)
	down.exclude = own
	if space.intersect_ray(down).is_empty(): return "floating (nothing under it)"
	var shape := BoxShape3D.new()
	shape.size = Vector3.ONE * INSIDE_BOX
	var box := PhysicsShapeQueryParameters3D.new()
	box.shape = shape
	box.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * INSIDE_UP)
	box.collision_mask = WORLD_MASK
	box.exclude = own
	if not space.intersect_shape(box, 1).is_empty(): return "inside something"
	return ""


## Set down again near where it lay, else in the mod's own place, else in the briefcase.
func _rescue(briefcase: Node, store: Object, token: String, kept: Transform3D, body: Variant, why: String) -> void:
	var spot: Variant = _spot(kept)
	var where := ""
	if spot is Transform3D:
		where = "set down again on open ground %.1f m off" % (spot as Transform3D).origin.distance_to(kept.origin)
	else:
		var own: Variant = fallback.call(token) if fallback.is_valid() else null
		if own is Dictionary and (own as Dictionary).get("pose") is Transform3D:
			spot = (own as Dictionary).pose
			where = str((own as Dictionary).get("where", "back in its place"))
	var loan: Dictionary = (store.get("loans") as Dictionary)[token]
	if not spot is Transform3D and STORE._place(store.get("slots"), str(loan.get("id", item_id)), int(loan.get("slot", -1))) < 0:
		if not _told: print("[%s] %s was %s, nothing near fits, and the briefcase is full: it waits for room" % [mod_id, item_id, why])
		_told = true
		return
	_told = false
	if before_move.is_valid(): before_move.call(token, body, not spot is Transform3D)
	if body is Node and is_instance_valid(body):
		(briefcase.get("loose") as Dictionary).erase(token)
		(body as Node).queue_free()
	if spot is Transform3D:
		store.call("update_drops", {token: spot})
		print("[%s] %s was %s: %s" % [mod_id, item_id, why, where])
		if not where.begins_with("set down again"): _say("%s was stuck where you left it, so it's %s." % [label, where])
	elif bool(store.call("put", token)):
		print("[%s] %s was %s, and nothing near fits: back in the briefcase" % [mod_id, item_id, why])
		_say("%s was stuck where you left it, so it's back in your briefcase." % label)


## Open ground near where it lay that it fits on, or null.
func _spot(kept: Transform3D) -> Variant:
	if not fits.is_valid(): return null
	var facing := Basis(Vector3.UP, kept.basis.get_euler().y)
	for distance: float in rings:
		for i in (1 if distance == 0.0 else AROUND):
			var at := kept.origin + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / AROUND) * distance
			var ground: Variant = _ground(at)
			if not ground is Vector3 or HOUSE.at(get_tree(), ground) != null: continue
			var pose: Variant = fits.call(Transform3D(facing, ground))
			if pose is Transform3D: return pose
	return null


## The ground at `at` (x and z): the first thing under a ray from above the terrain's height there,
## if it is that height (not a roof or a treetop); null where there is no terrain or no ground.
func _ground(at: Vector3) -> Variant:
	var height := _terrain(at)
	if not is_finite(height): return null
	var hit: Variant = _ground_under(Vector3(at.x, height + LOOK_FROM, at.z), LOOK_FROM + 5.0)
	if not hit is Vector3 or absf((hit as Vector3).y - height) > GROUND_NEAR: return null
	return hit


## The ground's collision at `at` (x and z) is loaded: something under a ray from just above the
## terrain's height there; where there is no terrain, his own ground solid will do.
func _loaded(at: Vector3, camera: Node3D) -> bool:
	var height := _terrain(at)
	if not is_finite(height): return _ground_under(camera.global_position, 50.0) != null
	return _ground_under(Vector3(at.x, height + 2.0, at.z), 6.0) != null


func _ground_under(from: Vector3, depth: float) -> Variant:
	if not is_inside_tree(): return null
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * depth, WORLD_MASK)
	var hit := get_viewport().get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else null


## The terrain's own height at `at` (world_terrain.gd height_at), NAN where it has none.
func _terrain(at: Vector3) -> float:
	var terrain: Node = get_tree().get_first_node_in_group("world_terrain") if is_inside_tree() else null
	return float(terrain.call("height_at", at)) if terrain != null and terrain.has_method("height_at") else NAN


## Its loan token while it is set down in the world (not in a home), or "".
func _set_down(store: Object) -> String:
	var loans: Dictionary = store.get("loans")
	for token: Variant in loans:
		var loan: Dictionary = loans[token]
		if CATALOG.canonical(str(loan.get("id", ""))) == item_id and loan.has("world_transform") and not loan.has("furnishing_home"): return str(token)
	return ""


## Its own bodies (the item's, and any grown on it), left out of the checks.
static func _own(body: Node) -> Array[RID]:
	var bodies: Array[RID] = []
	for node: Node in [body] + body.find_children("*", "CollisionObject3D", true, false):
		if node is CollisionObject3D: bodies.append((node as CollisionObject3D).get_rid())
	return bodies


## The player's message line (the hotbar's: wrist_hotbar.gd set_message), cleared after a while.
func _say(text: String) -> void:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	var hotbar: Node = briefcase.get("hotbar") if briefcase != null else null
	if hotbar == null or not hotbar.has_method("set_message"): return
	hotbar.set_message(text)
	await get_tree().create_timer(5.0).timeout
	if is_instance_valid(hotbar) and str(hotbar.get("message")) == text: hotbar.set_message("")
