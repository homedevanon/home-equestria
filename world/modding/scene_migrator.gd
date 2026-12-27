extends RefCounted
## Mod scenes made before the native port (2026-12-07) keep working: automatic migration at boot.
##
## Several game scripts now extend native classes of the pony_solver extension: pony_locomotion.gd (and
## so hybrid_mare.gd, background_pony.gd, princess_hybrid.gd, zecora.gd and every mod script that
## extends them) needs a PonyLocomotionCore node, pony_navigator.gd a PonyNavigatorNative, anon_body.gd
## an AnonBodyNative, desktop_player.gd a DesktopPlayerNative. Godot 4.5 refuses to attach such a
## script to a node saved with the old engine type ("Script inherits from native type ..."), so a
## custom pony scene from an older mod (root saved as CharacterBody3D) would load with no script.
## The game's own scenes were rewritten once (tools/modding/migrate_native_bases.py).
##
## For mod packs, mod_loader.gd boot() calls migrate() after every pack is mounted and every script
## extension applied. For each scene in a mounted pack that mentions one of those scripts, it finds the
## nodes whose script needs a native type the node's saved type is a parent of. For those it builds
## the scene once (an edit-state instance), puts a node of the right type in each such node's place
## with the scene's saved properties (the script's own saved variables included), groups and signal
## connections, packs the result and gives it the scene's path (take_over_path), so every later
## load() of that path, by the game or by any mod, gets the fixed scene. Nothing on disk changes.
## Scenes that mention none of the scripts are not loaded at all (boot time stays the same).
## Rollback for a run: `--scene-migrate=off`.

## Fixed scenes stay referenced here: the resource cache holds them only while something does.
static var kept: Array[PackedScene] = []
static var report: Array[String] = []

## Script file names whose native base changed; a scene that mentions none of them is skipped.
const NEEDLES := ["pony_locomotion.gd", "hybrid_mare.gd", "background_pony.gd", "princess_hybrid.gd",
	"zecora.gd", "pony_navigator.gd", "anon_body.gd", "desktop_player.gd"]

## `scenes`: res:// paths of the scene files mounted packs brought (".remap" stripped).
## `scripts`: res:// paths of the .gd files mounted packs brought (mod scripts that may extend ours).
static func migrate(scenes: Array, scripts: Array) -> int:
	if "--scene-migrate=off" in OS.get_cmdline_user_args() or scenes.is_empty(): return 0
	# Every needle is a script filename. The ordinary packs contain models
	# without scripts. Exclude them before compiling four actor trees solely
	# to ask their base type, or reading the script index three times.
	var candidates := _scripted_scenes(scenes, scripts)
	if candidates.is_empty(): return 0
	var needles: Array = NEEDLES.duplicate()
	var targets := _native_targets()
	# Mod scripts that extend one of ours (directly or through another mod script) are needles too.
	# A text script counts only by its extends line (0.3.3.4: counting any mention made a compat pack's
	# main.gd a needle, so main.tscn and the town scenes were loaded at boot for nothing). A compiled
	# script (.gdc) cannot be read that way and counts by any mention, as before.
	for _pass in 3:
		for path: String in scripts:
			var file := path.get_file()
			if file in needles: continue
			if _extends_needle(_bytes(path), needles, targets): needles.append(file)
	var fixed := 0
	for path: String in candidates:
		var data := _bytes(path)
		if not _mentions(data, needles): continue
		# A text scene is read first: only a node saved with an old type and one of the scripts is
		# loaded and rebuilt. Without this, every game scene a compat pack carries (main.tscn, the town
		# scenes) was loaded with its whole world and built once at boot for nothing (0.3.3.4: ~5 s of
		# boot with the bundled mods alone, more with large mod sets). Binary scenes are loaded as before.
		if _is_text_scene(data) and not _text_needs_fix(data.get_string_from_utf8(), needles, targets): continue
		fixed += _migrate_scene(path)
	if fixed > 0: print("[mods] scene migration: %d node(s) given their new native type (%s)" % [fixed, ", ".join(report)])
	return fixed

## Use exactly the same remap and byte search as _mentions. All game
## needles and mounted .gd/.gdc script paths contain ".gd". If another
## caller supplies an unusual filename, keep the full check.
static func _scripted_scenes(scenes: Array, scripts: Array) -> Array:
	var filterable := true
	for path: String in scripts:
		if not path.get_file().contains(".gd"):
			filterable = false
			break
	var candidates: Array = []
	var seen := {}
	for path: String in scenes:
		if seen.has(path): continue
		seen[path] = true
		if not filterable or _mentions(_bytes(path), [".gd"]): candidates.append(path)
	return candidates

static func _bytes(path: String) -> PackedByteArray:
	var real := path
	if FileAccess.file_exists(path + ".remap"):
		var remap := ConfigFile.new()
		if remap.load(path + ".remap") == OK: real = str(remap.get_value("remap", "path", path))
	return FileAccess.get_file_as_bytes(real) if FileAccess.file_exists(real) else PackedByteArray()

static func _mentions(data: PackedByteArray, needles: Array) -> bool:
	if data.is_empty(): return false
	var text := data.get_string_from_ascii()
	for needle: String in needles:
		if text.contains(needle): return true
	return false

