extends Node
## The Mods autoload: runs each active mod's entry script and gives mods their hooks.
## world/modding/mod_loader.gd has already mounted the packs, merged JSON and extended scripts.
## An entry script is a Node; it is added as a child of this autoload, so `Mods` is its parent:
##   extends Node
##   func _ready() -> void:
##       Mods.on_node("res://world/characters/locomotion/pony_locomotion.gd", _on_pony)
##       Mods.world_ready.connect(func(game: Node) -> void: print(Mods.state("my_mod")))
## Mods can also reach anything in the scene tree directly; these are the stable shortcuts.
## Hooks (API 1, 2026-12-03, docs/MODDING.md): events, filters, an input router, "use" providers and
## the words owner let a mod add to a game file instead of replacing it (world/modding/hooks.gd).

const LOADER := preload("res://world/modding/mod_loader.gd")
const HOOKS := preload("res://world/modding/hooks.gd")
## The hook API number. Raise it only when a hook is added (mod.json "api"; mod_loader.gd HOOK_API
## must say the same number: the loader cannot preload this script without a cycle).
const API := 1
const GAME_SCRIPT := "res://world/game.gd"
const SHUTDOWN := preload("res://world/shutdown_waits.gd")

## A world is starting (world/game.gd, under the loading cover, after its save is restored and
## before the arrival story reads it): `is_new` for a brand-new world, which a running scenario mod
## has just stamped (world/modding/scenario.gd). world_context is open; the world is not loaded yet.
signal world_starting(game: Node, is_new: bool)
## A world finished loading (world/game.gd ready). `game` exposes player, world_context, etc.
signal world_ready(game: Node)
## The world is being left (back to the title or quitting).
signal world_closed(game: Node)
## The player body exists in the world (desktop or VR rig).
signal player_ready(player: Node)

var game: Node
var _loading_world:=0
## Script ancestry is fixed for a given Script. Cache matching callbacks
## in registration order. Group membership and arbitrary predicates stay
## live and are tested after _ready. Never retain a Script across worlds.
enum Watch { SCRIPT, GROUP, CLASS, PREDICATE }
var _watchers: Array = []  # [kind, key, callback]
var _watch_plain: Array = []
var _watch_by_script := {}
var _hooks: HOOKS = HOOKS.new()


## One lettering for signs and titles (dev 2026-12-26: "unify fonts"). Packs that still ask for the old sign font
## (fishing, weather chart, pin the tail) get the game's own through its path; their files stay as their authors made them.
const LETTERING := preload("res://world/ui/fonts/CelestiaMediumRedux.ttf")
const OLD_LETTERING := "res://world/ui/fonts/PonyvilleMedium.ttf"
static var _old_lettering: FontVariation


func _init() -> void:
	_hooks.host = self
	if _old_lettering == null:
		_old_lettering = FontVariation.new()
		_old_lettering.base_font = LETTERING
		_old_lettering.take_over_path(OLD_LETTERING)


func _ready() -> void:
	set_process_unhandled_input(not _hooks.claims.is_empty())
	get_tree().node_added.connect(_on_node_added)
	for mod: Dictionary in LOADER.active(): _start(mod)
	# On a direct world boot the main scene can precede this autoload's
	# ready callback. No future node_added event will replay its entry.
	var initial:=get_tree().current_scene
	if is_instance_valid(initial) and _is_game(initial):_watch_game(initial)


## Settings → Mods switch (mod_loader.gd switch()). Starts or stops the pack's entry scripts now
## when it can; returns false when the change waits for the next launch. An entry started
## mid-game has missed world_ready and player_ready: it reads `Mods.game` in its _ready instead.
## A stopped entry is freed; its _exit_tree must undo what it changed in the world.
func switch(file: String, enabled: bool) -> bool:
	if not LOADER.switch(file, enabled): return false
	for mod: Dictionary in LOADER.mods:
		if mod.file != file: continue
		if enabled and mod.errors.is_empty(): _start(mod)
		elif not enabled: _stop(str(mod.id))
	return true

