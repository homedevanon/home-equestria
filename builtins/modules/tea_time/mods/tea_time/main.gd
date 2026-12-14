extends Node
## Tea Time. When a pony offers Anon tea (or he asks her for some) and he says yes, he really gets a
## cup: once they are both inside the same house she takes a moment to brew it, then hands him a
## cup of her own kind of tea (teas.gd) and a cup of her own appears in front of her, on a table if
## there is one. He drinks it like any drink (VR: tilt to the mouth; desktop: hold left-click).
## The empty cup goes back to her (click her, or hold it out to her in VR) or, set down anywhere,
## is cleared away. Her cup goes when Anon leaves the house.
## The pony's offer and Anon's answer are read from the conversation director's `reply` and
## `transcript` signals (the model has no tag for tea). The teas are data:
## merge/world/food/definitions.json, models from tools/tea_time/make_tea_scenes.gd.

const MOD := "tea_time"
const TEAS := preload("res://mods/tea_time/teas.gd")
const MODELS := "res://mods/tea_time/models/teacup_%s.scn"
const HOUSE := preload("res://world/buildings/house_interior.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")

## An offer (or his request) waits this long for his yes (or her agreement).
const OFFER_WAIT := 120.0
## Agreed tea waits this long for the two of them to be inside the same house.
const AGREED_WAIT := 900.0
## Brewing, once both are inside (user 2026-11-14: a short pause, 10-20 s).
const BREW_MIN := 10.0
const BREW_MAX := 20.0
## Anon must be this close to her to be handed the cup (same house as well).
const HAND_REACH := 4.0
## An empty cup set down is cleared away after this many seconds.
const CLEAR_AFTER := 3.0
const NEAR_TALK := 7.0
const GIVE_REACH := 3.0         # desktop: looking at her from this close with the empty cup
const GIVE_AIM := 0.6
const VR_GIVE_REACH := 0.8      # VR: the empty cup held this close to her head

## Her words: "tea" with one of these is an offer. His words: "tea" with one of these is a request.
const OFFERS := ["would you like", "care for", "fancy", "how about", "shall i", "let me", "i'll make", "i will make",
	"i'll put", "i'll brew", "kettle", "brew", "pour", "a cup", "some tea", "join me", "come in", "stay for", "have some", "?"]
const REQUESTS := ["can i", "could i", "may i", "could you", "can you", "would you", "i'd like", "i would like", "i'd love",
	"i would love", "please", "make me", "have some", "some tea", "a cup", "love some", "love a"]
## Yes / no, from the first list that matches (as in raritys_cave).
const SAYS_YES := ["no problem", "of course", "why not", "i'd love", "i would love", "love to", "love some", "love a",
	"that sounds", "sounds lovely", "sounds good", "sounds great", "please", "absolutely", "definitely", "certainly",
	"yes", "yeah", "yep", "yup", "sure", "okay", "ok", "alright", "all right", "coming right up", "right away", "kettle"]
const SAYS_NO := ["no thanks", "no thank you", "not today", "not right now", "maybe later", "rather not", "can't", "cannot",
	"sorry", "no", "nope", "nah", "i'm fine", "im fine", "i'm good", "im good", "i'll pass", "pass"]

var inventory: Node
var _game: Node
var _director: Node
var _root: Node3D               # her cups hang under this
## pony id -> {"stage": "offered"|"asked"|"agreed", "at": seconds, "due": seconds or -1}
var _pending := {}
## Her cups: [{"pony", "node", "house"}]
var _cups: Array = []
var _set_down := {}             # token of an empty cup set down -> seconds when seen
var _tick := 0.0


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
	_root = Node3D.new()
	_root.name = "TeaTimeCups"
	add_child(_root)
	_listen(game.get("director") as Node)
	set_physics_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)


func _exit_tree() -> void:
	_clear()


func _clear() -> void:
	_listen(null)
	if is_instance_valid(_root): _root.queue_free()
	_root = null
	_pending = {}
	_cups = []
	_set_down = {}


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


# --- listening ------------------------------------------------------------------------------------

func _listen(director: Node) -> void:
	if is_instance_valid(_director):
		if _director.is_connected("transcript", _on_transcript): _director.disconnect("transcript", _on_transcript)
		if _director.is_connected("reply", _on_reply): _director.disconnect("reply", _on_reply)
	_director = director if is_instance_valid(director) and director.has_signal("transcript") and director.has_signal("reply") else null
	if _director != null:
		_director.connect("transcript", _on_transcript)
		_director.connect("reply", _on_reply)


