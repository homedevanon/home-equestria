extends Node
## Pinkie's Cupcakes. Sugarcube Corner's kitchen gets the user's own oven, with a door that opens
## (models/oven.glb + oven_door.glb, in place of the game's code-built BakeryOven).
## Now and then Pinkie writes Anon a short letter asking him to come by (a favour, reward "thanks",
## so the game never pays automatically) and waits in the kitchen. Then the two of them bake:
##   1. flour, sugar, eggs and butter stand on the back worktop: carry each one to the mixing bowl
##      on the oven's stovetop and tip it in;
##   2. stir the bowl (STIRS clicks) until it is batter;
##   3. carry the bowl to the cupcake tray and pour the batter in;
##   4. carry the tray to the oven: it bakes for BAKE_MINUTES in-game minutes;
##   5. take the baked tray out and set it down on the stovetop;
##   6. carry the piping bag to the tray and frost the cupcakes;
##   7. take two cupcakes (the game's own food:cupcake). Pinkie is told and offers a few bits from
##      her purse; her AI only pays ([pay_player]) if he accepts.
## Everything Anon carries is a held item (merge/world/food/definitions.json, tagged "tool" in
## merge/world/inventory/item_tags.json so it cannot be gifted, eaten or sold). Each step swaps the
## item in his hand for its next form, or takes it from him. Anything he puts away or drops and loses
## shows up again where it started. The favour's notebook words: merge/world/mechanics/data/events.json.

const MOD := "pinkie_cupcakes"
const MODELS := "res://mods/pinkie_cupcakes/models/%s.glb"
const PINKIE := "pinkie_pie"
const FAVOUR := "event:pinkie_cupcakes"
const FAVOUR_WHY := "she needs an extra pair of hooves in the Sugarcube Corner kitchen"
const FAVOUR_HOURS := 24.0
## What she offers when it is done, at most (less if her purse is lighter).
const OFFER_BITS := 10
## Cupcakes Anon keeps (user 2026-11-15: two).
const KEEP := 2
const CUPCAKE := "food:cupcake"
## In-game minutes in the oven (user 2026-11-15: ten).
const BAKE_MINUTES := 10.0
const STIRS := 3

## When she asks: any season, on a day that rolls under ASK_CHANCE, at least COOLDOWN_DAYS after
## the last time, from ASK_HOUR in the morning.
const ASK_CHANCE := 0.2         # user 2026-11-17: 20% (was 25%)
const COOLDOWN_DAYS := 6
const ASK_HOUR := 7.0

## The held items, by what they are.
const FLOUR := "food:pinkie-flour"
const SUGAR := "food:pinkie-sugar"
const EGGS := "food:pinkie-eggs"
const BUTTER := "food:pinkie-butter"
const BOWL := "food:pinkie-batter-bowl"
const TRAY_BATTER := "food:pinkie-tray-batter"
const TRAY_BAKED := "food:pinkie-tray-baked"
const PIPING := "food:pinkie-piping-bag"
const ITEMS := [FLOUR, SUGAR, EGGS, BUTTER, BOWL, TRAY_BATTER, TRAY_BAKED, PIPING]
## The four ingredients, in save order: item, model, word.
const INGREDIENTS := [
	[FLOUR, "flour_bag", "flour"],
	[SUGAR, "sugar_jar", "sugar"],
	[EGGS, "egg_carton_open", "eggs"],
	[BUTTER, "butter", "butter"],
]

## The kitchen (world/buildings/sugarcube/bakery_room.gd, kitchen_details.gd), in BakeryRoom space:
## FLOOR 0.90, the back wall at z -3.95. The back worktop's top is at 1.8375.
const ROOM_PATH := "Zones/PonyvilleTown/sugarcube_corner/BakeryRoom"
const WORKTOP_Y := 1.8375
## The ingredients beside the preparation board (it covers x -3.82..-3.14 on the right worktop).
const INGREDIENT_AT := [Vector3(-2.95, WORKTOP_Y, -3.60), Vector3(-4.00, WORKTOP_Y, -3.60), Vector3(-2.95, WORKTOP_Y, -3.25), Vector3(-4.00, WORKTOP_Y, -3.25)]
## On the oven's stovetop, in the oven's own frame (models/oven.glb: origin floor centre, front +Z;
## the body's top at y 0.91, the burners' at 0.942 over x -0.385..0.385). The cake table keeps its pie.
const BOWL_AT := Vector3(-0.25, 0.942, 0.0)
const TRAY_AT := Vector3(0.22, 0.942, 0.0)
const PIPING_AT := Vector3(-0.50, 0.91, 0.22)
## Pinkie waits in the aisle beside the oven (BakeryRoom space), facing the stovetop.
const WAIT_AT := Vector3(-4.55, 0.90, -2.30)
const FACE_AT := Vector3(0.0, 0.95, 0.0)    # oven frame
## Pinkie talks Anon through a few of the steps (not all): the stage it starts, and what to say.
const CUES := {
	"stir": "Anon just tipped the last ingredient into the mixing bowl. Cheer him on to stir it now, something like \"Okay, now stir, stir, stir!\"",
	"batter": "Anon just finished stirring: the bowl is smooth cupcake batter. Excitedly tell him to pour it into the cupcake tray next.",
	"baking": "Anon just put the tray of batter in the oven. Tell him now they wait about ten minutes, and you can't wait!",
	"frost": "The tray of baked cupcakes is out of the oven and set down on the stovetop. Tell Anon it's time for the best part: frosting them with the piping bag!",
}

## oven.glb: DoorHinge is where the door's origin sits closed; it swings down about its own X axis.
const DOOR_OPEN := 1.45          # radians, the top falling toward the room
const DOOR_SPEED := 2.2          # radians a second
const DOOR_HOLD := 2.5           # seconds the door stays open after the tray goes in or out
const SHOW_DISTANCE := 60.0
const FADE_MARGIN := 2.0

