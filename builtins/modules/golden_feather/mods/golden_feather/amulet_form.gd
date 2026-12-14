extends Node
## The Changeling Amulet in Anon's own hooves: while it is in his briefcase, right-clicking its slot opens a menu (the
## game's pony creator, amulet_menu.gd) and he takes any shape a player can have: Anon, or Anonmare / Anonfilly /
## Anoncolt / Anonstallion as an earth pony, unicorn or pegasus, any eye colour. He changes inside the amulet's golden
## flame. The new shape is saved as the world's player form (the game puts it on again on load).
##
## The game only ever attaches a pony form once, as a world loads (player/pony_form.gd attach); it has no way back.
## Going back is done here: the pony driver and body are taken away, the player rig gets its human view and collision
## back (set_form_driver(null), set_body_capsule), and the ambience its human footsteps. Pony to pony = away, then on.
## Desktop only: in room-scale VR the game always plays as Anon.

const PLAYER_FORM := preload("res://world/life/player_form.gd")
const MENU := preload("res://mods/golden_feather/amulet_menu.gd")
const FLAME := preload("res://mods/golden_feather/flame.gd")
const BASE := "res://mods/golden_feather/"
const PONY_FORM_PATH := "res://player/pony_form.gd"
## 0.6.8 (user): changeling green, as the Queen Chrysalis mod's flame (its shader's own colours; gold until 0.6.7: 1.0, 0.42, 0.0 / 2.6, 2.0, 0.55)
const FLAME_GREEN := Vector3(0.0, 1.0, 0.03)
const CORE_GREEN := Vector3(0.0, 2.8, 0.4)

## Longest wait for the briefcase to shut before the menu opens.
const CASE_WAIT_S := 3.0

var amulet: Node
var busy := false
## Tests only: attaches a pony form in place of the game's player/pony_form.gd attach(game, form) (the real player pony
## can't be built headless).
var attach_with: Callable
## The rig's human collision capsule [radius, height], read while he is human (or from the player scene).
var _human_capsule: Array = []


func _game() -> Node:
	return amulet.get("mod").get("game") as Node if amulet != null and amulet.get("mod") != null else null


func world_ready() -> void:
	busy = false
	_remember_capsule()


## Why he can't change now, or "" if he can. `in_case`: asked from the open briefcase, which locks his controls itself.
func blocked(in_case := false) -> String:
	var game := _game()
	if not is_instance_valid(game): return "no world"
	if busy: return "You are already changing."
	if str(amulet.call("holder")) != "anon": return "The Changeling Amulet isn't yours."
	if game.get("xr_active") == true: return "The amulet won't change you in room-scale VR."
	var rig: Node = game.get("player")
	if not is_instance_valid(rig): return "no player"
	if rig.get("controls_locked") == true and not in_case: return "You can't change shape right now."
	if rig.get("flying") == true: return "Land first."
	if is_instance_valid(rig.get("seat") as Object): return "Stand up first."
	if game.get("player_sleeping") == true: return "You can't change shape while asleep."
	var driver := _driver()
	if driver != null and (driver.get("_seated") == true or driver.get("_on_balloon") == true or driver.get("_landing") == true): return "Stand still on the ground first."
	var inventory: Node = game.get("inventory")
	var held: Variant = inventory.get("held") if is_instance_valid(inventory) else null
	if held is Dictionary and not (held as Dictionary).is_empty(): return "Put away what you're holding first."
	return ""


func _driver() -> Node:
	return get_tree().get_first_node_in_group("player_pony_form") if is_inside_tree() else null


## The briefcase's right click on the amulet's slot.
func open_menu() -> void:
	var why := blocked(true)
	if not why.is_empty():
		_say(why)
		return
	var game := _game()
	var inventory: Node = game.get("inventory")
	var case: Variant = inventory.get("case") if is_instance_valid(inventory) else null
	busy = true
	await close_case(case)
	busy = false
	why = blocked()
	if not why.is_empty():
		_say(why)
		return
	busy = true
	var menu: Node = MENU.new()
	menu.name = "ChangelingAmuletMenu"
	game.add_child(menu)
	var form: Dictionary = await menu.call("run", game)
	if is_instance_valid(menu): menu.queue_free()
	busy = false
	if is_instance_valid(game) and game.get("xr_active") != true: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if form.is_empty() or not is_instance_valid(game) or game != _game(): return
	await change_to(form)


## 0.6.12: closes the briefcase and waits until it has really gone: its lid takes about a third of a second to shut,
## and only then (briefcase.gd `dismissed`) does the briefcase give Anon's controls back. 0.6.0-0.6.11 waited two frames,
## so in game the menu always found his controls still locked ("You can't change shape right now"). Gives up after 3 s.
func close_case(case: Variant) -> void:
	if not (case is Node) or not is_instance_valid(case) or not (case as Node).has_method("close"): return
	var node := case as Node
	if node is Node3D and not (node as Node3D).visible: return
	node.call("close")
	var waited := 0.0
	while is_instance_valid(node) and node is Node3D and (node as Node3D).visible and waited < CASE_WAIT_S:
		await get_tree().process_frame
		waited += get_process_delta_time()
	await get_tree().process_frame   # the briefcase's own dismissed handler has run: controls given back


