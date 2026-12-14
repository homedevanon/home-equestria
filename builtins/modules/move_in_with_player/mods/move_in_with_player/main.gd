extends Node
## Move In With Anon. The game's move-in is Anon moving into his partner's home; a partner with none can't. With this
## mod, when such a partner agrees to move in, the game's own move-in resolves to his house instead
## (relationship_runtime_ext.gd), and the game records it as their shared home (player_bonds.gd shared_home_id) and
## makes it theirs (its bed for two).
##
## How it changes the game: as each world is ready, its relationship runtime and its population take this mod's
## subclasses of their scripts (relationship_runtime_ext.gd, pony_population_ext.gd), their state carried over
## (_adopt). Not mod.json "extends": on the player's build the game's scripts are binary tokens, and on game 0.3.0,
## where this was first made, the mod loader couldn't compile an extension over those, and its plain take-over left
## the world unable to load. Giving the two objects a subclass of their own script works on every version. This keeps
## her life there:
## - As one of its residents, by default: her roster place moves to his house's region (so her days are planned there,
##   as any resident's), and she's listed in his house (pony_population_ext.gd), so her home, her bed and her name on
##   it are the game's ("Anon and Celestia's house"). What her roster place was is kept, and given back if they part.
## - As a sleeper only, for a character another mod keeps off the roster or runs itself (set_sleeper_only(id)): she's
##   among his house's sleepers, its bed hers to share, her home to the living world and to the game is his house
##   (pony_population_ext.gd home_house: from 0.3.1 the game's night sends a pony with no home elsewhere), and at her
##   bedtime she's sent to their bed whenever she's about (night_rest.gd send_to_bed), unless she's in a conversation
##   or about somepony's request, as the game's own bedtime waits. Her roster place and where she is otherwise stay
##   her own mod's; if it puts her on his town's roster, she's kept off the game's house lists all the same
##   (pony_population_ext.gd _assign_houses), so no house of her own and no house's name. Nothing in this pack calls
##   it: it is there for other mods.
## - A princess who lives with him isn't also sent on a chance visit (princess_visits.gd): each day's roll for her is
##   marked done, as the game marks a visit that came.
## - His house changing (a later game version or another mod could give him another): partners who shared the old one
##   share the new one, and a resident's roster place follows it (_carry_partners).
## - Several partners in one house (two living with him, or a Mirror Pool copy of one, who keeps her shared home), in
##   his house or in one he moved into: one shared bed, the house's sleepers its residents, him and every partner, and
##   set again when one leaves (relationship_runtime_ext.gd _apply_household). A copy isn't on the roster, so she lives
##   there as a sleeper, not a resident: her name isn't on the house.
## - Switched off in Settings (the game frees a stopped entry and asks it to undo what it changed): resident partners
##   get their roster places back and leave his house's list, and his house's sleepers are the game's (_exit_tree);
##   the game's two objects keep this mod's subclasses, which answer as the game's own with this node gone (but for
##   several partners in one house, which stays right until the world closes). Switched on again, they move back in
##   (their old places are kept in the save). Switched on with a world up, the first check waits for the mods that
##   keep sleeper-only partners to register them (also kept in the save). The roster can't be changed at run time
##   only: the game writes it into every world save and back on load.
## - His front door, for a partner taller than it: the game lets a pony through a house's door only if she fits it
##   (house_interior.gd fits), and half of Ponyville's plots have doors lower than Celestia needs. His house takes this
##   mod's subclass of the game's house script (house_interior_ext.gd) once somepony lives with him, and for a pony who
##   lives or sleeps there through this mod the door's height no longer counts (door_profile); her width is still the
##   game's to judge, and every other pony and every other house keep the game's rule. Whoever stands inside his house
##   may walk out whatever her height (the house's own answer, with or without this mod's node: after a break-up, or
##   with the mod switched off, a tall pony indoors isn't shut in); that lets nopony in.
## The game's own house pass never houses a partner: it would give her the emptiest plot in town, and its family step
## would bring her housemate after her for good. So she is listed with him before anything runs that pass: at a
## move-in before her roster place is saved (_refresh), and at a load before the game's first pass, which it runs
## while it is still making the world (_on_population_made). After a world's first refresh the houses are assigned
## once more, so a plot the game gave her while this mod wasn't in charge is given up at once (_reassign_once).
## Partners who have a home of their own keep the game's way: he moves into hers. If the game ever has a move-in with
## the player of its own (game_has_own: told by a few likely names for it), this steps aside entirely. Saved in the
## world (Mods.state("move_in_with_player")): roster places kept, sleeper-only ids, his house as last seen.
##
## For other mods: the node is in the group "move_in_with_player". set_sleeper_only(id), lives_with_player(id),
## player_home(), handles(id), game_has_own().