const REACH := 2.2               # desktop, from the camera to a thing
const AIM := 0.22                # how far off the look line still counts
const VR_REACH := 0.32           # VR, from a held thing (or the grip) to its target

const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
const FACTS := preload("res://world/mechanics/facts.gd")
const ASKS := preload("res://world/mechanics/asks/asks.gd")
const LEDGER := preload("res://world/mechanics/ledger.gd")
const ITEM_CATALOG := preload("res://world/inventory/item_catalog.gd")
const DEV := preload("res://world/dev_tools.gd")
const ESSENCE := preload("res://world/life/essence.gd")
const LIFE_CORE := preload("res://world/life/living_world.gd")
const LETTER_POST := preload("res://world/letters/letter_post.gd")
const LETTER_STORE := preload("res://world/letters/letter_store.gd")
const STATIC_MERGE := preload("res://world/buildings/static_mesh_merge.gd")
## Pinkie waits in the kitchen from the letter until the cupcakes are done (or the favour runs
## out); RELEASE_AFTER seconds later she goes back to her day and the kitchen is tidied.
const OWNER := "pinkie_cupcakes:"
const ENCOUNTER := "pinkie_cupcakes:%s"
const RELEASE_AFTER := 45.0
const WAIT_REASON := "Waiting in the Sugarcube Corner kitchen to bake cupcakes with Anon"
const LETTER_TEXT := "Dear Anon!!!\nCan you come over to Sugarcube Corner? I need an extra pair of hooves in the kitchen and it's SUPER important!\nSee you soon!!!\nLove, Pinkie Pie"
const ENCOUNTER_KNOWS := "You have a huge cupcake order to fill and you can't bake that many on your own, so you wrote Anon a short, excited letter asking him to come to Sugarcube Corner because you need an extra pair of hooves in the kitchen. He doesn't know what it's for yet. When he comes, or asks what you need, tell him it's a cupcake emergency and explain the steps cheerfully: the flour, sugar, eggs and butter are on the back worktop; he carries each one to the mixing bowl on top of the oven (the stovetop) and tips it in, stirs the bowl until it's batter, pours the batter into the cupcake tray, puts the tray in the oven for ten minutes, takes it out and sets it on the stovetop, then frosts the cupcakes with the piping bag. Tell him he gets to keep two cupcakes for himself. You wait in the kitchen with him, chatting and cheering him on."

## The grab router (world/inventory/grab_router.gd) only asks providers whose `inventory` is the player's.
var inventory: Node
var _game: Node
var _room: Node3D               # the game's BakeryRoom
var _kitchen: Node3D            # every node this mod places, in the room's space
var _oven: Node3D
var _door: Node3D
var _door_angle := 0.0
var _door_open_for := 0.0
var _oven_tray: Node3D          # the tray in the oven: "batter" and "baked" children
var _props := {}                # "ingredient_N", "bowl_empty", "bowl_batter", "tray_empty", "tray_batter", "tray_baked", "tray_frosted", "piping" -> Node3D
var _retry := 0.0
var _vr_check := 0.0
var _release_in := -1.0


func _ready() -> void:
	add_to_group("grab_providers")
	add_to_group("interaction_hint_sources")
	Mods.world_ready.connect(_on_world)
	Mods.world_closed.connect(_on_closed)
	set_physics_process(false)
	set_process(false)
	if Mods.game != null: _on_world(Mods.game)


func _on_world(game: Node) -> void:
	_clear()
	_game = game
	inventory = game.get("inventory") as Node
	_retry = 0.0
	set_physics_process(true)
	set_process(true)


func _on_closed(_game_node: Node) -> void:
	_clear()
	_game = null
	inventory = null
	set_physics_process(false)
	set_process(false)


func _exit_tree() -> void:
	# Switched off mid-game: Pinkie gets her day back and the game's oven comes back.
	if is_instance_valid(_game) and _game.is_inside_tree(): _release_pinkie()
	if is_instance_valid(_room) and _room.is_inside_tree(): _remerge(_room, true)
	_clear()


func _clear() -> void:
	if is_instance_valid(_kitchen): _kitchen.queue_free()
	_kitchen = null
	_room = null
	_oven = null
	_door = null
	_oven_tray = null
	_props = {}
	_door_angle = 0.0
	_door_open_for = 0.0


func _state() -> Dictionary:
	return Mods.state(MOD)


func _today() -> int:
	return int(FACTS.clock().day)


func _hours() -> float:
	return float(FACTS.clock().hours)


## In-game hours since day 0, for the oven's timer.
func _clock_hours() -> float:
	return float(_today()) * 24.0 + _hours()


func _active() -> bool:
	return bool(_state().get("active", false))


## Where the baking is: "" (no favour), "mix", "stir", "batter", "tray", "baking", "baked",
## "carry_baked", "frost", "frosted", "done".
func _stage() -> String:
	return str(_state().get("stage", ""))


func _set_stage(stage: String) -> void:
	_state()["stage"] = stage
	Mods.save_changed()
	_update_props()
	print("[pinkie_cupcakes] step: ", stage)
	if CUES.has(stage): _cue(stage)


## Pinkie says a short line for the step just begun, in her own voice and words (the game speaks only
## generated lines). Dropped if Anon has already moved on to another step before she gets to it.
func _cue(stage: String) -> void:
	var director: Node = _game.get("director") as Node if is_instance_valid(_game) else null
	if director == null or not director.has_method("queue_generated_intent"): return
	var key := "pinkie_cupcakes:cue:%s:%s" % [str(_state().get("ask_id", "")), stage]
	var purpose := str(CUES[stage]) + " Speak to Anon in character, one or two short, bubbly sentences."
	director.call("queue_generated_intent", PINKIE, purpose, key, func() -> bool: return _stage() == stage, Callable(), true)


