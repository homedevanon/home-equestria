extends SceneTree
## modChad's modManager 1.1.1 as the default Mods screen (2026-12-03, DESIGN 5.2 of
## docs/research/MODDING_OVERHAUL_2026_12_03). Checks: his pack is mounted with no error; the
## settings page is his extension (it has mm_view); the game's warning card shows on the Mods tab,
## sits outside the Mods list, survives mm_rebuild and hides on Graphics. Check the
## permanent online filter, default download hosts, and no request on opening Mods.
## Then the loader boots again with his pack off, and the game's own Mods tab shows.
## Before staging: copy his .pck into <XDG_DATA_HOME>/home-equestria-public/mods/. After staging:
## pass --bundled-dir=<ROOT>/bundled_mods. The Settings autoload boots the mods before this runs.
##   XDG_DATA_HOME=<scratch>/xdg-manager timeout -k 5 300 godot --headless --xr-mode off \
##     --audio-driver Dummy --path home-equestria-public -s res://tools/modding/test_mod_manager.gd \
##     -- [--bundled-dir=<ROOT>/bundled_mods]
## Prints MOD_MANAGER_RESULT checks=N failures=M.
const ID := "modchads_modmanager"
const BROWSE := "res://mods/modchads_modmanager/menu/browse.gd"
const PAGE := "res://world/ui/settings_page.gd"
var checks := 0
var failures := 0


func _initialize() -> void: run.call_deferred()


func check(ok: bool, text: String) -> void:
	checks += 1
	print("[manager] ", "PASS " if ok else "FAIL ", text)
	if not ok: failures += 1