const GROUP := "move_in_with_player"
const OWNER := "move_in_with_player"
const ESSENCE := preload("res://world/life/essence.gd")
const NIGHT_REST := preload("res://world/life/night_rest.gd")
const CONFIG := preload("res://world/population/pony_population_config.gd")
## Ponies the game gives a home of their own outside the region whose residents it houses (game 0.3.1: Zecora's hut,
## kept for her by zecora_hut.gd), as NIGHT_REST.SKY_HOMES is the game's own list for the sky. A later game version
## with more such homes means one more name here.
const HOMES_ELSEWHERE := ["zecora"]
const CHECK_SECONDS := 1.0
## Hours before her bedtime that a sleeper-only partner is sent to bed (so the night's own step never curls her up where
## she stands first).
const EARLY := 0.2
## Signs of the game's own move-in with the player: a method on its relationship runtime or bonds, or a bond kind.
const GAME_METHODS := ["move_in_with_player", "player_home_for_offer", "_player_home_for_offer", "partner_moves_in"]
const GAME_KINDS := ["move_in_player", "move_in_with_player", "partner_move_in"]

var game: Node
## Ponies living with him as sleepers only (other mods' choice): id -> true. Kept in the world's save too
## (Mods.state(OWNER).sleeper_only), so a restart of this mod knows them before their mod calls again.
var _sleeper_only := {}
## Checks to wait before the first refresh when this mod starts with a world already up (switched on in Settings):
## other mods register their sleeper-only partners on their own ticks.
var _settle_checks := 0
## Who lives with him now, by the game's shared home: id -> his house's place id. Refreshed every CHECK_SECONDS.
var _living := {}
## His house as of the last check (also in the save: Mods.state(OWNER).home), to see it change.
var _last_home := ""
var _tick := 0.0
var _beds := {}   # id -> the night she was last sent to bed
var _bed_tries := {}   # id -> when (seconds) she was last sent
## A night's bed request that came to nothing (picked up, another command, her own [wake_up]): sent again after this.
const BED_RETRY := 300.0
## Whether the game has a move-in with the player of its own (game_has_own), worked out as a world opens, and again each
## check until its relationship runtime and its bonds are both there to look at (_own_known): a script gains no methods
## while it runs.
var _game_own := false
var _own_known := false
## Objects left alone because they weren't on the game script expected, by instance id: said once for each (_adopt is
## asked every second).
var _refused := {}
## What the game lacks of what this mod calls and reads with no check of its own at the call (_look_for_game_parts),
## found as a world opens: empty on the game versions it was made for. With anything in it this mod does nothing in that
## world.
var missing: PackedStringArray = []
## The game's population script, for the population as the game makes it (_on_population_made).
const GAME_POPULATION := "res://world/population/pony_population.gd"
## This world's houses have been assigned once more after its first refresh (_reassign_once).
var _reassigned := false
## Said once a world: the game refused a roster this mod had changed (_save_roster).
var _roster_refused := false
## This mod's subclass of the game's house script (_door_ext), loaded when first wanted: a script the game has changed
## under can't be used, and then only the door's help is lost (_door_off, said once), not the mod.
const DOOR_EXT := "res://mods/move_in_with_player/house_interior_ext.gd"
var _door_script: Script
var _door_off := false


func _ready() -> void:
	add_to_group(GROUP)
	Mods.world_ready.connect(_on_world_ready)
	Mods.on_node(GAME_POPULATION, _on_population_made)
	Mods.world_closed.connect(func(_world: Variant = null) -> void:
		game = null
		_game_own = false
		_own_known = false
		_living.clear())
	# Switched on with a world up (Settings > Mods): the first refresh waits a couple of checks, so the mods that keep
	# sleeper-only partners have registered them first.
	if Mods.game != null: _on_world_ready(Mods.game, 2)


func _on_world_ready(world: Node, settle := 0) -> void:
	game = world
	_living.clear()
	_beds.clear()
	_refused.clear()
	_reassigned = false
	_roster_refused = false
	missing = _look_for_game_parts()
	if not missing.is_empty():
		push_warning("[move_in] made for game 0.3.1: this version lacks %s. Move In With Anon does nothing in this world." % ", ".join(missing))
		return
	_look_for_own()
	for id: Variant in (_state().get("sleeper_only", {}) as Dictionary): _sleeper_only[str(id)] = true
	_adopt_all()
	_last_home = str(_state().get("home", ""))
	_settle_checks = settle
	# Not while the game has a move-in with the player of its own: this mod then changes nothing, at a world's
	# opening either (until 0.1.2 this one refresh still ran, and moved roster places).
	if settle == 0 and not _game_own:
		_refresh()
		_reassign_once()
	_give_back_strays()
	print("[move_in] ready: %d living with Anon%s" % [_living.size(), " (the game has its own: standing aside)" if _game_own else ""])


## The world's population as the game makes it (Mods.on_node: at its `ready`, inside the game's add_child, before the
## game sets it up, puts the save's roster on it and runs its first house pass: game.gd, living_world_runtime.gd
## bind_population). The world isn't announced until after that pass, and with a partner living with him it was the
## game's own at every load: she was a town resident with no house to it, got the emptiest plot for that pass, and
## where the roster had split a household her housemate was moved into that plot after her and stayed there. So with
## anypony living with him by the game's records, the population is on this mod's script from here, and that first
## pass already keeps her off the game's lists. Nothing else is done here; _on_world_ready does the rest as before.
## Not for a world that is up already (this mod switched on in Settings: _on_world_ready waits there).
func _on_population_made(node: Node) -> void:
	var world := node.get_parent()
	if world == null or world.get("population") != node or node.get_script() == POPULATION_EXT: return
	if is_instance_valid(Mods.game) and Mods.game == world: return
	game = world
	_living.clear()
	_refused.clear()
	missing = _look_for_game_parts()
	if not missing.is_empty(): return
	_look_for_own()
	if _game_own: return
	for id: Variant in (_state().get("sleeper_only", {}) as Dictionary): _sleeper_only[str(id)] = true
	_living = _partners_now(false)
	if _living.is_empty(): return
	_adopt(node, POPULATION_EXT)
	print("[move_in] %d living with Anon as this world is made: the population is on its move-in script before the game's first house pass" % _living.size())


