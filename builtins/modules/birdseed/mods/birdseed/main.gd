extends Node
## Fluttershy's Birdseed. A little grove of three trees stands just south of Fluttershy's cottage
## (the mod's own models), with ten birdhouses: eight hang from the medium and large trees, two sit
## on the small tree's post. They are always there, empty most days.
## Now and then (any season) Fluttershy writes Anon a letter asking him to feed the birds (a favour,
## reward "thanks", so the game never pays automatically) and waits by the grove. A bag of birdseed
## leans on the south wall of her henhouse with a cup beside it: Anon takes a cup of seed, pours it
## on a birdhouse porch, and goes back to the bag to refill, until all ten are full. Fluttershy is
## then told so and offers him a few bits from her own purse; her AI only pays ([pay_player]) if he
## accepts. The seed stays on the porches until the next morning.
## The cups are data: merge/world/food/definitions.json ("food:birdseed-cup" empty,
## "food:birdseed-cup-full"), tagged "tool" in merge/world/inventory/item_tags.json so they cannot be
## gifted or sold. The favour's notebook words come from merge/world/mechanics/data/events.json.

const MOD := "birdseed"
const MODELS := "res://mods/birdseed/models/%s.scn"   # baked from tools/birdseed/models_src by tools/shrink_textures/bake.gd
## The cup is a container item (like a cider mug): full is the item, empty its "food-empty:" form.
const CUP_FULL := "food:birdseed-scoop"
const CUP_EMPTY := "food-empty:birdseed-scoop"
## Cup ids from the first test build; any left in a save are removed.
const OLD_CUPS := ["food:birdseed-cup", "food:birdseed-cup-full"]
const FLUTTERSHY := "fluttershy"
const FAVOUR := "event:birdseed"
const FAVOUR_WHY := "she needs help with the birds by her cottage"
const FAVOUR_HOURS := 24.0
## What she offers when it is done, at most (less if her purse is lighter).
const OFFER_BITS := 10

## When she asks: any season, on a day that rolls under ASK_CHANCE, at least COOLDOWN_DAYS after
## the last time, from ASK_HOUR in the morning.
const ASK_CHANCE := 0.2         # user 2026-11-17: 20% (was 25%)
const COOLDOWN_DAYS := 6
const ASK_HOUR := 7.0

## The grove, just south (+Z) of the cottage (scenery "snazzys_fluttershy_cottage_01" at 151,-19.9,-10).
## y is only a hint: each tree stands on the terrain. GROVE_YAW turns every tree so the birdhouse
## fronts (+Z in the models) face north, toward the cottage.
const MEDIUM_AT := Vector3(144.0, -20.0, 30.0)
const LARGE_AT := Vector3(155.0, -20.0, 34.0)
const SMALL_AT := Vector3(150.0, -20.0, 23.0)
const GROVE_YAW := PI
## The trees and birdhouses are shown at this size (user 2026-11-13: too big; at 0.65 the porches
## sit about 1.3-2.0 m up instead of 2.1-3.1 m).
const GROVE_SCALE := 0.65
## Per tree, times GROVE_SCALE (user 2026-11-13: the medium tree 10% smaller still).
const TREE_SCALE := {"medium": 0.9, "large": 1.0, "small": 1.0}

## The ten birdhouses, in save order (index = save key: never reorder, only append). "hang": an
## empty in trees.glb; "pile": an empty in small_tree.glb (its birdhouses are part of the tree).
const HOUSES := [
	{"tree": "medium", "hang": "hang_1", "model": "birdhouse_blue_short"},
	{"tree": "medium", "hang": "hang_2", "model": "birdhouse_green_short"},
	{"tree": "medium", "hang": "hang_3", "model": "birdhouse_blue_short"},
	{"tree": "medium", "hang": "hang_4", "model": "birdhouse_green_short"},
	{"tree": "medium", "hang": "hang_5", "model": "birdhouse_blue_short"},
	{"tree": "large", "hang": "hang_6", "model": "birdhouse_green_long"},
	{"tree": "large", "hang": "hang_7", "model": "birdhouse_green_long"},
	{"tree": "large", "hang": "hang_8", "model": "birdhouse_blue_long"},
	{"tree": "small", "pile": "seed_pile1"},
	{"tree": "small", "pile": "seed_pile2"},
]
## Bird-habitat crowns (tree-local centre height, radius), for ambient birdsong and falling leaves.
const CROWNS := {"medium": [4.3, 2.8], "large": [5.6, 4.0], "small": [3.0, 1.4]}

## The seed bag leans on the south wall of Fluttershy's henhouse ("henhouse_02" at 133,-20.3,16; its
## south wall runs from 139.0,18.6 to 131.3,21.3, facing 0.33,0.95). y is a hint.
const BAG_AT := Vector3(136.2, -20.1, 19.9)
const BAG_YAW := 0.333          # bag front (+Z) facing away from the wall
const BAG_LEAN := -0.12         # top leaning back onto the wall
const CUP_BESIDE := Vector3(0.36, 0.0, 0.06)   # the spare cup on the ground, bag-local

const SHOW_DISTANCE := 250.0
const SMALL_SHOW := 90.0
const FADE_MARGIN := 6.0

