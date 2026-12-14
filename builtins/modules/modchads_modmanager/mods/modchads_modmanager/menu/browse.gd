extends RefCounted
## Settings → Mods, Browse online: the listings at mods.pones.top (read-only GET of /api/mods, as
## its AGENTS.md describes), newest first, with newer versions of mods you have at the top.
## content_filter.gd's hard block (sexual content involving fillies, foals, colts or any young
## character) has no setting: it is applied before a listing is kept, again before it is drawn and
## again before any download. Other adult listings follow the "Adult listings" switch (hidden by
## default, saved in the mod's data folder). Listings the site's security check red-flagged are
## dropped too. Fetched when
## the tab opens (at most every CACHE_SECONDS) or on Refresh, never polled. Install downloads a
## .pck over HTTPS into the mods folder after a second press, checks it is a Godot pack, and the
## game loads it at the next start. One-click installs and updates need a download from a trusted
## host (GitHub) and a security check without findings (install_check). The "u.pone.rs" switch
## (off by default, two presses to turn on) also allows u.pone.rs and listings with findings/mixed
## checks; red-flagged listings and the hard block stay out. Anything else, a .zip or
## no download opens the listing's page instead. The index and downloads are shared with the
## Problems tab (ensure_index, download).

const STYLE := preload("res://world/ui/menu_style.gd")
const LOADER := preload("res://world/modding/mod_loader.gd")
const FILTER := preload("res://mods/modchads_modmanager/menu/content_filter.gd")
const INDEX := "https://mods.pones.top"
const AGENT := "modChads-modManager/1.1.2 (Home: Equestria)"
const CACHE_SECONDS := 600.0
const PAGE_SIZE := 30
const MOST_BYTES := 400 * 1024 * 1024
const ARM_SECONDS := 5.0
## Hosts a one-click install or update may download from (and their subdomains).
const TRUSTED_HOSTS := ["github.com", "githubusercontent.com"]
## Allowed only while the player's "u.pone.rs" switch is on (allow_pone).
const PONE_HOSTS := ["u.pone.rs"]
## Security check states that block a one-click install or update.
const BAD_REVIEWS := ["red_flag", "findings", "mixed"]
const MODES := [["newest", "Newest"], ["mine", "Updates for my mods"], ["new", "Not installed"], ["checked", "Security check passed"], ["rated", "Highest rated"]]
const REVIEW := {"no_findings": ["Security check: no findings", "mint"], "findings": ["Security check: findings", "peach"],
	"incomplete": ["Security check: incomplete", "butter"], "not_reviewed": ["Not checked yet", "faint"],
	"stale": ["Security check: out of date", "butter"], "mixed": ["Security check: downloads differ", "peach"]}

## Kept between visits to the tab (blocked listings are never stored).
static var cache: Array = []
static var cache_at := -1.0
static var hidden_filter := 0
static var hidden_flag := 0
## Adult listings hidden in the last fill (the hard block's count is hidden_filter).
static var hidden_nsfw := 0
## The player's "Adult listings" choice. It never reaches the hard block.
static var show_nsfw := false
## The player's "Downloads from u.pone.rs" choice (off by default). Never reaches red flags or the hard block.
static var allow_pone := false
## When "Allow" was first pressed; a second press within ARM_SECONDS turns it on.
static var _pone_armed_at := -100.0
static var _settings_read := false
const SETTINGS_ID := "modchads_modmanager"

static var last_error := ""
## listing id -> "Downloading…", "Installed: restart to load", "Failed: …"
static var installing: Dictionary = {}
static var fetching := false
static var _waiters: Array[Callable] = []
## listing id -> seconds of the first Install / Update press (shared by every view).
static var armed: Dictionary = {}

var page
var list: VBoxContainer
var body: VBoxContainer
var chips: HFlowContainer
var query := ""
var mode := "newest"
var shown := PAGE_SIZE
var loading := false



## mods.pones.top ids arrive as JSON numbers, which Godot parses as floats (37 -> "37.0").
static func listing_id(item: Dictionary) -> String:
	var v = item.get("id", "")
	if typeof(v) == TYPE_FLOAT and v == floor(v):
		return str(int(v))
	return str(v)


func _init(settings_page, tab_list: VBoxContainer) -> void:
	page = settings_page; list = tab_list
	_read_settings()
	var fs: int = page.font_size
	var bar := HBoxContainer.new(); bar.add_theme_constant_override("separation", 8); list.add_child(bar)
	var field := LineEdit.new(); field.placeholder_text = "Search mods.pones.top…"; field.clear_button_enabled = true
	field.max_length = 80; field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", fs - 1); field.focus_entered.connect(page._redraw); bar.add_child(field)
	field.text_changed.connect(func(text: String) -> void: query = text; shown = PAGE_SIZE; fill())
	var refresh: Button = page._button(bar, "Refresh", func() -> void:
		loading = true; fill()
		ensure_index(page, func() -> void:
			loading = false
			if _alive(): fill(), true))
	refresh.add_theme_font_size_override("font_size", fs - 3)
	chips = HFlowContainer.new(); chips.add_theme_constant_override("h_separation", 6); chips.add_theme_constant_override("v_separation", 6)
	list.add_child(chips)
	body = VBoxContainer.new(); body.add_theme_constant_override("separation", 6)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; list.add_child(body)
	fetch()


static func _settings_path() -> String:
	return Mods.data_folder(SETTINGS_ID).path_join("settings.cfg")