## What this mod calls or reads in the game with no check of its own at the call (game 0.3.1's names), looked for as a
## world opens: the names of what is missing. A part of the game that isn't there at all is no miss: each use checks
## for that itself.
func _look_for_game_parts() -> PackedStringArray:
	var gone: PackedStringArray = []
	var population := _population()
	if population != null:
		if not population.get("available") is Dictionary: gone.append("population.available")
		for method: String in ["home_house", "residents_of", "_signature"]:
			if not population.has_method(method): gone.append("population.%s" % method)
		if not population.get("live") is Dictionary: gone.append("population.live")
		# Read as text to tell a spawn under way (_adopt_all): a name that's gone would read as one for ever.
		if not "_spawning" in population: gone.append("population._spawning")
		var config: Variant = population.get("config")
		if config is Object:
			if not (config as Object).get("assignments") is Dictionary: gone.append("population.config.assignments")
			if not (config as Object).has_method("save_file"): gone.append("population.config.save_file")
	var bonds := _bonds()
	if bonds != null:
		for method: String in ["record_for", "_save"]:
			if not bonds.has_method(method): gone.append("player_bonds.%s" % method)
	# The game's night and its princesses' chance visits, where they are there (made after the population: not yet as
	# the population is made, _on_population_made).
	var rest: Node = get_tree().get_first_node_in_group("night_rest") if is_inside_tree() else null
	if rest != null and is_instance_valid(game) and game.is_ancestor_of(rest) and not rest.get("_bed_requests") is Dictionary: gone.append("night_rest._bed_requests")
	var chance: Node = game.get_node_or_null("PrincessVisits") if is_instance_valid(game) else null
	if chance != null and not chance.has_method("_mark_done"): gone.append("princess_visits._mark_done")
	# The game's scripts this mod extends: one the game has changed under gives a script that can't be used, and putting
	# that on a game object would leave the object with no script at all.
	for script: Script in [RUNTIME_EXT, POPULATION_EXT]:
		if not script.can_instantiate(): gone.append("a game script %s can extend" % script.resource_path.get_file())
	return gone


## Switched off in Settings (the game frees a stopped entry, and asks it to undo what it changed): partners living with
## him as residents get their roster places back (kept in the save, so switching it on again moves them back in), and his
## house's sleepers are the game's again. The world's population and relationship runtime keep this mod's subclasses:
## swapping a script mid-game drops the coroutines its old instance has waiting, and with this node gone both answer as
## the game's own (_assign_houses, _home_for_offer, _apply_household). A partner's own mod may see this mod gone and do
## its own (Queen Chrysalis's has her visit as before).
func _exit_tree() -> void:
	# Out of the group and nopony listed first: the population keeps this mod's script, and its house pass (run by the
	# roster's save below) would otherwise list them in his house again from this node, still in the tree as it leaves.
	remove_from_group(GROUP)
	var living := _living.duplicate()
	_living.clear()
	if not is_instance_valid(game) or _game_own or not missing.is_empty(): return
	var population := _population()
	var config: Object = population.get("config") if population != null else null
	var kept: Dictionary = _state().get("roster_before", {})
	var changed := false
	if config != null:
		var assignments: Dictionary = config.get("assignments")
		var was := {}
		for id: String in living:
			if _sleeper_only.has(id) or not kept.has(id): continue
			var before := str(kept[id])
			was[id] = assignments.get(id)
			if before.is_empty(): assignments.erase(id)
			else: assignments[id] = before
			_unhouse(population, id)
			changed = true
		if changed and not _save_roster(population, config, was): changed = false
	var home := _house(player_home())
	if home != null and population != null: home.call("set_sleepers", _game_sleepers(home, population))
	print("[move_in] switched off: %s" % ("roster places given back" if changed else "nothing to give back"))


## --- For other mods ---

## `id` lives with him as a sleeper only, never a listed resident: her place on the roster and where she is otherwise
## stay the calling mod's.
func set_sleeper_only(id: String, on := true) -> void:
	var known: Dictionary = _state().get("sleeper_only", {}) if _state().get("sleeper_only") is Dictionary else {}
	if on:
		# Taken the resident way before her mod called (a start order, or this mod switched on mid-game): her roster
		# place back as it was.
		if not _sleeper_only.has(id) and _living.has(id): _give_back(id)
		_sleeper_only[id] = true
		known[id] = true
	else:
		_sleeper_only.erase(id)
		known.erase(id)
	if is_instance_valid(game):
		_state()["sleeper_only"] = known
		Mods.save_changed()


func is_sleeper_only(id: String) -> bool:
	return _sleeper_only.has(id)


## They share his house, by the game's own record: true whether or not this mod is standing in (also while the game
## has a move-in of its own, or parts of the game are missing).
func lives_with_player(id: String) -> bool:
	return _living.has(id) or (not player_home().is_empty() and _shared_home(id) == player_home())