const BAG_REACH := 2.4          # desktop, from the camera to the bag's mouth
const BAG_AIM := 0.4
const PORCH_REACH := 3.4        # desktop, from the camera to a porch (some hang ~3 m up)
const PORCH_AIM := 0.3
const VR_BAG_REACH := 0.45
const VR_PORCH_REACH := 0.35

const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
const FOOD := preload("res://world/food/food_interaction.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const ASKS := preload("res://world/mechanics/asks/asks.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")
const DEV := preload("res://world/dev_tools.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const LIFE_CORE := preload("res://world/life/living_world.gd")
const LETTER_POST := preload("res://world/letters/letter_post.gd")
const LETTER_STORE := preload("res://world/letters/letter_store.gd")
## Fluttershy waits by the grove from the letter until the last birdhouse is full (or the favour
## runs out); RELEASE_AFTER seconds later she goes back to her day.
const OWNER := "birdseed:"
const ENCOUNTER := "birdseed:%s"
const RELEASE_AFTER := 45.0
const WAIT_AT := Vector3(146.5, -20.0, 25.0)    # between the henhouse and the grove; y is a hint
const WAIT_REASON := "Waiting by the birdhouses south of her cottage for Anon's help"
const LETTER_TEXT := "Dear Anon,\nCould you, um, come by my cottage when you have a moment? I could really use some help with the birds.\nThank you so much,\nFluttershy"
const ENCOUNTER_KNOWS := "The birds near your cottage need feeding: the ten birdhouses in the little grove just south of your cottage (three trees) are empty. You wrote Anon a short letter only asking him to come by and help with the birds, so he does not know what the job is yet. When he comes, or asks what you need, explain it gently: take a cup of birdseed from the bag leaning on the south wall of your henhouse, pour it on a birdhouse porch, and go back to the bag to refill the cup for the next one, until all ten are full. Also tell him, a little embarrassed, why you can't just do it yourself: it's a lot of flying up and down between the bag and all those birdhouses, and you're afraid your wings would give out long before you finished. You wait by the grove to watch the birds."

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _grove: Node3D              # every node this mod places
var _trees := {}                # "medium"/"large"/"small" -> holder Node3D
var _porches: Array = []        # per house: {"seed": Node3D, "point": Vector3, "house": Node3D}
var _bag: Node3D
var _spare_cup: Node3D
var _placed := false
var _cleared_foliage := false
var _retry := 0.0
var _vr_check := 0.0
var _release_in := -1.0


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
	# Switched off mid-game: Fluttershy gets her day back.
	if is_instance_valid(_game) and _game.is_inside_tree(): _release_fluttershy()
	_clear()


func _clear() -> void:
	if is_in_group("bird_habitats"): remove_from_group("bird_habitats")
	if is_instance_valid(_grove): _grove.queue_free()
	_grove = null
	_trees = {}
	_porches = []
	_bag = null
	_spare_cup = null
	_placed = false
	_cleared_foliage = false


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


func _active() -> bool:
	return bool(_state().get("active", false))


func _filled() -> Array:
	var state := _state()
	if not state.get("filled") is Array: state["filled"] = []
	return state.filled


## Once a second: place the grove (the terrain must answer first), roll the day, keep the favour,
## the seed and Fluttershy in step. In VR, held cups near the bag or a porch are checked more often.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_vr_check -= delta
	if _vr_check <= 0.0:
		_vr_check = 0.2
		_vr_check_cups()
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	if not _placed and not _place_grove(): return
	if not _cleared_foliage: _clear_foliage()
	_roll_day()
	_start_if_due()
	_check_favour()
	_update_seed()
	_update_spare_cup()
	_keep_fluttershy()


# --- the grove ----------------------------------------------------------------------------------------

func _terrain_y(at: Vector3) -> Variant:
	var height := WorldTerrain.instance.height_at(at) if is_instance_valid(WorldTerrain.instance) else NAN
	return height if is_finite(height) else null


## Builds the three trees, the birdhouses, the seed piles and the bag. False while the terrain there
## has not loaded yet (tried again next second).
func _place_grove() -> bool:
	for at: Vector3 in [_tree_at("medium"), _tree_at("large"), _tree_at("small"), _bag_at()]:
		if _terrain_y(at) == null: return false
	var trees_scene := load(MODELS % "trees") as PackedScene
	var small_scene := load(MODELS % "small_tree") as PackedScene
	if trees_scene == null or small_scene == null:
		push_warning("[birdseed] missing tree models")
		_placed = true
		return false
	_grove = Node3D.new()
	_grove.name = "BirdseedGrove"
	add_child(_grove)
	# trees.glb holds both trees side by side with their hang empties at file positions; each tree is
	# moved into its own holder, the empties kept relative to their tree.
	var both: Node = trees_scene.instantiate()
	var hangs := {}
	for key: String in ["medium", "large"]:
		var tree_node := both.find_child("Tree_Medium" if key == "medium" else "Tree_Large", true, false) as Node3D
		if tree_node == null:
			push_warning("[birdseed] trees.glb has no tree for " + key)
			continue
		var holder := _tree_holder(key, _tree_at(key))
		var origin := tree_node.transform.origin
		tree_node.get_parent().remove_child(tree_node)
		holder.add_child(tree_node)
		tree_node.transform = Transform3D(tree_node.transform.basis, Vector3.ZERO)
		for row: Dictionary in HOUSES:
			if str(row.tree) != key: continue
			var hang := both.find_child(str(row.hang), true, false) as Node3D
			if hang != null: hangs[str(row.hang)] = Transform3D(hang.transform.basis.orthonormalized(), hang.transform.origin - origin)
		_add_trunk(holder, tree_node)
	both.free()
	var small_holder := _tree_holder("small", _tree_at("small"))
	var small: Node3D = small_scene.instantiate()
	small_holder.add_child(small)
	var small_trunk := small.find_child("Tree_Small", true, false) as Node3D
	if small_trunk != null: _add_trunk(small_holder, small_trunk)
	var seed_scene := load(MODELS % "birdhouse_seed") as PackedScene
	for index in HOUSES.size():
		var row: Dictionary = HOUSES[index]
		var holder := _trees.get(str(row.tree)) as Node3D
		var porch := {"seed": null, "point": Vector3.INF, "house": holder}
		if holder != null:
			var seed_at: Variant = null    # holder-local transform of the seed pile
			if row.has("hang") and hangs.has(str(row.hang)):
				var house_scene := load(MODELS % str(row.model)) as PackedScene
				if house_scene != null:
					var house: Node3D = house_scene.instantiate()
					holder.add_child(house)
					house.transform = hangs[str(row.hang)]
					porch.house = house
					var marker := house.find_child("seed", true, false) as Node3D
					if marker != null: seed_at = house.transform * Transform3D(marker.transform.basis.orthonormalized(), marker.transform.origin)
			elif row.has("pile"):
				var marker := small.find_child(str(row.pile), true, false) as Node3D
				if marker != null: seed_at = Transform3D(marker.transform.basis.orthonormalized(), marker.transform.origin)
			if seed_at != null and seed_scene != null:
				var seed_node: Node3D = seed_scene.instantiate()
				seed_node.name = "Seed_%d" % index
				holder.add_child(seed_node)
				seed_node.transform = seed_at
				seed_node.visible = false
				_far_fade(seed_node, SMALL_SHOW)
				porch.seed = seed_node
				porch.point = seed_node.global_position + Vector3(0.0, 0.05, 0.0)
		_porches.append(porch)
	for holder: Node3D in _trees.values(): _far_fade(holder, SHOW_DISTANCE)
	_place_bag()
	_drop_old_cups()
	add_to_group("bird_habitats")
	_placed = true
	print("[birdseed] grove placed (%d birdhouses)" % _porches.size())
	return true


func _tree_holder(key: String, at: Vector3) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Tree_" + key.capitalize()
	_grove.add_child(holder)
	holder.global_transform = Transform3D(Basis(Vector3.UP, GROVE_YAW).scaled(Vector3.ONE * _scale(key)), Vector3(at.x, float(_terrain_y(at)), at.z))
	_trees[key] = holder
	return holder


## A trunk the player cannot walk through, sized from the trunk mesh's lowest vertices, and a flat
## body high above the crown so the game's own foliage plants no trees inside ours (biome_foliage.gd
## skips a slot whose downward ray hits a body; nothing walks 20 m up).
func _add_trunk(holder: Node3D, trunk: Node3D) -> void:
	var radius := 0.3
	if trunk is MeshInstance3D and (trunk as MeshInstance3D).mesh != null:
		var mesh := (trunk as MeshInstance3D).mesh
		var total := 0.0
		var count := 0
		for surface in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(surface)
			for v: Vector3 in arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array:
				if v.y < 0.6:
					total += Vector2(v.x, v.z).length()
					count += 1
		if count > 0: radius = clampf(total / count * _scale(str(holder.name).trim_prefix("Tree_").to_lower()), 0.1, 0.7)
	# Beside the tree, not in it: the tree is scaled, and physics bodies must not be.
	var body := StaticBody3D.new()
	body.name = "Trunk"
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = 2.0
	shape.shape = cylinder
	shape.position = Vector3(0.0, 1.0, 0.0)
	body.add_child(shape)
	var crown_radius := _crown(str(holder.name).trim_prefix("Tree_").to_lower()).y
	var roof := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(crown_radius * 2.0 + 1.0, 0.2, crown_radius * 2.0 + 1.0)
	roof.shape = box
	roof.position = Vector3(0.0, 22.0, 0.0)
	body.add_child(roof)
	_grove.add_child(body)
	body.global_position = holder.global_position


## A tree's crown at the grove's size: (height of its middle above the root, radius).
func _crown(key: String) -> Vector2:
	var crown: Array = CROWNS.get(key, [4.0, 3.0])
	return Vector2(float(crown[0]), float(crown[1])) * _scale(key)


## A tree's size: GROVE_SCALE times its own TREE_SCALE.
func _scale(key: String) -> float:
	return GROVE_SCALE * float(TREE_SCALE.get(key, 1.0))


## Rebuilds the game's foliage cells around the grove once, now that our blockers stand there.
func _clear_foliage() -> void:
	_cleared_foliage = true
	var area := Rect2(Vector2(minf(_tree_at("medium").x, _tree_at("small").x) - 6.0, minf(_tree_at("small").z, _tree_at("medium").z) - 6.0), Vector2.ZERO)
	area = area.expand(Vector2(_tree_at("large").x + 6.0, _tree_at("large").z + 6.0))
	for habitat: Node in get_tree().get_nodes_in_group("bird_habitats"):
		if habitat != self and habitat.has_method("_rebuild_generated"): habitat.call("_rebuild_generated", area, 0.0)


func _place_bag() -> void:
	var scene := load(MODELS % "birdseed_bag") as PackedScene
	if scene == null: return
	_bag = Node3D.new()
	_bag.name = "SeedBag"
	_grove.add_child(_bag)
	var bag_at := _bag_at()
	_bag.global_transform = Transform3D(Basis(Vector3.UP, _bag_yaw()), Vector3(bag_at.x, float(_terrain_y(bag_at)), bag_at.z))
	var model: Node3D = scene.instantiate()
	_bag.add_child(model)
	model.transform = Transform3D(Basis(Vector3.RIGHT, BAG_LEAN), Vector3.ZERO)
	_far_fade(model, SMALL_SHOW)
	var cup_scene := load(MODELS % "birdseed_cup_empty") as PackedScene
	if cup_scene != null:
		_spare_cup = cup_scene.instantiate()
		_bag.add_child(_spare_cup)
		_spare_cup.position = CUP_BESIDE
		_far_fade(_spare_cup, SMALL_SHOW)


func _bag_point() -> Vector3:
	return _bag.global_transform * Vector3(0.0, 0.38, 0.0)


# --- birds: the grove's crowns for the game's birdsong, falling leaves and snow shelter ----------------

func tree_canopies(origin: Vector3, radius: float) -> Array:
	var result: Array = []
	for key: String in _trees:
		var holder := _trees[key] as Node3D
		if not is_instance_valid(holder): continue
		var crown := _crown(key)
		var at := holder.global_position + Vector3(0.0, crown.x, 0.0)
		if at.distance_to(origin) <= radius:
			result.append({"position": at, "radius": crown.y, "kind": 0, "root": holder.global_position})
	return result


## No perches: the game's ambient birdsong is not drawn to the grove (user 2026-11-13: no extra
## bird sounds). ambience.gd asks every habitat, so this must still answer.
func bird_perches(_origin: Vector3, _near_distance := 25.0, _far_distance := 70.0) -> Array:
	return []


# --- the day's roll and the favour --------------------------------------------------------------------

## Once a day, from ASK_HOUR: yesterday's seed is eaten (unless a favour is still going), and does
## Fluttershy ask today?
func _roll_day() -> void:
	var today := _today()
	if int(_state().get("rolled_day", -1)) == today or _hours() < ASK_HOUR: return
	_state()["rolled_day"] = today
	if not _active(): _filled().clear()
	var since := today - int(_state().get("last_ask", -1000))
	if not _active() and since >= COOLDOWN_DAYS and _friends_with_anon(FLUTTERSHY) and randf() < ASK_CHANCE:
		_state()["due_day"] = today
		print("[birdseed] Fluttershy asks today (day %d)" % today)
	Mods.save_changed()


## Starts the favour once it is in the notebook. She may already have another favour open; then it
## waits, but only for today.
func _start_if_due() -> void:
	if not _state().has("due_day"): return
	if int(_state().due_day) != _today():
		_state().erase("due_day")
		Mods.save_changed()
		return
	if _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var made := _ask_fluttershy(asks)
	if bool(made.get("ok", false)): _begin(str(made.id))


## Her favour (source "letter": the game then sends no note of its own) and her letter.
func _ask_fluttershy(asks: Node) -> Dictionary:
	var made: Dictionary = asks.create(FLUTTERSHY, FAVOUR, "thanks", FAVOUR_WHY, "letter", FAVOUR_HOURS)
	if bool(made.get("ok", false)): _send_letter()
	return made


## Her note goes into the post due now: Derpy drops it in Anon's mailbox, or swoops in and hands it
## to him while he has no home (world/letters/courier/letter_courier.gd).
func _send_letter() -> void:
	var post := LETTER_POST.find(get_tree())
	if post == null:
		push_warning("[birdseed] no letter post; Fluttershy's letter was not sent")
		return
	var now := float(post.call("_now"))
	var id := LETTER_STORE.create(post.call("_context"), {"kind": "note", "from": FLUTTERSHY, "to": "player", "stationery": "plain",
		"status": "scheduled", "text": LETTER_TEXT, "written_at": now, "due_at": now, "gist": "asking him to come by her cottage and help with the birds", "ai": "fallback"})
	if id.is_empty(): return
	var context: Variant = post.call("_context")
	if context != null and (context as Node).has_method("record"):
		(context as Node).call("record", "letter_to_anon", "You wrote Anon a short note asking him to come by your cottage and help with the birds.",
			[FLUTTERSHY], [FLUTTERSHY, "player"], "note:" + id)
	var courier: Variant = post.call("_courier")
	if courier != null: (courier as Node).call("schedule_drop", id, now)
	print("[birdseed] Fluttershy sent Anon a letter (%s)" % id)


func _begin(ask_id: String) -> void:
	var state := _state()
	state.erase("due_day")
	state["active"] = true
	state["ask_id"] = ask_id
	state["last_ask"] = _today()
	_filled().clear()
	Mods.save_changed()
	print("[birdseed] the birdhouses need filling; favour ", ask_id)


## The favour gone from the notebook without Anon finishing (expired, cancelled): it just ends; the
## seed he did pour stays until the morning.
func _check_favour() -> void:
	if not _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var id := str(_state().get("ask_id", ""))
	for row: Dictionary in asks.open_rows():
		if str(row.id) == id: return
	_end()
	print("[birdseed] the favour closed without Anon finishing")


func _end() -> void:
	var state := _state()
	state["active"] = false
	state.erase("ask_id")
	Mods.save_changed()


## All ten are full: the favour is done (for her thanks, no automatic payment) and Fluttershy hears
## it and offers to pay him.
func _done() -> void:
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	_end()
	_release_in = RELEASE_AFTER
	if asks != null and not id.is_empty():
		var closed: Dictionary = asks._close(id, "done")
		if not closed.is_empty(): closed["outcome"] = "Anon filled all ten birdhouses with birdseed."
		var impressions: Variant = asks.context.get("impressions") if is_instance_valid(asks.context) else null
		if is_instance_valid(impressions): impressions.commit(FLUTTERSHY, {"friendship": 2}, "ask:" + id)
		if is_instance_valid(asks.facts):
			asks.facts.add("ask_done", {"actor": "player", "target": FLUTTERSHY, "ref": id},
				"Anon filled the birdhouses by Fluttershy's cottage with birdseed.", [FLUTTERSHY, "player"])
	_offer_pay(asks)
	print("[birdseed] Anon filled every birdhouse")


func _offer_pay(asks: Node) -> void:
	var director: Variant = _game.get("director")
	if not is_instance_valid(director) or not (director as Node).has_method("told_paid"): return
	var purse := LEDGER.purse(asks.context, FLUTTERSHY) if asks != null and is_instance_valid(asks.context) else OFFER_BITS
	var offer := mini(OFFER_BITS, purse)
	var note := "Anon just filled all ten birdhouses by your cottage with birdseed, the favour you asked him."
	if offer > 0:
		note += (" Thank him and shyly offer him %d bits for his trouble. Only hand them over with [pay_player: %d]" +
			" if he accepts; if he turns the money down, respect that and do not pay him.") % [offer, offer]
	else:
		note += " Thank him warmly; your purse is empty, so you cannot pay him today."
	(director as Node).call("told_paid", FLUTTERSHY, note)


## The seed shows on every porch Anon has filled (until the morning).
func _update_seed() -> void:
	var filled := _filled()
	for index in _porches.size():
		var seed_node: Variant = _porches[index].seed
		if is_instance_valid(seed_node): (seed_node as Node3D).visible = filled.has(index)


func _pour(index: int, side: String, item: Node) -> bool:
	if not _swap_held(side, item, CUP_EMPTY): return false
	_filled().append(index)
	Mods.save_changed()
	_update_seed()
	if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	print("[birdseed] birdhouse %d filled (%d/%d)" % [index, _filled().size(), _porches.size()])
	if _active() and _filled().size() >= _porches.size(): _done()
	return true


# --- Fluttershy waits by the grove ------------------------------------------------------------------

func _keep_fluttershy() -> void:
	if _release_in > 0.0: _release_in -= 1.0
	var wanted := _active() or _release_in > 0.0
	if not wanted:
		if _state().has("held") or _state().has("paused"): _release_fluttershy()
		return
	if _active(): _state()["held"] = str(_state().get("ask_id", ""))
	var key := ENCOUNTER % str(_state().get("held", ""))
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		var story := {
			"title": "waiting by the birdhouses", "place": "the grove south of Fluttershy's cottage",
			"participants": [FLUTTERSHY], "movers": {FLUTTERSHY: [OWNER]}, "hold": true,
			"knows": {FLUTTERSHY: [ENCOUNTER_KNOWS]},
			"commitment": {FLUTTERSHY: "Stay by the birdhouses until Anon has filled them all."},
			"allowed": "You stay by the birdhouses until they are all full. If Anon asks you to go somewhere, follow or sit, that waits until the birds are fed.",
			"beats": []}
		if not bool((encounters as Node).call("active", key)):
			if _active(): (encounters as Node).call("begin", key, story)
		else:
			var row: Variant = ((encounters as Node).call("_store") as Dictionary).get(key)
			if row is Dictionary and (row as Dictionary).get("knows") != story.knows:
				for field: String in ["knows", "commitment", "allowed"]: (row as Dictionary)[field] = story[field]
				(encounters as Node).call("_changed")
	var spot: Variant = _wait_spot()
	if spot == null: return
	var actor := _fluttershy()
	if actor != null:
		_lift_essence_pause()
		_walk_to_spot(actor, spot as Vector3)
	elif _active():
		_park_essence(spot as Vector3)


func _fluttershy() -> Node3D:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(FLUTTERSHY) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


# --- the old town or the Ponyville Overhaul ---------------------------------------------------------

## The game's bundled Ponyville Overhaul (0.3.2) moves Fluttershy's cottage and henhouse (user
## 2026-11-27: the grove stood ~300 m from her new cottage). With it on, the grove moves as a whole,
## its three trees as laid out above, so their middle is the user's spot OV_GROVE (x, z); Fluttershy's
## wait spot moves with it. The seed bag keeps its place on the henhouse's south wall: henhouse_02
## stands at (428, 11.5) turned -2.0026 there (was 133, 16 turned -2.80835), so the bag goes to the
## same spot in the henhouse's frame and turns with it. A switched-off overhaul is not mounted at
## all, so its migration script tells too.
const OVERHAUL := "ponyville_overhaul"
const OVERHAUL_MARK := "res://world/towns/ponyville/overhaul_migration.gd"
const OV_GROVE := Vector2(417.0, 21.0)
const OV_BAG_AT := Vector3(433.03, -11.0, 11.86)
const OV_BAG_YAW := 1.139

var _overhaul_on: Variant = null


## True while the overhaul remakes the town (asked once: it only changes on a restart).
func _overhaul() -> bool:
	if _overhaul_on == null: _overhaul_on = Mods.is_active(OVERHAUL) or ResourceLoader.exists(OVERHAUL_MARK)
	return bool(_overhaul_on)


## How far the grove (and Fluttershy's wait spot) is moved from where it was measured.
func _grove_shift() -> Vector3:
	if not _overhaul(): return Vector3.ZERO
	var middle := (MEDIUM_AT + LARGE_AT + SMALL_AT) / 3.0
	return Vector3(OV_GROVE.x - middle.x, 0.0, OV_GROVE.y - middle.z)


func _tree_at(key: String) -> Vector3:
	var at: Vector3 = MEDIUM_AT if key == "medium" else (LARGE_AT if key == "large" else SMALL_AT)
	return at + _grove_shift()


func _bag_at() -> Vector3:
	return OV_BAG_AT if _overhaul() else BAG_AT


func _bag_yaw() -> float:
	return OV_BAG_YAW if _overhaul() else BAG_YAW


func _wait_spot() -> Variant:
	var wait_at := WAIT_AT + _grove_shift()
	var y: Variant = _terrain_y(wait_at)
	return null if y == null else Vector3(wait_at.x, float(y), wait_at.z)


func _grove_middle() -> Vector3:
	return (_tree_at("medium") + _tree_at("large") + _tree_at("small")) / 3.0 + Vector3(0.0, 2.0, 0.0)


func _walk_to_spot(actor: Node3D, spot: Vector3) -> void:
	actor.set_meta("event_placed", true)
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	var owner_now := str(nav.get("command_owner"))
	# Someone else steering her right now (a conversation turning her to Anon): leave it be.
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + FLUTTERSHY)
		nav.set("wander_enabled", false)
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > 1.2:
		if not bool(nav.get("_has_target")): nav.call("go_to", spot, 0)   # Gait.TROT
		nav.set("face_point", Vector3.INF)
	else:
		if bool(nav.get("_has_target")): nav.call("stay")
		var middle := _grove_middle()
		middle.y = actor.global_position.y + 1.0
		nav.set("face_point", middle)


func _park_essence(spot: Vector3) -> void:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population) or not ESSENCE.unloaded(population, FLUTTERSHY): return
	var resident := ESSENCE.record(population, FLUTTERSHY)
	if resident.is_empty(): return
	var core: RefCounted = ESSENCE.core(population)
	if not _state().has("paused"):
		ESSENCE.leave_outing(population, FLUTTERSHY, WAIT_REASON)
		if core != null and not bool(resident.get("paused", false)):
			core.pause_resident(FLUTTERSHY, true, WAIT_REASON)
			_state()["paused"] = true
			Mods.save_changed()
	resident.position = LIFE_CORE.vector(spot)
	resident.last_reason = WAIT_REASON


