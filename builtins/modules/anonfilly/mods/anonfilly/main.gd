extends Node
## Anonfilly, the player's own filly form, living in Ponyville as an ordinary resident.
##
## Almost everything is data:
##
## - `identity` (anon_filly.tres): a young earth pony with AnonPony's green coat, black mane and
##   tail and black question-mark cutie mark, on the shared background rig. Her hair is the
##   player's own `anon_pony_hair.scn`, copied into this mod, so mane and tail move with the same
##   anchors and tail physics as every other background mare.
## - `merge/world/characters/background/catalog.json` adds her id to the population catalogue, so
##   the roster can place her.
## - `merge/world/population/default_assignments.json` gives her Ponyville as her home.
## - `anonfilly.json` + `anonfilly.md` give her a voice of her own for the AI director.
##
## Three things data cannot do, all fixed here:
##
## 1. Her day plan. game_mare_wiring.gd hard-codes `res://world/ai/schedules/<id>.json`, a game
##    path a mod cannot ship into, so her PonySchedule is pointed at this mod's JSON on spawn.
##
## 2. Being in the catalogue at every moment a save is read. PonyPopulationConfig.catalogue() only
##    lists her while `res://mods/anonfilly/anon_filly.tscn` resolves. If it does not:
##
##      - game_saves.valid() fails with "Unavailable pony: anonfilly" and the WHOLE save is
##        rejected ("Could not resume the saved game; started fresh"), and
##      - game_saves._tolerate() prunes her from the save's roster, which restore_residents()
##        then writes back to population.json, deleting her from the world for good.
##
##    Both are silent, so this script says out loud when the scene does not resolve.
##
## 3. Staying on the roster. PonyPopulationConfig.apply_data() REPLACES `assignments` wholesale,
##    so any world whose population.json predates this mod drops her. This script re-adds her and
##    rewrites that file.
##
## It also repairs a load bug in world/game_saves.gd that loses the whole save when loading from
## the pause menu; `_process` below carries the explanation, since it is not about her at all.

const ID := "anonfilly"
const SCHEDULE := "res://mods/anonfilly/schedule.json"
const SCENE := "res://mods/anonfilly/anon_filly.tscn"
## The pony rig: every background identity, Anonfilly included, runs on this script.
const BACKGROUND := "res://world/characters/background/background_pony.gd"
## How long to keep looking for the Schedule node game_mare_wiring.gd adds right after her.
const SCHEDULE_TRIES := 20
## Where she lives when the roster has lost her; the shipped default puts her in Ponyville.
const HOME := "ponyville"
## world/game_saves.gd. Static `pending` / `requested_world` live here, not on the world node.
const SAVES := preload("res://world/game_saves.gd")

var _schedules: Dictionary = {}   # pony -> true, so a rebuilt pony is wired again
var _checked := false


func _ready() -> void:
	_report_catalogue()
	get_tree().node_added.connect(_on_node_added)
	Mods.world_closed.connect(_fill_requested_world)
	set_process(true)
	Mods.on_node(BACKGROUND, _on_pony)
	Mods.world_ready.connect(_on_world_ready)
	# A mod switched on mid-game has missed world_ready; Mods.game is set for it.
	if Mods.game != null: _on_world_ready(Mods.game)


## Work around a load bug in world/game_saves.gd (see the block below).
##
## `load_save()` -- the pause menu's Saved games -> Load -- stages the document but never sets
## `GameSaves.requested_world`, the static game.gd reads before it opens a world:
##
##     pending=doc;restoring=true
##     get_tree().reload_current_scene()        # requested_world left empty
##
## The title screen's own loader (`stage()`) does set it, which is why only a load from inside a
## game is affected. With it empty, the reloaded world falls back to the default world id, so
## `take_resume()` compares the document against the wrong one:
##
##     if not doc.is_empty() and not valid(doc,host.context_world_id): _resume_failed(); return {}
##
## and `valid()` refuses it on its first line (`doc.get("world_id")!=world_id`). The player then
## sees "[saves] Could not resume the saved game; started fresh.", is asked who they are again and
## starts a brand-new world at the spawn point. That reads as "my save came back as the wrong
## character, and the town emptied", but nothing was restored at all: the save was discarded.
##
## A world whose id really is "default" never shows it, because the fallback happens to match.
##
## This node lives on the `Mods` autoload, so it survives `reload_current_scene()` and can repair
## the staged load before the new world consumes it. Fill in the world id the load is missing;
## never overwrite one the title screen already set.
##
## Timing is the whole trick, and `_process` is what makes it work. `load_save()` stages `pending`
## and calls `reload_current_scene()` in the same call; the scene change is deferred to the end of
## the frame, so idle frames still run with `pending` set and the new world not yet built. Polling
## there wins the race. `world_closed` fires too late (the old scene is freed after the new one
## loads) and `node_added` proved unreliable for this, so neither is used.
func _on_node_added(node: Node) -> void:
	var script := node.get_script() as Script
	var path := script.resource_path if script != null else ""
	if not path.ends_with("game.gd"): return
	_fill_requested_world()