## A pony spoke: an offer of tea, or her answer to Anon asking for some.
func _on_reply(id: String, text: String) -> void:
	if not _near_anon(id): return
	var words := _clean(text)
	var row: Dictionary = _pending.get(id, {})
	if str(row.get("stage", "")) == "asked":
		var answer := _answer(words)
		if answer == "yes" or (answer == "" and (" tea " in words)):
			_agree(id, "she said yes to his asking")
			return
		if answer == "no":
			_pending.erase(id)
			return
	if str(row.get("stage", "")) == "agreed": return
	if (" tea " in words) and _has_any(words, OFFERS):
		_pending[id] = {"stage": "offered", "at": _now(), "due": -1.0}
		print("[tea_time] %s offered tea: %s" % [id, text.left(70)])


## Anon spoke; whom to is settled by the director in the same call, so it is read a moment later.
func _on_transcript(text: String) -> void:
	call_deferred("_heard", text)


func _heard(text: String) -> void:
	if not is_instance_valid(_director): return
	var id := str(_director.get("_current"))
	if id.is_empty() or not _near_anon(id): return
	var words := _clean(text)
	var row: Dictionary = _pending.get(id, {})
	var stage := str(row.get("stage", ""))
	if stage == "offered" and _now() - float(row.at) <= OFFER_WAIT:
		match _answer(words):
			"yes": _agree(id, "he said yes")
			"no": _pending.erase(id)
		return
	if stage != "agreed" and (" tea " in words) and _has_any(words, REQUESTS):
		_pending[id] = {"stage": "asked", "at": _now(), "due": -1.0}
		print("[tea_time] Anon asked %s for tea: %s" % [id, text.left(70)])


func _agree(id: String, why: String) -> void:
	_pending[id] = {"stage": "agreed", "at": _now(), "due": -1.0}
	print("[tea_time] tea with %s (%s): %s" % [id, why, TEAS.KINDS[TEAS.slug_for(id)].name])


static func _clean(text: String) -> String:
	var clean := ""
	for character in text.to_lower().replace("’", "'"):
		clean += character if (character >= "a" and character <= "z") or character == "'" or character == "?" else " "
	return " " + " ".join(clean.replace("?", " ? ").split(" ", false)) + " "


static func _has_any(words: String, phrases: Array) -> bool:
	for phrase: String in phrases:
		if (" %s " % phrase) in words: return true
	return false


static func _answer(words: String) -> String:
	for phrase: String in SAYS_YES:
		if (" %s " % phrase) in words: return "yes"
	for phrase: String in SAYS_NO:
		if (" %s " % phrase) in words: return "no"
	return ""


# --- brewing and handing over --------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_vr_give_back()
	_tick -= delta
	if _tick > 0.0: return
	_tick = 0.5
	_brew()
	_clear_set_down()
	_clear_cups()


## Agreed tea: once she and Anon are inside the same house a brewing pause starts (it starts again if
## either steps out); when it is over and he is close, she hands him the cup.
func _brew() -> void:
	for id: String in _pending.keys():
		var row: Dictionary = _pending[id]
		var age := _now() - float(row.at)
		if str(row.stage) != "agreed":
			if age > OFFER_WAIT: _pending.erase(id)
			continue
		if age > AGREED_WAIT:
			_pending.erase(id)
			print("[tea_time] %s's tea went cold: they never got inside together" % id)
			continue
		var actor := _pony(id)
		var player := _player_point()
		var house: Node3D = HOUSE.at(get_tree(), actor.global_position) if actor != null else null
		if house == null or not player.is_finite() or HOUSE.at(get_tree(), player) != house:
			row.due = -1.0
			continue
		if float(row.due) < 0.0:
			row.due = _now() + randf_range(BREW_MIN, BREW_MAX)
			print("[tea_time] %s is brewing tea" % id)
			continue
		if _now() < float(row.due) or player.distance_to(actor.global_position) > HAND_REACH: continue
		if _serve(id, actor, house): _pending.erase(id)


func _serve(id: String, actor: Node3D, house: Node3D) -> bool:
	var item := TEAS.item_for(id)
	var store: Variant = inventory.get("inventory") if is_instance_valid(inventory) else null
	if store == null or int(store.call("grant", item, 1)) < 0:
		print("[tea_time] no room in Anon's briefcase for the tea")
		return false
	var where := "hand" if _to_hand(item) else "briefcase"
	_place_her_cup(id, actor, house)
	print("[tea_time] %s served Anon %s (%s)" % [id, TEAS.KINDS[TEAS.slug_for(id)].name, where])
	var director: Variant = _game.get("director")
	if is_instance_valid(director) and (director as Node).has_method("told_paid"):
		(director as Node).call("told_paid", id, "You just brewed tea and handed Anon a cup of your %s; a cup of your own sits in front of you." % TEAS.KINDS[TEAS.slug_for(id)].name)
	return true