func _lift_essence_pause() -> void:
	if not _state().has("paused"): return
	_state().erase("paused")
	Mods.save_changed()
	var core: RefCounted = ESSENCE.core(_game.get("population"))
	if core != null: core.pause_resident(FLUTTERSHY, false)


func _release_fluttershy() -> void:
	_release_in = -1.0
	var held := str(_state().get("held", ""))
	_state().erase("held")
	Mods.save_changed()
	_lift_essence_pause()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters) and not held.is_empty(): (encounters as Node).call("complete", ENCOUNTER % held)
	var actor := _fluttershy()
	if actor == null: return
	if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.set("face_point", Vector3.INF)
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	print("[birdseed] Fluttershy goes back to her day")


# --- the cups -------------------------------------------------------------------------------------

## The spare cup sits by the bag whenever Anon has no birdseed cup of his own.
func _update_spare_cup() -> void:
	if is_instance_valid(_spare_cup): _spare_cup.visible = not _owns_cup()


## Anon has `id` somewhere: in the briefcase, a hand, or dropped in the world.
func _owns(id: String) -> bool:
	if not is_instance_valid(inventory): return false
	var store: Variant = inventory.get("inventory")
	if store == null: return false
	for slot: Variant in store.get("slots"):
		if slot is Dictionary and not (slot as Dictionary).is_empty() and ITEM_CATALOG.canonical(str(slot.get("id", ""))) == id: return true
	for loan: Variant in (store.get("loans") as Dictionary).values():
		if loan is Dictionary and ITEM_CATALOG.canonical(str(loan.get("id", ""))) == id: return true
	return false


