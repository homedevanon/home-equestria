extends Node
## Anon Name 1.2 (FillyFag): a name for Anon, kept per world.
##
## Settings gets its own "Anon Name" entry in the sidebar (under MORE, after the other mods' entries)
## with the name field (at the end of the Mods tab when no sidebar is found). The name is stored in
## the current world's save (Mods.state), so every world has its own.
##
## Ponies get one prompt line, "Anon's name is <Name>, they prefer to be called this name.":
##   - every pony at friendship level Friend or higher;
##   - any pony, whatever her level, once Anon has said the name while talking with her. That is
##     remembered for the world.
## The line goes in through the game's "pony_prompt_notes" group (world/ai/director_prompts.gd
## _prompt_notes, solo and group prompts). It carries an invisible mark, and ext/llm_client_ext.gd
## (an extension of world/ai/llm_client.gd build_request) turns every other "Anon" of a request with
## that mark into the name, in the player's edited prompts too.

const ID := "anon_name"
const PAGE_SCRIPT := "res://world/ui/settings_page.gd"
const NOTES_GROUP := "pony_prompt_notes"
const SECTION_META := "anon_name_section"
const TAB_META := "anon_name_tab"
const NAME_MAX := 40
## bond_rules.gd CLOSENESS / bond_ladder.gd FRIEND_NAMES: index 2 is "Friend".
const CLOSENESS := ["stranger", "acquaintance", "friend", "good_friend", "best_friend", "blood_brothers", "kindred_soul"]
const FRIEND_LEVEL := 2

## panel instance id -> {"page", "section", "edit", "status", "save", "clear", and for the sidebar
## entry "button", "side", "lists", "title", "heading", "active"}
var _views: Dictionary = {}
## page instance id -> true while waiting for the page to build its tabs
var _pending: Dictionary = {}


func _ready() -> void:
	add_to_group(NOTES_GROUP)
	Mods.world_ready.connect(_on_world_changed)
	Mods.world_closed.connect(_on_world_changed)
	Mods.on_node(PAGE_SCRIPT, _on_page)


# --- Prompt line ----------------------------------------------------------------------------------

## Called by director_prompts.gd for every pony prompt (group "pony_prompt_notes").
func prompt_note(pony: String) -> String:
	if pony.is_empty() or pony == "player" or not _has_world(): return ""
	var state: Dictionary = Mods.state(ID)
	var anon_name: String = _clean(str(state.get("name", "")))
	if anon_name.is_empty(): return ""
	var heard: Dictionary = _heard(state)
	if not heard.has(pony) and _player_said(anon_name):
		heard[pony] = true
		Mods.save_changed()
		print("[anon_name] %s heard Anon say the name" % pony)
		_refresh_all.call_deferred()
	# The invisible mark after Anon tells ext/llm_client_ext.gd that this request is for a pony who
	# knows the name: it turns every other Anon in the request into the name.
	var line: String = "- Anon\u200b's name is %s, they prefer to be called this name." % anon_name
	if heard.has(pony): return line + " You heard it from Anon."
	if _level(pony) >= FRIEND_LEVEL: return line
	return ""


func _heard(state: Dictionary) -> Dictionary:
	var heard: Variant = state.get("heard")
	if heard is Dictionary: return heard
	var fresh: Dictionary = {}
	state["heard"] = fresh
	return fresh


## True when Anon's words this turn (conversation_director _player_text) contain the name.
func _player_said(anon_name: String) -> bool:
	if not is_inside_tree(): return false
	var director: Node = get_tree().get_first_node_in_group("conversation_director")
	if director == null: return false
	var said: Variant = director.get("_player_text")
	if not said is String or (said as String).strip_edges().is_empty(): return false
	return mentions(said as String, anon_name)


## The whole name, or its first word for a name of several words, as a word of its own in `text`.
static func mentions(text: String, anon_name: String) -> bool:
	var words := PackedStringArray([anon_name])
	var first: String = anon_name.get_slice(" ", 0)
	if first != anon_name and first.length() >= 2: words.append(first)
	for word: String in words:
		var regex := RegEx.new()
		if regex.compile("(?i)(?<![\\p{L}\\p{N}_])" + _escape(word) + "(?![\\p{L}\\p{N}_])") == OK:
			if regex.search(text) != null: return true
		elif text.to_lower().contains(word.to_lower()):
			return true
	return false


static func _escape(text: String) -> String:
	var out := ""
	for c: String in text:
		if "\\^$.|?*+()[]{}-/#".contains(c): out += "\\" + c
		else: out += c
	return out