static func _read_settings() -> void:
	if _settings_read: return
	_settings_read = true
	var cfg := ConfigFile.new()
	if cfg.load(_settings_path()) == OK:
		show_nsfw = cfg.get_value("browse", "show_nsfw", false) == true
		allow_pone = cfg.get_value("browse", "allow_pone_rs", false) == true


static func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(_settings_path())
	cfg.set_value("browse", "show_nsfw", show_nsfw)
	cfg.set_value("browse", "allow_pone_rs", allow_pone)
	DirAccess.make_dir_recursive_absolute(_settings_path().get_base_dir())
	cfg.save(_settings_path())


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _alive() -> bool:
	return is_instance_valid(body) and body.is_inside_tree()


func fetch() -> void:
	loading = true
	if _alive(): fill()
	ensure_index(page, func() -> void:
		loading = false
		if _alive(): fill())


## Calls `done` once the index is in the cache (fetched now when it is missing, stale or `force`).
## One request at a time: callers that ask while it runs are called when it finishes.
static func ensure_index(host: Node, done: Callable, force := false) -> void:
	if not force and cache_at >= 0.0 and _now() - cache_at <= CACHE_SECONDS:
		done.call(); return
	_waiters.append(done)
	if fetching: return
	fetching = true; last_error = ""
	var http := HTTPRequest.new(); http.timeout = 20.0; http.body_size_limit = 16 * 1024 * 1024
	host.add_child(http)
	http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
		http.queue_free(); _on_index(result, code, bytes))
	var err := http.request(INDEX + "/api/mods", ["Accept: application/json", "User-Agent: " + AGENT])
	if err != OK:
		http.queue_free(); _finish("Could not start the request (error %d)." % err)


static func _finish(why: String) -> void:
	fetching = false; last_error = why
	var waiting := _waiters.duplicate(); _waiters.clear()
	for w: Callable in waiting:
		if w.is_valid(): w.call()