## The cup in that hand: CUP_EMPTY, CUP_FULL or "".
func _held_cup(side: String) -> String:
	var item := _held_item(side)
	if item == null: return ""
	var id := ITEM_CATALOG.canonical(str(item.get_meta("item_id", "")))
	return id if id in [CUP_EMPTY, CUP_FULL] else ""


func _held_item(side: String) -> Node:
	if not is_instance_valid(inventory): return null
	var held: Variant = inventory.get("held")
	if not held is Dictionary or not (held as Dictionary).has(side): return null
	var item: Variant = held[side]
	return item as Node if is_instance_valid(item) else null


## The held item leaves Anon's hand for good (the same steps as a gift in hand_feeding.gd).
func _consume_held(side: String, item: Node) -> bool:
	var token := str(item.get_meta("token", ""))
	var store: Variant = inventory.get("inventory")
	if store == null or not (store.get("loans") as Dictionary).has(token) or not bool(store.call("consume", token)): return false
	var held: Dictionary = inventory.get("held")
	held.erase(side)
	(inventory.get("loose") as Dictionary).erase(token)
	(inventory.get("_track") as Dictionary).erase(side)
	inventory.call("_claim", side, false)
	item.queue_free()
	inventory.call("_refresh_holding")
	return true


## The cup in that hand is filled (at the bag) or emptied (on a porch) where it is: the same loan
## changes id, as a cider mug does at a keg (world/mechanics/stations/stand_keg.gd), so no cup is
## ever added or lost.
func _swap_held(side: String, item: Node, new_id: String) -> bool:
	var store: Variant = inventory.get("inventory")
	var token := str(item.get_meta("token", ""))
	if store == null or not bool(store.call("replace_held", token, new_id)): return false
	item.set_meta("item_id", new_id)
	var visual: Variant = item.get_meta("food_visual") if item.has_meta("food_visual") else null
	if visual is Node3D and is_instance_valid(visual):
		(visual as Node3D).set("food_id", new_id)
		(visual as Node3D).call("show_empty" if new_id == CUP_EMPTY else "show_full")
		if item is RigidBody3D and item.get_child_count() > 0 and item.get_child(0) is CollisionShape3D:
			FOOD.configure(item as RigidBody3D, visual as Node3D, item.get_child(0) as CollisionShape3D)
	inventory.call("_refresh_holding")
	return true