## This mod has her move-in in hand: it's standing in (not the game's own), and she has no home of her own.
func handles(id: String) -> bool:
	return missing.is_empty() and not _game_own and not _has_own_house(id)


## His house's place id (the house the game gave him: arrival_story.gd data.home), "" without one.
func player_home() -> String:
	var story: Node = get_tree().get_first_node_in_group("arrival_story") if is_inside_tree() else null
	var data: Variant = story.get("data") if story != null else null
	return str((data as Dictionary).get("home", "")) if data is Dictionary else ""


## The relationship runtime's question (relationship_runtime_ext.gd), for a partner the game finds no home for just now:
## his house if she has no home of her own at all; "" if she has one that only isn't in the world at the moment (the
## game then has no move-in to offer, as without this mod), if the game has its own move-in with the player, or if he
## has no house.
func player_home_for(id: String) -> String:
	if _game_own or not missing.is_empty() or _has_own_house(id): return ""
	return player_home()


## The population's question for a pony the game finds no home for (pony_population_ext.gd home_house): his house, for a
## partner living with him as a sleeper only, while it's in the world; else null (everypony else, or the game has its own).
func sleeper_home(id: String) -> Node3D:
	if _game_own or not _sleeper_only.has(id) or not lives_with_player(id): return null
	return _house(player_home())


## For the population's house pass (pony_population_ext.gd): partners living with him as residents, id -> his house.
func listed_partners() -> Dictionary:
	if _game_own or _living.is_empty(): return {}
	var out := {}
	for id: String in _living:
		if not _sleeper_only.has(id): out[id] = _living[id]
	return out


## For the population's house pass (pony_population_ext.gd): partners living with him as sleepers only, id -> his house.
## Their own mod may put them on his town's roster (for a resident's day there): the pass keeps them
## off its lists, so no house of their own, and no house's name.
func sleeper_partners() -> Dictionary:
	if _game_own or _living.is_empty(): return {}
	var out := {}
	for id: String in _living:
		if _sleeper_only.has(id): out[id] = _living[id]
	return out


## The game has a move-in with the player of its own (a future version): this mod then does nothing.
func game_has_own() -> bool:
	return _game_own


## _game_own for this world, from its relationship runtime and its bonds; _own_known once both were there to look at.
func _look_for_own() -> void:
	var runtime: Node = get_tree().get_first_node_in_group("player_relationships") if is_inside_tree() else null
	var bonds := _bonds()
	_own_known = runtime != null and bonds != null
	_game_own = false
	for name: String in GAME_METHODS:
		if runtime != null and runtime.get_script() != null and _game_method(runtime.get_script(), name): _game_own = true
		if bonds != null and bonds.has_method(name): _game_own = true
	if bonds != null:
		var kinds: Variant = bonds.get("KINDS")
		if kinds is Array:
			for kind: String in GAME_KINDS:
				if kind in (kinds as Array): _game_own = true


## The method is the game's own, not this mod's extension (which defines none of these).
static func _game_method(script: Script, name: String) -> bool:
	for row: Dictionary in script.get_script_method_list():
		if str(row.name) == name: return true
	return false


## --- Each second ---

func _process(delta: float) -> void:
	_tick += delta
	if _tick < CHECK_SECONDS: return
	_tick = 0.0
	if not is_instance_valid(game) or not missing.is_empty(): return
	if not _own_known: _look_for_own()
	if _game_own: return
	_adopt_all()
	if game.get_node_or_null("LoadingCover") != null: return
	if _settle_checks > 0:
		_settle_checks -= 1
		return
	_refresh()
	_reassign_once()
	var population := _population()
	if population == null: return
	var home := _house(player_home())
	for id: String in _living:
		if _sleeper_only.has(id) and home != null:
			ESSENCE.remember(population, "home:" + id, home.call("center"))
			_bedtime(id, home, population)
		if id in CONFIG.PRINCESSES: _no_chance_visit(id)
	if home != null: _sleepers(home, population)


## Who lives with him, from the game's own records, and what follows when that changes: moving in, moving out.
func _refresh() -> void:
	if _game_own: return
	var bonds := _bonds()
	var place := player_home()
	if bonds == null: return
	if not place.is_empty() and place != _last_home:
		if not _last_home.is_empty(): _carry_partners(bonds, _last_home, place)
		_last_home = place
		_state()["home"] = place
		Mods.save_changed()
	var now := _partners_now()
	for id: String in now:
		if _living.has(id): continue
		# Listed with him first: _moved_in saves the roster with her in his town, and that save runs the game's house
		# pass. Not yet listed (as until 0.1.2), she was a town resident with no house to that pass: it gave her the
		# emptiest plot, and its family step moved a housemate of hers in after her.
		_living[id] = place
		_moved_in(id, place)
	for id: String in _living.keys():
		if not now.has(id): _moved_out(id)
	_living = now