static func _on_index(result: int, code: int, bytes: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS: _finish("Could not reach mods.pones.top (%s)." % _result_text(result)); return
	if code == 429: _finish("mods.pones.top asked to wait a little. Try Refresh again later."); return
	if code != 200: _finish("mods.pones.top answered %d." % code); return
	var data: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not data is Array: _finish("mods.pones.top sent something this menu does not understand."); return
	var kept: Array = []
	hidden_filter = 0; hidden_flag = 0
	for item: Variant in data:
		if FILTER.hard_blocked(item): hidden_filter += 1; continue
		var review: Variant = (item as Dictionary).get("security_review", {})
		if review is Dictionary and str((review as Dictionary).get("state", "")) == "red_flag": hidden_flag += 1; continue
		kept.append(item)
	cache = kept; cache_at = _now()
	_finish("")


## Godot's HTTPRequest results in plain words (the number is HTTPRequest.Result).
const RESULTS := {
	0: ["SUCCESS", "it worked"],
	1: ["CHUNKED_BODY_SIZE_MISMATCH", "the server sent a broken reply"],
	2: ["CANT_CONNECT", "could not connect to the server"],
	3: ["CANT_RESOLVE", "no internet, or the server's address can't be found"],
	4: ["CONNECTION_ERROR", "the connection dropped"],
	5: ["TLS_HANDSHAKE_ERROR", "the secure (HTTPS) connection failed"],
	6: ["NO_RESPONSE", "the server didn't answer"],
	7: ["BODY_SIZE_LIMIT_EXCEEDED", "the file is too big"],
	8: ["BODY_DECOMPRESS_FAILED", "the reply couldn't be unpacked"],
	9: ["REQUEST_FAILED", "the request couldn't be sent"],
	10: ["DOWNLOAD_FILE_CANT_OPEN", "couldn't write to the mods folder"],
	11: ["DOWNLOAD_FILE_WRITE_ERROR", "writing the file failed (disk full?)"],
	12: ["REDIRECT_LIMIT_REACHED", "the server sent the download elsewhere more times than allowed"],
	13: ["TIMEOUT", "timed out"],
}


static func _result_text(result: int) -> String:
	return str(RESULTS[result][1]) if RESULTS.has(result) else "unknown error %d" % result


## "result 12 REDIRECT_LIMIT_REACHED (…), HTTP 302" for the log.
static func _result_detail(result: int, code: int) -> String:
	var name := str(RESULTS[result][0]) if RESULTS.has(result) else "?"
	return "Godot result %d %s (%s), HTTP %d" % [result, name, _result_text(result), code]


## Every install step and failure goes to the game's log (and the output console) as
## "[modchads_modmanager] install <name> <version> (listing <id>): …". Failures are warnings.
static func _log(item: Dictionary, text: String, failed := false) -> void:
	var line := "[modchads_modmanager] install %s %s (listing %s): %s" % [str(item.get("name", "")), str(item.get("version", "")), listing_id(item), text]
	if failed: push_warning(line)
	print(line)


## Shows the failure on the listing and logs it with the technical detail.
static func _fail(item: Dictionary, why: String, detail: String, changed: Callable) -> void:
	installing[listing_id(item)] = "Failed: %s." % why
	_log(item, "FAILED: %s%s" % [why, (" [" + detail + "]") if not detail.is_empty() else ""], true)
	changed.call()


## Name keys of every installed mod -> its version (mods that are off count too).
## Installed mods by name key: {version, author}. Name only (no search aliases: those are for
## finding listings, not for deciding what is an update of what).
static func _installed() -> Dictionary:
	var out := {}
	for row: Dictionary in LOADER.pack_rows():
		var author := str(row.get("author", ""))
		out[_key(str(row.title))] = {"version": str(row.version), "author": author}
		var declared: Dictionary = row.get("declared", {}) if row.get("declared") is Dictionary else {}
		for id: Variant in declared:
			var info: Variant = declared[id]
			if info is Dictionary: out[_key(str((info as Dictionary).get("name", "")))] = {"version": str((info as Dictionary).get("version", "")), "author": author}
	for mod: Dictionary in LOADER.mods: out[_key(str(mod.name))] = {"version": str(mod.version), "author": str(mod.get("author", ""))}
	out.erase("")
	return out


## Whether a listing's author is one of the authors of an installed mod. The installed field can
## name several ("Anon (original), adapted by modChad"); the listing's whole author must equal one
## of them. Anon / Anonymous / no author never match: anyone can post under those names, so such a
## listing is never offered as an update (the player can still open its page).
static func same_author(listing_author: String, installed_author: String) -> bool:
	var want := _key(listing_author)
	if want in ["", "anon", "anonymous"]: return false
	var s := " " + installed_author.to_lower() + " "
	for sep: String in ["(", ")", ",", ";", "&", "/", "+", " and ", "adapted by", "merged by", "edited by", "original", "patch"]:
		s = s.replace(sep, "|")
	for part: String in s.split("|", false):
		if _key(part) == want: return true
	return false


static func _key(text: String) -> String:
	var out := ""
	for c in text.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"): out += c
	return out


## The cached listing with the same name, an author of the installed mod (same_author) and a newer
## version than `mine`, or {}.
static func newer_listing(name: String, mine: String, author: String) -> Dictionary:
	var k := _key(name)
	if k.is_empty(): return {}
	for item: Dictionary in cache:
		if _key(str(item.get("name", ""))) != k or not same_author(str(item.get("author", "")), author): continue
		if LOADER.version_older(mine, str(item.get("version", ""))) and not FILTER.hard_blocked(item): return item
	return {}


## "new", "newer" (you have an older one) or "have"; with the version you have. Only a listing with
## the same name and an author of the installed mod counts as yours.
static func _status(item: Dictionary, installed: Dictionary) -> Array:
	var k := _key(str(item.get("name", "")))
	if installed.has(k) and same_author(str(item.get("author", "")), str(installed[k].author)):
		var mine := str(installed[k].version)
		return ["newer" if LOADER.version_older(mine, str(item.get("version", ""))) else "have", mine]
	return ["new", ""]


func fill() -> void:
	if not _alive(): return
	for child in body.get_children():
		body.remove_child(child); child.queue_free()
	var fs: int = page.font_size
	_fill_chips()
	if loading:
		page._note(body, "Loading the listings from mods.pones.top…")
		page._redraw(); return
	if not last_error.is_empty():
		page._note(body, last_error)
		var retry: Button = page._button(body, "Try again", func() -> void: fetch())
		retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_footer(); page._redraw(); return
	page._note(body, "Listings from mods.pones.top, posted by players. Install downloads the mod's .pck into your mods folder after a second press; it loads the next time the game starts.")
	var installed := _installed()
	var q := query.strip_edges().to_lower()
	var newer: Array = []; var rest: Array = []
	hidden_nsfw = 0
	for item: Dictionary in cache:
		# The hard block again, whatever is in the cache; then the player's adult-listings choice.
		if FILTER.hard_blocked(item): continue
		if FILTER.is_nsfw(item) and not show_nsfw:
			hidden_nsfw += 1; continue
		if not q.is_empty():
			var text := " ".join(PackedStringArray([str(item.get("name", "")), str(item.get("short_description", "")), str(item.get("author", "")), str(item.get("search_aliases", ""))])).to_lower()
			var ok := true
			for word in q.split(" ", false):
				if not text.contains(word): ok = false; break
			if not ok: continue
		var status := _status(item, installed)
		if mode == "mine" and status[0] != "newer": continue
		if mode == "new" and status[0] != "new": continue
		if mode == "checked":
			var review: Variant = item.get("security_review", {})
			if not (review is Dictionary and str((review as Dictionary).get("state", "")) == "no_findings"): continue
		if status[0] == "newer" and mode != "rated": newer.append([item, status])
		else: rest.append([item, status])
	if mode == "rated":
		rest.sort_custom(func(a: Array, b: Array) -> bool: return float((a[0] as Dictionary).get("rating", 0)) > float((b[0] as Dictionary).get("rating", 0)))
	if not newer.is_empty():
		_heading("Newer versions of your mods", "%d found" % newer.size())
		for pair: Array in newer: _listing(pair[0], pair[1])
	if mode != "mine":
		_heading("Highest rated" if mode == "rated" else "Listings", "%d" % rest.size())
		if rest.is_empty(): body.add_child(STYLE.label("None match.", "Faint", maxi(12, fs - 4)))
		for i in mini(shown, rest.size()): _listing(rest[i][0], rest[i][1])
		if rest.size() > shown:
			var more: Button = page._button(body, "Show more (%d left)" % (rest.size() - shown), func() -> void: shown += PAGE_SIZE; fill())
			more.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	elif newer.is_empty():
		body.add_child(STYLE.label("Every mod you have that is listed there is up to date.", "Faint", maxi(12, fs - 4)))
	_footer()
	page._redraw()


func _fill_chips() -> void:
	for child in chips.get_children():
		chips.remove_child(child); child.queue_free()
	var fs: int = page.font_size
	for entry: Array in MODES:
		var id := str(entry[0])
		var chip: Button = page._button(chips, str(entry[1]), func() -> void: mode = id; shown = PAGE_SIZE; fill())
		chip.theme_type_variation = "Chip"; chip.toggle_mode = true; chip.set_pressed_no_signal(mode == id)
		chip.custom_minimum_size = Vector2(0, fs * 1.6); chip.add_theme_font_size_override("font_size", fs - 4)


func _heading(text: String, detail: String) -> void:
	var fs: int = page.font_size
	var space := Control.new(); space.custom_minimum_size.y = fs * 0.5; body.add_child(space)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 10); body.add_child(line)
	var title := STYLE.label(text, "Heading", fs + 4); title.size_flags_vertical = Control.SIZE_SHRINK_END; line.add_child(title)
	var sub := STYLE.label(detail, "Faint", maxi(12, fs - 5)); sub.size_flags_vertical = Control.SIZE_SHRINK_END; line.add_child(sub)


