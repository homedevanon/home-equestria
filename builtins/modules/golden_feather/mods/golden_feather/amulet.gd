extends Node
## The Changeling Amulet: a bronze triangle pendant with emeralds, the amulet that gives Princess Celestia the shape of
## Golden Feather. There is one in the world, and it is never sold: Celestia herself may hand it to Anon, and only she
## will take it back from him (0.6.10, user: she is the sister who takes disguises; Luna declines it).
## A save from before 0.6.10 may still have it with Luna: she wears it and hands it back to Anon when he asks.
##
## Where it is: state.amulet.holder = "celestia" (hers, the start), "anon" (in Anon's hands or briefcase, or dropped
## somewhere) or "luna". Worn = held by that princess and not taken off (the game's wardrobe "pony_off" list).
## Celestia can take Golden Feather's shape only while she wears it.
##
## In Anon's briefcase it changes his own shape: right-click its slot (amulet_form.gd).
##
## Celestia gives it only when Anon knows her secret, is her Kindred Soul (the top of the friendship ladder) and has asked
## for it, and even then only if he convinces her: her note says so, and the game's own [give: ...] action lists it among
## what she could hand him (gifts_ext.gd). She never gives it, or takes it off, while she is Golden Feather. Luna hands
## it back to Anon whenever he asks. If the model agrees in words without the action, her words hand it over (_words).
##
## The look: one copy fitted to each body (amulet/amulet_<body>.scn: the mare body = Golden Feather's pegasus form,
## Celestia's, Luna's), skinned to the wearer's own skeleton; the copy whose neck bone is nearest the wearer's is used.

const GROUP := "golden_feather_amulet"
const ITEM := "wear:changeling-amulet:0"
const KIND := "changeling-amulet"
const NAME := "The Changeling Amulet"
const WEARERS := ["celestia", "luna"]
## Who takes it from Anon (the wardrobe's give). Luna only still wears it from an old save.
const TAKERS := ["celestia"]
const CELESTIA := "celestia"
const LUNA := "luna"
const SCENES := ["res://mods/golden_feather/amulet/amulet_mare.scn", "res://mods/golden_feather/amulet/amulet_celestia.scn",
	"res://mods/golden_feather/amulet/amulet_luna.scn"]
const DISPLAY := "res://mods/golden_feather/amulet/amulet_display.res"
const LADDER := preload("res://world/relationships/bond_ladder.gd")
const HAND_OVER := preload("res://world/mechanics/hand_over.gd")
## Celestia wears it in her own form too (it is hers); false = only Golden Feather shows it.
const SHOW_ON_CELESTIA := true
## How long Anon's asking for it stands (seconds).
const ASK_WAIT := 600.0
## Her words handing it over wait this long for the game's own [give] action first.
const WORDS_DELAY := 3.0

const ASK_RX := "\\b(give|hand|pass|lend|loan|entrust|trust)\\b[^.!?]{0,30}\\bamulet\\b|\\b((can|could|may|might) i|i (can|could|may|might))\\b[^.!?]{0,30}\\b(have|hold|keep|borrow|take|wear|look after|look at|test|try|use)\\b[^.!?]{0,30}\\bamulet\\b|\\bi\\b[^.!?]{0,12}\\b(want|need|would like|'d like|wish)\\b[^.!?]{0,30}\\bamulet\\b|\\b(let me|allow me to)\\b[^.!?]{0,20}\\b(have|hold|keep|borrow|take|wear|look after|test|try|use)\\b[^.!?]{0,30}\\bamulet\\b"
## 0.6.12: the same asks with "it", counted only while the amulet is the topic (Anon named it within TOPIC_S).
const ASK_IT_RX := "\\b(give|hand|pass|lend|loan|entrust)\\b[^.!?]{0,12}\\b(it|that)\\b[^.!?]{0,12}\\b(to )?me\\b|\\b((can|could|may|might) i|i (can|could|may|might))\\b[^.!?]{0,30}\\b(have|hold|keep|borrow|take|wear|test|try|use)\\b[^.!?]{0,8}\\b(it|that)\\b|\\b(let me|allow me to)\\b[^.!?]{0,20}\\b(have|hold|borrow|take|wear|test|try|use|put)\\b[^.!?]{0,8}\\b(it|that)\\b( on)?"
const TOPIC_S := 300.0
const GIVE_RX := "\\b(take it|here it is|here,? take|it'?s yours|it is yours|keep it safe|i entrust|i give (it|you)|i'?ll give (it|you)|i will give (it|you)|i'?m giving|i am giving|hand(ing)? it (to|over)|it'?s in your (hands|care|keeping)|guard it well|take good care of it|(be )?careful with it|here you (are|go)|mind the clasp|(let me|allow me to|i'?ll) (take|slip|unclasp|unfasten|lift) it off|it'?s (all )?yours now|try it on|wear it well|use it (well|wisely)|it'?s in your (hooves|hoof|hands) now)"
const NO_RX := "\\b(no|not|never|can'?t|cannot|won'?t|shan'?t|mustn'?t|refuse|sorry)\\b"