## Who shares his house by the game's own records: id -> his house. `in_catalogue`: only ponies the population can
## bring (a partner the game no longer has, her mod removed, keeps her record, but there's nopony to house); false
## as the population is made, before its catalogue is read (_on_population_made).
func _partners_now(in_catalogue := true) -> Dictionary:
	var now := {}
	var bonds := _bonds()
	var place := player_home()
	if bonds == null or place.is_empty(): return now
	var records: Variant = (bonds.get("data") as Dictionary).get("records", {}) if bonds.get("data") is Dictionary else {}
	if not records is Dictionary: return now
	var population := _population()
	var available: Dictionary = population.get("available") if population != null and population.get("available") is Dictionary else {}
	for id: String in records:
		if in_catalogue and not available.has(id): continue
		var row: Variant = (records as Dictionary)[id]
		if row is Dictionary and str((row as Dictionary).get("shared_home_id", "")) == place: now[id] = place
	return now


## The houses assigned once more after a world's first refresh (the population's own reassign_houses), with somepony
## living with him and the population on this mod's script: a plot the game's own pass gave a partner while this
## mod wasn't in charge (switched off, or switched on with the world up) is given up now, not at the next question
## about a house. Left for the next check while the population can't be taken over yet (a spawn under way).
func _reassign_once() -> void:
	if _reassigned or _game_own: return
	var population := _population()
	if population == null: return
	if _living.is_empty():
		_reassigned = true
		return
	if population.get_script() != POPULATION_EXT: return
	_reassigned = true
	if population.has_method("reassign_houses"): population.call("reassign_houses")


## His house changed (a later game version, or another mod, gives him another; the game grants one only once): partners who
## shared the old one share the new one, written as the game itself writes it (player_bonds.gd _save), and a resident's
## roster place follows it. The game's own household step then moves their bed (relationship_runtime.gd
## _apply_household). Without this a change of house would read as a parting.
func _carry_partners(bonds: Node, old: String, new: String) -> void:
	var records: Variant = (bonds.get("data") as Dictionary).get("records", {}) if bonds.get("data") is Dictionary else {}
	if not records is Dictionary: return
	for id: String in (records as Dictionary).keys():
		var row: Dictionary = bonds.call("record_for", id)
		if str(row.get("shared_home_id", "")) != old: continue
		row["shared_home_id"] = new
		bonds.call("_save", id, row)
		print("[move_in] his home is %s now (it was %s): %s lives with him there" % [new, old, id])
		if _living.has(id):
			_living[id] = new
			if not _sleeper_only.has(id): _moved_in(id, new)


## She's moved in: as a resident, her roster place follows his house (what it was is kept, to give back if they part).
func _moved_in(id: String, place: String) -> void:
	if _sleeper_only.has(id):
		print("[move_in] %s lives with Anon now (a sleeper in %s)" % [id, place])
		return
	var population := _population()
	var config: Object = population.get("config") if population != null else null
	if config == null: return
	var assignments: Dictionary = config.get("assignments")
	var region := str(population.get("HOME_REGION")) if population.get("HOME_REGION") != null else "ponyville"
	var home := _house(place)
	if home != null: region = str(WorldLayout.nearest(home.global_position).get("id", region))
	var kept: Dictionary = _state().get("roster_before", {})
	var noted := not kept.has(id)
	if noted: kept[id] = str(assignments.get(id, ""))
	_state()["roster_before"] = kept
	if str(assignments.get(id, "")) != region:
		var before := {id: assignments.get(id)}
		assignments[id] = region
		if not _save_roster(population, config, before):
			# The game wouldn't have the roster with her in his town: her place is as it was, and nothing is kept to
			# give back. She still shares his house by the game's record, listed there while her place allows.
			if noted: kept.erase(id)
			Mods.save_changed()
			print("[move_in] %s lives with Anon now (in %s; her roster place stays as it was)" % [id, place])
			return
	Mods.save_changed()
	print("[move_in] %s lives with Anon now (a resident of %s, in %s)" % [id, place, region])


## They've parted (the game's break-up clears their shared home): her roster place as it was. Off the list first, or the
## population's house pass, run by the roster's save, lists her in his house again (listed_partners).
func _moved_out(id: String) -> void:
	_living.erase(id)
	_give_back(id)
	print("[move_in] %s no longer lives with Anon" % id)


## Her roster place as it was before she moved in (kept in the save), and the keeping done.
func _give_back(id: String) -> void:
	var kept: Dictionary = _state().get("roster_before", {})
	if not kept.has(id): return
	var population := _population()
	var config: Object = population.get("config") if population != null else null
	if config != null:
		var before := str(kept[id])
		var assignments: Dictionary = config.get("assignments")
		var was := {id: assignments.get(id)}
		if before.is_empty(): assignments.erase(id)
		else: assignments[id] = before
		_unhouse(population, id)
		# A roster the game refuses (the town she came from is gone from it): her place stays where it is, and what it
		# was stays kept.
		if not _save_roster(population, config, was): return
	kept.erase(id)
	Mods.save_changed()


## Off his house's list: the game's house pass never takes a pony back out of a house when her roster place leaves
## Ponyville, so the house would keep her name ("Anon and Beauty's house") after a break-up.
func _unhouse(population: Node, id: String) -> void:
	var houses: Variant = population.get("houses") if population != null else null
	if not houses is Dictionary or not (houses as Dictionary).has(id): return
	(houses as Dictionary).erase(id)
	population.set("_houses_version", int(population.get("_houses_version")) + 1)


