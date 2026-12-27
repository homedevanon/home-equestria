extends SceneTree
## Core actions with every bundled mod mounted (modding overhaul pilot, 2026-12-03). Two base fixes
## nearly shipped without a compat rebuild because board_games_compat carried whole copies of
## interactor.gd, desktop_player.gd, voice_hud.gd and conversation_director.gd. The game now has hook
## points for them (world/modding/hooked_files.json), so this checks that the core actions still work
## as players use them, with the packs on top:
##   1. every bundled pack row mounted (when on and not held), no error, its mods without errors, and
##      every .gd it carries loads;
##   2. Board Games leaves the game's hook owners intact, and the loaded interactor has the hook point;
##   3. G pickup of a clip-tier pony (no collision capsule) through _looking_at_pony / _try_pick_up
##      (the mouse cannot be captured headless, so they are called directly), interact.picked_up once;
##   4. one spoken line through conversation_director's speak path starts exactly one caption;
##   5. Board Games' use provider is registered and answers a board table in view;
##   6. the words owner: an owner set on the HUD hides the caption, words_shown fires with shown 0.
## Checks that need the Mods hook API print SKIP when it is missing (not counted as failures).
## Game scripts are loaded at run time only: a preload would compile them before the packs mount.
##   XDG_DATA_HOME=<scratch>/xdg-core timeout -k 5 600 godot --headless --xr-mode off --audio-driver Dummy \
##     --path home-equestria-public -s res://tools/modding/test_core_actions.gd -- --bundled-dir=<root>/bundled_mods
## Prints CORE_ACTIONS_RESULT checks=N failures=M.

const HOOKED := "res://world/modding/hooked_files.json"

## The director's speak path without voice, LLM or world (the stubs of tools/ai/test_generated_intents.gd).
const DIRECTOR_SOURCE := """extends "res://world/ai/conversation_director.gd"
func _synthesize_voice(_text: String, _profile: Dictionary, _emotion: String, _done: Callable) -> bool: return true
func _ready() -> void: pass
func _process(_delta: float) -> void: pass
func _physics_process(_delta: float) -> void: pass
func _exit_tree() -> void: pass
func situation_block(_id: String) -> String: return "Synthetic observations."
func _show_indicator(_mode: String) -> void: pass
func _hide_indicator() -> void: pass
func _set_attention(_id: String, _listener: Node3D) -> void: pass
func _set_dialogue_face(_id: String, _face: String) -> void: pass
func _clear_dialogue_face(_id: String, _delivered:=false) -> void: pass
func _listener_available() -> bool: return true
func _audience(_actor: Node3D) -> Array[String]: return ["player"]
func _record_heard(_speaker: String, _listener: String, _text: String, _heard: Array[String]) -> void: pass
"""

class ActionRecorder extends Node:
	func commit(_id: String, _actions: Array, _targets: Dictionary, _turn: int) -> String: return ""
class Speech extends Node:
	var state := "idle"
	func set_muted(_value: bool) -> void: pass
class Actor extends Node3D:
	func is_speaking() -> bool: return false
	func stop_speaking() -> void: pass
class Table extends Node:
	var begun := 0
	func desktop_begin() -> bool:
		begun += 1; return true

var checks := 0
var failures := 0
var skips := 0
var events := {}

func _initialize() -> void: run.call_deferred()

func check(ok: bool, text: String) -> void:
	checks += 1
	print("[core_actions] ", "PASS " if ok else "FAIL ", text)
	if not ok: failures += 1

func skip(text: String) -> void:
	skips += 1
	print("[core_actions] SKIP ", text)

func mods_node() -> Node: return root.get_node_or_null("Mods")

func count_event(name: String) -> bool:
	var mods := mods_node()
	if mods == null or not mods.has_method("on_event"): return false
	events[name] = 0
	mods.call("on_event", "core_actions_test", name, func(_a = null, _b = null, _c = null) -> void: events[name] += 1)
	return true