func _start(mod: Dictionary) -> void:
	if str(mod.entry).is_empty() or has_node(NodePath(str(mod.id))): return
	var script := load(str(mod.entry)) as Script
	var node: Variant = script.new() if script != null and script.can_instantiate() else null
	if not node is Node:
		push_warning("[mods] %s: entry %s is not a Node script" % [mod.id, mod.entry]); return
	(node as Node).name = str(mod.id)
	add_child(node)

func _stop(id: String) -> void:
	# Hooks first: a mod can register without an entry node of its own name (2026-12-03).
	_hooks.remove_mod(id)
	set_process_unhandled_input(not _hooks.claims.is_empty())
	var node := get_node_or_null(NodePath(id))
	if node == null: return
	remove_child(node)
	node.queue_free()
	_watchers = _watchers.filter(func(watcher: Array) -> bool:
		var owner := (watcher[2] as Callable).get_object() as Node
		return owner == null or (owner != node and not node.is_ancestor_of(owner)))
	_watch_plain = _watchers.filter(func(w: Array) -> bool: return w[0] != Watch.SCRIPT)
	_watch_by_script.clear()


## Every mod found this launch, loaded or not (Settings → Mods lists these).
func list() -> Array: return LOADER.mods.duplicate(true)

## Every mod pack seen this launch, with its switch (the loader's own rows; prefer pack_rows()).
func packs() -> Array: return LOADER.packs.duplicate(true)

## Every mod pack seen this launch in mount order, in a stable shape for mod managers and the Mods
## screen (world/modding/mod_loader.gd pack_rows()): {file, ids, title, author, version, bundled,
## default_on, enabled, mounted, switched_on, switchable, held, superseded_by, reason, warning, overrides,
## patches, patch_of, patched_by, update, update_url, game_version, error, covered, hooked (game files taken
## back from the pack's whole copies, 2026-12-03)}. `file` is what switch() takes;
## bundled mods are "bundled/<file>".
func pack_rows() -> Array[Dictionary]: return LOADER.pack_rows()

## The scenario of the scenario mod running this launch ({id, name, version, mod, start, skip_opening,
## initial_state, description}), {} when none (world/modding/scenario.gd active_scenario()).
func scenario() -> Dictionary: return preload("res://world/modding/scenario.gd").active_scenario()

func is_active(id: String) -> bool:
	# Older packs use this query to choose coordinates on the new town.
	# Keep feature probes working without creating duplicate mod rows.
	if LOADER.bundled_dir == LOADER.BUNDLED.INTERNAL and LOADER.CORE_TOWN.has(id): return true
	return LOADER.active().any(func(mod: Dictionary) -> bool:
		return mod.id == id or (mod.has("integrated") and mod.integrated.has(id)))

## Calls `callback(node)` for every node that matches, now and whenever one enters the tree,
## once it is ready. `matcher` is a script path (the node's script or any script it extends),
## "group:<name>", "class:<Godot class>", or a Callable(node) -> bool.
func on_node(matcher: Variant, callback: Callable) -> void:
	var kind := Watch.SCRIPT
	var key: Variant = matcher
	if matcher is Callable:
		kind = Watch.PREDICATE
	else:
		var text := str(matcher)
		if text.begins_with("group:"):
			kind = Watch.GROUP
			key = StringName(text.substr(6))
		elif text.begins_with("class:"):
			kind = Watch.CLASS
			key = text.substr(6)
		else:
			key = text
	var watcher := [kind, key, callback]
	_watchers.append(watcher)
	if kind != Watch.SCRIPT: _watch_plain.append(watcher)
	_watch_by_script.clear()
	var existing := get_tree().root.find_children("*", str(key) if kind == Watch.CLASS else "", true, false)
	for node: Node in existing:
		if not is_instance_valid(node): continue
		if node.is_node_ready():
			if matches(node, matcher): callback.call(node)
		elif kind != Watch.SCRIPT or matches(node, matcher):
			# A direct boot enters the entire initial scene before autoloads
			# finish registering their watchers. Observe pending nodes too.
			# Group membership and predicates are evaluated after _ready.
			_wait_for_ready(node)