func _owns_cup() -> bool:
	return _owns(CUP_EMPTY) or _owns(CUP_FULL)


## Cups from the first test build leave the briefcase (their ids are gone).
func _drop_old_cups() -> void:
	var store: Variant = inventory.get("inventory") if is_instance_valid(inventory) else null
	if store == null: return
	for id: String in OLD_CUPS: store.call("discard", id)


func _bag_ready() -> bool:
	return is_instance_valid(_bag) and _bag.is_inside_tree()


## A cup from the bag (empty hand), a refill (empty cup), or the cup put back (any cup, once the
## birds are fed). True when it did something.
func _use_bag(side: String) -> bool:
	if not _bag_ready() or not is_instance_valid(inventory): return false
	var cup := _held_cup(side)
	var item := _held_item(side)
	var did := false
	if not _active():
		if cup.is_empty(): return false
		did = _consume_held(side, item)
	elif cup == CUP_EMPTY:
		did = _swap_held(side, item, CUP_FULL)
	elif cup.is_empty() and item == null and not _owns_cup():
		did = not HAND_OVER.give_to_anon(inventory, CUP_FULL, side).is_empty()
	if did:
		_update_spare_cup()
		if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	return did


## What the bag does for this hand: "take", "refill", "return" or "".
func _bag_action(side: String) -> String:
	var cup := _held_cup(side)
	if not _active(): return "return" if not cup.is_empty() else ""
	if cup == CUP_EMPTY: return "refill"
	# One cup only: a cup in the briefcase (or set down somewhere) has to be fetched and refilled.
	if cup.is_empty() and _held_item(side) == null and not _owns_cup(): return "take"
	return ""