## Her friendship level with Anon (0 Stranger, 1 Acquaintance, 2 Friend, ...), -1 when unknown.
func _level(pony: String) -> int:
	var context: Node = _context()
	if context == null: return -1
	# What the profile page shows (relationship_runtime.gd sets it on pony_impressions.gd).
	var impressions: Variant = context.get("impressions")
	if is_instance_valid(impressions) and impressions is Object:
		var provider: Variant = (impressions as Object).get("ladder_provider")
		if provider is Callable and (provider as Callable).is_valid():
			var levels: Variant = (provider as Callable).call(pony)
			if levels is Dictionary and (levels as Dictionary).get("friendship") is Dictionary:
				var row: Dictionary = (levels as Dictionary).get("friendship")
				if row.has("level"): return int(row.get("level"))
	# The relationship records themselves (player_bonds.gd).
	var bonds: Variant = context.get("player_bonds")
	if is_instance_valid(bonds) and bonds is Object:
		if (bonds as Object).has_method("standing"):
			var standing: Variant = (bonds as Object).call("standing", pony)
			if standing is Dictionary:
				var at: int = CLOSENESS.find(str((standing as Dictionary).get("closeness", "")))
				if at >= 0: return at
		if (bonds as Object).has_method("record_for"):
			var record: Variant = (bonds as Object).call("record_for", pony)
			if record is Dictionary and (record as Dictionary).get("bond") is Dictionary:
				var bond: Dictionary = (record as Dictionary).get("bond")
				var at2: int = CLOSENESS.find(str(bond.get("closeness", "")))
				if at2 >= 0: return at2
	return -1


func _context() -> Node:
	if not is_instance_valid(Mods.game): return null
	var context: Variant = Mods.game.get("world_context")
	if is_instance_valid(context) and context is Node: return context
	return null


func _has_world() -> bool:
	return _context() != null


static func _clean(text: String) -> String:
	var out := text.replace("\n", " ").replace("\r", " ").replace("\t", " ")
	for bad: String in ["[", "]", "{", "}", "<", ">", "\""]: out = out.replace(bad, "")
	while out.contains("  "): out = out.replace("  ", " ")
	return out.strip_edges().left(NAME_MAX)


func _pony_name(id: String) -> String:
	var director: Node = get_tree().get_first_node_in_group("conversation_director") if is_inside_tree() else null
	if director != null:
		var characters: Variant = director.get("characters")
		if characters is Dictionary and (characters as Dictionary).has(id):
			var entry: Variant = (characters as Dictionary)[id]
			if entry is Dictionary and (entry as Dictionary).get("profile") is Dictionary:
				var profile: Dictionary = (entry as Dictionary).get("profile")
				return str(profile.get("name", id))
	return id.replace("_", " ").capitalize()


# --- Settings: own sidebar entry ------------------------------------------------------------------
## The settings page (settings_page.gd) has a sidebar of tab buttons and one row list per tab
## (_lists). Anon Name adds its own button at the end of the sidebar (under MORE, after the other
## mods' entries) and its own panel beside the tab lists; the button shows the panel. When the page
## has no sidebar this mod can find, the section goes at the end of the Mods tab instead.

func _on_page(page: Node) -> void:
	if page is Control: _attach_soon(page as Control)


## The page builds its sidebar and tabs in setup(), which can come after it enters the tree.
func _attach_soon(page: Control) -> void:
	var key := page.get_instance_id()
	if _pending.has(key): return
	_pending[key] = true
	var done := false
	for i in 300:
		if not is_inside_tree() or not is_instance_valid(page): break
		if _attach_tab(page):
			done = true
			break
		await get_tree().process_frame
	if not done and is_inside_tree() and is_instance_valid(page): _attach_in_mods(page)
	_pending.erase(key)


func _lists(page: Control) -> Array:
	var lists: Variant = page.get("_lists")
	var out: Array = []
	if lists is Array:
		for list: Variant in lists:
			if is_instance_valid(list) and list is Control: out.append(list)
	return out