func _added() -> Array:
	var state := _state()
	if not state.get("added") is Array: state["added"] = []
	return state.added


## Once a second: place the oven and the kitchen things (the room must be loaded), roll the day,
## keep the favour, the oven timer and Pinkie in step. In VR, held things near a target are
## checked more often.
func _physics_process(delta: float) -> void:
	if not is_instance_valid(_game) or not _game.is_inside_tree(): return
	_vr_check -= delta
	if _vr_check <= 0.0:
		_vr_check = 0.2
		_vr_check_hands()
	_retry -= delta
	if _retry > 0.0: return
	_retry = 1.0
	if not _keep_kitchen(): return
	_roll_day()
	_start_if_due()
	_check_favour()
	_check_oven()
	_check_lost()
	_keep_pinkie()


## The oven door swings smoothly.
func _process(delta: float) -> void:
	if not is_instance_valid(_door): return
	if _door_open_for > 0.0: _door_open_for -= delta
	var want := DOOR_OPEN if _door_open_for > 0.0 else 0.0
	if is_equal_approx(_door_angle, want): return
	_door_angle = move_toward(_door_angle, want, DOOR_SPEED * delta)
	_door.transform = Transform3D(_door.get_meta("closed_basis") as Basis * Basis(Vector3.RIGHT, _door_angle), _door.transform.origin)


# --- the kitchen ----------------------------------------------------------------------------------

## Finds the bakery room and places everything once (again if the room is rebuilt). False while it
## is not there yet.
func _keep_kitchen() -> bool:
	if is_instance_valid(_kitchen) and is_instance_valid(_room) and _room.is_inside_tree(): return true
	_clear()
	var room := _game.get_node_or_null(ROOM_PATH) as Node3D
	if room == null or not room.is_inside_tree(): return false
	var game_oven := room.get_node_or_null("BakeryOven") as Node3D
	if game_oven == null:
		push_warning("[pinkie_cupcakes] Sugarcube Corner has no BakeryOven; the kitchen was not set up")
		return false
	_room = room
	_kitchen = Node3D.new()
	_kitchen.name = "PinkieCupcakesKitchen"
	add_child(_kitchen)
	_kitchen.global_transform = room.global_transform
	_place_oven(game_oven)
	_place_props()
	if game_oven.visible: _remerge(room, false)
	_update_props()
	print("[pinkie_cupcakes] kitchen set up (oven at %s)" % _oven.global_position)
	return true


func _model(name: String) -> Node3D:
	var scene := load(MODELS % name) as PackedScene
	if scene == null:
		push_warning("[pinkie_cupcakes] no model " + name)
		return Node3D.new()
	return scene.instantiate() as Node3D


func _place_oven(game_oven: Node3D) -> void:
	_oven = _model("oven")
	_oven.name = "Oven"
	_kitchen.add_child(_oven)
	_oven.transform = game_oven.transform
	_far_fade(_oven)
	var hinge := _oven.find_child("DoorHinge", true, false) as Node3D
	_door = _model("oven_door")
	_door.name = "OvenDoor"
	_oven.add_child(_door)
	var hinge_at := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.058, 0.372))
	if hinge != null: hinge_at = _oven.global_transform.affine_inverse() * hinge.global_transform
	_door.transform = Transform3D(hinge_at.basis.orthonormalized(), hinge_at.origin)
	_door.set_meta("closed_basis", _door.transform.basis)
	_far_fade(_door)
	var spot := _oven.find_child("TraySpot", true, false) as Node3D
	_oven_tray = Node3D.new()
	_oven_tray.name = "OvenTray"
	_oven.add_child(_oven_tray)
	_oven_tray.position = (_oven.global_transform.affine_inverse() * spot.global_position) if spot != null else Vector3(0.0, 0.368, 0.05)
	for kind: String in ["batter", "baked"]:
		var tray := _model("cupcake_tray_" + kind)
		tray.name = kind
		_oven_tray.add_child(tray)
		_far_fade(tray)
	_oven_tray.visible = false


func _place_props() -> void:
	for index in INGREDIENTS.size():
		_prop("ingredient_%d" % index, str(INGREDIENTS[index][1]), INGREDIENT_AT[index])
	var stove := Transform3D(_oven.transform.basis.orthonormalized(), _oven.transform.origin)
	_prop("bowl_empty", "mixing_bowl_empty", stove * BOWL_AT, stove.basis)
	_prop("bowl_batter", "mixing_bowl_batter", stove * BOWL_AT, stove.basis)
	for kind: String in ["empty", "batter", "baked", "frosted"]:
		_prop("tray_" + kind, "cupcake_tray_" + kind, stove * TRAY_AT, stove.basis)
	_prop("piping", "piping_bag_frosting", stove * PIPING_AT, stove.basis)


func _prop(key: String, model: String, at: Vector3, basis := Basis.IDENTITY) -> void:
	var node := _model(model)
	node.name = key.to_pascal_case()
	_kitchen.add_child(node)
	node.transform = Transform3D(basis, at)
	node.visible = false
	_far_fade(node)
	_props[key] = node


## The point on a thing to look at or reach for: a little above its base.
func _point(key: String) -> Vector3:
	var node := _props.get(key) as Node3D
	if not is_instance_valid(node): return Vector3.INF
	var lift := 0.12 if key.begins_with("ingredient") or key == "piping" else 0.06
	return node.global_position + Vector3(0.0, lift, 0.0)


func _oven_point() -> Vector3:
	return _oven.global_transform * Vector3(0.0, 0.40, 0.42) if is_instance_valid(_oven) else Vector3.INF


func _bowl_key() -> String:
	return "bowl_batter" if _stage() == "batter" else "bowl_empty"