func _vr_check_cups() -> void:
	if not _placed or not _available() or bool(inventory.get("_desktop")): return
	for side: String in ["left", "right"]:
		var cup := _held_cup(side)
		if cup.is_empty(): continue
		var item := _held_item(side) as Node3D
		if item == null: continue
		if cup == CUP_FULL:
			var index := _nearest_porch(item.global_position, VR_PORCH_REACH)
			if index >= 0:
				_pour(index, side, item)
				return
		elif _bag_ready() and item.global_position.distance_to(_bag_point()) <= VR_BAG_REACH:
			_use_bag(side)
			return


## The unfilled porch nearest `at` within reach, or -1.
func _nearest_porch(at: Vector3, reach: float) -> int:
	var best := -1
	var best_distance := reach
	var filled := _filled()
	for index in _porches.size():
		var point: Vector3 = _porches[index].point
		if not point.is_finite() or filled.has(index): continue
		var distance := at.distance_to(point)
		if distance < best_distance:
			best = index
			best_distance = distance
	return best


# --- desktop: look and click or press E -----------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


## How far off the look line `point` is, or INF when it is out of reach or behind.
func _aim_miss(point: Vector3, reach: float) -> float:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null: return INF
	var forward := -camera.global_basis.z
	var to := point - camera.global_position
	var along := to.dot(forward)
	if along <= 0.0 or to.length() > reach: return INF
	return (to - forward * along).length()