func _attach_tab(page: Control) -> bool:
	var lists := _lists(page)
	if lists.is_empty(): return false
	var side: Container = _sidebar(page)
	if side == null: return false
	for child: Node in side.get_children():
		if child.has_meta(TAB_META) and not child.is_queued_for_deletion(): return true
	var template: Button = _last_tab_button(page, side)
	if template == null: return false
	var content: Node = (lists[0] as Node).get_parent()
	if not content is Container: return false

	var button := template.duplicate(0) as Button
	button.name = "AnonNameTab"
	button.set_meta(TAB_META, true)
	button.text = "Anon Name"
	# Out of the page's button group: the page's own buttons must not react to ours. This mod
	# keeps the pressed looks in step itself.
	button.button_group = null
	button.set_pressed_no_signal(false)
	var size := 22
	if template.icon != null: size = maxi(12, template.icon.get_height())
	var icon := _icon("heart", size)
	if icon != null: button.icon = icon
	side.add_child(button)
	side.move_child(button, template.get_index() + 1)

	var panel := VBoxContainer.new()
	panel.name = "AnonNamePanel"
	panel.set_meta(SECTION_META, true)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 10)
	panel.visible = false
	var title := Label.new()
	title.text = "Anon Name"
	title.theme_type_variation = &"Heading"
	title.add_theme_font_size_override("font_size", 30)
	panel.add_child(title)
	_fill(panel, page)
	content.add_child(panel)

	var key := panel.get_instance_id()
	var view: Dictionary = _views[key]
	view["button"] = button
	view["side"] = side
	view["lists"] = lists
	view["title"] = title
	view["active"] = false
	button.pressed.connect(_show_tab.bind(key))
	_watch_side(key)
	for list: Control in lists: list.visibility_changed.connect(_guard.bind(key))
	panel.visibility_changed.connect(_refresh.bind(key))
	print("[anon_name] settings entry added to the sidebar")
	return true


## The container holding most of the page's tab buttons (Graphics, Audio, Mods, ...).
func _sidebar(page: Control) -> Container:
	var names := _tab_names(page)
	if names.is_empty(): names = PackedStringArray(["Graphics", "Audio", "Mods", "Updates", "Controls"])
	var counts: Dictionary = {}
	for node: Node in page.find_children("*", "Button", true, false):
		if not (node as Button).text.strip_edges() in names: continue
		var parent := node.get_parent()
		if parent is Container: counts[parent] = int(counts.get(parent, 0)) + 1
	var best: Container = null
	var most := 2
	for parent: Variant in counts:
		if int(counts[parent]) > most:
			most = int(counts[parent])
			best = parent
	return best


func _last_tab_button(page: Control, side: Container) -> Button:
	var names := _tab_names(page)
	var last: Button = null
	for child: Node in side.get_children():
		if child is Button and not child.has_meta(TAB_META):
			if names.is_empty() or (child as Button).text.strip_edges() in names or last != null: last = child
	return last


func _icon(icon_name: String, size: int) -> Texture2D:
	var script: Variant = load("res://world/ui/menu_icon.gd")
	if not script is Script: return null
	for method: Dictionary in (script as Script).get_script_method_list():
		if str(method.get("name", "")) == "texture":
			var texture: Variant = (script as Script).call("texture", icon_name, size)
			return texture if texture is Texture2D else null
	return null


## Every other sidebar button leaves the Anon Name panel (checked again on each show: other mods
## may add their buttons later).
func _watch_side(key: int) -> void:
	var view := _view(key)
	if view.is_empty() or not is_instance_valid(view.get("side")): return
	for child: Node in (view.get("side") as Node).get_children():
		if child is BaseButton and not child.has_meta(TAB_META):
			var leave := _leave_tab.bind(key, child)
			if not (child as BaseButton).pressed.is_connected(leave): (child as BaseButton).pressed.connect(leave)


func _show_tab(key: int) -> void:
	var view := _view(key)
	if view.is_empty(): return
	_watch_side(key)
	var page: Control = view.get("page")
	view["active"] = true
	# The heading at the top of the page names the tab: show ours there, else our own title.
	var heading: Label = _heading(view)
	if heading != null:
		view["heading"] = heading
		heading.text = "Anon Name"
	(view.get("title") as Label).visible = heading == null
	for list: Variant in view.get("lists", []):
		if is_instance_valid(list): (list as Control).visible = false
	var card: Variant = page.get("_mods_warning")
	if is_instance_valid(card) and card is Control: (card as Control).visible = false
	(view.get("section") as Control).visible = true
	var scroll: Variant = page.get("_scroll")
	if is_instance_valid(scroll) and scroll is ScrollContainer: (scroll as ScrollContainer).scroll_vertical = 0
	for child: Node in (view.get("side") as Node).get_children():
		if child is BaseButton and (child as BaseButton).toggle_mode: (child as BaseButton).set_pressed_no_signal(child.has_meta(TAB_META))
	_refresh(key)


func _leave_tab(key: int, pressed: BaseButton) -> void:
	var view := _view(key)
	if view.is_empty() or not bool(view.get("active", false)): return
	_deactivate(view)
	_settle.call_deferred(key, pressed)