## 0.7.0 (user): Celestia stranded as Golden Feather (Anon has the amulet) needs it back to be herself again and lower
## the sun. Whenever she is near Anon she asks for it; his refusing (in words, or walking off / keeping it until she
## goes) spreads bad talk about him round Ponyville: he is holding the princess hostage. As herself she only asks now
## and then (her note), with no consequences.
const RECALL_RANGE := 8.0
## An open request: Anon this far from her, she gone, or this long without the amulet back = refused.
const RECALL_WALK_OFF := 30.0
const RECALL_WAIT := 240.0
## After a refusal she asks again this much later (seconds), if still near him.
const RECALL_AGAIN := 300.0
const REFUSE_RX := "\\b(no|nope|nah|not (yet|now|today|right now)|never|i won'?t|i will not|i'?m not (giving|going to give)|i'?m keeping|i'?ll keep|i want to keep|i'?d rather keep|mine now|finders,? keepers|forget it|i don'?t think so|maybe (later|tomorrow)|you can'?t have)\\b"
const AGREE_RX := "\\b(here you (go|are)|of course|sure|okay|ok|yes|take it|it'?s yours|right away|here it is)\\b"
## Each refusal: the game's own notoriety (a deed against Celestia, `weight` x 3 points of a 100 maximum; ponies retell it
## when they meet) plus word of it to every pony in town (their memory).
const GOSSIP_WEIGHT := 15.0
const GOSSIP := "Anon is keeping a treasured heirloom of Princess Celestia's and refuses to give it back, though she needs it: he is holding the princess to ransom for no reason"
const RECALL_INTENT := "[Observed situation, not player speech] You are Golden Feather, and Anon still has your Changeling Amulet. Without it you cannot return to your true form, and you must be yourself again by sunset to lower the sun. Ask him, in one or two sentences and in Golden Feather's voice, to give it back to you now."

var mod: Node
var _recall := {}
var _recall_next := 0.0
var _asked_at := -1.0e9
var _topic_at := -1.0e9
## Set while hand_over(..., force) runs, so the game's give lists the amulet for her.
var _handing := ""
var _asked_of := ""
static var _scenes: Dictionary = {}


static func find(tree: SceneTree) -> Node:
	return tree.get_first_node_in_group(GROUP) if tree != null else null


func _ready() -> void:
	add_to_group(GROUP)
	var form: Node = (load("res://mods/golden_feather/amulet_form.gd") as GDScript).new()
	form.name = "Form"
	form.set("amulet", self)
	add_child(form)


## Game scripts that preload shop_items.gd / shop_item_visual.gd (0.3.3.2). One compiled before the mod loader applied
## this mod's shop extensions (another mod's earlier extension can pull it in, e.g. through the player or the briefcase)
## keeps the game's own shop script, which doesn't know the amulet: then nothing can hand it to Anon ("no room").
const SHOP_USERS := ["res://world/inventory/item_catalog.gd", "res://world/inventory/item_tags.gd",
	"res://world/inventory/briefcase_inventory.gd", "res://world/inventory/briefcase_drops.gd",
	"res://world/inventory/briefcase_item_use.gd", "res://world/inventory/briefcase_vr_hands.gd",
	"res://world/inventory/rubbish_rules.gd", "res://world/characters/accessories/pony_wardrobe.gd",
	"res://world/customization/clothing_profile.gd", "res://world/customization/clothing_view.gd",
	"res://world/customization/pony_outfit.gd", "res://world/mechanics/gifts/belongings.gd",
	"res://world/relationships/hand_feeding.gd", "res://world/shop/shop_display.gd", "res://world/shop/shop_purchase.gd",
	"res://world/ui/interaction_hints.gd"]
## Game scripts whose constant must be the script as extended by this mod: {script: {constant: extended script}}.
## (The last two are the Ponyville Overhaul's own: its letters make their own model client, its town chest reads the shop.)
const REBIND := {"res://world/mechanics/mechanics.gd": {"GIFTS": "res://world/mechanics/gifts/gifts.gd"},
	"res://world/letters/letter_post.gd": {"LLM": "res://world/ai/llm_client.gd"},
	"res://world/props/town_chest/chest_store.gd": {"SHOP": "res://world/shop/shop_items.gd"}}
## Scripts whose own CATALOG constant decides whether Anon can receive the amulet (the briefcase's store).
const CATALOG_HOLDERS := ["res://world/inventory/inventory_store.gd"]
const SHOP_PATH := "res://world/shop/shop_items.gd"
const VISUAL_PATH := "res://world/shop/shop_item_visual.gd"