## `item` from the briefcase into Anon's hand (desktop: his hand; VR: right, else left). What that
## hand held goes back into the briefcase first. False when no hand can take it now.
func _to_hand(item: String) -> bool:
	var store: Variant = inventory.get("inventory")
	var index := -1
	var slots: Variant = store.get("slots") if store != null else null
	if slots is Array:
		for i in (slots as Array).size():
			var slot: Variant = slots[i]
			if slot is Dictionary and ITEM_CATALOG.canonical(str((slot as Dictionary).get("id", ""))) == item:
				index = i
				break
	if index < 0: return false
	var sides: Array = ["desktop"] if bool(inventory.get("_desktop")) else ["right", "left"]
	for side: String in sides:
		var pose := Transform3D.IDENTITY
		if side == "desktop":
			var eye: Camera3D = inventory.get("camera") as Camera3D
			if eye != null: pose = eye.global_transform
		else:
			var sample: Dictionary = inventory.call("hand_sample", side)
			if not bool(sample.get("active", false)): continue
			pose = sample.pose
		var held: Variant = inventory.get("held")
		if held is Dictionary and (held as Dictionary).has(side) and inventory.has_method("_return_held"):
			inventory.call("_return_held", side)
		if inventory.has_method("hand_busy") and bool(inventory.call("hand_busy", side)): continue
		if bool(inventory.call("take_slot", side, index, pose, false)): return true
	return false


# --- her cup --------------------------------------------------------------------------------------

## A cup of her tea in front of her: on a table within reach if there is one, else on the floor.
func _place_her_cup(id: String, actor: Node3D, house: Node3D) -> void:
	for cup: Dictionary in _cups:
		if str(cup.pony) == id and is_instance_valid(cup.node): return
	var scene := load(MODELS % TEAS.slug_for(id)) as PackedScene
	if scene == null or not is_instance_valid(_root): return
	var cup: Node3D = scene.instantiate()
	_root.add_child(cup)
	cup.global_transform = Transform3D(Basis(Vector3.UP, randf() * TAU), _cup_spot(actor))
	_cups.append({"pony": id, "node": cup, "house": house})


## The highest flat spot 0.4-1.2 m above her floor in front of her (a table), else the floor 0.5 m
## ahead of her.
func _cup_spot(actor: Node3D) -> Vector3:
	var space := actor.get_world_3d().direct_space_state
	var forward := -actor.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.01 else Vector3.FORWARD
	var floor_y := actor.global_position.y
	var best := Vector3.INF
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1
	query.exclude = [actor.get_rid()] if actor is CollisionObject3D else []
	for along: float in [0.5, 0.8, 1.1]:
		for side: float in [0.0, -0.35, 0.35]:
			var p := actor.global_position + forward * along + forward.cross(Vector3.UP) * side
			query.from = Vector3(p.x, floor_y + 1.4, p.z)
			query.to = Vector3(p.x, floor_y + 0.3, p.z)
			var hit := space.intersect_ray(query)
			if hit.is_empty() or (hit.normal as Vector3).y < 0.9: continue
			var at: Vector3 = hit.position
			if at.y - floor_y >= 0.4 and at.y - floor_y <= 1.2 and (not best.is_finite() or at.y > best.y): best = at
	if best.is_finite(): return best + Vector3(0.0, 0.002, 0.0)
	return Vector3(actor.global_position.x, floor_y, actor.global_position.z) + forward * 0.5


## Her cup is cleared away once Anon has left that house.
func _clear_cups() -> void:
	var player := _player_point()
	var here: Node3D = HOUSE.at(get_tree(), player) if player.is_finite() else null
	for i in range(_cups.size() - 1, -1, -1):
		var cup: Dictionary = _cups[i]
		if not is_instance_valid(cup.node) or here != cup.house:
			if is_instance_valid(cup.node): (cup.node as Node).queue_free()
			_cups.remove_at(i)


# --- the empty cup ----------------------------------------------------------------------------------

static func _is_empty_cup(id: String) -> bool:
	return id.begins_with("food-empty:tea-")


func _held_id(side: String) -> String:
	var item := _held_item(side)
	return "" if item == null else ITEM_CATALOG.canonical(str(item.get_meta("item_id", "")))


func _held_item(side: String) -> Node:
	if not is_instance_valid(inventory): return null
	var held: Variant = inventory.get("held")
	if not held is Dictionary or not (held as Dictionary).has(side): return null
	var item: Variant = held[side]
	return item as Node if is_instance_valid(item) else null