func _deactivate(view: Dictionary) -> void:
	view["active"] = false
	(view.get("section") as Control).visible = false
	var button: Variant = view.get("button")
	if is_instance_valid(button): (button as BaseButton).set_pressed_no_signal(false)


## After the page handled the press: a tab it thought was already open may still be hidden, and the
## heading may still say Anon Name.
func _settle(key: int, pressed: BaseButton) -> void:
	var view := _view(key)
	if view.is_empty() or bool(view.get("active", false)) or not is_instance_valid(pressed): return
	var page: Control = view.get("page")
	var label := (pressed as Button).text.strip_edges() if pressed is Button else ""
	var lists: Array = view.get("lists", [])
	var shown := lists.any(func(list: Variant) -> bool: return is_instance_valid(list) and (list as Control).visible)
	if not shown and not label.is_empty() and page.has_method("show_tab"):
		page.call("show_tab", label)
		shown = lists.any(func(list: Variant) -> bool: return is_instance_valid(list) and (list as Control).visible)
	if not shown and not label.is_empty():
		var index := _tab_names(page).find(label)
		if index >= 0 and index < lists.size() and is_instance_valid(lists[index]): (lists[index] as Control).visible = true
	var heading: Variant = view.get("heading")
	if is_instance_valid(heading) and (heading as Label).text == "Anon Name" and not label.is_empty(): (heading as Label).text = label
	if pressed.toggle_mode: pressed.set_pressed_no_signal(true)
	_redraw(page)


## A tab list shown while our panel is open means the page switched tabs on its own: step aside.
func _guard(key: int) -> void:
	_guard_later.call_deferred(key)


func _guard_later(key: int) -> void:
	var view := _view(key)
	if view.is_empty() or not bool(view.get("active", false)): return
	for list: Variant in view.get("lists", []):
		if is_instance_valid(list) and (list as Control).visible:
			_deactivate(view)
			return


## The page heading: a big label outside the sidebar and the tab rows whose text is a tab name.
func _heading(view: Dictionary) -> Label:
	var page: Control = view.get("page")
	var side: Node = view.get("side")
	var content: Node = (view.get("section") as Node).get_parent()
	var names := _tab_names(page)
	var known: Variant = view.get("heading")
	if is_instance_valid(known): return known
	var best: Label = null
	for node: Node in page.find_children("*", "Label", true, false):
		var label := node as Label
		if side.is_ancestor_of(label) or content.is_ancestor_of(label) or not label.is_visible_in_tree(): continue
		if not label.text.strip_edges() in names: continue
		if best == null or label.get_theme_font_size("font_size") > best.get_theme_font_size("font_size"): best = label
	return best


# --- Fallback: a section at the end of the Mods tab -----------------------------------------------

func _attach_in_mods(page: Control) -> void:
	var names := _tab_names(page)
	var lists := _lists(page)
	var index := -1
	for i in names.size():
		if _plain(names[i]) == "mods": index = i
	if index < 0 or index >= lists.size(): return
	var list: Node = lists[index]
	if not list is Container: return
	for child: Node in list.get_children():
		if child.has_meta(SECTION_META): return
	var section := VBoxContainer.new()
	section.name = "AnonNameSection"
	section.set_meta(SECTION_META, true)
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 8)
	section.add_child(HSeparator.new())
	var title := Label.new()
	title.text = "Anon Name"
	title.theme_type_variation = &"Heading"
	title.add_theme_font_size_override("font_size", 26)
	section.add_child(title)
	_fill(section, page)
	list.add_child(section)
	section.visibility_changed.connect(_refresh.bind(section.get_instance_id()))
	print("[anon_name] no sidebar found; section added to the Mods tab")


func _tab_names(page: Control) -> PackedStringArray:
	var tabs: Variant = null
	var settings: Node = get_node_or_null("/root/Settings")
	if settings != null:
		var script: Variant = settings.get_script()
		if script is Script: tabs = (script as Script).get_script_constant_map().get("TABS")
		if not tabs is Array: tabs = settings.get("TABS")
	if not tabs is Array:
		var page_script: Variant = page.get_script()
		if page_script is Script: tabs = (page_script as Script).get_script_constant_map().get("TABS")
	var names := PackedStringArray()
	if tabs is Array:
		for tab: Variant in tabs:
			if tab is Array and not (tab as Array).is_empty(): names.append(str((tab as Array)[0]).strip_edges())
			else: names.append(str(tab).strip_edges())
	return names


static func _plain(text: String) -> String:
	var out := ""
	for c: String in text.to_lower():
		if c >= "a" and c <= "z": out += c
	return out


# --- The name field (shared by the panel and the fallback section) ---------------------------------

