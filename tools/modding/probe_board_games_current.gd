extends SceneTree
## Check the integrated Board Games sources or a --bundled-dir fixture.
## Each script still overriding core must keep the complete public API.
## --dump DIR saves the mounted script texts for comparison.
## Isolate the player profile and expect BOARD_GAMES_CURRENT_DONE PASS.
var failures := 0
var checks := 0


func _initialize() -> void: run.call_deferred()


func check(ok: bool, text: String) -> void:
	checks += 1
	print("[bg-current] ", "PASS " if ok else "FAIL ", text)
	if not ok: failures += 1


func arg(name: String) -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find(name)
	return args[at + 1] if at >= 0 and at + 1 < args.size() else ""


func functions(text: String) -> PackedStringArray:
	var out := PackedStringArray()
	for found: RegExMatch in RegEx.create_from_string("(?m)^(?:static\\s+)?func\\s+(\\w+)").search_all(text): out.append(found.get_string(1))
	return out


func run() -> void:
	var loader: GDScript = load("res://world/modding/mod_loader.gd")
	if not loader.booted: loader.boot()
	print("[bg-current] bundled dir: ", loader.bundled_dir)
	var rows: Array = loader.call("pack_rows")
	var parent: Dictionary = {}; var compat: Dictionary = {}
	for row: Dictionary in rows:
		if row.file == "bundled/board_games.pck": parent = row
		if row.file == "bundled/board_games_compat.pck": compat = row
	check(not parent.is_empty() and parent.enabled and parent.mounted and not parent.held, "board_games is on and mounted (%s)" % str(parent.get("reason", "missing")))
	var integrated: bool = loader.bundled_dir == loader.BUNDLED.INTERNAL
	if integrated:
		check(compat.is_empty(), "no separate Board Games compatibility layer")
		check(parent.get("hooked", []).is_empty(), "no legacy hooks needed")
		check(root.get_node("Mods").call("is_active", "board_games_compat") == true, "compatibility ID resolves to parent")
		check(ResourceLoader.exists("res://mods/board_games/hooks.gd"), "use provider ships with Board Games")
	else:
		check(not compat.is_empty() and compat.enabled and compat.mounted and compat.patch_of == "bundled/board_games.pck", "compatibility fixture mounted")
		check(bool(parent.get("covered", false)), "legacy board_games is covered by its patch")
	var replaced: PackedStringArray = parent.get("overrides", PackedStringArray())
	var scripts := Array(replaced).filter(func(path: String) -> bool: return path.get_extension() == "gd" and FileAccess.file_exists(ProjectSettings.globalize_path(path)))
	var mine: PackedStringArray = replaced if integrated else compat.get("overrides", PackedStringArray())
	var expected := 17 if integrated else 25
	check(scripts.size() == expected, "board_games replaces %d game scripts (expected %d)" % [scripts.size(),expected])
	var dump := arg("--dump")
	for path: String in scripts:
		var mounted := FileAccess.get_file_as_string(path)
		var tree := FileAccess.get_file_as_string(ProjectSettings.globalize_path(path))
		if not dump.is_empty():
			var out := dump.path_join(path.trim_prefix("res://"))
			DirAccess.make_dir_recursive_absolute(out.get_base_dir())
			var file := FileAccess.open(out, FileAccess.WRITE); file.store_string(mounted); file.close()
		var script := load(path) as GDScript
		var missing := Array(functions(tree)).filter(func(name: String) -> bool: return name not in functions(mounted))
		check(path in mine and script != null and script.can_instantiate() and missing.is_empty() and not mounted.is_empty(),
			"%s: the adapter serves (%d lines; game file %d lines), compiles, keeps every game function%s" % [path, mounted.count("\n"), tree.count("\n"), "" if missing.is_empty() else " MISSING " + str(missing)])
	print("BOARD_GAMES_CURRENT_DONE ", "PASS" if failures == 0 else "FAIL", " checks=", checks, " failures=", failures)
	await process_frame
	quit(0 if failures == 0 else 1)