func _fill_requested_world(_game: Node = null) -> void:
	if SAVES.pending.is_empty() or not SAVES.requested_world.is_empty(): return
	var world := str(SAVES.pending.get("world_id", ""))
	if world.is_empty(): return
	SAVES.requested_world = world
	print("[anonfilly] load into world %s: set the world id game_saves.load_save() left out" % world)


## The repair itself, every idle frame; see the block above for why this is the right hook.
func _process(_delta: float) -> void:
	_fill_requested_world()


## Say plainly whether the game can see her scene. Everything that reads a save depends on this,
## and when it is false the only symptom is a rejected save and a vanished pony.
func _report_catalogue() -> void:
	if ResourceLoader.exists(SCENE): return
	push_error("[anonfilly] %s does not resolve, so saves that mention her will be rejected and she " % SCENE
		+ "will be pruned from the roster. Reinstall the mod pack and restart.")


func _on_world_ready(game: Node) -> void:
	_checked = false
	# The population node is built a few frames after the world itself.
	for attempt in 240:
		if not is_instance_valid(game): return
		if _restore_roster(game): return
		await get_tree().physics_frame


## Make sure the live population knows her, in the two places a save is checked against.
## Returns true once done (or when there is nothing to fix), false to try again next frame.
func _restore_roster(game: Node) -> bool:
	var population: Node = game.get("population")
	if not is_instance_valid(population) or population.get("config") == null: return false
	# PonyPopulationConfig is a RefCounted, not a Node: typing it as Node is a runtime error.
	var config: RefCounted = population.config
	# Ready only after the roster has been read; assignments before that are the defaults.
	if not ("assignments" in config) or not (config.assignments is Dictionary): return false
	# Without the scene in the catalogue, adding the id would only make saves fail validation.
	if not ResourceLoader.exists(SCENE): return true
	# PonyPopulation caches the catalogue once, at setup(). If the mod's merged catalog.json was
	# not mounted at that instant, `available` lacks her forever and _spawn() cannot place her.
	var available: Variant = population.get("available")
	if available is Dictionary and not available.has(ID):
		population.available[ID] = SCENE
		print("[anonfilly] added her scene to the population catalogue")
	if config.assignments.has(ID): return true
	if _checked: return true
	_checked = true
	config.assignments[ID] = HOME
	# save_file validates before replacing, and writes the world's own population.json.
	if config.has_method("save_file") and not config.save_file(population.get("config_path")):
		push_warning("[anonfilly] could not add her to the roster: %s" % str(config.get("error")))
		return true
	# The population reloads its config on a signature change; nudge the stamp it compares.
	if "_stamp" in population and population.has_method("_signature"):
		population.set("_stamp", population.call("_signature"))
	print("[anonfilly] restored to the %s roster (this world's population file predates the mod)" % HOME)
	return true


func _on_pony(pony: Node) -> void:
	# Every background pony passes through here; only this mod's fledgling is ours.
	var identity: Variant = pony.get("identity")
	if not identity is Resource or str(identity.get("id")) != ID: return
	_hand_schedule(pony)


## Swap her Schedule's data for this mod's. The node is a child added by the game a moment after
## the pony itself, so wait for it rather than assuming it is there.
func _hand_schedule(pony: Node) -> void:
	for attempt in SCHEDULE_TRIES:
		if not is_instance_valid(pony) or not pony.is_inside_tree(): return
		var schedule: Node = pony.get_node_or_null("Schedule")
		if schedule != null:
			if _schedules.get(pony, false): return
			var text := FileAccess.get_file_as_string(SCHEDULE)
			var data: Variant = JSON.parse_string(text) if not text.is_empty() else null
			if data is Dictionary:
				schedule.schedule_path = SCHEDULE
				if "data" in schedule: schedule.set("data", data)
				_schedules[pony] = true
			else:
				push_warning("[anonfilly] %s is not valid JSON; she keeps the default wander" % SCHEDULE)
			return
		await get_tree().physics_frame