## An empty teacup set down anywhere is cleared away a moment later.
func _clear_set_down() -> void:
	if not is_instance_valid(inventory): return
	var loose: Variant = inventory.get("loose")
	var store: Variant = inventory.get("inventory")
	if not loose is Dictionary or store == null: return
	var seen := {}
	for token: Variant in (loose as Dictionary).keys():
		var item: Variant = loose[token]
		if not is_instance_valid(item) or not _is_empty_cup(ITEM_CATALOG.canonical(str((item as Node).get_meta("item_id", "")))): continue
		var held: Variant = inventory.get("held")
		if held is Dictionary and (held as Dictionary).values().has(item): continue
		seen[token] = true
		if not _set_down.has(token):
			_set_down[token] = _now()
		elif _now() - float(_set_down[token]) >= CLEAR_AFTER and bool(store.call("consume", str(token))):
			(loose as Dictionary).erase(token)
			(item as Node).queue_free()
			_set_down.erase(token)
			print("[tea_time] the empty cup was cleared away")
	for token: Variant in _set_down.keys():
		if not seen.has(token): _set_down.erase(token)


## The held empty cup goes back to her.
func _give_back(side: String, item: Node, to: String) -> bool:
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
	if inventory.has_method("_haptic") and side != "desktop": inventory.call("_haptic", side)
	print("[tea_time] Anon gave %s the empty cup back" % to)
	return true


func _vr_give_back() -> void:
	if not _available() or bool(inventory.get("_desktop")): return
	for side: String in ["left", "right"]:
		if not _is_empty_cup(_held_id(side)): continue
		var item := _held_item(side) as Node3D
		for id: String in _live_ids():
			var actor := _pony(id)
			if actor != null and item.global_position.distance_to(actor.global_position + Vector3(0.0, 1.0, 0.0)) <= VR_GIVE_REACH:
				_give_back(side, item, id)
				return


# --- desktop: look at her and click or press E --------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


func _aim_miss(point: Vector3, reach: float) -> float:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null: return INF
	var forward := -camera.global_basis.z
	var to := point - camera.global_position
	var along := to.dot(forward)
	if along <= 0.0 or to.length() > reach: return INF
	return (to - forward * along).length()


## The pony Anon looks at while holding an empty teacup, or "".
func _looked_pony() -> String:
	if not _available() or not bool(inventory.get("_desktop")) or not _is_empty_cup(_held_id("desktop")): return ""
	var best := ""
	var best_miss := GIVE_AIM
	for id: String in _live_ids():
		var actor := _pony(id)
		if actor == null: continue
		var miss := _aim_miss(actor.global_position + Vector3(0.0, 0.9, 0.0), GIVE_REACH)
		if miss < best_miss:
			best = id
			best_miss = miss
	return best


func interaction_hint() -> Dictionary:
	var id := _looked_pony()
	if id.is_empty(): return {}
	var actor := _pony(id)
	return {"target": actor, "point": actor.global_position + Vector3(0.0, 0.9, 0.0), "text": "Click / E · Give the cup back", "outline": null}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here (public for the playtest bridge).
func press() -> bool:
	var id := _looked_pony()
	if id.is_empty(): return false
	var item := _held_item("desktop")
	return item != null and _give_back("desktop", item, id)


## VR: nothing to grab (the cup is handed over and given back by holding it out).
func grab_offer(_side: String, _sample: Dictionary) -> Dictionary:
	return {}


func grab_take(_side: String, _offer: Dictionary, _sample: Dictionary) -> bool:
	return false


# --- helpers ----------------------------------------------------------------------------------------

func _live_ids() -> Array:
	var population: Variant = _game.get("population") if is_instance_valid(_game) else null
	var live: Variant = (population as Node).get("live") if is_instance_valid(population) else null
	return (live as Dictionary).keys() if live is Dictionary else []


func _pony(id: String) -> Node3D:
	var population: Variant = _game.get("population") if is_instance_valid(_game) else null
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(id) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


func _player_point() -> Vector3:
	var body: Variant = inventory.get("player_body") if is_instance_valid(inventory) else null
	return (body as Node3D).global_position if body is Node3D and is_instance_valid(body) else Vector3.INF


func _near_anon(id: String) -> bool:
	var actor := _pony(id)
	var player := _player_point()
	return actor != null and player.is_finite() and player.distance_to(actor.global_position) <= NEAR_TALK


## Testing (playtest bridge `call`): tea with `id` agreed now, as if she offered and he said yes.
func debug_agree(id: String) -> String:
	_agree(id, "debug")
	return "Tea with %s agreed: %s" % [id, TEAS.KINDS[TEAS.slug_for(id)].name]


func debug_state() -> Dictionary:
	var out := {"pending": _pending.duplicate(true), "cups": []}
	for cup: Dictionary in _cups:
		if is_instance_valid(cup.node): out.cups.append([cup.pony, (cup.node as Node3D).global_position])
	return out
