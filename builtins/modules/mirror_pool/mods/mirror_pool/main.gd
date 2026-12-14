extends Node
## Mirror Pool (mod entry; the pool from Too Many Pinkie Pies, S3E3). The player has a pocket pool, a
## briefcase item: one wherever he left it, and a new one in the case only when he has none anywhere
## (session_item.gd, which also shows its picture). Set down on open ground it opens into the mirror pool
## (mirror_pool.gd), marked on the map, and whoever goes in comes out as two of herself (pool_flow.gd). The
## copies stay with the world (pool_clones.gd) wherever the pool goes, picked up, carried or put away,
## until the spell from the episode sends them back (pool_flow.gd _cast_from_gaze): Twilight or Starlight
## one copy she can see at a time, Celestia or Luna any copy anywhere, every copy of one pony, or every
## copy there is. Each goes as a streak of pink magic (send_back.gd) to wherever the pool is. With the mod
## switched off in Settings > Mods they are kept but out of the world, and come back when it is on again.
## Ponies who see any of it remember it, and one of them says so (pool_witness.gd). The family answers the
## player in one request (pool_prompts.gd). A pool the world no longer holds where it was set down (an
## update or a mod changed the ground) is set down again on open ground nearby, else put in the briefcase,
## the copies left as they are (set_down_rescue.gd).