## Which things show, from the step (and what Anon is carrying).
func _update_props() -> void:
	if not is_instance_valid(_kitchen): return
	var stage := _stage()
	var on := not stage.is_empty()
	var added := _added()
	for index in INGREDIENTS.size():
		var id := str(INGREDIENTS[index][0])
		_show("ingredient_%d" % index, on and stage == "mix" and not added.has(index) and not _owns(id))
	_show("bowl_empty", on and stage != "batter")
	_show("bowl_batter", stage == "batter" and not _owns(BOWL))
	_show("tray_empty", stage in ["mix", "stir", "batter"])
	_show("tray_batter", stage == "tray" and not _owns(TRAY_BATTER))
	_show("tray_baked", stage == "frost")
	_show("tray_frosted", stage in ["frosted", "done"])
	_show("piping", stage == "frost" and not _owns(PIPING))
	if is_instance_valid(_oven_tray):
		_oven_tray.visible = stage in ["baking", "baked"]
		(_oven_tray.get_node("batter") as Node3D).visible = stage == "baking"
		(_oven_tray.get_node("baked") as Node3D).visible = stage == "baked"


func _show(key: String, visible: bool) -> void:
	var node := _props.get(key) as Node3D
	if is_instance_valid(node): node.visible = visible


## The game draws the room's furniture as a few merged meshes (static_mesh_merge.gd), its oven among
## them, before any mod runs. Takes that merge apart, hides (or shows again) the game's oven, and
## merges the room again; the room's draw-distance policy (interior_range.gd) gets the new meshes.
func _remerge(room: Node3D, show_game_oven: bool) -> void:
	var game_oven := room.get_node_or_null("BakeryOven") as Node3D
	if game_oven == null: return
	var interior: Node = null
	for sibling: Node in room.get_parent().get_children():
		if sibling.has_method("_apply_bakery_range"): interior = sibling
	var originals: Variant = interior.get("_range_originals") if interior != null else null
	for child: Node in room.get_children():
		if child is MeshInstance3D and str(child.name).begins_with("MergedRoom") and child.has_meta(STATIC_MERGE.META):
			if originals is Dictionary: (originals as Dictionary).erase(child)
			room.remove_child(child)
			child.queue_free()
	for node: Node in room.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.has_meta(STATIC_MERGE.META): continue
		mesh.remove_meta(STATIC_MERGE.META)
		mesh.visible = true
		if originals is Dictionary and (originals as Dictionary).has(mesh): mesh.visibility_range_end = float(originals[mesh])
	game_oven.visible = show_game_oven
	STATIC_MERGE.merge(room, [], [], "MergedRoom", STATIC_MERGE.town_shadow_floor(interior) if interior != null else 0.0)
	if originals is Dictionary:
		for key: Variant in (originals as Dictionary).keys():
			if not is_instance_valid(key): (originals as Dictionary).erase(key)
		for child: Node in room.get_children():
			if child is MeshInstance3D and str(child.name).begins_with("MergedRoom"): originals[child] = (child as MeshInstance3D).visibility_range_end
	if interior != null: interior.call("_apply_bakery_range", true)


# --- the day's roll and the favour ----------------------------------------------------------------

## Once a day, from ASK_HOUR: does Pinkie ask today?
func _roll_day() -> void:
	var today := _today()
	if int(_state().get("rolled_day", -1)) == today or _hours() < ASK_HOUR: return
	_state()["rolled_day"] = today
	var since := today - int(_state().get("last_ask", -1000))
	if not _active() and _stage().is_empty() and since >= COOLDOWN_DAYS and _friends_with_anon(PINKIE) and randf() < ASK_CHANCE:
		_state()["due_day"] = today
		print("[pinkie_cupcakes] Pinkie asks today (day %d)" % today)
	Mods.save_changed()