## At a world's start: roster places kept for partners who no longer live with him (they parted while this mod was off)
## go back.
func _give_back_strays() -> void:
	if _game_own or _bonds() == null: return
	var kept: Dictionary = _state().get("roster_before", {})
	var his := player_home()
	for id: String in kept.keys():
		var shared := _shared_home(id)
		if shared.is_empty() or (not his.is_empty() and shared != his):
			print("[move_in] %s no longer lives with Anon (parted while this mod was off): her roster place back" % id)
			_give_back(id)


## The roster written as the game writes it, and the living world told. `before`: the places this change touched as
## they were (id -> region, null for none). A roster the game refuses (pony_population_config.gd save_file: a pony or a
## region it doesn't know) is put back as it was, with one warning a world, and false: left changed in memory it
## would be in every save from then on, and the game would refuse those too.
func _save_roster(population: Node, config: Object, before := {}) -> bool:
	if not bool(config.call("save_file", population.get("config_path"))):
		var assignments: Dictionary = config.get("assignments")
		for id: Variant in before:
			if before[id] == null: assignments.erase(id)
			else: assignments[id] = before[id]
		if not _roster_refused:
			_roster_refused = true
			push_warning("[move_in] the game refused the roster with the place of %s changed: put back as it was" % ", ".join(before.keys().map(func(id: Variant) -> String: return str(id))))
		return false
	population.set("_stamp", population.call("_signature"))
	var life: Node = game.get("life") if is_instance_valid(game) else null
	if is_instance_valid(life) and life.has_method("_sync_roster"): life.call("_sync_roster")
	return true


## His house's sleepers as the game has them: its residents and him.
func _game_sleepers(home: Node3D, population: Node) -> Array:
	var want: Array = population.call("residents_of", str(home.call("place_id")))
	if not want.has("player"): want.append("player")
	return want


## His house's sleepers: its residents (her too, when she's one), him, and anyone living with him as a sleeper only. The
## game sets a house's sleepers from its residents when it streams in, and adds him when a move-in applies.
func _sleepers(home: Node3D, population: Node) -> void:
	var want := _game_sleepers(home, population)
	for id: String in _living:
		if _sleeper_only.has(id) and not want.has(id): want.append(id)
	var have: Variant = home.get("_sleepers")
	if have is Array:
		var lacking := false
		for id: String in want:
			if not (have as Array).has(id): lacking = true
		if not lacking: return
	RUNTIME_EXT.sleepers_into(home, want)


## A sleeper-only partner's bedtime, a little early: to their bed in his house, the AI's own [go_to_bed] way; the morning
## gets her up. Only while she's about (population.live): where she is otherwise is her own mod's. As the game's own
## bedtime does (night_rest.gd _talking, _busy), it waits while she's in a conversation or about something somepony asked
## of her (the player's commands, her own AI's), and a request that came to nothing is made again after BED_RETRY.
func _bedtime(id: String, home: Node3D, population: Node) -> void:
	var entry: Variant = (population.get("live") as Dictionary).get(id)
	if not entry is Dictionary: return
	var actor: Variant = (entry as Dictionary).get("actor")
	var clock := get_node_or_null("/root/TimeOfDay")
	var rest: Node = get_tree().get_first_node_in_group("night_rest")
	if clock == null or rest == null or not is_instance_valid(actor): return
	var night := int(clock.day) - (1 if float(clock.hours) < 16.0 else 0)
	if not _night(id, night, float(clock.hours)): return
	if (rest.get("_bed_requests") as Dictionary).has(id) or bool((actor as Node).get("sleeping")):
		_beds[id] = night
		return
	# The game's own night already has her on her way to bed or in it (its step for her, now that his house is her home to
	# it: pony_population_ext.gd home_house): it's the night's, and a request from here would start a second over it.
	var stepping: Variant = (rest.get("_state") as Dictionary).get(id) if rest.get("_state") is Dictionary else null
	if stepping is Dictionary and str((stepping as Dictionary).get("phase", "")) not in ["", "done"]:
		_beds[id] = night
		return
	if bool(rest.call("_talking", id)) or bool(rest.call("_busy", actor)): return
	# 0.3.1: he's lying in their bed already. Getting in is joining him, which the bed takes only from nearby, and each try
	# from further off stops her where she is (night_rest.gd send_to_bed). At her bedtime the game's own night walks her
	# over and offers to join him (_anon_in_bed): his house is her home to it (pony_population_ext.gd home_house).
	if rest.has_method("_player_rest_on") and rest.call("_player_rest_on", home.call("ensure_bed", id)) != null: return
	var now := Time.get_ticks_msec() * 0.001
	if int(_beds.get(id, -999)) == night and now - float(_bed_tries.get(id, -INF)) < BED_RETRY: return
	if bool(rest.call("send_to_bed", id, home, id)):
		_beds[id] = night
		_bed_tries[id] = now
		print("[move_in] bedtime: %s to their bed in %s" % [id, str(home.call("place_id"))])


static func _night(id: String, night: int, h: float) -> bool:
	var times: Vector2 = NIGHT_REST.bedtime(id, night)
	var bed := times.x - EARLY
	if bed < 0.0: bed += 24.0
	if bed > times.y: return h >= bed or h < times.y
	return h >= bed and h < times.y