const STATE_ID := "mirror_pool"
const POOL := preload("res://mods/mirror_pool/mirror_pool.gd")
const POOL_FLOW := preload("res://mods/mirror_pool/pool_flow.gd")
const POOL_PROMPTS := preload("res://mods/mirror_pool/pool_prompts.gd")
const CLONES := preload("res://mods/mirror_pool/pool_clones.gd")
const WITNESS := preload("res://mods/mirror_pool/pool_witness.gd")
const SESSION_ITEM := preload("res://mods/mirror_pool/session_item.gd")
const RESCUE := preload("res://mods/mirror_pool/set_down_rescue.gd")
const HOUSE := preload("res://world/buildings/house_interior.gd")
## A spot the pool is set down again on (set_down_rescue.gd): the ground under its corners within this
## of each other, and nothing of the world's this high over it.
const RESCUE_LEVEL := 0.8
const RESCUE_CLEAR := 1.2
const STORE := preload("res://world/inventory/inventory_store.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const ICON := preload("res://mods/mirror_pool/icons/mirror_pool.png")
## The pocket pool's item id, defined as a retired food (merge/world/food/retired_definitions.json), so
## the briefcase can hold it and no shop sells it.
const POOL_ITEM := "food:mirror-pool"
## The ids of the two world-lore notes: the pool's, and the spell's.
const LORE_ID := "eqg_mirror_pool"
const SPELL_LORE_ID := "mirror_pool_spell"
## The words that bring up each note (whole words: world_context.gd _matches). Not the bare "pool" (the
## town has others; near the open one, a pony is told of it in her own prompt: pool_prompts.gd), nor
## "spell", which in Twilight's company is about anything; not a copy in view either: a note brought in by
## anything but its own words takes room from the game's own notes.
const POOL_WORDS := ["mirror pool", "mirror pools"]
const SPELL_WORDS := ["copy", "copies", "clone", "clones", "cloned", "duplicate", "duplicates", "send back", "sent back", "send her back", "send them back"]
const DRY := "The pool's magic runs dry."
const ANON_EYE := 1.72   # player/anon_body.gd MODEL_EYE_HEIGHT
## Every so often the map marks where the pool lies open (world_map_view.gd set_activity_markers).
const MARK_EVERY := 2.0

var game: Node
var pools: Array[Node] = []
var pool_flow: Node
var clones: Node
var witness: RefCounted
var session: Node
var rescue: Node
var _prompts_before: Object
var _director: Node
var _holds := {}   # pony id -> the action id of the hold this mod has on her
var _mark_left := 0.0
var _dry_until := 0


func _ready() -> void:
	pool_flow = POOL_FLOW.new(); pool_flow.name = "PoolFlow"; pool_flow.mod = self
	add_child(pool_flow)
	clones = CLONES.new(); clones.name = "PoolClones"; clones.mod = self
	add_child(clones)
	witness = WITNESS.new(); witness.mod = self
	session = SESSION_ITEM.new()
	session.name = "SessionItem"
	session.set("item_id", POOL_ITEM)
	session.set("mod_id", STATE_ID)
	session.set("icon", ICON)
	# The mod taking pools away (switched off, or a spare) is not the player picking one up.
	session.set("before_clear", func(keep_token: String) -> void:
		for pool: Node in pools:
			if is_instance_valid(pool) and str(pool.item.get_meta("token", "")) != keep_token: pool.quiet = true)
	session.connect("switched", func(off: bool) -> void: _lore(not off))
	add_child(session)
	rescue = RESCUE.new()
	rescue.name = "SetDownRescue"
	rescue.set("item_id", POOL_ITEM)
	rescue.set("mod_id", STATE_ID)
	rescue.set("label", "The mirror pool")
	rescue.set("fits", _pool_fits)
	rescue.set("busy", func(_token: String) -> bool: return bool(session.call("switched_off")) or not (pool_flow.get("_busy") as Dictionary).is_empty())
	# Taken away to be made again elsewhere (or put in the case), it is no pick-up: the copies stay.
	rescue.set("before_move", func(token: String, body: Variant, into_case: bool) -> void:
		var pool: Node = (body as Node).get_node_or_null("MirrorPool") if body is Node and is_instance_valid(body) else null
		if pool != null: pool.set("quiet", true)
		if into_case: forget_open(token))
	add_child(rescue)
	Mods.on_node("res://world/ai/conversation_director.gd", _on_director)
	Mods.on_node("res://world/food/food_item.gd", _on_food_item)
	Mods.world_ready.connect(_on_world_ready)
	if is_instance_valid(Mods.game): _on_world_ready(Mods.game)


func _exit_tree() -> void:
	if is_instance_valid(_director) and _prompts_before != null: _director.set("_prompts", _prompts_before)
	_show_markers([])


func _on_world_ready(world: Node) -> void:
	game = world
	_holds.clear()
	_lore(not session.call("switched_off"))
	# The copies' files from another world go, and the standing of copies this world does not keep.
	clones.load_world.call_deferred()
	# A pony the pool had when the game was saved: an encounter and a paused day nothing ends.
	pool_flow.clear_leftovers.call_deferred()


func _process(delta: float) -> void:
	_mark_left -= delta
	if _mark_left > 0.0: return
	_mark_left = MARK_EVERY
	var markers: Array[Dictionary] = []
	var at := open_pool_at()
	if at.is_finite() and not session.call("switched_off"):
		markers.append({"id": "activity:mirror_pool", "name": "Mirror Pool", "kind": "mirror_pool", "position": Vector2(at.x, at.z), "activity": "mirror_pool"})
	_show_markers(markers)


func _show_markers(markers: Array[Dictionary]) -> void:
	if not is_inside_tree(): return
	for map_view: Node in get_tree().get_nodes_in_group("world_map_views"):
		map_view.set_activity_markers("mirror_pool", markers)


## Where the pool lies set down, from the briefcase's own record of it (so also while it is too far
## off to be made: briefcase_drops.gd); INF when it is not set down.
func open_pool_at() -> Vector3:
	var store := inventory_store()
	if store == null: return Vector3.INF
	var loans: Dictionary = store.get("loans")
	for token: Variant in loans:
		var loan: Dictionary = loans[token]
		if CATALOG.canonical(str(loan.get("id", ""))) == POOL_ITEM and loan.has("world_transform") and not loan.has("furnishing_home"):
			return STORE.decode_pose(loan.world_transform).origin
	return Vector3.INF


## What everypony knows about the pool and the spell that sends a copy back, while the mod is on; taken
## out of the world when it is switched off, so the saves after that do not keep them. Each comes up only
## on its own words (POOL_WORDS, SPELL_WORDS); how to go in, and how to cast it, are told to those near
## the pool and those who can cast, in their own part of the prompt (pool_prompts.gd _durable_context).
func _lore(on: bool) -> void:
	var context: Node = game.get("world_context") if is_instance_valid(game) else null
	if context == null: return
	if not on:
		context.remove_lore(LORE_ID)
		context.remove_lore(SPELL_LORE_ID)
		return
	context.set_lore({"id": LORE_ID, "text": POOL_FLOW.POOL_LORE, "triggers": POOL_WORDS.duplicate(), "viewers": [], "scope": "memory", "priority": 60})
	context.set_lore({"id": SPELL_LORE_ID, "text": POOL_FLOW.SPELL_LORE, "triggers": SPELL_WORDS.duplicate(), "viewers": [], "scope": "memory", "priority": 60})


## The open pool on `ground` (its centre, facing as its basis): outdoors, the ground under its middle and
## corners within RESCUE_LEVEL of each other, and nothing of the world's (layer 1) over it; the pose its
## item lies at there, or null (set_down_rescue.gd fits).
func _pool_fits(ground: Transform3D) -> Variant:
	if not is_inside_tree() or HOUSE.at(get_tree(), ground.origin) != null: return null
	var space := get_viewport().get_world_3d().direct_space_state
	var half: Vector2 = POOL.HALF_SIZE * float(player_eye_height()) / POOL.DEFAULT_EYE
	var low := INF
	var high := -INF
	var middle := NAN
	for corner: Vector2 in [Vector2.ZERO, half, Vector2(-half.x, half.y), Vector2(half.x, -half.y), -half]:
		var point := ground.origin + ground.basis * Vector3(corner.x, 0.0, corner.y)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(point + Vector3.UP * 3.0, point + Vector3.DOWN * 3.0, 1))
		if hit.is_empty(): return null
		var y := float((hit.position as Vector3).y)
		if is_nan(middle): middle = y
		low = minf(low, y)
		high = maxf(high, y)
	if high - low > RESCUE_LEVEL: return null
	var shape := BoxShape3D.new()
	shape.size = Vector3(half.x * 2.0, RESCUE_CLEAR, half.y * 2.0)
	var box := PhysicsShapeQueryParameters3D.new()
	box.shape = shape
	box.transform = Transform3D(ground.basis, Vector3(ground.origin.x, high + 0.15 + RESCUE_CLEAR * 0.5, ground.origin.z))
	box.collision_mask = 1
	if not space.intersect_shape(box, 1).is_empty(): return null
	return Transform3D(ground.basis, Vector3(ground.origin.x, middle + POOL.ITEM_HALF_HEIGHT, ground.origin.z))