## The unfilled porch Anon looks at (holding a full cup), or -1.
func _looked_porch() -> int:
	var best := -1
	var best_miss := PORCH_AIM
	var filled := _filled()
	for index in _porches.size():
		var point: Vector3 = _porches[index].point
		if not point.is_finite() or filled.has(index): continue
		var miss := _aim_miss(point, PORCH_REACH)
		if miss < best_miss:
			best = index
			best_miss = miss
	return best


## {"do": "pour"/"take"/"refill"/"return", "porch": index} or {}.
func _desktop_action() -> Dictionary:
	if not _placed or not _available() or not bool(inventory.get("_desktop")): return {}
	if _held_cup("desktop") == CUP_FULL:
		var index := _looked_porch()
		if index >= 0: return {"do": "pour", "porch": index}
	if _bag_ready() and _aim_miss(_bag_point(), BAG_REACH) < BAG_AIM:
		var action := _bag_action("desktop")
		if not action.is_empty(): return {"do": action}
	return {}


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	var action := _desktop_action()
	match str(action.get("do", "")):
		"pour":
			var porch: Dictionary = _porches[int(action.porch)]
			return {"target": porch.house, "point": porch.point, "text": "Click / E · Pour the birdseed", "outline": null}
		"take": return {"target": _bag, "point": _bag_point(), "text": "Click / E · Scoop a cup of birdseed", "outline": null}
		"refill": return {"target": _bag, "point": _bag_point(), "text": "Click / E · Refill the cup", "outline": null}
		"return": return {"target": _bag, "point": _bag_point(), "text": "Click / E · Put the cup back", "outline": null}
	return {}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here. True when it did something.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press() -> bool:
	var action := _desktop_action()
	match str(action.get("do", "")):
		"pour":
			var item := _held_item("desktop")
			return item != null and _pour(int(action.porch), "desktop", item)
		"take", "refill", "return": return _use_bag("desktop")
	return false