func run() -> void:
	for i in 3: await process_frame
	var loader: GDScript = load("res://world/modding/mod_loader.gd")
	check(not (loader.packs as Array).is_empty(), "the Settings autoload booted the bundled packs (%d rows)" % (loader.packs as Array).size())
	check_packs(loader)
	check_hooked(loader)
	await check_pickup()
	await check_spoken_line()
	check_use_provider()
	await check_words_owner()
	print("CORE_ACTIONS_RESULT checks=%d failures=%d skips=%d" % [checks, failures, skips])
	quit(0 if failures == 0 else 1)

## 1. Rows and scripts.
func check_packs(loader: GDScript) -> void:
	for row: Dictionary in loader.pack_rows():
		if not row.bundled: continue
		var on := bool(row.enabled) and not bool(row.held) and str(row.superseded_by).is_empty()
		var mod_errors: Array = []
		var extensions: Array = []
		for mod: Dictionary in loader.mods:
			if mod.file == row.file: extensions.append_array(mod.extends)
			if mod.file == row.file and not (mod.errors as Array).is_empty(): mod_errors.append("%s: %s" % [mod.id, mod.errors])
		var bad: Array = []
		if on and row.mounted:
			var scripts: Array = Array(row.overrides).filter(func(path: String) -> bool: return path.ends_with(".gd"))
			for id: String in row.ids: scripts += scripts_under("res://mods/%s/" % id)
			for path: String in scripts:
				var script: Script = _installed_extension(loader,path) if path in extensions else load(path) as Script
				var abstract := script != null and script.has_method("is_abstract") and bool(script.call("is_abstract"))
				if script == null or (not abstract and not script.can_instantiate()): bad.append(path)
		check((row.mounted or not on) and str(row.error).is_empty() and mod_errors.is_empty() and bad.is_empty(),
			"%s: %s%s%s%s" % [row.file, "mounted" if row.mounted else ("off" if not on else "NOT mounted"),
			(" error " + str(row.error)) if not str(row.error).is_empty() else "", (" mod errors " + str(mod_errors)) if not mod_errors.is_empty() else "",
			(" scripts that do not load " + str(bad)) if not bad.is_empty() else ""])

# An extension can depend on the previous layer at the same target. Compiling
# its source in isolation skips the loader’s rebased parent, and may even
# replace the production cache entry during the test. Walk the actual chain
# and require the mounted source under that target, ignoring only its rewritten
# extends line. Each member must still instantiate.
func _installed_extension(loader: GDScript, path: String) -> Script:
	var source := FileAccess.get_file_as_string(path)
	var target: String = loader._extends_target(source,path)
	if target.is_empty(): return load(path) as Script
	var expected: String = loader._with_head(source,target)
	var layer := load(target) as Script
	while layer != null:
		if not layer.can_instantiate(): return null
		if layer.has_source_code() and loader._with_head(layer.source_code,target) == expected: return layer
		layer = layer.get_base_script()
	return null

func scripts_under(folder: String) -> Array:
	var out: Array = []
	if not DirAccess.dir_exists_absolute(folder): return out
	for name: String in ResourceLoader.list_directory(folder):
		if name.ends_with("/"): out += scripts_under(folder + name)
		elif name.trim_suffix(".remap").ends_with(".gd"): out.append(folder + name.trim_suffix(".remap"))
	return out

## 2. The game took its hooked files back from board_games' whole copies.
func check_hooked(loader: GDScript) -> void:
	var table: Variant = JSON.parse_string(FileAccess.get_file_as_string(HOOKED)) if FileAccess.file_exists(HOOKED) else null
	var files: Array = (table as Dictionary).get("mods", {}).get("board_games", {}).get("files", []) if table is Dictionary else []
	var row := {}
	for r: Dictionary in loader.pack_rows():
		if "board_games" in (r.ids as Array): row = r
	if not row.has("hooked"): skip("board_games row has no \"hooked\" key (the api track's loader rule is missing)")
	elif files.is_empty(): skip("hooked_files.json lists no file for board_games")
	elif not row.mounted: check(false, "board_games is not mounted, so nothing is hooked (%s)" % row.reason)
	elif loader.bundled_dir == loader.BUNDLED.INTERNAL:
		# A shipped integrated pack must never replace these owners. Legacy
		# external fixtures exercise the restore hook in the other branch.
		check(row.hooked.is_empty(), "integrated Board Games needs no repair pack")
		for path: String in files:
			check(path not in row.overrides and ResourceLoader.exists(path), "core owns " + path)
	else:
		var missing := files.filter(func(path: String) -> bool: return path not in (row.hooked as PackedStringArray))
		check(missing.is_empty(), "board_games row hooked holds every hooked file (missing %s)" % [missing])
	var probe: Node = (load("res://player/interactor.gd") as GDScript).new()
	check(probe.has_method("_use_context"), "the loaded interactor.gd has the game's use hook point (_use_context)")
	probe.free()