## A princess living with him: today's chance visit already counts as come (princess_visits.gd _roll reads the game's
## own record of visits that came), so she isn't sent down from Canterlot as well.
func _no_chance_visit(id: String) -> void:
	var visits: Node = game.get_node_or_null("PrincessVisits")
	var clock := get_node_or_null("/root/TimeOfDay")
	if visits == null or clock == null: return
	var h := float(clock.hours)
	var key := ("day:%d" % int(clock.day)) if id == "celestia" else ("night:%d" % (int(clock.day) if h >= 12.0 else int(clock.day) - 1))
	var rolled: Variant = visits.get("_rolled")
	if rolled is Dictionary and float((rolled as Dictionary).get(key, 0.0)) == INF: return
	visits.call("_mark_done", key)


## --- The game's objects, with this mod's subclasses of their scripts ---

const RUNTIME_EXT := preload("res://mods/move_in_with_player/relationship_runtime_ext.gd")
const POPULATION_EXT := preload("res://mods/move_in_with_player/pony_population_ext.gd")


## The world's relationship runtime and population, on this mod's scripts (each once; a new world brings new ones). Not
## while the game has a move-in with the player of its own. Never mid-spawn: swapping a script drops the coroutines its
## old instance has waiting, and the population's spawn is one (it would never clear `_spawning`, and nopony would spawn
## again in that world). The next check tries again.
func _adopt_all() -> void:
	if not is_instance_valid(game) or _game_own or not missing.is_empty(): return
	var runtime: Variant = game.get("relationship_runtime")
	if runtime is Node and is_instance_valid(runtime): _adopt(runtime as Node, RUNTIME_EXT)
	var population: Variant = game.get("population")
	if population is Node and is_instance_valid(population) and str((population as Node).get("_spawning")) == "": _adopt(population as Node, POPULATION_EXT)
	_adopt_door()


## His house on this mod's subclass of the game's house script (house_interior_ext.gd: its door's answer for those who
## live there, door_profile), once somepony lives with him. A house he had before keeps the script and answers as the
## game's (door_profile knows his house by where he lives now); a house made anew (a load) is taken when it's seen.
## Never while its furniture is being laid: house_interior.gd _do_furnish waits on the furnisher over many frames, and
## swapping a script drops what its old instance has waiting (the house would never finish furnishing). What a house
## holds is its script's own variables (its floor plan and doorway, its bed and extra beds, its sleepers, how far its
## furnishing has got, what it has measured of its rooms): _adopt carries every one over and reads each back. Its
## timers and deferred calls name the house and a method, which the subclass has; its furniture, door and bed are
## its children and stay.
func _adopt_door() -> void:
	if _door_off or _living.is_empty(): return
	var home := _house(player_home())
	if home == null: return
	var script := _door_ext()
	if script == null or home.get_script() == script: return
	if not ("_furnished" in home and "furnish_done" in home and home.has_method("fits")):
		_door_help_off()
		return
	if bool(home.get("_furnished")) and not bool(home.get("furnish_done")): return
	_adopt(home, script)


func _door_ext() -> Script:
	if _door_script != null or _door_off: return _door_script
	var script: Script = (load(DOOR_EXT) as Script) if ResourceLoader.exists(DOOR_EXT) else null
	if script == null or not script.can_instantiate():
		_door_help_off()
		return null
	_door_script = script
	return script


## The game's house script isn't as this mod knows it (a later game version): the door's help alone is off, said once.
func _door_help_off() -> void:
	if _door_off: return
	_door_off = true
	push_warning("[move_in] made for game 0.3.1: this version's house script isn't as this mod knows it. A partner taller than his front door is held by the game's own door rule; the rest of Move In With Anon works as before.")


## The house's question (house_interior_ext.gd fits) about a pony the game's door rule refuses and who isn't standing
## inside it (the way out is the house's own to give). If `house` is his house and `profile` is the body, as it is
## now, of a pony who lives or sleeps there through this mod: a copy of the profile that clears any height, for the
## game's own rule to answer on (her width is the game's to judge still). Else null: the game's answer stands. Nothing
## is kept: a transformed princess or Queen Chrysalis in a shape is read by the body she has when the door is asked.
func door_profile(house: Node3D, profile: Resource) -> Resource:
	if _game_own or not missing.is_empty() or profile == null: return null
	var place := player_home()
	if place.is_empty() or _house(place) != house: return null
	for body: Node in _bodies_of_his_house(place):
		if body.get("profile") == profile:
			var lowered := profile.duplicate()
			lowered.set("clearance", 0.0)
			return lowered
	return null


## The bodies, as they are now, of the ponies who live or sleep in his house through this mod: everypony whose shared
## home it is by the game's record (those this mod lists, and relationship_runtime_ext.gd partners_of: a mirror-pool
## copy too), wherever the game keeps her body (the population's live list, the relationship runtime's actors).
func _bodies_of_his_house(place: String) -> Array[Node]:
	var ids := {}
	for id: String in _living: ids[id] = true
	var runtime: Variant = game.get("relationship_runtime") if is_instance_valid(game) else null
	var has_runtime := runtime is Node and is_instance_valid(runtime)
	if has_runtime and (runtime as Node).has_method("partners_of"):
		for id: Variant in ((runtime as Node).call("partners_of", place) as Array): ids[str(id)] = true
	var population := _population()
	var live: Variant = population.get("live") if population != null else null
	var actors: Variant = (runtime as Node).get("actors") if has_runtime else null
	var out: Array[Node] = []
	for id: String in ids:
		var entry: Variant = (live as Dictionary).get(id) if live is Dictionary else null
		var body: Variant = (entry as Dictionary).get("actor") if entry is Dictionary else null
		if not is_instance_valid(body) and actors is Dictionary: body = (actors as Dictionary).get(id)
		if is_instance_valid(body) and body is Node and not out.has(body): out.append(body as Node)
	return out