func finish() -> void:
	print("MOD_MANAGER_RESULT checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)


func manager_row(loader: Script) -> Dictionary:
	for row: Dictionary in loader.pack_rows():
		if ID in (row.ids as Array) or str(row.get("bundle_id", "")) == ID: return row
	return {}


## A built page in the tree; the same size the pause menu uses.
func build_page(script: Script) -> Variant:
	var page: Variant = script.new()
	root.add_child(page)
	page.setup(Vector2(1600, 900), 20, "Back")
	return page


func mods_list(page: Variant) -> VBoxContainer:
	var tabs: Array = root.get_node("Settings").TABS
	for i in tabs.size():
		if str(tabs[i][0]) == "Mods": return page._lists[i]
	return null


func has_button(node: Node, text: String) -> bool:
	for child in node.find_children("*", "Button", true, false):
		if (child as Button).text == text: return true
	return false


func http_requests() -> Array:
	var updater := root.get_node_or_null("Updater")
	return root.find_children("*", "HTTPRequest", true, false).filter(func(n: Node) -> bool:
		return updater == null or not updater.is_ancestor_of(n))


func run() -> void:
	if not OS.get_environment("XDG_DATA_HOME").contains("xdg-"):
		printerr("MOD_MANAGER_REFUSED requires an isolated XDG_DATA_HOME containing xdg-"); quit(2); return
	var loader: Script = load("res://world/modding/mod_loader.gd")
	var row := manager_row(loader)
	check(not row.is_empty(), "his pack is listed (%s)" % ("bundled" if bool(row.get("bundled", false)) else "player copy"))
	if row.is_empty(): finish(); return
	check(bool(row.mounted) and bool(row.enabled) and not bool(row.held) and str(row.error).is_empty(),
		"his pack is mounted, on, not held, no error (reason=%s error=%s)" % [row.reason, row.error])
	var mod_errors := ["not loaded"]
	for mod: Dictionary in loader.mods:
		if mod.id == ID: mod_errors = mod.errors
	check(mod_errors.is_empty(), "his mod has no load error %s" % [mod_errors])

	# Only requests the manager could start count. The game's own Updates tab (world/update/updater.gd,
	# node /root/Updater) owns an HTTPRequest whenever a settings page is built; that is not his.
	var http_before := http_requests().size()
	var page: Variant = build_page(load(PAGE))
	check("mm_view" in page, "the settings page is his extension (it has mm_view)")
	page.show_tab("Mods")
	var card: Control = page.get("_mods_warning")
	var list := mods_list(page)
	# A compat pack built before 2026-12-03 replaces settings_page.gd with a copy that has no card.
	check(card != null, "the page has the warning card (else a stale pack replaces settings_page.gd)")
	if card == null: finish(); return
	check(card != null and card.is_visible_in_tree(), "the warning card is visible on the Mods tab")
	check(card != null and not list.is_ancestor_of(card) and card.get_parent() == page._scroll.get_parent(),
		"the card sits above the scroll, not in the Mods list")
	check(card != null and card.get_index() == page._scroll.get_index() - 1, "the card is just above the scroll")
	var texts: Array = card.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	check(page.MODS_WARNING in texts, "the card has the exact warning text")
	check(not has_button(list, "Open mods folder"), "his Mods tab replaces the game's (no \"Open mods folder\" button)")
	check(page.mm_rebuild.is_valid(), "his installed.gd set mm_rebuild")
	if page.mm_rebuild.is_valid(): page.mm_rebuild.call()
	await process_frame
	check(is_instance_valid(card) and card.is_visible_in_tree() and not list.is_ancestor_of(card), "the card survives mm_rebuild")
	page.show_tab("Graphics")
	check(not card.visible, "the card hides on Graphics")
	page.show_tab("Mods")
	check(card.visible, "the card shows again on Mods")

	var browse: GDScript = load(BROWSE)
	var cfg_path: String = root.get_node("Mods").data_folder(ID).path_join("settings.cfg")
	check(not FileAccess.file_exists(cfg_path), "no browse settings.cfg in the fresh data folder")
	browse.set("_settings_read", false)
	browse.call("_read_settings")
	check(browse.get("show_nsfw") == null, "online content filtering has no toggle")
	check(browse.get("allow_pone") == false, "u.pone.rs downloads start off")
	check(browse.get("fetching") == false and browse.get("cache_at") < 0.0, "building the page fetched nothing from mods.pones.top")
	var http_nodes := http_requests()
	check(http_nodes.size() == http_before, "no HTTPRequest node was added (%s)" % [http_nodes.map(func(n: Node) -> String: return str(n.get_path()))])
	page.queue_free()
	await process_frame

	# Off: boot again with his pack switched off. The extension took over PAGE's path in the cache
	# and a boot cannot undo that, so the page is compiled fresh from the file the loader leaves
	# standing (the game's, or a compat pack's copy), as a new launch would load it.
	var bundled := bool(row.bundled)
	if bundled: preload("res://world/modding/bundled_mods.gd").set_on(ID, bool(row.default_on), false)
	loader.boot([], [], PackedStringArray() if bundled else PackedStringArray([str(row.file)]), null)
	var off := manager_row(loader)
	check(not off.is_empty() and not bool(off.mounted), "booted with his pack off: listed, not mounted")
	check(loader.active().all(func(mod: Dictionary) -> bool: return mod.id != ID), "his mod is not active")
	var base := GDScript.new()
	base.source_code = FileAccess.get_file_as_string(PAGE)
	check(base.reload() == OK, "the standing settings_page.gd compiles")
	var plain: Variant = build_page(base)
	plain.show_tab("Mods")
	check(not ("mm_view" in plain), "the fallback page is the game's own")
	for button: Button in mods_list(plain).find_children("*", "Button", true, false):
		if button.text == "User Mods":
			button.pressed.emit()
			break
	check(has_button(mods_list(plain), "Open mods folder"), "the game's own Mods tab shows (\"Open mods folder\")")
	check(plain.get("_mods_warning") != null and plain._mods_warning.is_visible_in_tree(), "the warning card shows without the manager too")
	if bundled: preload("res://world/modding/bundled_mods.gd").set_on(ID, bool(row.default_on), true)
	plain.queue_free()
	await process_frame
	finish()
