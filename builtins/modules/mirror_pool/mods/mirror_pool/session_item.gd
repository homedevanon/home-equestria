extends Node
## A briefcase item the player has one of: kept wherever he left it, and a new one given only when he
## has none anywhere. It keeps no save data of its own. The same file is in pinkie_copter and
## mirror_pool: keep the two the same.
## - At each spawn one the save brought back stays where it is: in the case, in its slot (so a copter on
##   a quick slot stays on its key), else set down or placed in a home. Any other copy goes. With none
##   anywhere, a new one comes: into the case's first free slot after the quick slots (wrist_hotbar.gd
##   SLOTS) when there is one, or wherever `place_new` puts it.
## - The game saves the briefcase itself (briefcase.json on every change, the world's autosave every
##   60 s), and a save holding an item whose mod is gone does not load (game_saves.gd valid,
##   inventory_store.gd valid_document). So once the mod is switched off in Settings > Mods (for a mod
##   that merges data that takes effect at the next launch, mod_loader.gd switch), every copy goes at
##   once, and at each spawn while it stays off, so the saves after it load without the mod. Switched
##   on again, a new one comes.
## - Its picture goes into item_catalog.gd's icon cache: a pack can only add files under
##   res://mods/<id>/, not to the game's baked icons (world/inventory/icons/baked).

## Settings > Mods switched this mod off (true) or on again (false) during the session.
signal switched(off: bool)

const LOADER := preload("res://world/modding/mod_loader.gd")
const HOTBAR := preload("res://world/inventory/wrist_hotbar.gd")
const CATALOG := preload("res://world/inventory/item_catalog.gd")
const CHECK_EVERY := 2.0

var item_id := ""
var mod_id := ""
var icon: Texture2D
## Called before copies are taken away, with the loan token of the one that stays ("" when none does),
## for what has to be undone first (a rider put off the copter; the one that stays is left as it is).
var before_clear := Callable()
## Called instead of putting a new one in the case, when the mod has somewhere of its own for it;
## returns whether it did.
var place_new := Callable()
## This mod's pack as Settings > Mods switches it; empty when the mod runs from source.
var pack_file := ""
var game: Node
var _off := false
var _wait := CHECK_EVERY


func _ready() -> void:
	for row: Dictionary in Mods.list():
		if str(row.get("id", "")) == mod_id: pack_file = str(row.get("file", ""))
	if not pack_file.ends_with(".pck"): pack_file = ""
	_show_icon(true)
	Mods.world_ready.connect(_on_world_ready)
	Mods.world_closed.connect(_on_world_closed)
	if is_instance_valid(Mods.game): _on_world_ready(Mods.game)


func _exit_tree() -> void:
	_show_icon(false)


func _on_world_ready(world: Node) -> void:
	game = world
	_spawn.call_deferred(world)


func _on_world_closed(_world: Node) -> void:
	game = null


## A spawn: the player has one, or none while the mod is switched off. Waits for the briefcase to be up.
func _spawn(world: Node) -> void:
	for i in 60:
		if game != world or not is_instance_valid(world): return
		var store := _store()
		if store != null and bool(store.get("writable")):
			var off := switched_off()
			var gone := clear() if off else _keep_one()
			if gone > 0: print("[%s] %d spare %s taken away" % [mod_id, gone, item_id])
			if not off and count() == 0: _new_one()
			return
		await get_tree().create_timer(1.0).timeout


func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0: return
	_wait = CHECK_EVERY
	var off := switched_off()
	if off == _off or _menu_open(): return
	_off = off
	switched.emit(off)
	if not is_instance_valid(game): return
	if off: print("[%s] switched off in Settings > Mods: %d %s taken away" % [mod_id, clear(), item_id])
	elif count() == 0: _new_one()


## One for a player who has none: wherever `place_new` puts it, else in the case.
func _new_one() -> bool:
	if place_new.is_valid() and bool(place_new.call()): return true
	return give()


## Settings > Mods has this mod's pack switched off; it goes at the next launch.
func switched_off() -> bool:
	return not pack_file.is_empty() and LOADER.disabled_files().has(pack_file)


## Settings, the pause menu or the saves are open. Each holds the player's controls while open and gives
## them back as it found them when it closes, so what the switch takes away (a rider put off the copter,
## his controls given back) waits until it is closed: done under Settings, closing it would lock him again.
func _menu_open() -> bool:
	if not is_instance_valid(game): return false
	for menu_name: String in ["settings_menu", "pause_menu", "save_menu"]:
		var menu: Variant = game.get(menu_name)
		if is_instance_valid(menu) and (menu as Object).get("opened") == true: return true
	return false