## The first download that is a .pck over HTTPS, or {}.
## "" when a one-click install or update is allowed, else why not (shown under the button).
static func install_check(item: Dictionary) -> String:
	if FILTER.hard_blocked(item): return "Not available."
	if FILTER.is_nsfw(item) and not show_nsfw: return "Adult listings are hidden."
	var pck := _pck(item)
	if pck.is_empty(): return "No .pck download: get it from its page."
	var host := _host_of(str(pck.url))
	if host.is_empty(): return "The download link isn't a plain HTTPS address: get it from its page."
	var trusted := host_ok(str(pck.url))
	var pone := host in PONE_HOSTS
	if not trusted:
		if pone: return "Download is on %s, not GitHub: allow u.pone.rs below or get it from its page." % host
		return "Download is on %s, not GitHub: get it from its page." % host
	var review: Variant = item.get("security_review", {})
	var state := str((review as Dictionary).get("state", "not_reviewed")) if review is Dictionary else "not_reviewed"
	if state == "red_flag": return "The site's security check red-flagged it: read its page first."
	if state == "not_reviewed": return "The site hasn't checked this download yet: get it from its page."
	if state in BAD_REVIEWS and not allow_pone: return "The site's security check found issues: read its page first."
	return ""


## The host of an https:// address, or "" when it isn't a plain one: anything other than https, a
## user name (@), a port (:) or a backslash in the address part is refused.
static func _host_of(url: String) -> String:
	if not url.begins_with("https://") or url.contains("\\"): return ""
	var authority := url.substr(8).get_slice("/", 0).get_slice("?", 0).get_slice("#", 0)
	if authority.is_empty() or authority.contains("@") or authority.contains(":"): return ""
	return authority.to_lower()


## Whether a download may come from this address (the first link and every redirect): GitHub and
## its file servers, and u.pone.rs while the player allows it.
static func host_ok(url: String) -> bool:
	var host := _host_of(url)
	if host.is_empty(): return false
	var hosts: Array = TRUSTED_HOSTS + (PONE_HOSTS if allow_pone else [])
	for h: String in hosts:
		if host == h or host.ends_with("." + h): return true
	return false


## github.com/<owner>/<repo>/blob/<ref>/<path> is GitHub's file viewer (an HTML page);
## /raw/ at the same place is the file itself.
static func _direct_url(url: String) -> String:
	var parts := url.split("?")[0].split("#")[0].split("/")
	# https: / "" / github.com / owner / repo / blob / ref / path...
	if parts.size() > 6 and parts[2].to_lower() in ["github.com", "www.github.com"] and parts[5] == "blob":
		parts[5] = "raw"
		return "/".join(parts)
	return url


## [owner, repo, tag] for a github.com/<owner>/<repo>/releases/tag/<tag> page, else [].
## Its .pck is looked up through GitHub's API when Install is pressed (_resolve_release).
static func _release_of(url: String) -> Array:
	if not url.begins_with("https://"): return []
	var parts := url.split("?")[0].split("#")[0].split("/")
	if parts.size() == 8 and parts[2].to_lower() in ["github.com", "www.github.com"] and parts[5] == "releases" and parts[6] == "tag" \
			and not parts[3].is_empty() and not parts[4].is_empty() and not parts[7].is_empty():
		return [parts[3], parts[4], parts[7].uri_decode()]
	return []


## The download to install: a direct .pck over HTTPS first, else a GitHub release page (its .pck
## is found through the API when Install is pressed: "release" = [owner, repo, tag]). {} if none.
static func _pck(item: Dictionary) -> Dictionary:
	var downloads: Variant = item.get("downloads", [])
	if not downloads is Array: return {}
	for d: Variant in downloads:
		if not d is Dictionary: continue
		var name := str((d as Dictionary).get("filename", "")).get_file()
		var raw := str((d as Dictionary).get("url", ""))
		if not _release_of(raw).is_empty(): continue
		var url := _direct_url(raw)
		if name.to_lower().ends_with(".pck") and url.begins_with("https://"): return {"filename": name, "url": url}
	for d: Variant in downloads:
		if not d is Dictionary: continue
		var raw := str((d as Dictionary).get("url", ""))
		var rel := _release_of(raw)
		if not rel.is_empty(): return {"filename": str((d as Dictionary).get("filename", "")).get_file(), "url": raw, "release": rel}
	return {}