# --- VR: reach into the bag and squeeze the grip --------------------------------------------------

func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if not _available() or bool(inventory.get("_desktop")) or not _bag_ready() or not _active(): return {}
	if not bool(sample.get("active", false)) or _bag_action(side) != "take": return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var distance := from.distance_to(_bag_point())
	if distance >= VR_BAG_REACH: return {}
	return {"target": _bag, "point": _bag_point(), "distance": distance, "text": side.capitalize() + " grip · Scoop a cup of birdseed"}


func grab_take(side: String, _offer: Dictionary, _sample: Dictionary) -> bool:
	return _use_bag(side)


# --- helpers ----------------------------------------------------------------------------------------

static func _far_fade(node: Node, distance: float) -> void:
	if node is GeometryInstance3D:
		var mesh := node as GeometryInstance3D
		mesh.visibility_range_end = distance
		mesh.visibility_range_end_margin = FADE_MARGIN
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child: Node in node.get_children():
		_far_fade(child, distance)


## Testing: Ctrl+Shift+B makes Fluttershy ask now, whatever the roll or cooldown. Only while the
## game's developer tools are on (editor runs, or Settings > Updates pressed five times).
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_B or not key.ctrl_pressed or not key.shift_pressed: return
	if not DEV.enabled(): return
	print("[birdseed] ", debug_ask())
	get_viewport().set_input_as_handled()


## Fluttershy asks now and says what happened (also for the playtest bridge `call`).
func debug_ask() -> String:
	if not _placed: return "The grove is not placed yet."
	if _active(): return "Fluttershy already asked."
	var asks := ASKS.of(get_tree())
	if asks == null: return "Favours are not ready yet."
	var made := _ask_fluttershy(asks)
	if not bool(made.get("ok", false)): return "Fluttershy could not ask: " + str(made.get("error", "?"))
	_begin(str(made.id))
	_update_seed()
	return "Fluttershy sent Anon a letter; the birdhouses need filling."


## Where things are, for the playtest bridge.
func debug_where() -> Dictionary:
	var out := {"placed": _placed, "active": _active(), "filled": _filled().duplicate()}
	for key: String in _trees: out[key] = (_trees[key] as Node3D).global_position
	if _bag_ready(): out["bag"] = _bag_point()
	var porches: Array = []
	for porch: Dictionary in _porches: porches.append(porch.point)
	out["porches"] = porches
	return out


## User 2026-11-17: she only asks Anon (and sends him a letter) once she is at least his Friend:
## level FRIEND_LEVEL on the game's friendship ladder (bond_ladder.gd: Stranger 0, Acquaintance 1,
## Friend 2, Good Friend 3, ...), read through pony_impressions.gd ladder_provider.
const FRIEND_LEVEL := 2


func _friends_with_anon(id: String) -> bool:
	var asks: Node = preload("res://world/mechanics/asks/asks.gd").of(get_tree())
	var context: Variant = asks.get("context") if asks != null else null
	var impressions: Variant = (context as Node).get("impressions") if is_instance_valid(context) else null
	var ladder: Variant = (impressions as Object).get("ladder_provider") if is_instance_valid(impressions) else null
	if not ladder is Callable or not (ladder as Callable).is_valid(): return false
	var rows: Variant = (ladder as Callable).call(id)
	var row: Variant = (rows as Dictionary).get("friendship") if rows is Dictionary else null
	return row is Dictionary and int((row as Dictionary).get("level", 0)) >= FRIEND_LEVEL