## Starts the favour once it is in the notebook. She may already have another favour open; then it
## waits, but only for today.
func _start_if_due() -> void:
	if not _state().has("due_day"): return
	if int(_state().due_day) != _today():
		_state().erase("due_day")
		Mods.save_changed()
		return
	if _active() or not _stage().is_empty(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var made := _ask_pinkie(asks)
	if bool(made.get("ok", false)): _begin(str(made.id))


## Her favour (source "letter": the game then sends no note of its own) and her letter.
func _ask_pinkie(asks: Node) -> Dictionary:
	var made: Dictionary = asks.create(PINKIE, FAVOUR, "thanks", FAVOUR_WHY, "letter", FAVOUR_HOURS)
	if bool(made.get("ok", false)): _send_letter()
	return made


## Her note goes into the post due now: Derpy drops it in Anon's mailbox, or swoops in and hands it
## to him while he has no home (world/letters/courier/letter_courier.gd).
func _send_letter() -> void:
	var post := LETTER_POST.find(get_tree())
	if post == null:
		push_warning("[pinkie_cupcakes] no letter post; Pinkie's letter was not sent")
		return
	var now := float(post.call("_now"))
	var id := LETTER_STORE.create(post.call("_context"), {"kind": "note", "from": PINKIE, "to": "player", "stationery": "plain",
		"status": "scheduled", "text": LETTER_TEXT, "written_at": now, "due_at": now, "gist": "asking him to come to Sugarcube Corner because she needs an extra pair of hooves in the kitchen", "ai": "fallback"})
	if id.is_empty(): return
	var context: Variant = post.call("_context")
	if context != null and (context as Node).has_method("record"):
		(context as Node).call("record", "letter_to_anon", "You wrote Anon a short note asking him to come to Sugarcube Corner because you need an extra pair of hooves in the kitchen.",
			[PINKIE], [PINKIE, "player"], "note:" + id)
	var courier: Variant = post.call("_courier")
	if courier != null: (courier as Node).call("schedule_drop", id, now)
	print("[pinkie_cupcakes] Pinkie sent Anon a letter (%s)" % id)


func _begin(ask_id: String) -> void:
	var state := _state()
	state.erase("due_day")
	state["active"] = true
	state["ask_id"] = ask_id
	state["last_ask"] = _today()
	state["added"] = []
	state["stirs"] = 0
	state.erase("bake_at")
	_release_in = -1.0
	_clear_items()
	_set_stage("mix")
	print("[pinkie_cupcakes] the cupcakes need baking; favour ", ask_id)


## The favour gone from the notebook without Anon finishing (expired, cancelled): the kitchen is
## tidied and Pinkie goes back to her day.
func _check_favour() -> void:
	if not _active(): return
	var asks := ASKS.of(get_tree())
	if asks == null: return
	var id := str(_state().get("ask_id", ""))
	for row: Dictionary in asks.open_rows():
		if str(row.id) == id: return
	_end()
	_tidy()
	print("[pinkie_cupcakes] the favour closed without Anon finishing")


func _end() -> void:
	var state := _state()
	state["active"] = false
	state.erase("ask_id")
	Mods.save_changed()


## Everything put away: no step, no held baking things, the oven empty.
func _tidy() -> void:
	var state := _state()
	state["stage"] = ""
	state["added"] = []
	state["stirs"] = 0
	state.erase("bake_at")
	Mods.save_changed()
	_clear_items()
	_update_props()


## The cupcakes are done: the favour closes (for her thanks, no automatic payment) and Pinkie hears
## it and offers to pay him.
func _done() -> void:
	var asks := ASKS.of(get_tree())
	var id := str(_state().get("ask_id", ""))
	_end()
	_set_stage("done")
	_release_in = RELEASE_AFTER
	if asks != null and not id.is_empty():
		var closed: Dictionary = asks._close(id, "done")
		if not closed.is_empty(): closed["outcome"] = "Anon helped Pinkie bake and frost a whole tray of cupcakes."
		var impressions: Variant = asks.context.get("impressions") if is_instance_valid(asks.context) else null
		if is_instance_valid(impressions): impressions.commit(PINKIE, {"friendship": 2}, "ask:" + id)
		if is_instance_valid(asks.facts):
			asks.facts.add("ask_done", {"actor": "player", "target": PINKIE, "ref": id},
				"Anon helped Pinkie Pie bake a tray of cupcakes at Sugarcube Corner.", [PINKIE, "player"])
	_offer_pay(asks)
	print("[pinkie_cupcakes] the cupcakes are done")


func _offer_pay(asks: Node) -> void:
	var purse := LEDGER.purse(asks.context, PINKIE) if asks != null and is_instance_valid(asks.context) else OFFER_BITS
	var offer := mini(OFFER_BITS, purse)
	var note := "Anon just finished baking and frosting a whole tray of cupcakes with you, the favour you asked him, and took his two cupcakes."
	if offer > 0:
		note += (" Thank him and offer him %d bits for his help. Only hand them over with [pay_player: %d]" +
			" if he accepts; if he turns the money down, respect that and do not pay him.") % [offer, offer]
	else:
		note += " Thank him; your purse is empty, so you cannot pay him today."
	_tell_pinkie(note)


func _tell_pinkie(note: String) -> void:
	var director: Variant = _game.get("director")
	if is_instance_valid(director) and (director as Node).has_method("told_paid"): (director as Node).call("told_paid", PINKIE, note)


## The oven's timer: done baking after BAKE_MINUTES in-game minutes.
func _check_oven() -> void:
	if _stage() != "baking": return
	if _clock_hours() - float(_state().get("bake_at", _clock_hours())) < BAKE_MINUTES / 60.0: return
	_set_stage("baked")
	_tell_pinkie("The oven timer just went off: the cupcakes in the oven are baked. Tell Anon they're ready to come out!")


## Something Anon was carrying is gone (put away, dropped somewhere): its thing shows again where it
## started. A lost baked tray turns up on the stovetop, ready to frost.
func _check_lost() -> void:
	if _stage() == "carry_baked" and not _owns(TRAY_BAKED):
		_set_stage("frost")
		return
	_update_props()


# --- the steps -------------------------------------------------------------------------------------

## What Anon can do right now with the thing `key` ("ingredient_N", "bowl", "tray", "piping",
## "oven", "table"), holding `held` (an item id, or "" for an empty hand). "" when nothing.
func _action(key: String, held: String) -> String:
	var stage := _stage()
	if stage.is_empty(): return ""
	match key:
		"bowl":
			if stage == "mix" and _ingredient_index(held) >= 0 and not _added().has(_ingredient_index(held)): return "add"
			if stage == "stir" and held.is_empty(): return "stir"
			if stage == "batter" and held.is_empty() and not _owns(BOWL): return "take_bowl"
		"tray":
			if stage == "batter" and held == BOWL: return "pour"
			if stage == "tray" and held.is_empty() and not _owns(TRAY_BATTER): return "take_tray"
			if stage == "frost" and held == PIPING: return "frost"
			if stage == "frosted" and held.is_empty(): return "take_cupcakes"
		"piping":
			if stage == "frost" and held.is_empty() and not _owns(PIPING): return "take_piping"
		"oven":
			if stage == "tray" and held == TRAY_BATTER: return "bake"
			if stage == "baking": return "wait"
			if stage == "baked" and held.is_empty(): return "take_baked"
		"table":
			if stage == "carry_baked" and held == TRAY_BAKED: return "set_down"
		_:
			if key.begins_with("ingredient_") and stage == "mix" and held.is_empty():
				var index := int(key.trim_prefix("ingredient_"))
				if not _added().has(index) and not _owns(str(INGREDIENTS[index][0])): return "take_ingredient"
	return ""


func _ingredient_index(id: String) -> int:
	for index in INGREDIENTS.size():
		if str(INGREDIENTS[index][0]) == id: return index
	return -1


## Does `action` on `key` with the thing in `side`'s hand. True when it did something.
func _do(action: String, key: String, side: String) -> bool:
	var item := _held_item(side)
	var did := false
	match action:
		"take_ingredient":
			did = _give(str(INGREDIENTS[int(key.trim_prefix("ingredient_"))][0]), side)
		"add":
			var index := _ingredient_index(_held_id(side))
			did = _consume_held(side, item)
			if did:
				_added().append(index)
				print("[pinkie_cupcakes] %s in the bowl (%d/%d)" % [INGREDIENTS[index][2], _added().size(), INGREDIENTS.size()])
				if _added().size() >= INGREDIENTS.size():
					_state()["stirs"] = 0
					_set_stage("stir")
				else:
					Mods.save_changed()
		"stir":
			_state()["stirs"] = int(_state().get("stirs", 0)) + 1
			did = true
			if int(_state().stirs) >= STIRS: _set_stage("batter")
			else: Mods.save_changed()
		"take_bowl": did = _give(BOWL, side)
		"pour":
			did = _consume_held(side, item)
			if did: _set_stage("tray")
		"take_tray": did = _give(TRAY_BATTER, side)
		"bake":
			did = _consume_held(side, item)
			if did:
				_state()["bake_at"] = _clock_hours()
				_door_open_for = DOOR_HOLD
				_set_stage("baking")
		"take_baked":
			did = _give(TRAY_BAKED, side)
			if did:
				_door_open_for = DOOR_HOLD
				_set_stage("carry_baked")
		"set_down":
			did = _consume_held(side, item)
			if did: _set_stage("frost")
		"take_piping": did = _give(PIPING, side)
		"frost":
			did = _consume_held(side, item)
			if did: _set_stage("frosted")
		"take_cupcakes":
			for i in KEEP: HAND_OVER.give_to_anon(inventory, CUPCAKE, side)
			did = true
			_done()
	if did:
		_update_props()
		if inventory.has_method("_haptic"): inventory.call("_haptic", side)
	return did


func _give(id: String, side: String) -> bool:
	return not HAND_OVER.give_to_anon(inventory, id, side).is_empty()


func _minutes_left() -> int:
	var left := BAKE_MINUTES - (_clock_hours() - float(_state().get("bake_at", _clock_hours()))) * 60.0
	return maxi(1, ceili(left))


func _hint_text(action: String, key: String) -> String:
	match action:
		"take_ingredient": return "Take the " + str(INGREDIENTS[int(key.trim_prefix("ingredient_"))][2])
		"add": return "Add the " + str(INGREDIENTS[_ingredient_index(_held_id("desktop"))][2])
		"stir": return "Stir the batter (%d/%d)" % [int(_state().get("stirs", 0)) + 1, STIRS]
		"take_bowl": return "Pick up the bowl of batter"
		"pour": return "Pour the batter into the tray"
		"take_tray": return "Pick up the cupcake tray"
		"bake": return "Put the tray in the oven"
		"wait": return "Baking... %d min left" % _minutes_left()
		"take_baked": return "Take the cupcakes out"
		"set_down": return "Set the tray down"
		"take_piping": return "Pick up the piping bag"
		"frost": return "Frost the cupcakes"
		"take_cupcakes": return "Take your %d cupcakes" % KEEP
		"busy": return "Put away what you're holding first"
	return ""


## Every thing Anon can work with now: [key, point].
func _targets() -> Array:
	var out: Array = []
	for index in INGREDIENTS.size(): out.append(["ingredient_%d" % index, _point("ingredient_%d" % index)])
	out.append(["bowl", _point(_bowl_key())])
	out.append(["tray", _point("tray_empty")])
	out.append(["table", _point("tray_empty")])
	out.append(["piping", _point("piping")])
	out.append(["oven", _oven_point()])
	return out


# --- held things ------------------------------------------------------------------------------------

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


func _held_item(side: String) -> Node:
	if not is_instance_valid(inventory): return null
	var held: Variant = inventory.get("held")
	if not held is Dictionary or not (held as Dictionary).has(side): return null
	var item: Variant = held[side]
	return item as Node if is_instance_valid(item) else null


## The item id in that hand ("" for an empty hand). Anything that is not a baking thing reads as
## "busy", so it never counts as an empty hand.
func _held_id(side: String) -> String:
	var item := _held_item(side)
	if item == null: return ""
	var id := ITEM_CATALOG.canonical(str(item.get_meta("item_id", "")))
	return id if id in ITEMS else "busy"


## The held item leaves Anon's hand for good (the same steps as a gift in hand_feeding.gd).
func _consume_held(side: String, item: Node) -> bool:
	if item == null: return false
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


## Every baking thing leaves Anon: from his hands, then the briefcase.
func _clear_items() -> void:
	if not is_instance_valid(inventory): return
	var held: Variant = inventory.get("held")
	if held is Dictionary:
		for side: String in (held as Dictionary).keys():
			if _held_id(side) in ITEMS: _consume_held(side, _held_item(side))
	var store: Variant = inventory.get("inventory")
	if store == null: return
	for id: String in ITEMS:
		if _owns(id): store.call("discard", id)


# --- desktop: look and click or press E -------------------------------------------------------------

func _available() -> bool:
	if not is_instance_valid(inventory) or not is_instance_valid(_kitchen): return false
	var body: Variant = inventory.get("player_body")
	if not is_instance_valid(body) or bool((body as Node).get("controls_locked")): return false
	if inventory.has_method("_quick_blocked") and bool(inventory.call("_quick_blocked")): return false
	return true


## How far off the look line `point` is, or INF when it is out of reach or behind.
func _aim_miss(point: Vector3) -> float:
	var camera: Camera3D = inventory.get("camera") as Camera3D
	if camera == null or not point.is_finite(): return INF
	var forward := -camera.global_basis.z
	var to := point - camera.global_position
	var along := to.dot(forward)
	if along <= 0.0 or to.length() > REACH: return INF
	return (to - forward * along).length()


## {"do": action, "key": key} for what Anon looks at, or {}. Holding something that is not for the
## baking, a thing that wants an empty hand reads "busy" (the hint says to put it away first).
func _desktop_action() -> Dictionary:
	if _stage().is_empty() or not _available() or not bool(inventory.get("_desktop")): return {}
	var held := _held_id("desktop")
	var best := {}
	var best_miss := AIM
	for row: Array in _targets():
		var action := _action(str(row[0]), held)
		if action.is_empty() and held == "busy" and not _action(str(row[0]), "").is_empty(): action = "busy"
		if action.is_empty(): continue
		var miss := _aim_miss(row[1] as Vector3)
		if miss < best_miss:
			best = {"do": action, "key": str(row[0]), "point": row[1]}
			best_miss = miss
	return best


func interaction_hint() -> Dictionary:
	if not is_instance_valid(inventory) or not bool(inventory.get("_desktop")): return {}
	var action := _desktop_action()
	if action.is_empty(): return {}
	var text := _hint_text(str(action.do), str(action.key))
	if not str(action.do) in ["wait", "busy"]: text = "Click / E · " + text
	return {"target": _kitchen, "point": action.point, "text": text, "outline": null}


func _unhandled_input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	pressed = pressed or (event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E)
	if pressed and press(): get_viewport().set_input_as_handled()


## What a desktop click / E does here. True when it did something.
## (Public so the playtest bridge can press it headless, where the mouse is never captured.)
func press() -> bool:
	var action := _desktop_action()
	if action.is_empty() or str(action.do) in ["wait", "busy"]: return false
	return _do(str(action.do), str(action.key), "desktop")


# --- VR: bring a held thing to its target, or reach in with an empty hand and squeeze the grip -----

func _vr_check_hands() -> void:
	if _stage().is_empty() or not _available() or bool(inventory.get("_desktop")): return
	for side: String in ["left", "right"]:
		var held := _held_id(side)
		if held.is_empty() or held == "busy": continue
		var item := _held_item(side) as Node3D
		if item == null: continue
		for row: Array in _targets():
			var action := _action(str(row[0]), held)
			if action.is_empty() or action == "wait": continue
			if item.global_position.distance_to(row[1] as Vector3) <= VR_REACH:
				_do(action, str(row[0]), side)
				return


func grab_offer(side: String, sample: Dictionary) -> Dictionary:
	if _stage().is_empty() or not _available() or bool(inventory.get("_desktop")): return {}
	if not bool(sample.get("active", false)) or not _held_id(side).is_empty(): return {}
	var pose: Transform3D = sample.get("pose", Transform3D.IDENTITY)
	var from: Vector3 = sample.get("grip_position", pose.origin)
	if not from.is_finite(): return {}
	var best := {}
	var best_distance := VR_REACH
	for row: Array in _targets():
		var action := _action(str(row[0]), "")
		if action.is_empty() or action == "wait": continue
		var distance := from.distance_to(row[1] as Vector3)
		if distance < best_distance:
			best = {"target": _kitchen, "point": row[1], "distance": distance, "text": side.capitalize() + " grip · " + _hint_text(action, str(row[0])), "do": action, "key": str(row[0])}
			best_distance = distance
	return best


func grab_take(side: String, offer: Dictionary, _sample: Dictionary) -> bool:
	if not offer.has("do"): return false
	return _do(str(offer.do), str(offer.key), side)


# --- Pinkie waits in the kitchen --------------------------------------------------------------------

func _keep_pinkie() -> void:
	if _release_in > 0.0:
		_release_in -= 1.0
		if _release_in <= 0.0:
			_release_pinkie()
			if not _active(): _tidy()
			return
	var wanted := _active() or _release_in > 0.0
	if not wanted:
		if _state().has("held") or _state().has("paused"): _release_pinkie()
		# A save from after the cupcakes were done but before the tidy-up.
		if _stage() == "done": _tidy()
		return
	if _active(): _state()["held"] = str(_state().get("ask_id", ""))
	var key := ENCOUNTER % str(_state().get("held", ""))
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters):
		var story := {
			"title": "baking cupcakes", "place": "the Sugarcube Corner kitchen",
			"participants": [PINKIE], "movers": {PINKIE: [OWNER]}, "hold": true,
			"knows": {PINKIE: [ENCOUNTER_KNOWS]},
			"commitment": {PINKIE: "Stay in the kitchen until the cupcakes are baked and frosted."},
			"allowed": "You stay in the Sugarcube Corner kitchen until the cupcakes are done. If Anon asks you to go somewhere, follow or sit, that waits until the cupcakes are finished.",
			"beats": []}
		if not bool((encounters as Node).call("active", key)):
			if _active(): (encounters as Node).call("begin", key, story)
		else:
			var row: Variant = ((encounters as Node).call("_store") as Dictionary).get(key)
			if row is Dictionary and (row as Dictionary).get("knows") != story.knows:
				for field: String in ["knows", "commitment", "allowed"]: (row as Dictionary)[field] = story[field]
				(encounters as Node).call("_changed")
	var spot := _kitchen.global_transform * WAIT_AT
	var actor := _pinkie()
	if actor != null:
		_lift_essence_pause()
		_walk_to_spot(actor, spot)
	elif _active():
		_park_essence(spot)