func _listing(item: Dictionary, status: Array) -> void:
	var fs: int = page.font_size
	var id := listing_id(item)
	var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", page._row_idle); body.add_child(card)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 10); card.add_child(line)
	var texts := VBoxContainer.new(); texts.add_theme_constant_override("separation", 3)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL; line.add_child(texts)
	var title := RichTextLabel.new(); title.bbcode_enabled = true; title.fit_content = true; title.scroll_active = false
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("normal_font_size", fs - 2); title.add_theme_font_size_override("bold_font_size", fs - 2)
	var meta := PackedStringArray()
	if not str(item.get("version", "")).is_empty(): meta.append(str(item.get("version", "")))
	if not str(item.get("author", "")).is_empty(): meta.append(str(item.get("author", "")))
	title.text = "[b]%s[/b]  [color=#%s]%s[/color]" % [_bb(str(item.get("name", ""))), STYLE.MUTED.to_html(false), _bb(" · ".join(meta))]
	texts.add_child(title)
	var short := str(item.get("short_description", "")).strip_edges()
	if short.length() > 220: short = short.substr(0, 217) + "…"
	if not short.is_empty():
		var desc := STYLE.label(short, "Muted", fs - 4); desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL; texts.add_child(desc)
	var badges := HFlowContainer.new(); badges.add_theme_constant_override("h_separation", 6); texts.add_child(badges)
	var review: Variant = item.get("security_review", {})
	var state := str((review as Dictionary).get("state", "not_reviewed")) if review is Dictionary else "not_reviewed"
	var r: Array = REVIEW.get(state, ["Security check: %s" % state, "faint"])
	_badge(badges, str(r[0]), _colour(str(r[1])))
	if str(item.get("approval", "")) == "current": _badge(badges, "Approved", STYLE.MINT)
	match str(status[0]):
		"have": _badge(badges, "Installed (%s)" % status[1] if not str(status[1]).is_empty() else "Installed", STYLE.SKY)
		"newer": _badge(badges, "You have %s" % status[1], STYLE.MINT)
	var made_for := str(item.get("game_version", ""))
	if not made_for.is_empty() and made_for != LOADER.game_version(): _badge(badges, "Made for game %s" % made_for, STYLE.FAINT)
	var side := VBoxContainer.new(); side.add_theme_constant_override("separation", 6); side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(side)
	var progress := str(installing.get(id, ""))
	var why := install_check(item)
	if not progress.is_empty():
		var note := STYLE.label(progress, "Muted", fs - 4); note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = fs * 7; side.add_child(note)
	elif status[0] != "have" and why.is_empty():
		var is_armed := _now() - float(armed.get(id, -100.0)) < ARM_SECONDS
		var caption := ("Press again" if is_armed else ("Update" if status[0] == "newer" else "Install"))
		var install: Button = page._button(side, caption, func() -> void: press_install(page, item, func() -> void:
			if _alive(): fill()))
		if status[0] == "newer" or is_armed: install.theme_type_variation = "Primary"
		install.add_theme_font_size_override("font_size", fs - 3)
	elif status[0] != "have":
		var note := STYLE.label(why, "Faint", maxi(11, fs - 6)); note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = fs * 8; side.add_child(note)
	var open: Button = page._button(side, "Open page", func() -> void: _open_page(id))
	open.theme_type_variation = "Ghost"; open.add_theme_font_size_override("font_size", fs - 4)


## First press arms it (5 s), the second downloads. `changed` is called whenever its state moves.
static func press_install(host: Node, item: Dictionary, changed: Callable) -> void:
	if not install_check(item).is_empty(): return
	var id := listing_id(item)
	var pck := _pck(item)
	if _now() - float(armed.get(id, -100.0)) >= ARM_SECONDS:
		armed[id] = _now()
		Settings.message = "Press again to download %s %s by %s from %s. It is installed only if it is the exact file mods.pones.top checked." % [str(item.get("name", "")), str(item.get("version", "")), str(item.get("author", "Anonymous")), _host_of(str(pck.url))]
		changed.call()
		var tree := host.get_tree()
		if tree != null:
			await tree.create_timer(ARM_SECONDS + 0.1).timeout
			changed.call()
		return
	armed.erase(id)
	download(host, item, changed)


static func _mods_dir() -> String:
	if OS.has_feature("template") and not OS.has_feature("android"):
		var beside := OS.get_executable_path().get_base_dir().path_join("mods")
		if DirAccess.make_dir_recursive_absolute(beside) == OK: return beside
	var folder := ProjectSettings.globalize_path(LOADER.USER_DIR)
	DirAccess.make_dir_recursive_absolute(folder)
	return folder