## 0.6.11: recompiles every game script above that still holds a stale shop script (recompiling binds its preloads to
## the current, extended ones). Returns the paths recompiled. Run once all mods' extensions are in (main._ready) and again
## on world_ready.
static func repair_shop_users(boot := false) -> Array[String]:
	var fixed: Array[String] = []
	if boot:
		_rebind_bases(fixed)
		_rebind_stale_consts(fixed)
	# 1. Scripts holding the game's own shop script, recompiled in place (the item catalogue first of all).
	_repair_shop_holders(fixed)
	# 2. 0.6.13: the Ponyville Overhaul's mechanics.gd builds the gift system from its own preload of gifts.gd, compiled
	# before this mod's gifts extension: the game's give never listed the amulet. Recompiled at boot only, before a world
	# (and its mechanics node) exists. 0.6.14: AFTER step 1: recompiling it first made the engine compile a fresh item
	# catalogue at the catalogue's path while the briefcase's store kept the old, orphaned one ("no room").
	if boot:
		for path: String in REBIND:
			if not ResourceLoader.exists(path): continue
			var user := load(path) as GDScript
			var consts := user.get_script_constant_map() if user != null else {}
			var stale := false
			for key: String in REBIND[path]:
				var want: Variant = load(str(REBIND[path][key]))
				if consts.has(key) and consts[key] != want: stale = true
			if not stale: continue
			var result := user.reload(true)
			if result == OK: fixed.append(path)
			else: push_warning("[golden_feather] %s holds an old copy of a script this mod extends and couldn't be recompiled (error %d)" % [path, result])
		_repair_shop_holders(fixed)
	# 3. What counts: the catalogue the briefcase's store and the hand-over really use must know the amulet.
	for path: String in CATALOG_HOLDERS:
		if not ResourceLoader.exists(path): continue
		var holder_script := load(path) as GDScript
		var catalog: Variant = holder_script.get_script_constant_map().get("CATALOG") if holder_script != null else null
		if not (catalog is GDScript) or bool((catalog as GDScript).call("has", ITEM)): continue
		var result := (catalog as GDScript).reload(true)
		if result == OK and bool((catalog as GDScript).call("has", ITEM)):
			fixed.append(path + " (its catalogue)")
			continue
		# The catalogue object can't learn it: recompile its holder so it takes the live catalogue.
		result = holder_script.reload(true)
		var ok := result == OK and bool((holder_script.get_script_constant_map().get("CATALOG") as GDScript).call("has", ITEM))
		if ok: fixed.append(path)
		else: push_warning("[golden_feather] %s's item catalogue doesn't know the Changeling Amulet and couldn't be repaired (catalogue path '%s', its shop script '%s')" % [path, (catalog as GDScript).resource_path, str(((catalog as GDScript).get_script_constant_map().get("SHOP") as Script).resource_path) if (catalog as GDScript).get_script_constant_map().get("SHOP") is Script else "?"])
	if not fixed.is_empty(): print("[golden_feather] recompiled with the Changeling Amulet's shop extension: %s" % ", ".join(fixed))
	return fixed


## 0.7.1: the game scripts this mod extends (mod.json). For each, the mod loader compiles a copy of the game's script
## (user://mods/.bases/N.gd) as the extension's base, as this mod's turn comes: "golden_feather" sorts before most mods,
## so those copies bound their preloads before later mods' extensions existed. The briefcase's copy made Anon's clothing
## profile from the game's own clothing_profile.gd, never the Medieval Tunic's extension: the Wanderer Outfit never showed.
## At boot (no instances yet) every such base copy is recompiled in place, so its preloads see every mod's extension.
const EXTENDED := ["res://world/shop/shop_item_visual.gd", "res://world/shop/shop_items.gd", "res://world/life/princess_visits.gd",
	"res://world/ai/conversation_director.gd", "res://world/ai/llm_client.gd", "res://world/ai/memory/story_memory.gd",
	"res://world/ai/world_context.gd", "res://world/debug/command_console.gd", "res://world/characters/accessories/pony_wardrobe.gd",
	"res://world/relationships/hand_feeding.gd", "res://world/mechanics/gifts/gifts.gd", "res://world/customization/pony_outfit.gd",
	"res://world/inventory/briefcase_inventory.gd"]
const BASES_DIR := "user://mods/.bases/"


static func _rebind_bases(fixed: Array[String]) -> void:
	var seen := {}
	for target: String in EXTENDED:
		if not ResourceLoader.exists(target): continue
		var script := load(target) as Script
		while script != null:
			var path := script.resource_path
			if path.begins_with(BASES_DIR) and not path.get_file().contains("_extension") and not seen.has(path) and script is GDScript:
				seen[path] = true
				if (script as GDScript).reload(true) == OK: fixed.append("%s (base of %s)" % [path, target])
				else: push_warning("[golden_feather] couldn't recompile %s (the game's %s as extended): other mods' extensions may not reach it" % [path, target])
			script = script.get_base_script()


## 0.7.2 (user: no Outfit drop-down in the wardrobe): the game scripts those base copies pulled in were compiled then too, and a constant of theirs may hold a game
## script a later mod has extended since (the original is left behind with an empty path). The wardrobe
## (clothing_customizer.gd, VIEW) kept the game's own clothing_view.gd, so the Medieval Tunic's wardrobe screen never
## showed. Every game script reachable through constants from the scripts this mod extends is checked; one holding such
## an orphaned script is recompiled in place (not autoloads, not extensions: their path is the game's file).
## Game scripts the scripts above create with an inline preload (not in their constants, so not found by walking them):
## from the game's own source (with the Ponyville Overhaul's versions), e.g. the briefcase's clothing_customizer.gd.
const INLINE_SEEDS := ["res://world/ai/ai_config.gd", "res://world/ai/builtin_stt.gd",
	"res://world/ai/conversation_facing.gd", "res://world/ai/dialogue_feedback.gd",
	"res://world/ai/director_feedback.gd", "res://world/ai/impressions/pony_impressions.gd",
	"res://world/ai/llm_options.gd", "res://world/ai/pony_ambient_chatter.gd",
	"res://world/ai/pony_player_approaches.gd", "res://world/ai/vocal_noises.gd",
	"res://world/buildings/house_interior.gd", "res://world/cooking/cooking_station.gd",
	"res://world/customization/clothing_customizer.gd", "res://world/customization/clothing_profile.gd",
	"res://world/customization/wing_sandals.gd", "res://world/dev_tools.gd", "res://world/housing/home_furnishing.gd",
	"res://world/inventory/grab_router.gd", "res://world/life/player_form.gd",
	"res://world/relationships/player_bonds.gd", "res://world/ui/controller_pointer.gd",
	"res://world/ui/head_locked_hud.gd", "res://world/ui/profile/pony_inspector.gd",
	"res://world/ui/readable_text_theme.gd", "res://world/ui/spatial_menu_panel.gd", "res://world/ui/typing_guard.gd"]