## One into the case, in its first free slot after the quick slots when there is one. False when the
## case is full: then there is none until a spawn finds room.
func give() -> bool:
	var store := _store()
	if store == null: return false
	var slot := int(store.call("grant", item_id, 1))
	if slot < 0:
		print("[%s] no room in the briefcase for %s" % [mod_id, item_id])
		return false
	if slot < HOTBAR.SLOTS:
		var slots: Array = store.get("slots")
		for target in range(HOTBAR.SLOTS, slots.size()):
			if not (slots[target] as Dictionary).is_empty(): continue
			if bool(store.call("move_slot", slot, target)): slot = target
			break
	print("[%s] %s is in briefcase slot %d" % [mod_id, item_id, slot + 1])
	return true


## The copies a save brought back go but one: the first in the case, which stays in its slot; with none
## in the case, the first set down or in a home. Returns how many went.
func _keep_one() -> int:
	var store := _store()
	if store == null: return 0
	var slots: Array = store.get("slots")
	for i in slots.size():
		if CATALOG.canonical(str((slots[i] as Dictionary).get("id", ""))) == item_id: return clear(i)
	var loans: Dictionary = store.get("loans")
	for token: Variant in loans:
		if CATALOG.canonical(str((loans[token] as Dictionary).get("id", ""))) == item_id: return clear(-1, str(token))
	return 0


## Every copy goes: out of the case, out of a hand, off the ground, out of a home. Returns how many.
## One stays when asked: a unit in the slot `keep_slot`, or the loan `keep_token`.
func clear(keep_slot := -1, keep_token := "") -> int:
	var store := _store()
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	if store == null or briefcase == null: return 0
	if before_clear.is_valid(): before_clear.call(keep_token)
	var gone := 0
	var hands_emptied := false
	var loans: Dictionary = store.get("loans")
	var loose: Dictionary = briefcase.get("loose")
	var held: Dictionary = briefcase.get("held")
	for token: Variant in loans.keys():
		if str(token) == keep_token or CATALOG.canonical(str((loans[token] as Dictionary).get("id", ""))) != item_id: continue
		var body: Variant = loose.get(token)
		for side: Variant in held.keys():
			if held[side] == body:
				_empty_hand(briefcase, str(side))
				hands_emptied = true
		if bool(store.call("consume", str(token))): gone += 1
		loose.erase(token)
		if is_instance_valid(body): (body as Node).queue_free()
	# A unit at a time out of each slot (taken out, then used up), so that one can stay.
	var slots: Array = store.get("slots")
	for i in slots.size():
		var slot: Dictionary = slots[i]
		if slot.is_empty() or CATALOG.canonical(str(slot.get("id", ""))) != item_id: continue
		for unit in int(slot.get("count", 0)) - (1 if i == keep_slot else 0):
			if bool(store.call("consume", str(store.call("take", i)))): gone += 1
	if hands_emptied and briefcase.has_method("_refresh_holding"): briefcase.call("_refresh_holding")
	return gone


## Copies the player has: in the case, and out of it (in a hand, set down, in a home). One in a hand
## from the case is a slot's own unit, counted once.
func count() -> int:
	var store := _store()
	if store == null: return 0
	var total := 0
	for slot: Variant in store.get("slots"):
		if slot is Dictionary and CATALOG.canonical(str((slot as Dictionary).get("id", ""))) == item_id: total += int((slot as Dictionary).get("count", 0))
	for loan: Variant in (store.get("loans") as Dictionary).values():
		if CATALOG.canonical(str((loan as Dictionary).get("id", ""))) == item_id and not bool((loan as Dictionary).get("equipped", false)): total += 1
	return total


## A hand whose item is gone, emptied the way the game empties one after an eaten portion
## (food_interaction.gd).
func _empty_hand(briefcase: Node, side: String) -> void:
	(briefcase.get("held") as Dictionary).erase(side)
	var track: Variant = briefcase.get("_track")
	if track is Dictionary: (track as Dictionary).erase(side)
	if briefcase.has_method("_claim"): briefcase.call("_claim", side, false)


func _store() -> Object:
	var briefcase: Node = game.get("inventory") if is_instance_valid(game) else null
	return briefcase.get("inventory") if briefcase != null else null


## The briefcase draws an item's picture from item_catalog.gd's cache, which it fills from the game's
## baked icons before falling back to drawn initials. This item's picture goes straight into the cache.
func _show_icon(on: bool) -> void:
	var catalog: Object = load("res://world/inventory/item_catalog.gd")
	var icons: Variant = catalog.get("_icons") if catalog != null else null
	if icon == null or not icons is Dictionary: return
	if on: (icons as Dictionary)[item_id] = icon
	elif (icons as Dictionary).get(item_id) == icon: (icons as Dictionary).erase(item_id)