func _for_script(script: Script) -> Array:
	if script == null: return _watch_plain
	var id := script.get_instance_id()
	if _watch_by_script.has(id): return _watch_by_script[id]
	var paths := {}
	while script != null:
		paths[script.resource_path] = true
		script = script.get_base_script()
	var result := []
	for w: Array in _watchers:
		if w[0] != Watch.SCRIPT or paths.has(w[1]): result.append(w)
	# User mods may generate new scripts per object.
	if _watch_by_script.size() >= 1024: _watch_by_script.clear()
	_watch_by_script[id] = result
	return result


static func matches(node: Node, matcher: Variant) -> bool:
	if matcher is Callable: return bool((matcher as Callable).call(node))
	var text := str(matcher)
	if text.begins_with("group:"): return node.is_in_group(text.substr(6))
	if text.begins_with("class:"): return node.is_class(text.substr(6))
	var script := node.get_script() as Script
	while script != null:
		if script.resource_path == text: return true
		script = script.get_base_script()
	return false

## The "api" number mod `id` declares in its mod.json (0 when it declares none or is unknown).
func api_of(id: String) -> int:
	for mod: Dictionary in LOADER.mods:
		if mod.id == id: return int(mod.get("api", 0))
	return 0

## Events (API 1). `callback.callv(args)` for each, in registration order; return values are ignored.
## Names are "<area>.<what>": voice.line_started [actor, speaker, text], interact.picked_up [pony],
## interact.used [mod_id, ctx].
func on_event(mod_id: String, name: String, callback: Callable) -> void: _hooks.on_event(mod_id, name, callback)
func off_event(name: String, callback: Callable) -> void: _hooks.off_event(name, callback)
func emit_event(name: String, args: Array = []) -> void: _hooks.emit_event(name, args)

## Filters (API 1): `callback(value, context) -> value`, in ascending priority; the last one has the
## final say. A result of another type is refused and the previous value kept.
func add_filter(mod_id: String, name: String, callback: Callable, priority := 0) -> void: _hooks.add_filter(mod_id, name, callback, priority)
func remove_filter(name: String, callback: Callable) -> void: _hooks.remove_filter(name, callback)
func filter(name: String, value: Variant, context: Dictionary = {}) -> Variant: return _hooks.filter(name, value, context)

## Input router (API 1): claim a desktop key or mouse button press instead of catching it in
## _unhandled_input. `input`: an InputMap action, "key:E" (physical key), "mouse:left|right|middle".
## `callback(event) -> bool` (true = taken). Claims are asked in descending priority.
func claim_input(mod_id: String, input: String, callback: Callable, priority := 0, reason := "") -> void:
	_hooks.claim_input(mod_id, input, callback, priority, reason)
	set_process_unhandled_input(not _hooks.claims.is_empty())
func release_input(mod_id: String, input: String) -> void:
	_hooks.release_input(mod_id, input)
	set_process_unhandled_input(not _hooks.claims.is_empty())
## True when a claim took the event; the caller calls set_input_as_handled().
func route_input(event: InputEvent) -> bool:
	var handled := _hooks.route_input(event)
	# Routing may discard the last claim if a mod has freed its listener.
	if _hooks.claims.is_empty() and is_processing_unhandled_input():
		set_process_unhandled_input(false)
	return handled

## "Use" providers (API 1): `provider(ctx) -> bool`, asked in descending priority when the player
## uses what is in view (E or left click, player/interactor.gd _interact()). ctx: player, origin,
## direction, reach, distance, hit, hit_point, held, tree.
func add_use_provider(mod_id: String, provider: Callable, priority := 0) -> void: _hooks.add_use_provider(mod_id, provider, priority)
func remove_use_provider(provider: Callable) -> void: _hooks.remove_use_provider(provider)
func use_in_view(ctx: Dictionary) -> bool: return _hooks.use_in_view(ctx)

## Words owner (API 1): while `owner` holds the words, the voice HUD hides its caption and 3D words
## (voice_hud.gd words_owner, group "voice_huds"). False when another owner holds them.
func claim_words(mod_id: String, owner: Object, reason := "") -> bool: return _hooks.claim_words(mod_id, owner, reason)
func release_words(mod_id: String, owner: Object) -> void: _hooks.release_words(mod_id, owner)