func _pinkie() -> Node3D:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population): return null
	var live: Variant = (population as Node).get("live")
	var row: Variant = (live as Dictionary).get(PINKIE) if live is Dictionary else null
	var actor: Variant = (row as Dictionary).get("actor") if row is Dictionary else null
	return actor as Node3D if is_instance_valid(actor) and actor is Node3D and (actor as Node3D).is_inside_tree() else null


func _walk_to_spot(actor: Node3D, spot: Vector3) -> void:
	actor.set_meta("event_placed", true)
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav == null: return
	var owner_now := str(nav.get("command_owner"))
	# Someone else steering her right now (a conversation turning her to Anon): leave it be.
	if not owner_now.is_empty() and not owner_now.begins_with(OWNER) and not owner_now.begins_with("ai:"): return
	if not owner_now.begins_with(OWNER):
		nav.call("stay")
		nav.set("command_owner", OWNER + PINKIE)
		nav.set("wander_enabled", false)
	var away := Vector2(actor.global_position.x - spot.x, actor.global_position.z - spot.z).length()
	if away > 0.8:
		if not bool(nav.get("_has_target")): nav.call("go_to", spot, 0)   # Gait.TROT
		nav.set("face_point", Vector3.INF)
	else:
		if bool(nav.get("_has_target")): nav.call("stay")
		nav.set("face_point", _oven.global_transform * FACE_AT if is_instance_valid(_oven) else Vector3.INF)