## Whether a script extends one of the needles (or one of the native types itself).
static func _extends_needle(data: PackedByteArray, needles: Array, targets: Dictionary) -> bool:
	if data.is_empty(): return false
	var text := data.get_string_from_utf8()
	var head := text.substr(0, 4096)
	if not head.contains("extends"):
		return _mentions(data, needles)   # compiled (.gdc) or unusual: as before
	for line: String in text.split("\n", false):
		var stripped := line.strip_edges()
		if not stripped.begins_with("extends"): continue
		for needle: String in needles:
			if stripped.contains(needle): return true
		for native: String in targets:
			if stripped.contains(native): return true
		return false
	return false

static func _is_text_scene(data: PackedByteArray) -> bool:
	return data.size() > 10 and data.slice(0, 10).get_string_from_ascii() == "[gd_scene "

## The native types the game's scripts in NEEDLES need (PonyLocomotionCore, PonyNavigatorNative, ...).
## Mod scripts that extend ours need the same ones.
static func _native_targets() -> Dictionary:
	var out := {}
	for path: String in ["res://world/characters/locomotion/pony_locomotion.gd", "res://world/characters/navigation/pony_navigator.gd",
			"res://player/anon_body.gd", "res://player/desktop_player.gd"]:
		var script := load(path) as Script if ResourceLoader.exists(path) else null
		if script != null: out[String(script.get_instance_base_type())] = true
	return out

## Whether a text scene has a node saved with an engine type (not one of `targets`) whose script is
## one of the needles. Instanced nodes (no type) are skipped: their own scene carries the type.
static func _text_needs_fix(text: String, needles: Array, targets: Dictionary) -> bool:
	var ids := {}
	var lines := text.split("\n")
	for line: String in lines:
		if not line.begins_with("[ext_resource") or not line.contains("type=\"Script\""): continue
		var file := line.get_slice("path=\"", 1).get_slice("\"", 0).get_file()
		if file in needles: ids[line.get_slice(" id=\"", 1).get_slice("\"", 0)] = true
	if ids.is_empty(): return false
	var old_type := false
	for line: String in lines:
		if line.begins_with("["):
			old_type = false
			if line.begins_with("[node ") and line.contains(" type=\""):
				old_type = not targets.has(line.get_slice(" type=\"", 1).get_slice("\"", 0))
		elif old_type and line.begins_with("script = ExtResource(\""):
			if ids.has(line.get_slice("\"", 1)): return true
	return false

## The native type a node's script needs, when its saved type is a parent of it; "" otherwise.
static func _needed(state: SceneState, index: int) -> String:
	var type := String(state.get_node_type(index))
	if type.is_empty(): return ""   # an instanced scene: its own file carries the type
	for p in state.get_node_property_count(index):
		if state.get_node_property_name(index, p) != &"script": continue
		var script := state.get_node_property_value(index, p) as Script
		if script == null: return ""
		var base := String(script.get_instance_base_type())
		if base != type and ClassDB.class_exists(base) and ClassDB.is_parent_class(base, type): return base
		return ""
	return ""

static func _migrate_scene(path: String) -> int:
	var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
	if scene == null: return 0
	var state := scene.get_state()
	var todo := {}   # node path -> needed native type
	for i in state.get_node_count():
		var base := _needed(state, i)
		if not base.is_empty(): todo[state.get_node_path(i)] = [i, base]
	if todo.is_empty(): return 0
	# Building the old scene once tries to attach each script to its old node type and fails; that is
	# the case being fixed, so its "Script inherits from native type" errors are not printed.
	var printing := Engine.print_error_messages
	Engine.print_error_messages = false
	var root := scene.instantiate(PackedScene.GEN_EDIT_STATE_MAIN)
	Engine.print_error_messages = printing
	if root == null: return 0
	for node_path: NodePath in todo:
		var i: int = todo[node_path][0]
		var old: Node = root if String(node_path) == "." else root.get_node_or_null(node_path)
		if old == null: continue
		var node := ClassDB.instantiate(StringName(todo[node_path][1])) as Node
		node.name = old.name
		# The saved values, script first, so the script's own variables land on it.
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"script": node.set_script(state.get_node_property_value(i, p))
		for p in state.get_node_property_count(i):
			var prop := state.get_node_property_name(i, p)
			if prop != &"script": node.set(prop, state.get_node_property_value(i, p))
		for group: StringName in state.get_node_groups(i): node.add_to_group(group, true)
		old.replace_by(node, true)
		if old == root: root = node
		old.free()
	# Signal connections that touch a replaced node: made again (the old ones died with the node or
	# never formed, since the method lived in the script that could not attach).
	for c in state.get_connection_count():
		var from := state.get_connection_source(c)
		var to := state.get_connection_target(c)
		if not todo.has(from) and not todo.has(to): continue
		var source: Node = root if String(from) == "." else root.get_node_or_null(from)
		var target: Node = root if String(to) == "." else root.get_node_or_null(to)
		if source == null or target == null: continue
		var callable := Callable(target, state.get_connection_method(c))
		var binds := state.get_connection_binds(c)
		if not binds.is_empty(): callable = callable.bindv(binds)
		var unbinds := state.get_connection_unbinds(c)
		if unbinds > 0: callable = callable.unbind(unbinds)
		var signal_name := state.get_connection_signal(c)
		if not source.is_connected(signal_name, callable):
			source.connect(signal_name, callable, state.get_connection_flags(c) | CONNECT_PERSIST)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK:
		push_warning("[mods] scene migration: could not repack %s (error %d)" % [path, err])
		return 0
	packed.take_over_path(path)
	kept.append(packed)
	report.append(path.get_file())
	return todo.size()