## Install / Update, after the second press:
## 1. the site's review reports for this listing (GET /api/mods/<id>/security-review): the sha256 of
##    the file it checked for the current release (_reviewed_sha); none means no install;
## 2. a GitHub release page is resolved to its .pck through GitHub's API (_resolve_release);
## 3. the download, following redirects itself and checking every hop with host_ok (_fetch);
## 4. a Godot pack whose sha256 is the reviewed one, else nothing is installed (_downloaded);
## 5. saved as <name>-v<version>.pck (standard_name) without ever losing a pack (_place).
static func download(host: Node, item: Dictionary, changed: Callable) -> void:
	if not install_check(item).is_empty() or FILTER.hard_blocked(item): return
	var pck := _pck(item)
	var id := listing_id(item)
	installing[id] = "Checking the site's review…"; changed.call()
	var http := HTTPRequest.new(); http.timeout = 30.0; http.body_size_limit = 4 * 1024 * 1024; http.max_redirects = 3
	host.add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var why := ""
		var sha := ""
		if result != HTTPRequest.RESULT_SUCCESS: why = "could not reach mods.pones.top (%s)" % _result_text(result)
		elif code == 429: why = "mods.pones.top is busy: try again in a minute"
		elif code != 200: why = "mods.pones.top answered %d for its review" % code
		else:
			sha = _reviewed_sha(JSON.parse_string(body.get_string_from_utf8()))
			if sha.is_empty(): why = "the site has no review of this release's file yet: use Open page"
		if not why.is_empty():
			_fail(item, why, "security-review request: " + _result_detail(result, code), changed); return
		_log(item, "site review: expect sha256 %s" % sha)
		if pck.has("release"):
			installing[id] = "Finding the download…"; changed.call()
			_resolve_release(host, item, pck, sha, changed)
		else:
			_fetch(host, item, str(pck.url), sha, "", 0, changed))
	_log(item, "asking mods.pones.top for its review")
	var err := http.request(INDEX + "/api/mods/%s/security-review" % id.uri_encode(), ["User-Agent: " + AGENT, "Accept: application/json"])
	if err != OK:
		http.queue_free(); _fail(item, "could not reach mods.pones.top", "request() error %d %s" % [err, error_string(err)], changed)


## The sha256 (64 hex digits, lower case) of the file the site checked for the listing's current
## release, or "" when there is no such report.
static func _reviewed_sha(data: Variant) -> String:
	if not data is Dictionary: return ""
	var reports: Variant = (data as Dictionary).get("reports", [])
	if not reports is Array: return ""
	for r: Variant in reports:
		if not r is Dictionary or (r as Dictionary).get("current_release") != true: continue
		var sha := str((r as Dictionary).get("sha256", "")).strip_edges().to_lower()
		if sha.length() != 64: continue
		var hex := true
		for c in sha:
			if not ((c >= "0" and c <= "9") or (c >= "a" and c <= "f")): hex = false; break
		if hex: return sha
	return ""


## Asks GitHub which files the release has (one GET, only when Install is pressed) and downloads
## its .pck: the only one, else the one named like the listing's filename.
static func _resolve_release(host: Node, item: Dictionary, pck: Dictionary, sha: String, changed: Callable) -> void:
	var id := listing_id(item)
	var rel: Array = pck.release
	var api := "https://api.github.com/repos/%s/%s/releases/tags/%s" % [str(rel[0]).uri_encode(), str(rel[1]).uri_encode(), str(rel[2]).uri_encode()]
	var http := HTTPRequest.new(); http.timeout = 30.0; http.body_size_limit = 4 * 1024 * 1024; http.max_redirects = 3
	host.add_child(http)
	http.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var why := ""
		var pick := {}
		if result != HTTPRequest.RESULT_SUCCESS: why = _result_text(result)
		elif code == 403 or code == 429: why = "GitHub is limiting requests: try again later or use Open page"
		elif code != 200: why = "GitHub answered %d for that release" % code
		else:
			var data: Variant = JSON.parse_string(body.get_string_from_utf8())
			pick = _pick_asset(data, str(pck.filename))
			if pick.is_empty(): why = "no single .pck in that release: use Open page"
		if not why.is_empty():
			_fail(item, why, "GitHub release lookup %s: %s" % [api, _result_detail(result, code)], changed); return
		_log(item, "GitHub release asset: %s" % str(pick.url))
		_fetch(host, item, str(pick.url), sha, "", 0, changed))
	var err := http.request(api, ["User-Agent: " + AGENT, "Accept: application/vnd.github+json"])
	if err != OK:
		http.queue_free(); _fail(item, "could not reach GitHub", "request() error %d %s" % [err, error_string(err)], changed)


## {name, url} of the release's .pck (a GitHub-hosted HTTPS download), or {} if none or unclear.
static func _pick_asset(data: Variant, hint: String) -> Dictionary:
	if not data is Dictionary: return {}
	var assets: Variant = (data as Dictionary).get("assets", [])
	if not assets is Array: return {}
	var found: Array = []
	for a: Variant in assets:
		if not a is Dictionary: continue
		var name := str((a as Dictionary).get("name", "")).get_file()
		var url := str((a as Dictionary).get("browser_download_url", ""))
		var host := url.trim_prefix("https://").get_slice("/", 0).to_lower()
		if name.to_lower().ends_with(".pck") and url.begins_with("https://") and host == "github.com":
			found.append({"name": name, "url": url})
	if found.size() == 1: return found[0]
	var want := hint.to_lower().get_basename() if hint.to_lower().ends_with(".pck") else hint.to_lower()
	for f: Dictionary in found:
		if str(f.name).to_lower().get_basename() == want: return f
	return {}


const MOST_HOPS := 5