## 3. G pickup of a clip-tier pony.
func check_pickup() -> void:
	var world := Node3D.new(); root.add_child(world)
	load("res://world/audio/interaction_sounds.gd").setup(world)
	var ground := StaticBody3D.new(); world.add_child(ground)
	var shape_node := CollisionShape3D.new(); var box := BoxShape3D.new(); box.size = Vector3(60, .2, 60)
	shape_node.shape = box; ground.add_child(shape_node); ground.position.y = -.1
	var player := CharacterBody3D.new(); player.name = "Player"; player.position.y = .05; world.add_child(player)
	player.collision_layer = 1 << 9; player.collision_mask = 1
	var camera := Camera3D.new(); camera.position.y = 1.6; player.add_child(camera)
	var interactor: Node3D = (load("res://player/interactor.gd") as GDScript).new(); camera.add_child(interactor)
	var pony: Node3D = (load("res://world/characters/hybrid_mare/hybrid_mare.tscn") as PackedScene).instantiate()
	pony.position = Vector3(0, .03, -1.2); world.add_child(pony)
	for i in 40: await physics_frame
	# What pony_clip_tier.gd enter() does: no collision capsule, so the ray cannot meet her.
	var collision: Variant = pony.get("_collision")
	if collision is CollisionShape3D: (collision as CollisionShape3D).disabled = true
	if not pony.is_in_group("sim_ponies"): pony.add_to_group("sim_ponies")
	camera.look_at(pony.global_position + Vector3.UP * 0.5)
	for i in 3: await physics_frame
	var ray: RayCast3D = interactor.get("_ray")
	ray.force_raycast_update()
	var counting := count_event("interact.picked_up")
	check(interactor.call("_looking_at_pony") == pony, "G: the clip-tier pony in view is found (ray hit %s)" % (ray.get_collider() if ray.is_colliding() else "nothing"))
	check(bool(interactor.call("_try_pick_up")), "G: _try_pick_up() picks her up")
	check(interactor.get("held") == pony, "G: interactor.held is the pony")
	if counting: check(int(events["interact.picked_up"]) == 1, "G: interact.picked_up fired once (%d)" % events["interact.picked_up"])
	else: skip("interact.picked_up count (Mods has no on_event)")
	interactor.call("_drop")
	world.queue_free()
	await process_frame
	# This isolated room has no Game._exit_tree to retire its asynchronous
	# gathers. Lowering a pony while they are pending must release them too.
	for script_path in ["hybrid_near_mesh", "hybrid_far_mesh", "pony_touch_body"]:
		load("res://world/characters/hybrid_mare/%s.gd" % script_path).discard_pending()