func _park_essence(spot: Vector3) -> void:
	var population: Variant = _game.get("population")
	if not is_instance_valid(population) or not ESSENCE.unloaded(population, PINKIE): return
	var resident := ESSENCE.record(population, PINKIE)
	if resident.is_empty(): return
	var core: RefCounted = ESSENCE.core(population)
	if not _state().has("paused"):
		ESSENCE.leave_outing(population, PINKIE, WAIT_REASON)
		if core != null and not bool(resident.get("paused", false)):
			core.pause_resident(PINKIE, true, WAIT_REASON)
			_state()["paused"] = true
			Mods.save_changed()
	resident.position = LIFE_CORE.vector(spot)
	resident.last_reason = WAIT_REASON


func _lift_essence_pause() -> void:
	if not _state().has("paused"): return
	_state().erase("paused")
	Mods.save_changed()
	var core: RefCounted = ESSENCE.core(_game.get("population"))
	if core != null: core.pause_resident(PINKIE, false)


func _release_pinkie() -> void:
	_release_in = -1.0
	var held := str(_state().get("held", ""))
	_state().erase("held")
	Mods.save_changed()
	_lift_essence_pause()
	var encounters: Variant = _game.get("encounters")
	if is_instance_valid(encounters) and not held.is_empty(): (encounters as Node).call("complete", ENCOUNTER % held)
	var actor := _pinkie()
	if actor == null: return
	if actor.has_meta("event_placed"): actor.remove_meta("event_placed")
	var nav: Node = actor.get_node_or_null("Navigator")
	if nav != null and str(nav.get("command_owner")).begins_with(OWNER):
		nav.set("face_point", Vector3.INF)
		nav.call("stay")
		nav.set("command_owner", "")
		nav.set("wander_enabled", true)
	print("[pinkie_cupcakes] Pinkie goes back to her day")


