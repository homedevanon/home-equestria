extends SceneTree
## Boot a fresh profile and prove that the core town runs without either
## retired bundled pack. Use an isolated smoke-a-test data directory.
const LOADER := preload("res://world/modding/mod_loader.gd")
const LOGGER_SOURCE := """extends Logger
var errors: Dictionary = {}
var order: Array = []
var files: Dictionary = {}
var lock := Mutex.new()
func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var where := file
	if error_type == ERROR_TYPE_SCRIPT and not script_backtraces.is_empty() and script_backtraces[0].get_frame_count() > 0:
		where = script_backtraces[0].get_frame_file(0)
	var key := "%s | %s:%d %s | %s" % [["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(error_type, 0, 3)], where, line, function, rationale if not rationale.is_empty() else code]
	lock.lock()
	if not errors.has(key): errors[key] = 0; order.append(key); files[key] = [error_type, where, file, rationale + " " + code]
	errors[key] += 1
	lock.unlock()
func _log_message(message: String, error: bool) -> void:
	pass
"""

var logger: Object
var game: Node
var failures := 0


func _initialize() -> void:
	var script := GDScript.new()
	script.source_code = LOGGER_SOURCE
	if script.reload() == OK:
		logger = script.new()
		OS.add_logger(logger)
	run.call_deferred()


func arg(name: String, fallback := "") -> String:
	for item: String in OS.get_cmdline_user_args():
		if item.begins_with("--" + name + "="): return item.substr(name.length() + 3)
	return fallback


func check(ok: bool, what: String) -> void:
	print("OVERHAUL_BOOT %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok: failures += 1


func run() -> void:
	if not OS.get_environment("XDG_DATA_HOME").contains("smoke-a-test"):
		printerr("OVERHAUL_BOOT_REFUSED requires an isolated XDG_DATA_HOME containing smoke-a-test"); quit(2); return
	print("OVERHAUL_BOOT game version ", LOADER.game_version())
	for row: Dictionary in LOADER.pack_rows():
		if str(row.file).contains("overhaul") or str(row.file).contains("board_games"):
			print("OVERHAUL_BOOT pack %s mounted=%s enabled=%s held=%s game_version=%s overrides=%d reason=%s error=%s" % [row.file, row.mounted,
				row.enabled, row.held, row.game_version, (row.overrides as PackedStringArray).size(), row.reason, row.error])
		if row.bundled:
			check(str(row.file).get_file() not in ["ponyville_overhaul.pck", "ponyville_overhaul_compat.pck"], "no duplicate town pack")
	check(ResourceLoader.exists("res://world/towns/horseville/overhaul_migration.gd"), "core town migration visible")
	var watch := float(arg("watch", "60"))
	var started := Time.get_ticks_msec()
	var loaded := await _load_world(arg("world", "overhaul_compat_boot"))
	check(loaded, "the world finishes loading")
	if loaded:
		print("OVERHAUL_BOOT world loaded after %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
		check(root.get_node_or_null("WatchDay") != null, "the town code ran (its WatchDay node)")
		var t0 := Time.get_ticks_msec()
		var next := 0.0
		var last := 0
		while (Time.get_ticks_msec() - t0) / 1000.0 < watch:
			var t := (Time.get_ticks_msec() - t0) / 1000.0
			if t >= next:
				last = _census("t=%.0f" % t); next += 10.0
			await process_frame
		last = _census("end")
		check(last > 0, "ponies are out after %.0f s (%d)" % [watch, last])
	_errors()
	print("OVERHAUL_BOOT %s (%d failed)" % ["PASS" if failures == 0 else "FAIL", failures])
	print("OVERHAUL_BOOT_DONE")
	if is_instance_valid(game): game.queue_free()
	for frame in 5: await process_frame
	quit(0 if failures == 0 else 1)


func _census(label: String) -> int:
	if not is_instance_valid(game): print("OVERHAUL_BOOT census ", label, " no game"); return 0
	var alive := 0
	var ids: Array = []
	for actor: Variant in game.get("mares"):
		if not is_instance_valid(actor): continue
		alive += 1
		var identity: Resource = (actor as Node).get("identity")
		ids.append(str(identity.id) if identity != null else str((actor as Node).name))
	var pop: Node = game.get("population")
	var live := (pop.get("live") as Dictionary).size() if is_instance_valid(pop) and pop.get("live") is Dictionary else -1
	print("OVERHAUL_BOOT census %s mares=%d live=%d spawn_failure=%s ids=%s" % [label, alive, live, game.get("spawn_failure"), ids.slice(0, 12)])
	return alive


func _load_world(world_id: String) -> bool:
	var context: Node = (load("res://world/ai/world_context.gd") as GDScript).new()
	root.add_child(context)
	var opened: bool = context.open_world(world_id, OS.get_environment("EQ_CONTEXT_ROOT"))
	if opened:
		if not context.state.has("arrival"): context.state.arrival = {"stage": "done"}
		context._changed()
		context.flush()
	context.free()
	if not opened: return false
	var settings: Node = root.get_node("Settings")
	settings._values["setup/completed"] = true
	settings._values["ponies/max_nearby"] = 8
	settings._values["video/quality"] = "Low"
	game = load("res://world/main.tscn").instantiate()
	game.context_world_id = world_id
	root.add_child(game)
	current_scene = game
	var deadline := Time.get_ticks_msec() + 300000
	while Time.get_ticks_msec() < deadline:
		if not is_instance_valid(game): return false
		var cover := game.get_node_or_null("LoadingCover")
		if is_instance_valid(game.get("saves")) and game.saves.ready_to_save and cover == null: return true
		await process_frame
	return false


## The old pack list is no longer needed. Fail on any script or parse error.
func _errors() -> void:
	if logger == null: check(false, "the error logger is installed"); return
	var bad := 0
	print("OVERHAUL_BOOT errors: %d distinct" % (logger.order as Array).size())
	for key: String in logger.order:
		print("OVERHAUL_BOOT error x%d %s" % [logger.errors[key], key])
		var info: Array = logger.files[key]
		var parse := str(info[3]).contains("Parse Error") or str(info[3]).contains("Compile Error")
		if int(info[0]) == 2 or parse: bad += 1
	check(bad == 0, "no script or parse errors during world boot (%d)" % bad)