static func _rebind_stale_consts(fixed: Array[String]) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var autoloads := {}
	if tree != null:
		for node: Node in tree.root.get_children():
			var sc: Script = node.get_script()
			if sc != null: autoloads[sc.resource_path] = true
	var queue: Array[GDScript] = []
	var seen := {}
	for target: String in EXTENDED:
		if not ResourceLoader.exists(target): continue
		var script := load(target) as Script
		while script != null:
			if script is GDScript: queue.append(script as GDScript)
			script = script.get_base_script()
	for path: String in INLINE_SEEDS:
		if ResourceLoader.exists(path) and load(path) is GDScript: queue.append(load(path) as GDScript)
	while not queue.is_empty():
		var script: GDScript = queue.pop_back()
		if seen.has(script): continue
		seen[script] = true
		var stale := false
		for value: Variant in script.get_script_constant_map().values():
			if not (value is GDScript): continue
			var held := value as GDScript
			if held.resource_path.is_empty(): stale = stale or _orphaned(held)
			elif held.resource_path.begins_with("res://") and not seen.has(held): queue.append(held)
		var path := script.resource_path
		if not stale or not path.begins_with("res://") or path.begins_with("res://mods/") or autoloads.has(path) or _is_extension(script): continue
		if script.reload(true) == OK: fixed.append(path)
		else: push_warning("[golden_feather] couldn't recompile %s (it holds a game script another mod has extended since)" % path)


## A game script replaced by a mod's extension (its path went to the extension): it has the same functions as one of
## the mod loader's copies of the game scripts it extended. (Inner classes also have empty paths: they match none.)
static var _replaced := {}


static func _orphaned(held: GDScript) -> bool:
	if _replaced.is_empty():
		var loader := load("res://world/modding/mod_loader.gd") as GDScript
		var list: Variant = loader.get("extensions") if loader != null else null
		if list is Array:
			for ext: Variant in list:
				var base := (ext as Script).get_base_script() if ext is Script else null
				while base != null:
					if base.resource_path.begins_with(BASES_DIR) and not base.resource_path.get_file().contains("_extension"):
						_replaced[_signature(base)] = true
					base = base.get_base_script()
		_replaced["-"] = true
	return _replaced.has(_signature(held))


static func _signature(script: Script) -> String:
	var names: Array[String] = []
	for m: Dictionary in script.get_script_method_list(): names.append(str(m.name))
	names.sort()
	return "%s|%s" % [script.get_instance_base_type(), ",".join(names)]


## A mod's extension that took over a game script's path (its base chain runs through the mod loader's copies).
static func _is_extension(script: Script) -> bool:
	var base := script.get_base_script()
	while base != null:
		if base.resource_path.begins_with(BASES_DIR): return true
		base = base.get_base_script()
	return false


static func _repair_shop_holders(fixed: Array[String]) -> void:
	var shop: Script = load(SHOP_PATH)
	var visual: Script = load(VISUAL_PATH)
	for path: String in SHOP_USERS:
		if not ResourceLoader.exists(path): continue
		var script := load(path) as GDScript
		if script == null or not _holds_stale_shop(script, shop, visual): continue
		var result := script.reload(true)
		if result == OK:
			if path not in fixed: fixed.append(path)
		else: push_warning("[golden_feather] %s holds an old copy of the shop script and couldn't be recompiled (error %d)" % [path, result])


static func _holds_stale_shop(script: GDScript, shop: Script, visual: Script) -> bool:
	var constants := script.get_script_constant_map()
	for key: String in constants:
		var value: Variant = constants[key]
		if not (value is GDScript) or value == shop or value == visual or value == script: continue
		var other := value as GDScript
		if not other.resource_path.is_empty(): continue   # a live script at its own path: not an orphaned copy
		if other.has_method("definition") and other.has_method("form_note") and other.has_method("scene"): return true
		if other.get_instance_base_type() == &"Node3D" and _has_property(other, "item_id"): return true
	return false


static func _has_property(script: Script, name: String) -> bool:
	for p: Dictionary in script.get_script_property_list():
		if str(p.get("name", "")) == name: return true
	return false


func world_ready() -> void:
	repair_shop_users()
	_asked_at = -1.0e9
	_topic_at = -1.0e9
	_asked_of = ""
	_recall = {}
	_recall_next = 0.0
	state()
	get_node("Form").call("world_ready")
	# The item catalogue must see the shop extension (mod.json lists shop_visual_ext + shop_items_ext first: the loader
	# swaps scripts in that order, and a catalogue compiled earlier keeps the game's own shop list).
	if not bool((load("res://world/inventory/item_catalog.gd") as GDScript).call("has", ITEM)):
		push_warning("[golden_feather] the game's item catalogue doesn't know the Changeling Amulet even after recompiling it: Anon can't receive it")