## The player's message line (the hotbar's: wrist_hotbar.gd set_message) says the pool can make no more.
func dry() -> void:
	if Time.get_ticks_msec() < _dry_until: return
	_dry_until = Time.get_ticks_msec() + 4000
	print("[pool] %s (%d copies)" % [DRY, clones.count()])
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	var hotbar: Node = briefcase.get("hotbar") if briefcase != null else null
	if hotbar == null: return
	hotbar.set_message(DRY)
	await get_tree().create_timer(4.0).timeout
	if is_instance_valid(hotbar) and str(hotbar.get("message")) == DRY: hotbar.set_message("")


## A copy sent back by the spell: she flies to the pool, wherever it is as she goes (pool_now).
func send_back(id: String, caster: Node3D) -> void:
	witness.saw_spell(id, caster, clones.body_of(id))
	clones.send_back(id, pool_now, caster, 0.0, _arrived)


## The player picked the open pool up (mirror_pool.gd taken_up): it is closed, and the copies stay. Moving
## the pool never sends them back: carrying it somewhere new must not cost him his copies.
func _taken_up(_hand: Node3D, pool: Node) -> void:
	forget_open(str(pool.item.get_meta("token", "")))
	print("[pool] picked up; the copies stay")


## The open pool closed and not into a hand (mirror_pool.gd _physics_process), or left the world while
## open (its _exit_tree), told once that step is over: put straight into the case, it is closed. Let go
## of for distance (its record still set down) or with the world closing, nothing happens.
func pool_gone(token: String, _from: Vector3) -> void:
	if not is_instance_valid(game) or not game.is_inside_tree() or game.is_queued_for_deletion(): return
	var store := inventory_store()
	if store == null or (store.get("loans") as Dictionary).has(token): return
	forget_open(token)


## Copies sent back by a princess's spell at once (every copy of one pony, or every copy there is): to the
## pool, wherever it is as they fly (pool_now). Those near the caster fly back as streaks one after
## another; the rest, far off or not out in the world, simply go (pool_clones.gd send_back_many).
func send_back_group(ids: Array, caster: Node3D) -> void:
	if ids.is_empty(): return
	var from: Vector3 = caster.global_position if is_instance_valid(caster) else _to_player()
	clones.send_back_many(ids, pool_now, from, caster, _arrived)


## Where the pool is now, for a copy flying back to it. send_back.gd asks every frame, so her streak bends
## to follow the pool when he picks it up, puts it away or throws it. An open pool's water; else the pool
## itself wherever it is in the world (in his hand, or thrown and flying); else where it lies set down too
## far off to be made; else him (it is in his briefcase).
func pool_now() -> Vector3:
	var open := _open_pool()
	if open != null: return open.ground_point() + Vector3.UP * 0.3
	for pool: Node in pools:
		if is_instance_valid(pool) and is_instance_valid(pool.item) and (pool.item as Node3D).is_inside_tree(): return (pool.item as Node3D).global_position
	var lying := open_pool_at()
	if lying.is_finite(): return lying + Vector3.UP * 0.3
	return _to_player()


func _to_player() -> Vector3:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera.global_position + Vector3.DOWN * 0.45 if camera != null else Vector3.INF


## A streak come down at the pool: the pool open there, if one is, flashes.
func _arrived(at: Vector3) -> void:
	var pool := _open_pool()
	if pool != null and pool.ground_point().distance_to(at) < 2.0: pool.flash(at)