## Keys nothing else handled (the game's own keys never get here: autoloads get _unhandled_input
## last). Old packs keep their own _unhandled_input; the router does not touch them.
func _unhandled_input(event: InputEvent) -> void:
	if route_input(event): get_viewport().set_input_as_handled()

## This mod's section of the world save (a Dictionary kept with the world; empty before a world
## is loaded). Change it in place, then call save_changed().
func state(id: String) -> Dictionary:
	var context: Node = game.get("world_context") if is_instance_valid(game) else null
	if context == null: return {}
	if not context.state.get("mods") is Dictionary: context.state["mods"] = {}
	var all: Dictionary = context.state.mods
	if not all.get(id) is Dictionary: all[id] = {}
	return all[id]

## Marks the world save dirty so a mod's state() changes are written with the next autosave.
func save_changed() -> void:
	var context: Node = game.get("world_context") if is_instance_valid(game) else null
	if context != null and context.has_method("_changed"): context._changed()

## Folder for a mod's own files outside the world save (settings, caches): user://mods/data/<id>.
func data_folder(id: String) -> String:
	var folder := LOADER.USER_DIR.path_join("data").path_join(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
	return folder


func _on_node_added(node: Node) -> void:
	# A node added, removed and added again before it is ready would be connected twice
	# (player board #41: "Signal 'ready' is already connected").
	if _is_game(node):_watch_game(node)
	if _watchers.is_empty(): return
	# Script-path watchers can only match a node that has a script, and a script is set before a
	# node enters the tree. Most nodes the game adds have none (meshes, shapes, labels), and each
	# used to get a bound callable and a ready connection here (audit 2026-11-20).
	if _watch_plain.is_empty() and node.get_script() == null: return
	_wait_for_ready(node)

func _wait_for_ready(node: Node) -> void:
	var check := _check_watchers.bind(node)
	if not node.ready.is_connected(check): node.ready.connect(check, CONNECT_ONE_SHOT)

func _check_watchers(node: Node) -> void:
	if not is_instance_valid(node): return
	for w: Array in _for_script(node.get_script() as Script):
		var callback: Callable = w[2]
		if not callback.is_valid(): continue
		match w[0]:
			Watch.GROUP:
				if not node.is_in_group(w[1]): continue
			Watch.CLASS:
				if not node.is_class(w[1]): continue
			Watch.PREDICATE:
				var predicate: Callable = w[1]
				if not predicate.is_valid() or not predicate.call(node): continue
		callback.call(node)
		if not is_instance_valid(node): return


static func _is_game(node: Node) -> bool:
	var script := node.get_script() as Script
	return script != null and script.resource_path == GAME_SCRIPT

func _watch_game(node: Node) -> void:
	if not is_instance_valid(node) or game==node:return
	if node.is_node_ready() and node.is_inside_tree():
		_on_game_ready(node)
		return
	var game_ready:=_on_game_ready.bind(node)
	if not node.ready.is_connected(game_ready):node.ready.connect(game_ready, CONNECT_ONE_SHOT)


func _on_game_ready(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion() or game==node:return
	# Node.ready can fire after an interrupted or suspended game setup.
	# Subscribers need a real context, not a new empty dictionary on
	# each state() call. A replacement world invalidates this wait.
	var handle:=node.get_instance_id()
	if _loading_world==handle:return
	_loading_world=handle
	if "world_context" in node:
		for frame in 600:
			if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion() or _loading_world!=handle:break
			if is_instance_valid(node.get("world_context")):break
			if not await SHUTDOWN.frame(self):return
		if _loading_world!=handle:return
		_loading_world=0
		if not is_instance_valid(node) or not node.is_inside_tree() or node.is_queued_for_deletion() or not is_instance_valid(node.get("world_context")):return
	else:
		_loading_world=0
	game = node
	node.tree_exiting.connect(func() -> void:
		world_closed.emit(node)
		if game == node: game = null, CONNECT_ONE_SHOT)
	world_ready.emit(node)
	# The player rig can arrive a few frames after the world; wait for it, briefly.
	for i in 600:
		if not is_instance_valid(node) or node!=game or not node.is_inside_tree(): return
		var player: Variant = node.get("player")
		if player is Node and is_instance_valid(player):
			player_ready.emit(player); return
		if not await SHUTDOWN.frame(self): return