## Adds the description, name field, buttons and status line to `box` and registers it in _views.
func _fill(box: VBoxContainer, page: Control) -> void:
	box.add_child(_wrapped_label("Your name in this world only. Ponies who are your Friend, or whom you told your name yourself, see it in every prompt wherever it says Anon (custom prompts too). The others keep calling you Anon."))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var edit := LineEdit.new()
	edit.placeholder_text = "Your name"
	edit.max_length = NAME_MAX
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size.y = 42
	row.add_child(edit)
	var save := Button.new()
	save.text = "Save"
	save.custom_minimum_size = Vector2(110, 42)
	row.add_child(save)
	var clear := Button.new()
	clear.text = "Clear"
	clear.custom_minimum_size = Vector2(110, 42)
	row.add_child(clear)
	box.add_child(row)
	var status := _wrapped_label("")
	box.add_child(status)
	var key := box.get_instance_id()
	_views[key] = {"page": page, "section": box, "edit": edit, "status": status, "save": save, "clear": clear}
	edit.text_submitted.connect(func(_text: String) -> void: _save(key))
	save.pressed.connect(_save.bind(key))
	clear.pressed.connect(_clear.bind(key))
	_refresh(key)


func _wrapped_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"Muted"
	label.add_theme_font_size_override("font_size", 18)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _view(key: int) -> Dictionary:
	var view: Dictionary = _views.get(key, {})
	if view.is_empty() or not is_instance_valid(view.get("section")) or not is_instance_valid(view.get("edit")): return {}
	return view


func _save(key: int) -> void:
	var view := _view(key)
	if view.is_empty(): return
	var edit: LineEdit = view.get("edit")
	if not _has_world():
		_refresh(key)
		return
	var new_name: String = _clean(edit.text)
	var state: Dictionary = Mods.state(ID)
	var old_name: String = _clean(str(state.get("name", "")))
	if new_name != old_name:
		state["name"] = new_name
		# A new name has not been said to anypony yet.
		state["heard"] = {}
		Mods.save_changed()
		print("[anon_name] name for this world: \"%s\"" % new_name)
	edit.text = new_name
	edit.release_focus()
	_refresh_all()


func _clear(key: int) -> void:
	var view := _view(key)
	if view.is_empty(): return
	(view.get("edit") as LineEdit).text = ""
	_save(key)


func _refresh(key: int) -> void:
	var view := _view(key)
	if view.is_empty(): return
	var edit: LineEdit = view.get("edit")
	var status: Label = view.get("status")
	var world := _has_world()
	edit.editable = world
	(view.get("save") as Button).disabled = not world
	(view.get("clear") as Button).disabled = not world
	if not world:
		if not edit.has_focus(): edit.text = ""
		edit.placeholder_text = "Load a world first"
		status.text = "The name belongs to one world. Continue a saved game or start a new one, then set it here."
	else:
		var state: Dictionary = Mods.state(ID)
		var current: String = _clean(str(state.get("name", "")))
		if not edit.has_focus(): edit.text = current
		edit.placeholder_text = "Your name"
		if current.is_empty():
			status.text = "No name set for this world: ponies keep calling you Anon."
		else:
			var text := "Saved for this world (written with the next save). Ponies who are your Friend or closer call you %s." % current
			var told := PackedStringArray()
			for pony: Variant in _heard(state).keys(): told.append(_pony_name(str(pony)))
			if not told.is_empty(): text += "\nYou told it yourself to: " + ", ".join(told)
			status.text = text
	_redraw(view.get("page"))


func _refresh_all() -> void:
	for key: int in _views.keys():
		if _view(key).is_empty(): _views.erase(key)
		else: _refresh(key)


func _redraw(page: Variant) -> void:
	if not is_instance_valid(page): return
	var redraw: Variant = (page as Object).get("redraw")
	if redraw is Callable and (redraw as Callable).is_valid(): (redraw as Callable).call()


func _on_world_changed(_game: Node) -> void:
	# world_closed fires before Mods.game is cleared: look after it.
	_refresh_all.call_deferred()


## Switched off in Settings → Mods: the sidebar entry and panel go, the prompt line stops (the group
## goes with this node). The saved name stays in each world's save and is used again when switched
## back on.
func _exit_tree() -> void:
	for key: int in _views.keys():
		var view: Dictionary = _views[key]
		var page: Variant = view.get("page")
		if bool(view.get("active", false)) and is_instance_valid(page) and (page as Object).has_method("show_tab"):
			(page as Object).call("show_tab", "Mods")
		for part: String in ["button", "section"]:
			var node: Variant = view.get(part)
			if is_instance_valid(node): (node as Node).queue_free()
	_views.clear()