## 4. One spoken line, one caption start.
func check_spoken_line() -> void:
	var host := Node.new(); root.add_child(host)
	var source := GDScript.new(); source.source_code = DIRECTOR_SOURCE
	if source.reload() != OK:
		check(false, "the director test stub compiles"); return
	var director: Node = source.new(); host.add_child(director)
	director.set("speech", Speech.new()); host.add_child(director.get("speech"))
	var hud: Node = (load("res://world/ai/voice_hud.gd") as GDScript).new(); host.add_child(hud)
	director.set("hud", hud)
	director.set("config", (load("res://world/ai/ai_config.gd") as GDScript).new())
	var recorder := ActionRecorder.new(); host.add_child(recorder); director.set("actions", recorder)
	var actor := Actor.new(); host.add_child(actor)
	var head := Node3D.new(); host.add_child(head); director.set("player_head", head)
	(director.get("characters") as Dictionary)["pony"] = {"node": actor, "profile": {"name": "Pony"}, "history": [], "spoken": [], "heard": []}
	var starts := [0]
	hud.connect("words_shown", func(_actor: Node, _speaker: String, _text: String, shown: int) -> void:
		if shown == 0: starts[0] += 1)
	var counting := count_event("voice.line_started")
	director.set("_current", "pony"); director.set("state", "speaking")
	director.set("_pending_text", "Hello there."); director.set("_recorded", false)
	director.call("_on_speech_started", "pony")
	await process_frame
	check(starts[0] == 1, "one spoken line: hud.start_line ran once (%d)" % starts[0])
	if counting: check(int(events["voice.line_started"]) == 1, "one spoken line: voice.line_started fired once (%d)" % events["voice.line_started"])
	else: skip("voice.line_started count (Mods has no on_event)")
	host.queue_free()
	await process_frame

## 5. Board Games' use provider (its hooks.gd entry).
func check_use_provider() -> void:
	var mods := mods_node()
	var hooks: Variant = mods.get("_hooks") if mods != null else null
	if hooks == null or not (hooks as Object).get("providers") is Array:
		skip("board_games_compat use provider (Mods has no use providers)"); return
	var found: Array = (hooks.providers as Array).filter(func(item: Array) -> bool: return str(item[0]) in ["board_games", "board_games_compat"])
	check(found.size() == 1, "Board Games registered exactly one use provider (%d)" % found.size())
	var loader := load("res://world/modding/mod_loader.gd") as GDScript
	if loader.bundled_dir == loader.BUNDLED.INTERNAL and not found.is_empty():
		check(found[0][0] == "board_games", "provider belongs to the parent switch")
		check(bool(mods.call("is_active","board_games_compat")), "legacy board feature probe")
	if found.is_empty(): return
	var provider: Callable = found[0][1]
	var table := Table.new(); root.add_child(table)
	var body := StaticBody3D.new(); root.add_child(body); body.set_meta("board_table", table)
	var ctx := {"player": null, "origin": Vector3(0, 500, 0), "direction": Vector3.FORWARD, "reach": 3.0, "distance": 1.0,
		"hit": body, "hit_point": Vector3(0, 500, -1), "held": null, "tree": self}
	check(bool(provider.call(ctx)) and table.begun == 1, "the board table in view takes the use (desktop_begin)")
	ctx.held = body
	check(not bool(provider.call(ctx)) and table.begun == 1, "not while a pony is held")
	body.free(); table.free()

## 6. The board view owns the words.
func check_words_owner() -> void:
	var hud: Node = (load("res://world/ai/voice_hud.gd") as GDScript).new(); root.add_child(hud)
	hud.call("setup", null, false)
	var actor := Actor.new(); root.add_child(actor)
	var shown := [-1, 0]
	hud.connect("words_shown", func(_actor: Node, _speaker: String, _text: String, count: int) -> void:
		if shown[1] == 0: shown[0] = count
		shown[1] += 1)
	var owner := RefCounted.new()
	hud.set("words_owner", owner)
	hud.call("start_line", "Pony", "A line for the board view.", actor)
	await process_frame
	var label: Variant = hud.get("_label")
	var dialogue: Variant = hud.get("_dialogue")
	var hidden := (label == null or not (label as Control).visible) and (dialogue == null or not bool(dialogue.get("subtitle_enabled")))
	check(hidden, "words owner set: no caption and no overhead subtitle")
	check(shown[1] >= 1 and shown[0] == 0, "words owner set: words_shown fired first with shown 0 (first %d, %d times)" % [shown[0], shown[1]])
	check(hud.is_in_group("voice_huds"), "the HUD joined group voice_huds")
	hud.set("words_owner", null)
	hud.queue_free(); actor.queue_free()
	await process_frame
