extends SceneTree
## Offline test of the mounted Browse online and Problems entry points. Optional
## --catalog=<file> replays an API metadata response, never downloads a listing.
const ID := "modchads_modmanager"
const BROWSE := "res://mods/modchads_modmanager/menu/browse.gd"
var checks := 0
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		print("FAIL ", message)


func _item(fields: Dictionary) -> Dictionary:
	var item := {"id": 702, "name": "Garden lanterns", "author": "Tess", "version": "4.2.0",
		"downloads": [{"filename": "lantern.pck", "url": "https://github.com/example/lantern.pck"}],
		"security_review": {"state": "no_findings"}}
	item.merge(fields, true)
	return item


func _replay(script: GDScript, data: PackedByteArray) -> void:
	script.call("_on_index", HTTPRequest.RESULT_SUCCESS, 200, data)


func run() -> void:
	var data := OS.get_environment("XDG_DATA_HOME")
	if not data.contains("xdg-") or not OS.get_user_data_dir().begins_with(data):
		printerr("Use a disposable xdg- folder for Browse online tests.")
		quit(2)
		return
	var out := ""
	var snapshot := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
		if arg.begins_with("--catalog="): snapshot = arg.trim_prefix("--catalog=")
	var browse: GDScript = load(BROWSE)
	var filter: GDScript = load(BROWSE.get_base_dir().path_join("content_filter.gd"))
	var before := DirAccess.get_files_at("user://mods")
	var config_path: String = root.get_node("Mods").data_folder(ID).path_join("settings.cfg")
	DirAccess.make_dir_recursive_absolute(config_path.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("browse", "show_nsfw", true)
	cfg.set_value("browse", "allow_pone_rs", true)
	check(cfg.save(config_path) == OK, "fixture")
	browse.set("_settings_read", false)
	browse.call("_read_settings")
	check(browse.get("show_nsfw") == null and browse.get("allow_pone") == true, "legacy setting ignored, host preference kept")
	var hidden := [
		{"id":12.0}, {"id":"84"}, {"id":166}, {"name":"AnonFilly"}, {"name":"FILLIES at school"},
		{"name":"Foal club"}, {"name":"ColtPatch"}, {"name":"SKATALOO Scooter Ride"}, {"name":"CMC club"},
		{"name":"Smallest of Dates"}, {"tags":["adult"]}, {"search_aliases":["NSFW"]},
		{"short_description":"New Filly_Patch"}, {"description":"This adds a filly to town"},
		{"description":"18+ only"}, {"description":"N.S.F.W."}, {"content_rating":"R-18"},
		{"nsfw":true}, {"adult_only":"1"}, {"is_nsfw":true}, {"downloads":[{"filename":"filly_patch.pck"}]},
		{"download_url":"https://example.org/nsfw.pck"}, {"description":{}}, {"downloads":[null]}, {"name":null}
	]
	var allowed := _item({})
	var items := [allowed, _item({"security_review":{"state":"red_flag"}}), null, 1, {}, {"name":""}]
	for fields: Dictionary in hidden:
		var blocked := _item(fields)
		items.append(blocked)
		check(filter.call("hard_blocked", blocked), "blocked %s" % [fields.keys()])
		check(browse.call("install_check", blocked) == "Not available.", "install guard")
		check(browse.call("page_url", blocked) == "", "no direct detail URL")
		browse.call("press_install", root, blocked, func(): pass)
	check((browse.get("armed") as Dictionary).is_empty(), "no offer to confirm a blocked mod")
	for fields: Dictionary in [{}, {"author":"Filly Fan"}, {"description":"Foals attend school on weekdays."},
			{"description":"No filly patch required."}, {"name":"Schoolhouse clock"}, {"name":"Small classroom"}]:
		check(not filter.call("hard_blocked", _item(fields)), "unrelated listing %s" % [fields.keys()])
	_replay(browse, JSON.stringify(items).to_utf8_buffer())
	check((browse.get("cache") as Array).size() == 1, "only the ordinary listing is cached")
	check(browse.call("page_url", allowed) == "https://mods.pones.top/mod/702", "allowed detail")
	check(browse.call("install_check", allowed) == "", "reviewed HTTPS install remains available")
	check(not browse.call("newer_listing", "Garden lanterns", "1.0.0", "Tess").is_empty(), "ordinary update")
	var stale := _item({"name":"Cloud banners", "nsfw":true})
	(browse.get("cache") as Array).append(stale)
	check(browse.call("newer_listing", "Cloud banners", "1.0.0", "Tess").is_empty(), "no Problems update via stale cache")
	root.size = Vector2i(1280, 840)
	var card: Control = load("res://world/ui/menu_card.gd").new()
	card.size = root.size
	root.add_child(card)
	var page: Variant = load("res://world/ui/settings_page.gd").new()
	page.position = Vector2(30, 28)
	page.setup(Vector2(1220, 784), 20, "Close", false)
	card.add_child(page)
	page.show_tab("Mods")
	page.mm_view = "browse"
	page.mm_rebuild.call()
	await process_frame
	var seen: Array = page.mm_list.find_children("*","Button",true,false).map(func(b: Button): return b.text)
	check("Open website" in seen and "Refresh" in seen and "Open page" in seen, "browse controls")
	check("Show them" not in seen and "Hide them" not in seen and seen.count("Install") == 1, "only eligible entries have buttons")
	var view: Variant = page.mm_browse
	view.query = "Cloud banners"
	view.fill()
	await process_frame
	check(view.body.find_children("*", "RichTextLabel", true, false).is_empty(), "search cannot reveal a blocked listing")
	var rows: int = view.body.get_child_count()
	view._listing(stale, ["new", ""])
	check(view.body.get_child_count() == rows, "no detail card")
	if not snapshot.is_empty():
		var body := FileAccess.get_file_as_bytes(snapshot)
		var source: Array = JSON.parse_string(body.get_string_from_utf8())
		_replay(browse, body)
		var visible: Array = browse.get("cache")
		for item: Dictionary in visible:
			check(not filter.call("hard_blocked", item), "catalogue includes blocked entry")
			check(item.get("security_review",{}).get("state","") != "red_flag", "catalogue includes flagged entry")
		var ids := visible.map(func(item): return int(item.id))
		var removed := source.filter(func(item): return int(item.id) not in ids)
		check(visible.size() > 0, "catalogue is usable")
		print("BROWSE_REPLAY total=", source.size(), " visible=", visible.size(), " excluded=", removed.map(func(item): return int(item.id)))
		view.query = ""
		view.fill()
		if not out.is_empty() and DisplayServer.get_name() != "headless":
			await create_timer(.42).timeout
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("online.png"))
	check(before == DirAccess.get_files_at("user://mods"), "no installed file changed")
	card.queue_free()
	await process_frame
	print("BROWSE_CATALOG ", checks - failed, "/", checks)
	if not failed: print("BROWSE_CATALOG_OK")
	quit(0 if failed == 0 else 1)