func state() -> Dictionary:
	var s: Dictionary = mod.call("_state")
	if not (s.get("amulet") is Dictionary) or str((s.amulet as Dictionary).get("holder", "")) not in ["celestia", "anon", "luna"]:
		s["amulet"] = {"holder": CELESTIA}
	return s.amulet


func holder() -> String:
	return str(state().holder)


func set_holder(id: String) -> void:
	if holder() == id: return
	state().holder = id
	mod.call("_save")
	print("[golden_feather] the Changeling Amulet is now %s" % _where(id))


func _clock() -> float:
	return float(mod.get("_clock"))


func _wardrobe() -> Node:
	return get_tree().get_first_node_in_group("pony_wardrobe") if is_inside_tree() else null


func taken_off(id: String) -> bool:
	var wardrobe := _wardrobe()
	if wardrobe == null or not wardrobe.has_method("taken_off"): return false
	return KIND in ((wardrobe.call("taken_off") as Dictionary).get(id, []) as Array)


func worn_by(id: String) -> bool:
	return holder() == id and not taken_off(id)


## Celestia can take Golden Feather's shape: she has the amulet on.
func can_disguise() -> bool:
	return worn_by(CELESTIA)


## What the wardrobe puts on her: the amulet, when she holds it and hasn't taken it off.
func shows_on(id: String, golden: bool) -> bool:
	if not worn_by(id): return false
	return id != CELESTIA or golden or SHOW_ON_CELESTIA


func kindred() -> bool:
	return int((mod.call("_friendship") as Array)[0]) >= LADDER.FRIEND_NAMES.size() - 1


func anon_knows() -> bool:
	return bool((mod.call("_state") as Dictionary).get("anon_knows", false))


## Everything but being convinced: hers, Anon knows the secret and is her Kindred Soul. (0.7.0: also as Golden Feather:
## she is then stranded in that shape until he gives it back, see stranded().)
func celestia_could_give() -> bool:
	return holder() == CELESTIA and anon_knows() and kindred()


## She is Golden Feather and Anon has the amulet: she can't be herself again until he gives it back.
func stranded() -> bool:
	return bool(mod.get("disguised")) and holder() == "anon"


func asked(id: String) -> bool:
	return _asked_of == id and _clock() - _asked_at <= ASK_WAIT


## What gifts_ext.gd lists among what she could hand Anon.
func givable(id: String) -> bool:
	if _handing == id: return true
	if id == CELESTIA: return celestia_could_give() and asked(CELESTIA)
	if id == LUNA: return holder() == LUNA
	return false


## The game handed it to Anon (gifts_ext.gd).
func gave_to_anon(id: String) -> void:
	set_holder("anon")
	_asked_at = -1.0e9
	_asked_of = ""
	_redress(id)


## Anon gave it to a princess (wardrobe_ext.gd).
func received(id: String) -> void:
	set_holder(id)
	_redress(id)