## Downloads `url` into a temporary file of its own (`part`, made on the first hop), following up to
## MOST_HOPS redirects itself: every address, the first and each redirect, must pass host_ok.
static func _fetch(host: Node, item: Dictionary, url: String, sha: String, part: String, hops: int, changed: Callable) -> void:
	var id := listing_id(item)
	if not host_ok(url):
		if not part.is_empty(): DirAccess.remove_absolute(part)
		_fail(item, "the download went to %s, which isn't allowed" % (_host_of(url) if not _host_of(url).is_empty() else "an address that isn't plain HTTPS"), "hop %d: %s" % [hops, url], changed); return
	if part.is_empty():
		part = _mods_dir().path_join(".modmanager-%s-%d-%d.part" % [id.validate_filename(), Time.get_ticks_usec(), randi() % 100000])
	var http := HTTPRequest.new(); http.download_file = part; http.timeout = 180.0
	# 0: Godot follows no redirect itself; it stops with REDIRECT_LIMIT_REACHED (12) and passes on the
	# 3xx code and headers, and this follows the Location after checking it (host_ok).
	http.body_size_limit = MOST_BYTES; http.max_redirects = 0
	host.add_child(http)
	installing[id] = "Downloading…"; changed.call()
	_log(item, "downloading (hop %d): %s" % [hops, url])
	http.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, _b: PackedByteArray) -> void:
		http.queue_free()
		if code in [301, 302, 303, 307, 308] and result in [HTTPRequest.RESULT_SUCCESS, HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED]:
			var next := _location(headers, url)
			if hops >= MOST_HOPS or next.is_empty():
				DirAccess.remove_absolute(part)
				_fail(item, "too many redirects" if hops >= MOST_HOPS else "a redirect without an address", "hop %d %s: %s; headers: %s" % [hops, url, _result_detail(result, code), " | ".join(headers)], changed); return
			_log(item, "redirect %d -> %s" % [code, next])
			_fetch(host, item, next, sha, part, hops + 1, changed); return
		_downloaded(item, part, sha, result, code); changed.call())
	var err := http.request(url, ["User-Agent: " + AGENT])
	if err != OK:
		http.queue_free(); DirAccess.remove_absolute(part)
		_fail(item, "could not start the download", "request() error %d %s for %s" % [err, error_string(err), url], changed)


## The Location header of a redirect as a full address ("" if none). A path-only one keeps the
## current address's origin.
static func _location(headers: PackedStringArray, from: String) -> String:
	for h: String in headers:
		if h.to_lower().begins_with("location:"):
			var loc := h.substr(9).strip_edges()
			if loc.begins_with("/") and not loc.begins_with("//"): return "https://" + _host_of(from) + loc
			return loc
	return ""


static func _downloaded(item: Dictionary, part: String, sha: String, result: int, code: int) -> void:
	var id := listing_id(item)
	var why := ""
	var detail := _result_detail(result, code)
	if result != HTTPRequest.RESULT_SUCCESS: why = _result_text(result)
	elif code != 200: why = "the server answered %d" % code
	else:
		var f := FileAccess.open(part, FileAccess.READ)
		var magic := f.get_buffer(4).get_string_from_ascii() if f != null else ""
		var size := f.get_length() if f != null else 0
		if f != null: f.close()
		var got := FileAccess.get_sha256(part).to_lower()
		detail += ", %d bytes, sha256 %s (expected %s)" % [size, got, sha]
		if magic != "GDPC": why = "the file is not a Godot mod pack"
		elif got != sha: why = "the file isn't the one mods.pones.top checked (it may have changed since): use Open page"
	if why.is_empty():
		why = _place(part, item)
		if not why.is_empty(): detail += ", saving as %s" % standard_name(item)
	if not why.is_empty():
		DirAccess.remove_absolute(part)
		_fail(item, why, detail, func() -> void: pass)
		Settings.message = "Could not install %s: %s." % [str(item.get("name", "")), why]
	else:
		_log(item, "installed as %s [%s]" % [standard_name(item), detail])
		installing[id] = "Installed: restart to load"
		Settings.message = "Installed %s as %s (the exact file mods.pones.top checked). Restart the game to load it." % [str(item.get("name", "")), standard_name(item)]


## Files this session installed (name -> true): a second install of the same file may replace it.
static var placed: Dictionary = {}


## <name>-v<version>.pck from the listing: lower case, letters and digits, - between words
## ("modChad's modManager" 1.1.1 -> modchads-modmanager-v1.1.1.pck).
static func standard_name(item: Dictionary) -> String:
	var slug := ""
	for c in str(item.get("name", "")).to_lower().replace("'", "").replace("’", ""):
		slug += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "-"
	while slug.contains("--"): slug = slug.replace("--", "-")
	slug = slug.trim_prefix("-").trim_suffix("-")
	if slug.is_empty(): slug = "mod-" + listing_id(item)
	var version := ""
	for c in str(item.get("version", "")).strip_edges().trim_prefix("v").trim_prefix("V"):
		version += c if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c in [".", "-", "_"] else "-"
	while version.contains(".."): version = version.replace("..", ".")
	version = version.trim_prefix(".").trim_suffix(".")
	if version.is_empty(): version = "0"
	return ("%s-v%s.pck" % [slug, version]).validate_filename()