## Change Anon's shape to `form` (player_form.gd's {kind: human} or {kind: pony, race, sex, age, eyes}), in the flame.
## Returns "" when done, else why not.
func change_to(form: Dictionary, effect := true) -> String:
	var why := blocked()
	if not why.is_empty(): return why
	if not PLAYER_FORM.valid(form): return "not a shape"
	var game := _game()
	var current := PLAYER_FORM.active(get_tree())
	if _same(current, form): return ""
	busy = true
	var flame: Node3D = null
	var rig: Node3D = game.get("player") as Node3D
	if effect and is_instance_valid(rig):
		flame = FLAME.new()
		flame.name = "ChangelingAmuletFlame"
		game.add_child(flame)
		flame.call("setup", BASE, _flame_body(rig))
		flame.call("tint", FLAME_GREEN, CORE_GREEN)
		flame.set("hold", true)
		await flame.peak
		if game != _game(): busy = false; return "the world closed"
	var result := _switch(game, form)
	if is_instance_valid(flame): flame.call("release")
	busy = false
	if result.is_empty():
		print("[golden_feather] the Changeling Amulet: Anon is now %s" % PLAYER_FORM.describe(PLAYER_FORM.active(get_tree())))
	else:
		push_warning("[golden_feather] the Changeling Amulet couldn't change Anon: " + result)
		_say("The amulet flickers, but nothing changes.")
	return result


static func _same(a: Dictionary, b: Dictionary) -> bool:
	if PLAYER_FORM.is_pony(a) != PLAYER_FORM.is_pony(b): return false
	if not PLAYER_FORM.is_pony(a): return true
	for key: String in ["race", "sex", "age", "eyes"]:
		if str(a.get(key, "")) != str(b.get(key, "")): return false
	return true


## What the flame rises round: his pony body if he has one, else the rig.
func _flame_body(rig: Node3D) -> Node3D:
	var driver := _driver()
	var avatar: Variant = driver.get("avatar") if driver != null else null
	return avatar as Node3D if avatar is Node3D and is_instance_valid(avatar) else rig


## The change itself, no effect. "" when done.
func _switch(game: Node, form: Dictionary) -> String:
	var rig: Node3D = game.get("player") as Node3D
	if not is_instance_valid(rig): return "no player"
	var driver := _driver()
	if driver != null: _take_pony_away(game, rig, driver)
	else: _remember_capsule()
	PLAYER_FORM.store(game, form)
	if not PLAYER_FORM.is_pony(form): return ""
	var attached: Node = null
	if attach_with.is_valid(): attached = attach_with.call(game, form) as Node
	else: attached = (load(PONY_FORM_PATH) as GDScript).call("attach", game, form) as Node
	if attached != null: return ""
	# The pony couldn't be made: he stays human, and so does the saved form.
	PLAYER_FORM.store(game, PLAYER_FORM.human())
	return "the pony body couldn't be made"


func _take_pony_away(game: Node, rig: Node3D, driver: Node) -> void:
	var avatar: Variant = driver.get("avatar")
	driver.remove_from_group("player_pony_form")
	if rig.has_method("set_form_driver"): rig.call("set_form_driver", null)
	var capsule := _human_capsule if _human_capsule.size() == 2 else _capsule_from_scene(rig)
	if capsule.size() == 2 and rig.has_method("set_body_capsule"): rig.call("set_body_capsule", float(capsule[0]), float(capsule[1]))
	# His pony body's footsteps were the ambience's; the human ones come back.
	var ambience: Node = game.get_node_or_null("Ambience")
	if ambience != null and "_has_stepper" in ambience:
		ambience.set("_has_stepper", false)
		var movement: Variant = ambience.get("_movement")
		if movement is Node and is_instance_valid(movement): (movement as Node).set_physics_process(true)
	if driver.get_parent() != null: driver.get_parent().remove_child(driver)
	driver.queue_free()
	if avatar is Node and is_instance_valid(avatar):
		if (avatar as Node).get_parent() != null: (avatar as Node).get_parent().remove_child(avatar)
		(avatar as Node).queue_free()


func _remember_capsule() -> void:
	var game := _game()
	var rig: Node = game.get("player") if is_instance_valid(game) else null
	if not is_instance_valid(rig) or _driver() != null: return
	var col := rig.get_node_or_null("Collision") as CollisionShape3D
	if col != null and col.shape is CapsuleShape3D:
		_human_capsule = [(col.shape as CapsuleShape3D).radius, (col.shape as CapsuleShape3D).height]


static func _capsule_from_scene(rig: Node) -> Array:
	if rig.scene_file_path.is_empty() or not ResourceLoader.exists(rig.scene_file_path): return []
	var packed := load(rig.scene_file_path) as PackedScene
	var state := packed.get_state() if packed != null else null
	if state == null: return []
	for i in state.get_node_count():
		if str(state.get_node_name(i)) != "Collision": continue
		for p in state.get_node_property_count(i):
			if str(state.get_node_property_name(i, p)) == "shape":
				var shape: Variant = state.get_node_property_value(i, p)
				if shape is CapsuleShape3D: return [(shape as CapsuleShape3D).radius, (shape as CapsuleShape3D).height]
	return []


func _say(text: String) -> void:
	var game := _game()
	var inventory: Node = game.get("inventory") if is_instance_valid(game) else null
	var bar: Variant = inventory.get("hotbar") if is_instance_valid(inventory) else null
	if bar is Node and (bar as Node).has_method("set_message"): (bar as Node).call("set_message", text)
	print("[golden_feather] the Changeling Amulet: %s" % text)