func _open_pool() -> Node:
	for pool: Node in pools:
		if is_instance_valid(pool) and pool.grown: return pool
	return null


## The pool set down and opened (mirror_pool.gd _grow): made again later where it lay (streamed back in,
## or after a load), it opens the way it lay. Kept with the world; forgotten once it is picked up.
func was_open(token: String) -> bool:
	return str(Mods.state(STATE_ID).get("open", "")) == token


func opened(token: String) -> void:
	var state := Mods.state(STATE_ID)
	if str(state.get("open", "")) == token: return
	state["open"] = token
	Mods.save_changed()


func forget_open(token: String) -> void:
	var state := Mods.state(STATE_ID)
	if str(state.get("open", "")) != token: return
	state.erase("open")
	Mods.save_changed()


## Holds her where she is for a while (a story stay through her action executor), then she goes on.
## Each hold has an id of its own: the executor drops an action whose turn and id it has seen, and the
## director's turn only moves on when the player speaks, so a second hold under one id went unheard.
func _hold_still(id: String, seconds: float) -> void:
	var action := "eqg-hold-%s-%d" % [id, Time.get_ticks_msec()]
	_holds[id] = action
	_submit(id, {"id": action, "type": "stay", "duration_s": seconds})


## Ends this mod's last _hold_still on her early (the executor's cancel of that stay).
func _release_hold(id: String) -> void:
	if not _holds.has(id): return
	_submit(id, {"id": "eqg-release-%s-%d" % [id, Time.get_ticks_msec()], "type": "cancel", "action_id": _holds[id]})
	_holds.erase(id)


func _submit(id: String, action: Dictionary) -> void:
	var director: Node = game.get("director") if is_instance_valid(game) else null
	var actions: Variant = director.get("actions") if director != null else null
	var executor: Object = actions.executors.get(id) if actions != null else null
	if executor == null: return
	var turn: int = maxi(int(director.get("_turn_id")), int(executor.get("_latest_turn")))
	executor.submit([action], {}, turn)


## A pocket pool out of the briefcase gets its behaviour (mirror_pool.gd) on its world body.
func _on_food_item(visual: Node) -> void:
	if str(visual.get("food_id")) != POOL_ITEM: return
	var item := visual.get_parent() as RigidBody3D
	if item == null or not item.has_meta("token") or item.get_node_or_null("MirrorPool") != null: return
	var pool := POOL.new(); pool.name = "MirrorPool"
	pool.item = item; pool.mod = self
	item.add_child.call_deferred(pool)   # the item is still being added to the world here
	pool.stepped_in.connect(func(body: Node3D) -> void: pool_flow.stepped_in(body, pool))
	pool.taken_up.connect(func(hand: Node3D) -> void: _taken_up(hand, pool))
	pools.append(pool)
	pool.tree_exiting.connect(func() -> void: pools.erase(pool))


func nearest_pool(at: Vector3) -> Node:
	var best: Node = null
	for pool in pools:
		if is_instance_valid(pool) and pool.grown and (best == null or pool.ground_point().distance_to(at) < best.ground_point().distance_to(at)):
			best = pool
	return best


## The director's prompts with the pool's rules (pool_prompts.gd), swapped in as Voice Lookahead swaps
## its turns; put back if the mod goes off.
func _on_director(director: Node) -> void:
	var before: Object = director.get("_prompts")
	if before == null or before.get_script() == POOL_PROMPTS: return
	var prompts: Object = POOL_PROMPTS.new(director)
	prompts.set("_group_saved_bytes", before.get("_group_saved_bytes"))
	prompts.set("mod", self)
	director.set("_prompts", prompts)
	if director.get("_prompts") != prompts: return
	_prompts_before = before
	_director = director


func inventory_store() -> Object:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	return briefcase.get("inventory") if briefcase != null else null


func _population() -> Node:
	return game.get("population") if is_instance_valid(game) else null


## The resident with this id out in the world (spawned by the population, a story scene or the pool).
func resident(id: String) -> Node:
	if not is_instance_valid(game): return null
	for actor in game.mares:
		if is_instance_valid(actor) and actor.get("identity") != null and str(actor.identity.id) == id: return actor
	return null


## The player's eye height in metres: Anon's body is scaled so its eyes meet the camera.
func player_eye_height() -> float:
	var player: Node = game.get("player") if is_instance_valid(game) else null
	var anon: Node = player.find_child("AnonBody", true, false) if player != null else null
	if anon != null and "model_scale" in anon: return float(anon.model_scale) * ANON_EYE
	var camera := get_viewport().get_camera_3d()
	if camera != null and player is Node3D: return clampf(camera.global_position.y - (player as Node3D).global_position.y, 1.0, 2.2)
	return 1.615