## Puts the checked download in place as standard_name(). A file already there is replaced only if
## it is this same mod (the loader's row for it has the listing's name and author, or this session
## put it there); it is set aside first and put back if anything fails, so no pack is ever lost.
## "" when done, else why not.
static func _place(part: String, item: Dictionary) -> String:
	var name := standard_name(item)
	var final := part.get_base_dir().path_join(name)
	if not FileAccess.file_exists(final):
		if DirAccess.rename_absolute(part, final) != OK: return "could not save it in the mods folder"
		placed[name] = true
		return ""
	if not _same_mod_file(name, item): return "a different mod already uses the file name %s" % name
	var aside := part.get_base_dir().path_join(".modmanager-replaced-%d.bak" % Time.get_ticks_usec())
	if DirAccess.rename_absolute(final, aside) != OK: return "could not move the old %s aside" % name
	if DirAccess.rename_absolute(part, final) != OK:
		DirAccess.rename_absolute(aside, final)
		return "could not save it in the mods folder (the old file is unchanged)"
	DirAccess.remove_absolute(aside)
	placed[name] = true
	return ""


static func _same_mod_file(name: String, item: Dictionary) -> bool:
	if placed.has(name): return true
	for row: Dictionary in LOADER.pack_rows():
		if str(row.file) != name: continue
		return _key(str(row.title)) == _key(str(item.get("name", ""))) and same_author(str(item.get("author", "")), str(row.get("author", "")))
	return false


func _open_page(id: String) -> void:
	var url := INDEX + "/mod/" + id.uri_encode()
	Settings.message = ("Opened " if OS.shell_open(url) == OK else "Open this page in a browser: ") + url
	page.refresh(); page._redraw()


func _footer() -> void:
	var fs: int = page.font_size
	var adult := PanelContainer.new()
	adult.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(Color(STYLE.LILAC, 0.08), Color(STYLE.LILAC, 0.3), 1, 14, 14, 10)))
	body.add_child(adult)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 10); adult.add_child(line)
	var text := ("Adult listings (18+): shown." if show_nsfw else "Adult listings (18+): hidden.") + (" Hidden: %d." % hidden_nsfw if hidden_nsfw > 0 and not show_nsfw else "")
	var label := STYLE.label(text, "", fs - 4); label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; label.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(label)
	var flip: Button = page._button(line, "Hide them" if show_nsfw else "Show them", func() -> void:
		show_nsfw = not show_nsfw; _save_settings(); shown = PAGE_SIZE; fill())
	flip.add_theme_font_size_override("font_size", fs - 4); flip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pone_line()
	if hidden_flag > 0:
		_card("Hidden: %d %s that the site's security check red-flagged. Red-flagged listings are never offered here." % [hidden_flag, "listing" if hidden_flag == 1 else "listings"], STYLE.CORAL)
	_card("Never shown, whatever the settings: sexual content involving fillies, foals, colts or any other young character. This block has no switch and can't be installed around from this menu." + (" Hidden: %d." % hidden_filter if hidden_filter > 0 else ""), STYLE.FAINT)


## "Downloads from u.pone.rs" switch: Allow needs two presses (ARM_SECONDS), Stop one.
func _pone_line() -> void:
	var fs: int = page.font_size
	var panel := PanelContainer.new()
	var tint: Color = STYLE.CORAL if allow_pone else STYLE.LILAC
	panel.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(Color(tint, 0.08), Color(tint, 0.3), 1, 14, 14, 10)))
	body.add_child(panel)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 10); panel.add_child(line)
	var text := ("Downloads from u.pone.rs: allowed. Listings with security findings can be installed too." if allow_pone
		else "Downloads from u.pone.rs: off.") + " Packs from there aren't checked the same way as GitHub ones."
	var label := STYLE.label(text, "", fs - 4); label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; label.size_flags_vertical = Control.SIZE_SHRINK_CENTER; line.add_child(label)
	var armed := not allow_pone and _now() - _pone_armed_at < ARM_SECONDS
	var flip: Button = page._button(line, "Stop" if allow_pone else ("Press again" if armed else "Allow"), func() -> void:
		if allow_pone:
			allow_pone = false; _save_settings()
			Settings.message = "Downloads from u.pone.rs are off again."
		elif _now() - _pone_armed_at < ARM_SECONDS:
			allow_pone = true; _pone_armed_at = -100.0; _save_settings()
			Settings.message = "Downloads from u.pone.rs allowed. Only install packs you trust."
		else:
			_pone_armed_at = _now()
			Settings.message = "Press Allow again to allow downloads from u.pone.rs."
		fill())
	flip.add_theme_font_size_override("font_size", fs - 4); flip.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _card(text: String, color: Color) -> void:
	var fs: int = page.font_size
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(Color(color, 0.08), Color(color, 0.3), 1, 14, 14, 10)))
	body.add_child(card)
	var label := STYLE.label(text, "", fs - 4); label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; card.add_child(label)


func _badge(parent: Control, text: String, color: Color) -> void:
	var fs: int = page.font_size
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", STYLE.rounded(STYLE.box(Color(color, 0.14), Color(color, 0.45), 1, 99, 8, 1)))
	var label := Label.new(); label.text = text
	label.add_theme_font_size_override("font_size", maxi(11, fs - 8)); label.add_theme_color_override("font_color", color)
	chip.add_child(label); parent.add_child(chip)


static func _colour(name: String) -> Color:
	match name:
		"mint": return STYLE.MINT
		"peach": return STYLE.PEACH
		"butter": return STYLE.BUTTER
		"coral": return STYLE.CORAL
	return STYLE.FAINT


static func _bb(text: String) -> String:
	return text.replace("[", "[lb]")
