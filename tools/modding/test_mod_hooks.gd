extends SceneTree
## Mod hooks, API 1 (modding overhaul 2026-12-03, docs/MODDING.md; world/modding/hooks.gd, mods.gd,
## mod_loader.gd): events, filters, the input router, use providers, the words owner, mod.json "api",
## Mods._stop() removing a mod's hooks, and the loader rule for hooked files with its cover rule.
## Tiny packs are built here with PCKPacker in user:// (fixture texts in tools/modding/fixtures/hooks/).
##   XDG_DATA_HOME=<scratch>/xdg-<name> timeout -k 5 300 godot --headless --xr-mode off --audio-driver Dummy \
##       --path home-equestria-public -s res://tools/modding/test_mod_hooks.gd
## Prints MOD_HOOKS_RESULT checks=N failures=M.
const LOADER := preload("res://world/modding/mod_loader.gd")
const FIX := "res://tools/modding/fixtures/hooks/"
var failures := 0
var checks := 0
var temp := ""
var sources := 0

class Sink extends Object:
	var got: Array = []
	func hit(a: Variant, b: Variant) -> void: got.append([a, b])
	func keep(value: Variant, _context: Dictionary) -> Variant: return value
	func take(_event: InputEvent) -> bool: return true
	func use(_ctx: Dictionary) -> bool: return true

func _initialize() -> void: run.call_deferred()

func check(ok: bool, text: String) -> void:
	checks += 1
	print("[hooks] ", "PASS " if ok else "FAIL ", text)
	if not ok: failures += 1

func pack(path: String, files: Dictionary) -> void:
	var packer := PCKPacker.new()
	packer.pck_start(path)
	for target: String in files:
		var source := temp.path_join("src_%d" % sources); sources += 1
		var file := FileAccess.open(source, FileAccess.WRITE); file.store_string(str(files[target])); file.close()
		packer.add_file(target, source)
	packer.flush()

func manifest(id: String, version: String, extra: Dictionary = {}) -> String:
	var doc := {"id": id, "name": id.capitalize(), "version": version, "author": "Tester", "game_version": LOADER.game_version()}
	doc.merge(extra, true)
	return JSON.stringify(doc)

func script_text(mark: String) -> String:
	return "extends RefCounted\nconst MARK := \"%s\"\n" % mark

func mark_of(path: String) -> String:
	var script := load(path) as Script
	return str(script.get_script_constant_map().get("MARK", "")) if script != null else "(no script)"

func row_of(file: String) -> Dictionary:
	for row: Dictionary in LOADER.pack_rows():
		if row.file == file: return row
	return {}

func mod_of(id: String) -> Dictionary:
	for mod: Dictionary in LOADER.mods:
		if mod.id == id: return mod
	return {}

func key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code; event.pressed = true
	return event