## `node` takes `script`, a subclass of its own, keeping every value its own script holds (a new script instance starts
## from its defaults; none of the three game scripts has an _init), each read back after. Its signals, groups and
## children are the node's and stay.
func _adopt(node: Node, script: Script) -> void:
	if node.get_script() == script: return
	# Onto this mod's subclass, from the game's own script (the test would let the game's script back on too, which
	# nothing asks for); and only a script that can make an instance (one the game has changed under can't, and an
	# object given it is left with no script at all).
	var base: Script = script.get_base_script()
	var current := node.get_script() as Script
	if not script.can_instantiate() or current == null or (current != base and current.get_base_script() != script):
		if not _refused.has(node.get_instance_id()):
			_refused[node.get_instance_id()] = true
			push_warning("[move_in] %s isn't on the game script expected (%s): left alone" % [node.name, base.resource_path if base != null else "?"])
		return
	var values := {}
	for row: Dictionary in node.get_property_list():
		if int(row.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE: values[row.name] = node.get(row.name)
	node.set_script(script)
	for name: String in values: node.set(name, values[name])
	# Read back: a value the new instance didn't take would leave the object changed by the swap.
	var lost: PackedStringArray = []
	for name: String in values:
		var now: Variant = node.get(name)
		if not (is_same(now, values[name]) or (typeof(now) == typeof(values[name]) and now == values[name])): lost.append(name)
	if lost.is_empty(): print("[move_in] %s on its move-in script (%d values carried over, each read back the same)" % [node.name, values.size()])
	else: push_warning("[move_in] %s on its move-in script: %d of its %d values didn't carry over (%s)" % [node.name, lost.size(), values.size(), ", ".join(lost)])


## --- Lookups ---

## Whether the game has a home for her that isn't his house. What's in the world just now isn't enough to tell: the
## game finds a pony's house only while that house is loaded (pony_population.gd home_house), so away from town every
## pony looks homeless, and a move-in agreed there would bring a pony who has a house into his: her saved address
## becomes his house, her own (the library, say) is no longer kept for her, and her family is housed anew. So she has
## one if the game finds it now, or else, unless she lives with him through this mod:
## - the world has an address saved for her that isn't his house (population.houses);
## - she lives in the region whose residents the game houses (HOME_REGION): each has a house, or gets one at the game's
##   next pass over them;
## - hers is a home in the sky (night_rest.gd SKY_HOMES), or one the game keeps for her elsewhere (HOMES_ELSEWHERE).
func _has_own_house(id: String) -> bool:
	var population := _population()
	if population == null: return false
	var his := player_home()
	var house: Variant = population.call("home_house", id)
	if house != null: return str((house as Node).call("place_id")) != his
	# Living with him through this mod: her roster place and her saved address are his.
	if _living.has(id) or (_state().get("roster_before", {}) as Dictionary).has(id): return false
	var houses: Variant = population.get("houses")
	if houses is Dictionary and (houses as Dictionary).has(id): return str((houses as Dictionary)[id]) != his
	var config: Variant = population.get("config")
	var assignments: Variant = (config as Object).get("assignments") if config is Object else null
	var region := str(population.get("HOME_REGION")) if population.get("HOME_REGION") != null else "ponyville"
	if assignments is Dictionary and str((assignments as Dictionary).get(id, "")) == region: return true
	return NIGHT_REST.SKY_HOMES.has(id) or id in HOMES_ELSEWHERE


func _shared_home(id: String) -> String:
	var bonds := _bonds()
	if bonds == null: return ""
	var row: Variant = bonds.call("record_for", id)
	return str((row as Dictionary).get("shared_home_id", "")) if row is Dictionary else ""


func _house(place: String) -> Node3D:
	if place.is_empty() or not is_inside_tree(): return null
	for node: Node in get_tree().get_nodes_in_group("house_interiors"):
		if node is Node3D and node.has_method("place_id") and str(node.call("place_id")) == place: return node as Node3D
	return null


func _bonds() -> Node:
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	return (context as Node).get("player_bonds") if context is Node else null


func _population() -> Node:
	return game.get("population") if is_instance_valid(game) else null


## This mod's section of the world's save (as Mods.state gives it), through this mod's own `game`: that is set as the
## population is made, before the game announces the world and Mods.state knows it.
func _state() -> Dictionary:
	var context: Variant = game.get("world_context") if is_instance_valid(game) else null
	var state: Variant = (context as Node).get("state") if context is Node and is_instance_valid(context) else null
	if not state is Dictionary: return {}
	if not (state as Dictionary).get("mods") is Dictionary: (state as Dictionary)["mods"] = {}
	var all: Dictionary = (state as Dictionary)["mods"]
	if not all.get(OWNER) is Dictionary: all[OWNER] = {}
	return all[OWNER]