# --- helpers ----------------------------------------------------------------------------------------

static func _far_fade(node: Node) -> void:
	if node is GeometryInstance3D:
		var mesh := node as GeometryInstance3D
		mesh.visibility_range_end = SHOW_DISTANCE
		mesh.visibility_range_end_margin = FADE_MARGIN
		mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child: Node in node.get_children():
		_far_fade(child)


## Testing: Ctrl+Shift+P makes Pinkie ask now, whatever the roll or cooldown (and starts over if
## she already asked). Only while the game's developer tools are on (editor runs, or
## Settings > Updates pressed five times).
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo: return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_P or not key.ctrl_pressed or not key.shift_pressed: return
	if not DEV.enabled(): return
	print("[pinkie_cupcakes] ", debug_ask())
	get_viewport().set_input_as_handled()


## Pinkie asks now and says what happened (also for the playtest bridge `call`). An open favour is
## closed first, and the kitchen starts over.
func debug_ask() -> String:
	if not is_instance_valid(_kitchen): return "The Sugarcube Corner kitchen is not set up yet."
	var asks := ASKS.of(get_tree())
	if asks == null: return "Favours are not ready yet."
	if _active():
		var old := str(_state().get("ask_id", ""))
		_end()
		if not old.is_empty(): asks._close(old, "cancelled")
	_release_pinkie()
	_tidy()
	var made := _ask_pinkie(asks)
	if not bool(made.get("ok", false)): return "Pinkie could not ask: " + str(made.get("error", "?"))
	_begin(str(made.id))
	return "Pinkie sent Anon a letter; the cupcakes need baking."


## Testing: the oven finishes now.
func debug_finish_bake() -> String:
	if _stage() != "baking": return "Nothing is baking."
	_state()["bake_at"] = _clock_hours() - BAKE_MINUTES / 60.0
	_check_oven()
	return "The cupcakes are baked."


## Testing: does `action` on `key` with the desktop hand, without looking (for the playtest bridge).
func debug_do(key: String) -> String:
	var action := _action(key, _held_id("desktop"))
	if action.is_empty() or action == "wait": return "Nothing to do at %s now (step %s, holding %s)." % [key, _stage(), _held_id("desktop")]
	return "%s: %s" % [action, "done" if _do(action, key, "desktop") else "failed"]


## Where things are and what step it is, for the playtest bridge.
func debug_state() -> Dictionary:
	var out := {"kitchen": is_instance_valid(_kitchen), "active": _active(), "stage": _stage(), "added": _added().duplicate(),
		"stirs": int(_state().get("stirs", 0)), "holding": _held_id("desktop") if is_instance_valid(inventory) else ""}
	var hand := _held_item("desktop") if is_instance_valid(inventory) else null
	if hand != null: out["holding_id"] = str(hand.get_meta("item_id", ""))
	if is_instance_valid(_oven): out["oven"] = _oven.global_position
	for row: Array in _targets(): out[str(row[0])] = row[1]
	var actor := _pinkie()
	if actor != null: out["pinkie"] = actor.global_position
	if _stage() == "baking": out["minutes_left"] = _minutes_left()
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