func run() -> void:
	if not OS.get_environment("XDG_DATA_HOME").contains("xdg-"):
		printerr("MOD_HOOKS_REFUSED requires an isolated XDG_DATA_HOME (xdg-<name>)"); quit(1); return
	temp = ProjectSettings.globalize_path("user://hooks_test")
	DirAccess.make_dir_recursive_absolute(temp)
	var mods: Node = root.get_node_or_null("Mods")
	check(mods != null, "the Mods autoload is there")
	if mods == null:
		print("MOD_HOOKS_RESULT checks=%d failures=%d" % [checks, failures]); quit(1); return
	test_signatures(mods)
	test_events(mods)
	test_filters(mods)
	await test_router(mods)
	test_use(mods)
	test_words(mods)
	test_stop(mods)
	test_loader(mods)
	print("MOD_HOOKS_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)


func test_signatures(mods: Node) -> void:
	check((mods.get_script() as Script).get_script_constant_map().get("API") == 1 and LOADER.HOOK_API == 1, "Mods.API and the loader's HOOK_API are both 1")
	var wanted := {"api_of": ["id"], "on_event": ["mod_id", "name", "callback"], "off_event": ["name", "callback"],
		"emit_event": ["name", "args"], "add_filter": ["mod_id", "name", "callback", "priority"],
		"remove_filter": ["name", "callback"], "filter": ["name", "value", "context"],
		"claim_input": ["mod_id", "input", "callback", "priority", "reason"], "release_input": ["mod_id", "input"],
		"route_input": ["event"], "add_use_provider": ["mod_id", "provider", "priority"],
		"remove_use_provider": ["provider"], "use_in_view": ["ctx"], "claim_words": ["mod_id", "owner", "reason"],
		"release_words": ["mod_id", "owner"]}
	var found := {}
	for method: Dictionary in (mods.get_script() as Script).get_script_method_list():
		found[method.name] = (method.args as Array).map(func(arg: Dictionary) -> String: return str(arg.name))
	for name: String in wanted:
		check(found.get(name, []) == wanted[name], "Mods.%s(%s)" % [name, ", ".join(PackedStringArray(wanted[name]))])
	for old: String in ["switch", "list", "packs", "pack_rows", "scenario", "is_active", "on_node", "state", "save_changed", "data_folder"]:
		check(found.has(old), "the old Mods.%s is still there" % old)


func test_events(mods: Node) -> void:
	var order: Array = []
	var first := func(a: Variant, b: Variant) -> void: order.append(["first", a, b])
	var second := func(a: Variant, b: Variant) -> void: order.append(["second", a, b])
	mods.on_event("t_ev1", "test.order", first)
	mods.on_event("t_ev2", "test.order", second)
	var dead := Sink.new()
	mods.on_event("t_dead_ev", "test.order", dead.hit)
	dead.free()
	mods.emit_event("test.order", [1, "x"])
	check(order == [["first", 1, "x"], ["second", 1, "x"]], "events run in registration order with their args (%s)" % [order])
	check(mods._hooks.count_of("t_dead_ev") == 0, "a freed event callback is dropped")
	mods.off_event("test.order", first)
	order.clear()
	mods.emit_event("test.order", [2, "y"])
	check(order == [["second", 2, "y"]], "off_event removes one callback")
	mods.off_event("test.order", second)


func test_filters(mods: Node) -> void:
	var seen: Array = []
	var high := func(value: Variant, context: Dictionary) -> Variant:
		seen.append(context.get("speaker"))
		return str(value) + "b"
	var low := func(value: Variant, _context: Dictionary) -> Variant: return str(value) + "a"
	mods.add_filter("t_f_hi", "test.text", high, 10)
	mods.add_filter("t_f_lo", "test.text", low, -5)
	check(mods.filter("test.text", "", {"speaker": "Twilight"}) == "ab", "filters run in ascending priority, each on the last result")
	check(seen == ["Twilight"], "a filter gets the context")
	var wrong := func(_value: Variant, _context: Dictionary) -> Variant: return 5
	mods.add_filter("t_f_bad", "test.text", wrong, 20)
	check(mods.filter("test.text", "") == "ab", "a result of another type is refused; the value is kept")
	check(mods.filter("test.none", [1, 2]) == [1, 2], "a filter name nobody uses returns the value")
	var dead := Sink.new()
	mods.add_filter("t_dead_f", "test.text", dead.keep, 30)
	dead.free()
	check(mods.filter("test.text", "") == "ab" and mods._hooks.count_of("t_dead_f") == 0, "a freed filter callback is dropped")
	for item: Callable in [high, low, wrong]: mods.remove_filter("test.text", item)
	check(mods.filter("test.text", "z") == "z", "remove_filter removes them")


func test_router(mods: Node) -> void:
	var calls := {"low": 0, "high": 0, "mouse": 0, "push": 0}
	var low := func(_event: InputEvent) -> bool:
		calls.low += 1
		return true
	var high := func(_event: InputEvent) -> bool:
		calls.high += 1
		return true
	mods.claim_input("t_in_lo", "key:F9", low, 0, "low test")
	mods.claim_input("t_in_hi", "key:F9", high, 10, "high test")
	var event := key(KEY_F9)
	check(mods.route_input(event) and calls.high == 1 and calls.low == 0, "the higher priority claim takes the key; the lower one is not asked")
	check(not mods.route_input(event) and calls.high == 1, "the same event is routed only once")
	var line := LineEdit.new()
	root.add_child(line)
	line.grab_focus()
	await process_frame
	check(root.gui_get_focus_owner() == line, "(setup) a LineEdit has focus")
	check(not mods.route_input(key(KEY_F9)) and calls.high == 1, "no claim runs while a LineEdit has focus")
	line.release_focus()
	line.queue_free()
	await process_frame
	check(mods.route_input(key(KEY_F9)) and calls.high == 2, "after the text field the claim runs again")
	var release := key(KEY_F9); release.pressed = false
	check(not mods.route_input(release), "a key release is not routed")
	var echo := key(KEY_F9); echo.echo = true
	check(not mods.route_input(echo), "an echo is not routed")
	var on_mouse := func(_event: InputEvent) -> bool:
		calls.mouse += 1
		return true
	mods.claim_input("t_in_m", "mouse:right", on_mouse, 0, "mouse test")
	var click := InputEventMouseButton.new(); click.button_index = MOUSE_BUTTON_RIGHT; click.pressed = true
	check(mods.route_input(click) and calls.mouse == 1 and calls.high == 2, "a mouse claim takes only its button")
	var left := InputEventMouseButton.new(); left.button_index = MOUSE_BUTTON_LEFT; left.pressed = true
	check(not mods.route_input(left), "another button is not taken")
	# Through the viewport: Mods._unhandled_input routes keys nothing else handled.
	var on_push := func(_event: InputEvent) -> bool:
		calls.push += 1
		return true
	mods.claim_input("t_in_push", "key:F10", on_push, 0, "viewport test")
	root.push_input(key(KEY_F10))
	await process_frame
	check(calls.push == 1, "Mods._unhandled_input routes an unhandled key to its claim")
	var dead := Sink.new()
	mods.claim_input("t_dead_in", "key:F11", dead.take, 0, "dead")
	dead.free()
	check(not mods.route_input(key(KEY_F11)) and mods._hooks.count_of("t_dead_in") == 0, "a freed input callback is dropped")
	for pair: Array in [["t_in_lo", "key:F9"], ["t_in_hi", "key:F9"], ["t_in_m", "mouse:right"], ["t_in_push", "key:F10"]]:
		mods.release_input(pair[0], pair[1])
	check(not mods.route_input(key(KEY_F9)) and calls.high == 2, "release_input removes the claim")


func test_use(mods: Node) -> void:
	var saved: Array = mods._hooks.providers
	mods._hooks.providers = []   # bundled packs' providers stay out of this check
	var seen: Array = []
	var used: Array = []
	var keys := ["player", "origin", "direction", "reach", "distance", "hit", "hit_point", "held", "tree"]
	var low := func(ctx: Dictionary) -> bool:
		seen.append("low")
		return ctx.has_all(keys)
	var high := func(_ctx: Dictionary) -> bool:
		seen.append("high")
		return false
	var on_used := func(mod_id: String, _ctx: Dictionary) -> void: used.append(mod_id)
	mods.add_use_provider("t_use_lo", low, 1)
	mods.add_use_provider("t_use_hi", high, 5)
	mods.on_event("t_use_ev", "interact.used", on_used)
	var ctx := {"player": null, "origin": Vector3.ZERO, "direction": Vector3.FORWARD, "reach": 2.5, "distance": 2.5,
		"hit": null, "hit_point": Vector3.FORWARD * 2.5, "held": null, "tree": self}
	check(mods.use_in_view(ctx), "a provider takes the use")
	check(seen == ["high", "low"], "providers are asked in descending priority (%s)" % [seen])
	check(used == ["t_use_lo"], "interact.used names the provider's mod")
	mods.remove_use_provider(low)
	check(not mods.use_in_view(ctx), "no provider takes it after remove_use_provider")
	mods.remove_use_provider(high)
	var dead := Sink.new()
	mods.add_use_provider("t_dead_use", dead.use, 0)
	dead.free()
	check(not mods.use_in_view(ctx) and mods._hooks.count_of("t_dead_use") == 0, "a freed provider is dropped")
	mods.off_event("interact.used", on_used)
	mods._hooks.providers = saved


func test_words(mods: Node) -> void:
	var hud_script := load(FIX + "fake_hud.gd") as Script
	var huds: Array[Node] = []
	for i in 2:
		var hud: Node = hud_script.new()
		hud.add_to_group("voice_huds")
		root.add_child(hud)
		huds.append(hud)
	var first := Node.new(); var second := Node.new()
	check(mods.claim_words("t_w1", first, "test one"), "a free words owner can be claimed")
	check(huds.all(func(hud: Node) -> bool: return hud.get("words_owner") == first), "every voice HUD gets the owner")
	check(not mods.claim_words("t_w2", second, "test two"), "a second owner is refused while the first holds the words")
	check(mods.claim_words("t_w1", first, "again"), "the same owner again is fine")
	mods.release_words("t_w1", first)
	check(huds.all(func(hud: Node) -> bool: return hud.get("words_owner") == null), "release_words gives the words back")
	var direct: Node = hud_script.new()   # an owner set straight on the HUD (board_view.gd does this)
	huds[0].set("words_owner", direct)
	check(not mods.claim_words("t_w2", second, "direct test"), "an owner set directly on the HUD is respected")
	huds[0].set("words_owner", null)
	check(mods.claim_words("t_w2", second, "after"), "the words can be claimed once the direct owner leaves")
	mods._stop("t_w2")
	check(huds.all(func(hud: Node) -> bool: return hud.get("words_owner") == null), "stopping the mod gives its words back")
	for node: Node in huds: node.queue_free()
	for node: Node in [first, second, direct]: node.free()


func test_stop(mods: Node) -> void:
	var sink := Sink.new()
	mods.on_event("t_stop", "test.stop", sink.hit)
	mods.add_filter("t_stop", "test.stop", sink.keep)
	mods.claim_input("t_stop", "key:F12", sink.take)
	mods.add_use_provider("t_stop", sink.use)
	check(mods._hooks.count_of("t_stop") == 4, "(setup) four registrations")
	mods._stop("t_stop")
	check(mods._hooks.count_of("t_stop") == 0, "Mods._stop(id) removes every hook the mod registered")
	sink.free()


func test_loader(mods: Node) -> void:
	var base := {}
	for x: String in ["a", "b", "c", "d", "e"]: base[x] = FIX + "base_%s.gd" % x
	var cover := {"d1_cover.pck": {"res://mods/hook_cover/mod.json": manifest("hook_cover", "1.0.0", {"game_version": "0.0.1"}),
			base.d: script_text("OLD_D"), base.e: script_text("OLD_E")},
		"d2_cover_patch.pck": {"res://mods/hook_cover_patch/mod.json": manifest("hook_cover_patch", "1.0.0", {"patches": {"hook_cover": "1.0.0"}}),
			base.e: script_text("PATCH_E")}}
	var empty := temp.path_join("none"); DirAccess.make_dir_recursive_absolute(empty)
	# 1. Without the table the old parent is not covered: its patch skips base_d, so it is held.
	var dir1 := temp.path_join("mods1"); DirAccess.make_dir_recursive_absolute(dir1)
	for file: String in cover: pack(dir1.path_join(file), cover[file])
	LOADER.hooked_override = {"format": 1, "mods": {}}
	LOADER.boot([dir1], [empty], PackedStringArray(), "")
	var held := row_of("d1_cover.pck")
	check(held.get("held") == true and held.get("covered") == false, "without a hooked file the patch that skips one leaves its old parent held")
	# 2. The table: old packs lose their copies of listed files; api 1 and newer versions keep them.
	var dir2 := temp.path_join("mods2"); DirAccess.make_dir_recursive_absolute(dir2)
	for file: String in cover: pack(dir2.path_join(file), cover[file])
	pack(dir2.path_join("a_old.pck"), {"res://mods/hook_old/mod.json": manifest("hook_old", "1.0.0"),
		base.a: script_text("OLD_A"),
		# An old copy's own .remap must not send the path elsewhere either.
		base.a + ".remap": "[remap]\n\npath=\"res://mods/hook_old/elsewhere_a.gd\"\n",
		"res://mods/hook_old/elsewhere_a.gd": script_text("OLD_A_REMAP")})
	pack(dir2.path_join("b_api.pck"), {"res://mods/hook_new/mod.json": manifest("hook_new", "1.0.0", {"api": 1}), base.b: script_text("OLD_B")})
	pack(dir2.path_join("c_late.pck"), {"res://mods/hook_late/mod.json": manifest("hook_late", "1.1.0"), base.c: script_text("OLD_C")})
	pack(dir2.path_join("e_api2.pck"), {"res://mods/hook_api2/mod.json": manifest("hook_api2", "1.0.0", {"api": 2})})
	pack(dir2.path_join("f_apix.pck"), {"res://mods/hook_apix/mod.json": manifest("hook_apix", "1.0.0", {"api": "x"})})
	pack(dir2.path_join("g_apif.pck"), {"res://mods/hook_apif/mod.json": manifest("hook_apif", "1.0.0", {"api": 1.5})})
	var spec := {"up_to": "1.0.0", "since": "2026-12-03", "why": "test"}
	var table := {"format": 1, "mods": {}}
	for pair: Array in [["hook_old", [base.a]], ["hook_new", [base.b]], ["hook_late", [base.c]], ["hook_cover", [base.d]]]:
		var one := spec.duplicate(); one.files = pair[1]; table.mods[pair[0]] = one
	LOADER.hooked_override = table
	check(LOADER.hooked_table().mods.has("hook_old"), "hooked_table() returns the override in tests")
	LOADER.boot([dir2], [empty], PackedStringArray(), "")
	var old := row_of("a_old.pck")
	check(old.get("hooked") == PackedStringArray([base.a]), "the old pack's row lists the hooked file (%s)" % [old.get("hooked")])
	check(mark_of(base.a) == "BASE_A", "the game's own copy loads over the old pack's copy and its .remap (%s)" % mark_of(base.a))
	check(row_of("b_api.pck").get("hooked", ["x"]).is_empty() and mark_of(base.b) == "OLD_B", "a pack that declares api 1 keeps its copy (%s)" % mark_of(base.b))
	check(row_of("c_late.pck").get("hooked", ["x"]).is_empty() and mark_of(base.c) == "OLD_C", "a version above up_to keeps its copy (%s)" % mark_of(base.c))
	var parent := row_of("d1_cover.pck")
	check(parent.get("covered") == true and parent.get("held") == false and parent.get("mounted") == true,
		"COVER RULE: a patch that skips a hooked file still covers its old parent (not held)")
	check(parent.get("hooked") == PackedStringArray([base.d]) and mark_of(base.d) == "BASE_D", "the parent's hooked file is the game's (%s)" % mark_of(base.d))
	check(mark_of(base.e) == "PATCH_E", "the patch's own file still wins (%s)" % mark_of(base.e))
	# mod.json "api".
	check(mod_of("hook_old").get("api") == 0, "no api key = api 0")
	check(mod_of("hook_new").get("api") == 1 and mod_of("hook_api2").get("api") == 2, "api 1 and 2 are read")
	check("api must be a whole number" in mod_of("hook_apix").get("errors", []), "api \"x\" is a mod error")
	check("api must be a whole number" in mod_of("hook_apif").get("errors", []), "api 1.5 is a mod error")
	check(row_of("e_api2.pck").get("warning") == "Made for newer mod hooks (api 2; this game has 1).", "api above the game's sets the row warning")
	check(mod_of("hook_api2").get("errors", ["x"]).is_empty(), "a mod with a newer api still loads")
	check(mods.api_of("hook_api2") == 2 and mods.api_of("hook_old") == 0 and mods.api_of("no_such_mod") == 0, "Mods.api_of()")
	LOADER.hooked_override = null