func _redress(id: String) -> void:
	var wardrobe := _wardrobe()
	var game: Node = mod.get("game")
	if wardrobe == null or not is_instance_valid(game): return
	for pony: Variant in game.get("mares"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree(): continue
		var who: Resource = (pony as Node).get("identity")
		if who != null and str(who.get("id")) == id: wardrobe.call("dress", pony, id, wardrobe.call("_season"))


## Every spoken line (main.heard): Anon asking a princess for it; a princess's words handing it over.
func heard(speaker: String, listener: String, text: String, audience: Array) -> void:
	var lower := text.to_lower().replace("’", "'")
	if speaker == "player" and not _recall.is_empty() and (listener == CELESTIA or CELESTIA in audience):
		if refuses(lower): refused("Anon said no")
		elif RegEx.create_from_string(AGREE_RX).search(lower) != null: _recall.at = _clock()   # he agreed: time to hand it over
	if speaker == "player":
		var topic := _clock() - _topic_at <= TOPIC_S
		if "amulet" in lower: _topic_at = _clock()
		if not asks_for(lower, topic): return
		var to := listener if listener in WEARERS else ""
		if to.is_empty():
			for id: Variant in audience:
				if str(id) == holder() and str(id) in WEARERS: to = str(id)
		if to.is_empty(): return
		_asked_at = _clock()
		_asked_of = to
		print("[golden_feather] Anon asked %s for the Changeling Amulet" % to.capitalize())
		return
	if speaker in WEARERS and givable(speaker) and asked(speaker) and gives(lower):
		_words.call_deferred(speaker)


static func asks_for(lower: String, topic := false) -> bool:
	for sentence: String in _sentences(lower):
		var m := RegEx.create_from_string(ASK_RX).search(sentence)
		if m == null and topic: m = RegEx.create_from_string(ASK_IT_RX).search(sentence)
		if m == null: continue
		# "I don't want your amulet", "never give me ...": not asking
		if RegEx.create_from_string("\\b(don'?t|do not|never|won'?t|wouldn'?t|shouldn'?t|no longer)\\b").search(sentence.substr(0, m.get_end())) != null: continue
		return true
	return false


static func gives(lower: String) -> bool:
	for sentence: String in _sentences(lower):
		var m := RegEx.create_from_string(GIVE_RX).search(sentence)
		if m != null and RegEx.create_from_string(NO_RX).search(sentence) == null: return true
	return false


static func _sentences(lower: String) -> PackedStringArray:
	var out := PackedStringArray()
	for part in RegEx.create_from_string("[^.!?\\n]+").search_all(lower): out.append(part.get_string().strip_edges())
	return out


## Her words agreed to hand it over: unless the game's own [give] action already did, it goes to Anon now.
func _words(id: String) -> void:
	if WORDS_DELAY > 0.0 and is_inside_tree(): await get_tree().create_timer(WORDS_DELAY).timeout
	hand_over(id, "words")


## The game's own give (into Anon's briefcase, the gift remembered), when she may give it now. (0.6.12: also when she
## takes it off after he asked, wardrobe_ext.set_worn.)
## `force` (her taking it off, user's rule: Celestia only ever takes it off to give it to Anon): hers and she isn't
## Golden Feather is enough; no asking, secret or friendship check.
func hand_over(id: String, how := "taking it off", force := false) -> void:
	if force:
		if holder() != id: return
	elif not givable(id): return
	var gifts := _gifts()
	var body := _body(id)
	if gifts == null or body == null:
		push_warning("[golden_feather] the Changeling Amulet couldn't be handed to Anon: %s" % ("no gifts" if gifts == null else "her body isn't here"))
		return
	_handing = id if force else ""
	var result: Variant = gifts.call("give_to_anon", id, body, ITEM)
	_handing = ""
	# The game's gift system without this mod's extension (see REBIND) doesn't know she has it: hand it over here.
	if result is Dictionary and str((result as Dictionary).get("status")) != "completed" and holder() == id:
		result = _give_directly(id, body, gifts)
	var status := str((result as Dictionary).get("status", "")) if result is Dictionary else "?"
	print("[golden_feather] %s hands Anon the Changeling Amulet (%s): %s %s" % [id.capitalize(), how, status, str((result as Dictionary).get("reason", "")) if result is Dictionary else ""])
	if status != "completed": push_warning("[golden_feather] the Changeling Amulet didn't reach Anon: %s" % str(result))


## As the game's gifts.give_to_anon does it: into his hands or briefcase, the gift remembered, the sound, the ledger line.
func _give_directly(id: String, body: Node3D, gifts: Node) -> Dictionary:
	var game: Node = mod.get("game")
	var inventory: Node = game.get("inventory") as Node if is_instance_valid(game) else null
	if inventory == null: return {"status": "failed", "reason": "no briefcase"}
	var where := HAND_OVER.give_to_anon(inventory, ITEM)
	if where.is_empty(): return {"status": "failed", "reason": "Anon could not take it (no room in his briefcase?)"}
	var name := id.capitalize()
	var text := "%s gave Anon the changeling amulet." % name
	var facts: Variant = gifts.get("facts")
	var context: Variant = gifts.get("context")
	if facts is Object and is_instance_valid(facts) and (facts as Object).has_method("add"):
		(facts as Object).call("add", "received", {"actor": id, "target": "player", "item": ITEM, "count": 1, "amount": 0, "ref": "carried"}, text, [id, "player"])
	elif context is Object and is_instance_valid(context) and (context as Object).has_method("record"):
		(context as Object).call("record", "gift", text, [id, "player"], [id, "player"])
	if is_instance_valid(body): (load("res://world/audio/interaction_sounds.gd") as GDScript).call("play_purchase", body)
	(load("res://world/mechanics/ledger.gd") as GDScript).call("say", inventory, "%s gave you The Changeling Amulet." % name)
	gave_to_anon(id)
	return {"status": "completed", "reason": "Anon now has the changeling amulet in his %s (given by the mod)" % ("hand" if where == "hand" else "briefcase")}


func _gifts() -> Node:
	var game: Node = mod.get("game")
	var mechanics: Variant = game.get("mechanics") if is_instance_valid(game) else null
	var gifts: Variant = (mechanics as Object).get("gifts") if mechanics is Object and is_instance_valid(mechanics) else null
	return gifts as Node if gifts is Node else null


func _body(id: String) -> Node3D:
	var game: Node = mod.get("game")
	if not is_instance_valid(game): return null
	for pony: Variant in game.get("mares"):
		if not is_instance_valid(pony) or not (pony as Node3D).is_inside_tree(): continue
		var who: Resource = (pony as Node).get("identity")
		if who != null and str(who.get("id")) == id: return pony as Node3D
	return null


# --- Notes ------------------------------------------------------------------------------------------------------


## Celestia's lines about her amulet (appended to her own note).
func celestia_note() -> String:
	var disguised := bool(mod.get("disguised"))
	match holder():
		"anon":
			if bool(mod.get("disguised")):
				var refusals := int(state().get("refusals", 0))
				return "You are Golden Feather, and Anon has your Changeling Amulet: without it you cannot return to your true form, and you must be yourself again by sunset to lower the sun (and to raise it at dawn). Ask him to give it back; you need it now. If he refuses, you are hurt and upset, and you keep asking.%s" % \
					(" He has refused %d time(s) already, and word of it is going round Ponyville." % refusals if refusals > 0 else "")
			return "You gave the Changeling Amulet to Anon. Without it you cannot take Golden Feather's shape; if he gives it back to you, you will wear it again. Now and then you might ask whether you could have it back so you can be Golden Feather again; if he says no, accept it graciously: it is no great matter."
		"luna":
			return "Your sister Luna has the Changeling Amulet now: Anon gave it to her. Without it you cannot take Golden Feather's shape."
	if taken_off(CELESTIA):
		return "You have taken the Changeling Amulet off and put it away; while it is off you cannot take Golden Feather's shape. Put it on again whenever you wish."
	var lines: Array[String] = ["You wear the Changeling Amulet, a bronze triangle pendant set with emeralds on a fine chain: it is what gives you Golden Feather's shape."]
	lines.append("You never take it off except to give it to Anon: taking it off hands it to him.")
	if disguised:
		lines.append("If you gave it away while you are Golden Feather, you would be stuck in this shape until you had it back, and you must be yourself by sunset to lower the sun: you would be most reluctant to part with it now.")
	elif not (anon_knows() and kindred()):
		lines.append("It is yours alone: if anypony asks for it, decline kindly.")
	elif asked(CELESTIA):
		lines.append("Anon has asked you for it. Do not give it lightly: ask him why, and hand it to him only if what he says truly convinces you; if not, decline kindly. While he has it, you cannot become Golden Feather. If you are convinced, give it to him and say so as you do.")
	else:
		lines.append("Anon knows your secret and is your dearest friend: you might entrust it to him one day if he asked and truly convinced you, but you would never offer it yourself.")
	return " ".join(lines)


## Anon's words turn her request down.
static func refuses(lower: String) -> bool:
	for sentence: String in _sentences(lower):
		if RegEx.create_from_string(REFUSE_RX).search(sentence) != null: return true
	return false


## main.gd's tick: while she is stranded and near Anon, she asks for the amulet; an open request ends with it back, or
## refused (he walked off, she left, or too long).
func recall_tick() -> void:
	var actor: Variant = mod.get("actor")
	var here := bool(mod.call("_here"))
	if not _recall.is_empty():
		if holder() != "anon" or not bool(mod.get("disguised")):
			_recall = {}
			print("[golden_feather] Anon gave the Changeling Amulet back to Golden Feather")
		elif not here: refused("she had to leave without it")
		elif not bool(mod.call("_player_near", actor, RECALL_WALK_OFF)): refused("Anon walked off")
		elif _clock() - float(_recall.at) > RECALL_WAIT: refused("Anon kept it")
		return
	if not here or not stranded() or bool(mod.get("changing")) or _clock() < _recall_next: return
	if not bool(mod.call("_player_near", actor, RECALL_RANGE)): return
	var director: Node = mod.call("_director")
	if director == null or not director.has_method("queue_generated_intent"): return
	var key := "golden_feather:recall:%d" % int(_clock())
	if bool(director.call("queue_generated_intent", CELESTIA, RECALL_INTENT, key, func() -> bool: return stranded())):
		_recall = {"at": _clock()}
		_recall_next = _clock() + RECALL_AGAIN
		print("[golden_feather] Golden Feather asks Anon for the Changeling Amulet back")


## Anon refused to give it back: bad talk about him spreads.
func refused(why: String) -> void:
	_recall = {}
	_recall_next = _clock() + RECALL_AGAIN
	var s := state()
	s.refusals = int(s.get("refusals", 0)) + 1
	mod.call("_save")
	print("[golden_feather] Anon refused to give the Changeling Amulet back (%s): word spreads round Ponyville" % why)
	spread_gossip()


func spread_gossip() -> int:
	var game: Node = mod.get("game")
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	if not (context is Node) or not is_instance_valid(context): return 0
	var impressions: Variant = (context as Node).get("impressions")
	if impressions is Node and is_instance_valid(impressions) and (impressions as Node).has_method("note_deed"):
		(impressions as Node).call("note_deed", CELESTIA, "amulet", GOSSIP_WEIGHT, false)
		var notoriety: Variant = (impressions as Node).get("notoriety")
		var deeds: Variant = (notoriety as Dictionary).get("deeds") if notoriety is Dictionary else null
		if deeds is Array and not (deeds as Array).is_empty() and (deeds as Array)[-1] is Dictionary: ((deeds as Array)[-1] as Dictionary).text = GOSSIP
		if (impressions as Node).has_method("_save"): (impressions as Node).call("_save")
	var told: Array = []
	var population: Variant = game.get("population")
	var live: Variant = (population as Object).get("live") if population is Object and is_instance_valid(population) else null
	if live is Dictionary:
		for id: Variant in live:
			if str(id) != CELESTIA and str(id) not in told: told.append(str(id))
	if not told.is_empty():
		(context as Node).call("record", "gossip", "Word is going round Ponyville: %s." % GOSSIP, told, ["player"],
			"golden_feather:refused:%d:%d" % [int(state().get("refusals", 0)), Time.get_unix_time_from_system()])
	return told.size()


## Luna's lines about her sister's amulet.
func luna_note() -> String:
	match holder():
		"luna":
			var on := "You are wearing" if not taken_off(LUNA) else "You are keeping (not wearing)"
			return "%s your sister's Changeling Amulet, which Anon gave you. While you have it, Celestia cannot take Golden Feather's shape. It is hers, not yours: if Anon asks for it, hand it to him so he can return it to her." % on
		"anon":
			return "Celestia gave her Changeling Amulet to Anon; she cannot take Golden Feather's shape without it. If Anon offers it to you, decline kindly: it is your sister's, and disguises are her way, not yours; he should give it back to her."
	return ""


## The wearer's own line, for the game's "Right now you are wearing ..." (wardrobe_ext.gd).
static func worn_line(id: String) -> String:
	return "the Changeling Amulet (a bronze triangle pendant with emeralds)" if id in WEARERS else "a bronze pendant"


# --- The look -----------------------------------------------------------------------------------------------------


## The copy fitted to this skeleton: the one whose neck bone rest is nearest.
static func scene_for(skeleton: Skeleton3D) -> PackedScene:
	if skeleton == null: return null
	var bone := skeleton.find_bone("pony_neck1")
	if bone < 0: return null
	var neck := skeleton.get_bone_global_rest(bone).origin
	var best: PackedScene = null
	var best_d := INF
	for path: String in SCENES:
		if not _scenes.has(path):
			if not ResourceLoader.exists(path): continue
			var packed := load(path) as PackedScene
			var probe := packed.instantiate()
			_scenes[path] = [packed, probe.get_meta("neck1", Vector3.ZERO)]
			probe.free()
		var row: Array = _scenes[path]
		var d := (row[1] as Vector3).distance_to(neck)
		if d < best_d: best_d = d; best = row[0]
	return best


## Put on a pony the way the game puts its fitted pieces on (pony_fitted_accessories.gd _attach): under her pivot,
## in her model frame, skinned to her body skeleton. Named Wear_<kind> so the wardrobe takes it off again.
static func attach(pony: Node3D) -> MeshInstance3D:
	var body: Skeleton3D = pony.get("skeleton") as Skeleton3D
	var pivot: Node3D = pony.get("pivot") as Node3D
	if body == null or pivot == null: return null
	var packed := scene_for(body)
	if packed == null: return null
	var piece := packed.instantiate() as MeshInstance3D
	pivot.add_child(piece)
	var frame: Variant = pony.get("_model_frame")
	piece.transform = frame if frame is Transform3D else Transform3D.IDENTITY
	piece.skeleton = piece.get_path_to(body)
	piece.name = "Wear_" + KIND
	return piece


static func display() -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.name = "ChangelingAmulet"
	piece.mesh = load(DISPLAY) as Mesh
	piece.rotation.y = PI
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return piece


# --- Console ------------------------------------------------------------------------------------------------------


func status() -> String:
	var lines: Array[String] = ["The Changeling Amulet: %s%s." % [_where(holder()), " (taken off)" if holder() in WEARERS and taken_off(holder()) else ""]]
	lines.append("Golden Feather's shape: %s." % ("possible (Celestia wears it)" if can_disguise() else "not possible (Celestia isn't wearing it)"))
	if holder() == CELESTIA:
		var why: Array[String] = []
		if not anon_knows(): why.append("Anon doesn't know her secret")
		if not kindred(): why.append("Anon isn't her Kindred Soul (%s)" % str((mod.call("_friendship") as Array)[1]))
		if why.is_empty(): lines.append("She could entrust it to Anon if he asks and convinces her%s." % (" (he has asked)" if asked(CELESTIA) else ""))
		else: lines.append("She won't give it to Anon: %s." % ", ".join(why))
	if stranded(): lines.append("Golden Feather is stranded in that shape until Anon gives it back%s." % (" (she has asked: waiting)" if not _recall.is_empty() else ""))
	lines.append("Times Anon refused to give it back: %d." % int(state().get("refusals", 0)))
	return "\n".join(lines)


## Console: the amulet goes to Celestia, Luna or Anon (into his hands or briefcase) at once.
func debug_move(to: String) -> String:
	if to == LUNA: return "Luna won't take the Changeling Amulet: it is her sister's. Use gf amulet celestia|anon."
	if to not in ["celestia", "anon"]: return "Usage: gf amulet [celestia|anon]"
	# 0.7.0: allowed as Golden Feather too: she is then stranded in that shape until Anon gives it back (she asks him).
	if to == "anon":
		var game: Node = mod.get("game")
		var inventory: Variant = game.get("inventory") if is_instance_valid(game) else null
		if not inventory is Node or HAND_OVER.give_to_anon(inventory, ITEM).is_empty(): return "Anon couldn't take it (no room?)."
	var from := holder()
	var wardrobe := _wardrobe()
	if wardrobe != null and to in WEARERS:
		var off: Dictionary = wardrobe.call("taken_off")
		var list: Array = off.get(to, [])
		list.erase(KIND)
		if list.is_empty(): off.erase(to)
	set_holder(to)
	for id: String in WEARERS: _redress(id)
	return "The Changeling Amulet is now %s (was %s)." % [_where(to), _where(from)]


static func _where(id: String) -> String:
	match id:
		"celestia": return "Celestia's"
		"luna": return "with Luna"
		"anon": return "with Anon"
	return id
