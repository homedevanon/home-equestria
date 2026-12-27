extends SceneTree
## Use a fresh temporary profile, one harmless user pack and --no-ai.
## Run again with the manager disabled for the stock settings controls.
var page: Control
var loader: Script
var failed := false
var fallback := false
var destination: String

func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, detail: String) -> void:
	if not ok:
		print("MENU_FAILED ", detail)
		failed = true


func _find(label: String, scope: Node = null) -> Button:
	if scope == null: scope = page
	for node: Button in scope.find_children("*", "Button", true, false):
		if node.is_visible_in_tree() and node.text.begins_with(label): return node
	return null


func _press(label: String, scope: Node = null) -> void:
	var found := _find(label, scope)
	_check(found != null, "missing button " + label)
	if found != null: found.pressed.emit()
	await process_frame
	await process_frame


func _view(group: String) -> void:
	await create_timer(0.28).timeout
	await RenderingServer.frame_post_draw
	var shown: Array[String] = []
	if fallback:
		var controls: Dictionary = page.get("_mod_toggles")
		for key: String in controls:
			if is_instance_valid(controls[key]) and controls[key].is_visible_in_tree():
				shown.append(key)
	else:
		for child: Node in page.get("mm_body").get_children():
			if child.has_meta("mod_file"):
				shown.append(child.get_meta("mod_file"))
	var wanted: Array[String] = []
	for row: Dictionary in loader.pack_rows():
		if not str(row.patch_of).is_empty() or (fallback and not row.switchable): continue
		if group == "user":
			if not row.bundled: wanted.append(row.file)
		elif row.bundled and row.default_on == (group == "on"): wanted.append(row.file)
	shown.sort()
	wanted.sort()
	_check(wanted == shown and not wanted.is_empty(), "bad membership in " + group + " " + str(shown))
	_check(page.size.x <= root.size.x, "wider than viewport")
	var name := ("fallback-" if fallback else "manager-") + group
	print("MENU_VIEW ", name, " ", shown.size(), " ", page.size)
	_check(root.get_texture().get_image().save_png(destination.path_join(name + ".png")) == OK, "capture")


func _run() -> void:
	destination = OS.get_environment("ENTRY_OUT").simplify_path()
	var profile := OS.get_environment("XDG_DATA_HOME").simplify_path()
	if not profile.begins_with("/tmp/") or not OS.get_user_data_dir().simplify_path().begins_with(profile + "/") \
			or not destination.begins_with("/tmp/") or "--no-ai" not in OS.get_cmdline_user_args():
		quit(2)
		return
	loader = load("res://world/modding/mod_loader.gd")
	fallback = "--fallback" in OS.get_cmdline_user_args()
	_check(loader.bundled_dir == "res://builtins/runtime", "wrong catalog")
	_check(ResourceLoader.exists("res://world/towns/horseville/overhaul_migration.gd"), "missing core town")
	for row: Dictionary in loader.pack_rows():
		_check(str(row.file) not in ["bundled/ponyville_overhaul.pck", "bundled/ponyville_overhaul_compat.pck"], "obsolete town switch")
	var before_games: bool = loader.switched_on("bundled/board_games.pck")
	_check(not loader.switched_on("bundled/anonfilly.pck"), "Anonfilly default")
	_check(loader.switched_on("bundled/modchads_modmanager.pck") != fallback, "manager state")
	root.size = Vector2i(1240, 810)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var bg := ColorRect.new()
	bg.color = Color("#231735")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	page = load("res://world/ui/settings_page.gd").new()
	root.add_child(page)
	page.position = Vector2(18, 14)
	page.setup(Vector2(1204, 782), 20, "Back")
	for frame in 6: await process_frame
	page.show_tab("Mods")
	await _view("on")
	await _press("Default OFF")
	await _view("off")
	if not fallback:
		var sample := "bundled/anonfilly.pck"
		for value in [true, false]:
			var row: Control
			for card in page.get("mm_body").get_children():
				if card.get_meta("mod_file", "") == sample: row = card
			_check(row != null, "optional mod moved out of its original group")
			if row != null:
				await _press("On" if value else "Off", row)
				_check(loader.switched_on(sample) == value, "toggle did not persist")
	await _press("User Mods")
	await _view("user")
	_check(loader.switched_on("bundled/board_games.pck") == before_games, "changed unrelated switch")
	page.queue_free()
	await process_frame
	await process_frame
	if not failed: print("INTEGRATED_MENU_OK")
	quit(1 if failed else 0)
