extends VBoxContainer
## The Events tab: write-up progress, the journal-history banner, written-up
## events (with an inline editor) and the raw conversations.

const STYLE := preload("res://world/ui/menu_style.gd")
const COST_DIALOG := preload("res://mods/story_summary/ui/cost_dialog.gd")
const PAGE_SIZE := 40
const KINDS := ["promise", "plan", "secret", "relationship", "conflict", "deed", "news", "detail"]
const SECRECY := ["public", "normal", "private", "secret"]
const SECRECY_HELP := {"public": "town news", "normal": "ordinary talk", "private": "personal", "secret": "keep quiet"}
const LEVEL_WORDS := {"witnessed": "was there", "told": "was told", "rumour": "heard a rumour", "dreamt": "dreamt it"}
const REASONS := {
	"farewell": "said goodbye", "faded": "went quiet", "walked_off": "Anon walked off",
	"slept": "Anon went to sleep", "dream_end": "the dream ended", "rebuilt": "from the journal",
}

var font_size := 20
var _mod: Node
var _top: VBoxContainer
var _list: VBoxContainer
var _view := "events"
var _shown := PAGE_SIZE
var _expanded := {}
var _source_open := {}
var _editing := 0
var _confirm_delete := 0
var _editor := {}
var _dialog: ConfirmationDialog
var _info := {}
## When set, only this day's events are listed (the review before sleep), with
## no view switch and no journal-history banner.
var only_day := 0


func setup(size: int, day := 0) -> void:
	font_size = size
	only_day = day
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	_top = VBoxContainer.new()
	_top.add_theme_constant_override("separation", 8)
	add_child(_top)
	var switch := HBoxContainer.new()
	switch.add_theme_constant_override("separation", 6)
	switch.visible = only_day == 0
	add_child(switch)
	var group := ButtonGroup.new()
	for pair in [["events", "Events"], ["chains", "Conversations"]]:
		var b := _button(str(pair[1]))
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = pair[0] == _view
		b.pressed.connect(func () -> void:
			_view = str(pair[0])
			_shown = PAGE_SIZE
			_rebuild())
		switch.add_child(b)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_list)
	_dialog = COST_DIALOG.new()
	add_child(_dialog)
	_dialog.accepted_batch.connect(func (ids: Array) -> void:
		if _mod != null: _mod.write_up(ids))


## Called by the page with the mod and its panel_state(). While an event is
## being edited only the top (progress) area refreshes, so typing is not lost.
func show_info(mod: Node, info: Dictionary) -> void:
	_mod = mod
	_info = info
	_fill_top()
	if _editing == 0:
		_rebuild()


func _rebuild() -> void:
	for child in _list.get_children():
		child.queue_free()
	if _mod == null or _info.is_empty() or not bool(_info.get("has_world", false)):
		_list.add_child(_label("Load a world to see its events and conversations.", "Muted", -3))
		return
	if _view == "events":
		_fill_events()
	else:
		_fill_chains()


# --- Top: progress and history banner -------------------------------------------

func _fill_top() -> void:
	for child in _top.get_children():
		child.queue_free()
	if _info.is_empty() or not bool(_info.get("has_world", false)):
		return
	var batch: Dictionary = _info.get("batch", {})
	var queue := int(_info.get("queue", 0))
	var writing: Dictionary = _info.get("writing", {})
	var error := str(_info.get("write_error", ""))
	if not batch.is_empty() and (bool(batch.get("active", false)) or bool(batch.get("stopped", false)) or int(batch.get("done", 0)) > 0):
		var card := _card(Color(0.55, 0.8, 0.95, 0.08), Color(0.55, 0.8, 0.95, 0.35))
		var box: VBoxContainer = card.get_child(0)
		var state := "Writing up" if bool(batch.get("active", false)) else ("Stopped" if bool(batch.get("stopped", false)) else "Finished")
		box.add_child(_label("%s: %d of %d done%s." % [state, int(batch.done), int(batch.total),
			(", %d failed" % int(batch.failed)) if int(batch.get("failed", 0)) > 0 else ""], "", -2))
		box.add_child(_label("Tokens used so far: %s in · %s out." % [_thousands(int(batch.get("input", 0))), _thousands(int(batch.get("output", 0)))], "Muted", -4))
		if bool(batch.get("active", false)) and not bool(batch.get("stopped", false)):
			var stop := _button("Stop")
			stop.pressed.connect(func () -> void: _mod.stop_write_up())
			box.add_child(stop)
		_top.add_child(card)
	elif queue > 0:
		var what := "an event" if str(writing.get("kind", "")) != "resummary" else "a re-summary"
		_top.add_child(_label("Writing %s... (%d waiting)" % [what, maxi(0, queue - 1)] if not writing.is_empty() else "%d conversation%s waiting to be written up." % [queue, "" if queue == 1 else "s"], "Muted", -3))
	if not error.is_empty():
		_top.add_child(_label(error, "Muted", -3))
	_add_history_banner()


func _add_history_banner() -> void:
	if only_day > 0 or int(_info.get("history_lines", 0)) <= 0:
		return
	var rebuild: Dictionary = _info.get("rebuild", {})
	var card := _card(Color(1, 0.88, 0.54, 0.08), Color(1, 0.88, 0.54, 0.35))
	var box: VBoxContainer = card.get_child(0)
	if bool(_info.get("scanning", false)):
		box.add_child(_label("Scanning the journal for past conversations...", "", -3))
	elif rebuild.is_empty():
		box.add_child(_label("This world has history from before Story Summary.", "", -2))
		box.add_child(_label("Scan the journal to find your past conversations. Scanning is free: it does not use the AI.", "Muted", -4))
		var scan := _button("Scan journal")
		scan.pressed.connect(func () -> void: _mod.call("scan_history"))
		box.add_child(scan)
	else:
		var recent: Array = _mod.unwritten_rebuilt(int(rebuild.get("recent_days", 3)))
		var all: Array = _mod.unwritten_rebuilt()
		box.add_child(_label("Journal history: %d conversations over %d days; %d not written up yet." % [int(rebuild.get("chains", 0)), int(rebuild.get("days", 0)), all.size()], "", -2))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		if not recent.is_empty():
			var some := _button("Write up last %d days (%d)" % [int(rebuild.get("recent_days", 3)), recent.size()])
			some.pressed.connect(_ask_batch.bind(recent))
			row.add_child(some)
		if all.size() > recent.size():
			var every := _button("Write up all (%d)" % all.size())
			every.pressed.connect(_ask_batch.bind(all))
			row.add_child(every)
		var again := _button("Scan again")
		again.pressed.connect(func () -> void: _mod.call("scan_history"))
		row.add_child(again)
		box.add_child(row)
	_top.add_child(card)


func _ask_batch(chains: Array) -> void:
	if chains.is_empty():
		return
	var ids := chains.map(func (c: Dictionary) -> int: return int(c.id))
	_dialog.open(_mod.cost_preview(chains), ids, font_size)


# --- Events ---------------------------------------------------------------------

func _fill_events() -> void:
	var events: Array = _info.get("events", [])
	if only_day > 0:
		events = events.filter(func (e: Dictionary) -> bool: return int(e.get("day", 0)) == only_day)
		if events.is_empty():
			_list.add_child(_label("No events from today yet." + (" Today's last conversations are still being written up; they will appear here in a moment." if int(_info.get("queue", 0)) > 0 else ""), "Muted", -3))
			return
	if events.is_empty():
		_list.add_child(_label("No events yet.\n\nWhen a conversation ends, it is written up here as an event: what happened, who was there, and the pieces each pony now knows. You can edit any event, ask for a new write-up, or delete it.", "Muted", -3))
		return
	var sorted := events.duplicate()
	sorted.sort_custom(func (a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("day", 0)) > int(b.get("day", 0)) or (int(a.get("day", 0)) == int(b.get("day", 0)) and int(a.id) > int(b.id)))
	var day := -1
	for i in mini(_shown, sorted.size()):
		var event: Dictionary = sorted[i]
		if int(event.get("day", 0)) != day:
			day = int(event.get("day", 0))
			_list.add_child(_label("Day %d" % day, "Subheading", 0))
		_list.add_child(_event_card(event))
	_add_more(sorted.size())


func _event_card(event: Dictionary) -> Control:
	var id := int(event.id)
	var card := _card(Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.07))
	var box: VBoxContainer = card.get_child(0)
	if _editing == id:
		_editor_into(box, event)
		return card
	var title := str(event.get("title", "(untitled)"))
	if bool(event.get("edited", false)):
		title += "  (edited)"
	box.add_child(_label(title, "", -2))
	box.add_child(_label(str(event.get("summary", "")), "Muted", -4))
	var with_names := _names(event.get("members", []))
	var overheard := _names((event.get("witnesses", []) as Array).filter(func (p: Variant) -> bool: return not p in event.get("members", [])))
	var who := "With " + (", ".join(with_names) if not with_names.is_empty() else "nobody")
	if not overheard.is_empty():
		who += " · overheard by " + ", ".join(overheard)
	box.add_child(_label(who, "Muted", -5))
	var pieces: Array = event.get("pieces", [])
	box.add_child(_label("%d piece%s · %s" % [pieces.size(), "" if pieces.size() == 1 else "s", _usage_text(event.get("usage", {}))], "Muted", -5))
	if _expanded.has(id):
		for piece: Dictionary in pieces:
			var line := "• %s  [%s, %s]" % [piece.text, piece.kind, piece.secrecy]
			if not (piece.get("hidden_from", []) as Array).is_empty():
				line += "  hidden from " + ", ".join(_names(piece.hidden_from))
			box.add_child(_label(line, "Muted", -5))
			box.add_child(_label("    Known by: " + _knowers_text(str(piece.id)), "Muted", -6))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var more := _button("Hide pieces" if _expanded.has(id) else "Show pieces")
	more.pressed.connect(func () -> void:
		if _expanded.has(id): _expanded.erase(id)
		else: _expanded[id] = true
		_rebuild())
	row.add_child(more)
	var edit := _button("Edit")
	edit.pressed.connect(func () -> void:
		_editing = id
		_confirm_delete = 0
		_rebuild())
	row.add_child(edit)
	var source := _button("Hide source" if _source_open.has(id) else "Show source lines")
	source.pressed.connect(func () -> void:
		if _source_open.has(id): _source_open.erase(id)
		else: _source_open[id] = true
		_rebuild())
	row.add_child(source)
	box.add_child(row)
	if _source_open.has(id):
		for chain_id in event.get("chains", []):
			box.add_child(_transcript(int(chain_id)))
	return card


func _editor_into(box: VBoxContainer, event: Dictionary) -> void:
	var id := int(event.id)
	_editor = {"title": LineEdit.new(), "summary": TextEdit.new(), "pieces": [], "instruction": LineEdit.new()}
	box.add_child(_label("Editing event %d" % id, "Subheading", -2))
	box.add_child(_label("Title", "Muted", -5))
	var title: LineEdit = _editor.title
	title.text = str(event.get("title", ""))
	title.add_theme_font_size_override("font_size", font_size - 3)
	box.add_child(title)
	box.add_child(_label("Summary", "Muted", -5))
	var summary: TextEdit = _editor.summary
	summary.text = str(event.get("summary", ""))
	summary.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	summary.custom_minimum_size.y = font_size * 5.0
	summary.add_theme_font_size_override("font_size", font_size - 3)
	box.add_child(summary)

	for piece: Dictionary in event.get("pieces", []):
		var pc := _card(Color(1, 1, 1, 0.035), Color(1, 1, 1, 0.06))
		var pbox: VBoxContainer = pc.get_child(0)
		var fields := {"id": str(piece.id)}
		pbox.add_child(_label("Piece %s" % str(piece.id), "", -4))
		fields.text = _line_edit(pbox, "What the ponies who were there know", str(piece.text))
		fields.gist = _line_edit(pbox, "Gist: how it sounds as gossip", str(piece.gist))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		fields.kind = _option(row, KINDS, str(piece.kind), {})
		fields.secrecy = _option(row, SECRECY, str(piece.secrecy), SECRECY_HELP)
		var weight := SpinBox.new()
		weight.min_value = 1; weight.max_value = 3; weight.step = 1
		weight.value = int(piece.get("weight", 1))
		weight.prefix = "weight"
		row.add_child(weight)
		fields.weight = weight
		pbox.add_child(row)
		fields.hidden = _line_edit(pbox, "Hidden from (pony ids, comma separated)", ", ".join(piece.get("hidden_from", [])))
		fields.triggers = _line_edit(pbox, "Triggers (words that make it come up)", ", ".join(piece.get("triggers", [])))
		pbox.add_child(_label("Known by: " + _knowers_text(str(piece.id)), "Muted", -5))
		var remove := CheckBox.new()
		remove.text = "Remove this piece"
		remove.add_theme_font_size_override("font_size", font_size - 4)
		pbox.add_child(remove)
		fields.remove = remove
		(_editor.pieces as Array).append(fields)
		box.add_child(pc)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	var save := _button("Save changes")
	save.pressed.connect(_save_edit.bind(id))
	buttons.add_child(save)
	var cancel := _button("Cancel")
	cancel.pressed.connect(func () -> void:
		_editing = 0
		_rebuild())
	buttons.add_child(cancel)
	box.add_child(buttons)

	box.add_child(_label("Ask for a new write-up of this event's conversations (uses one AI request). Optional instruction:", "Muted", -5))
	var again_row := HBoxContainer.new()
	again_row.add_theme_constant_override("separation", 8)
	var instruction: LineEdit = _editor.instruction
	instruction.placeholder_text = "e.g. Fluttershy didn't hear the last part; keep it shorter"
	instruction.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	instruction.add_theme_font_size_override("font_size", font_size - 4)
	again_row.add_child(instruction)
	var again := _button("Re-summarize")
	again.pressed.connect(func () -> void:
		_mod.resummarize(id, instruction.text)
		_editing = 0
		_rebuild())
	again_row.add_child(again)
	box.add_child(again_row)

	var del_row := HBoxContainer.new()
	del_row.add_theme_constant_override("separation", 8)
	if _confirm_delete == id:
		del_row.add_child(_label("Delete this event? Its pieces are forgotten by every pony.", "", -4))
		var yes := _button("Delete")
		yes.pressed.connect(func () -> void:
			_mod.delete_event(id)
			_editing = 0
			_confirm_delete = 0
			_rebuild())
		del_row.add_child(yes)
		var no := _button("Keep it")
		no.pressed.connect(func () -> void:
			_confirm_delete = 0
			_rebuild())
		del_row.add_child(no)
	else:
		var del := _button("Delete event...")
		del.pressed.connect(func () -> void:
			_confirm_delete = id
			_rebuild())
		del_row.add_child(del)
	box.add_child(del_row)


func _save_edit(id: int) -> void:
	var pieces: Array = []
	var removed: Array = []
	for fields: Dictionary in _editor.get("pieces", []):
		if (fields.remove as CheckBox).button_pressed:
			removed.append(fields.id)
		pieces.append({
			"text": (fields.text as LineEdit).text, "gist": (fields.gist as LineEdit).text,
			"kind": KINDS[(fields.kind as OptionButton).selected], "secrecy": SECRECY[(fields.secrecy as OptionButton).selected],
			"weight": int((fields.weight as SpinBox).value),
			"hidden_from": _split((fields.hidden as LineEdit).text).map(func (n: String) -> String: return n.replace(" ", "_")),
			"triggers": _split((fields.triggers as LineEdit).text),
		})
	_mod.edit_event(id, {"title": (_editor.title as LineEdit).text, "summary": (_editor.summary as TextEdit).text,
		"pieces": pieces, "remove_pieces": removed})
	_editing = 0
	_rebuild()


# --- Conversations ---------------------------------------------------------------

func _fill_chains() -> void:
	var chains: Array = _info.get("chains", [])
	if chains.is_empty():
		_list.add_child(_label("No conversations recorded yet. Talk to a pony and the conversation will appear here.", "Muted", -3))
		return
	var sorted := chains.duplicate()
	sorted.sort_custom(func (a: Dictionary, b: Dictionary) -> bool: return int(a.get("last_line", 0)) > int(b.get("last_line", 0)))
	var day := -1
	for i in mini(_shown, sorted.size()):
		var chain: Dictionary = sorted[i]
		if int(chain.get("day", 0)) != day:
			day = int(chain.get("day", 0))
			_list.add_child(_label("Day %d" % day, "Subheading", 0))
		_list.add_child(_chain_card(chain))
	_add_more(sorted.size())


func _chain_card(chain: Dictionary) -> Control:
	var id := int(chain.get("id", 0))
	var card := _card(Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.07))
	var box: VBoxContainer = card.get_child(0)
	var ponies := _names((chain.get("members", []) as Array).filter(func (p: Variant) -> bool: return str(p) != "player"))
	box.add_child(_label("Anon with " + (", ".join(ponies) if not ponies.is_empty() else "nobody"), "", -2))
	var lines: int = (chain.get("lines", []) as Array).size()
	var bits: Array[String] = [_span(chain), "%d line%s" % [lines, "" if lines == 1 else "s"]]
	var place := str(chain.get("place", "")).replace("_", " ").replace(":", ", ").strip_edges()
	if not place.is_empty():
		bits.append(place)
	var state := str(chain.get("status", ""))
	var queued := id in (_info.get("queued_ids", []) as Array)
	if queued and state in ["closed", "failed", "discarded"]:
		state = "queued"
	match state:
		"queued": bits.append("waiting to be written up")
		"open": bits.append("ongoing")
		"wrapping": bits.append("being written up")
		"done": bits.append("written up as event %d" % int(chain.get("event", 0)))
		"merged": bits.append("merged into event %d" % int(chain.get("event", 0)))
		"failed": bits.append("write-up failed")
		"discarded": bits.append("event deleted")
		_: bits.append("ended: %s, not written up" % str(REASONS.get(str(chain.get("close_reason", "")), chain.get("close_reason", ""))))
	box.add_child(_label(" · ".join(bits), "Muted", -5))
	if state == "failed" and chain.has("error"):
		box.add_child(_label("Error: " + str(chain.error), "Muted", -5))
	var heard := _names((chain.get("witnesses", []) as Array).filter(func (p: Variant) -> bool: return not p in chain.get("members", [])))
	if not heard.is_empty():
		box.add_child(_label("Overheard by " + ", ".join(heard), "Muted", -5))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var toggle := _button("Hide lines" if _expanded.has(-id) else "Show lines")
	toggle.pressed.connect(func () -> void:
		if _expanded.has(-id): _expanded.erase(-id)
		else: _expanded[-id] = true
		_rebuild())
	row.add_child(toggle)
	if state in ["closed", "failed", "discarded"] and int(chain.get("event", 0)) <= 0:
		var write := _button("Write up" if state != "failed" else "Try again")
		write.pressed.connect(func () -> void: _mod.write_up([id]))
		row.add_child(write)
	box.add_child(row)
	if _expanded.has(-id):
		box.add_child(_transcript(id))
	return card


# --- Helpers --------------------------------------------------------------------

func _transcript(chain_id: int) -> Control:
	var text: PackedStringArray = []
	for line: Dictionary in _mod.transcript(chain_id):
		var to := str(line.get("to", ""))
		text.append("%s  %s%s: %s" % [line.time, line.who, (" to " + to) if not to.is_empty() else "", line.text])
	return _label("\n".join(text) if not text.is_empty() else "(The journal lines for this conversation are no longer available.)", "Muted", -5)


func _knowers_text(piece_id: String) -> String:
	var knowers: Dictionary = _mod.event_knowers(piece_id)
	if knowers.is_empty():
		return "nobody"
	var parts: Array[String] = []
	for pony: String in knowers:
		parts.append("%s (%s)" % [_mod.name_of(pony), LEVEL_WORDS.get(str(knowers[pony]), str(knowers[pony]))])
	return ", ".join(parts)


func _usage_text(usage: Dictionary) -> String:
	if usage.is_empty() or int(usage.get("calls", 0)) == 0:
		return "no AI use recorded"
	var prefix := "~" if bool(usage.get("estimated", false)) else ""
	var text := "%s%s in · %s%s out" % [prefix, _thousands(int(usage.get("input", 0))), prefix, _thousands(int(usage.get("output", 0)))]
	if int(usage.get("calls", 0)) > 1:
		text += " (%d requests)" % int(usage.calls)
	return text


func _names(ids: Array) -> Array:
	return ids.map(func (p: Variant) -> String: return _mod.name_of(str(p)))


func _add_more(total: int) -> void:
	if total <= _shown:
		return
	var more := _button("Show older (%d more)" % (total - _shown))
	more.pressed.connect(func () -> void:
		_shown += PAGE_SIZE
		_rebuild())
	_list.add_child(more)


func _span(chain: Dictionary) -> String:
	var a := int(chain.get("start", 0))
	var b := int(chain.get("end", 0))
	var t := func (m: int) -> String: return "%02d:%02d" % [int(m / 60) % 24, m % 60]
	var text: String = t.call(a)
	if int(chain.get("end_day", 0)) != int(chain.get("day", 0)):
		text += " to day %d %s" % [int(chain.get("end_day", 0)), t.call(b)]
	elif b != a:
		text += "–" + t.call(b)
	return text


func _line_edit(parent: Node, hint: String, value: String) -> LineEdit:
	parent.add_child(_label(hint, "Muted", -6))
	var edit := LineEdit.new()
	edit.text = value
	edit.add_theme_font_size_override("font_size", font_size - 4)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(edit)
	return edit


func _option(parent: Node, values: Array, current: String, help: Dictionary) -> OptionButton:
	var option := OptionButton.new()
	option.add_theme_font_size_override("font_size", font_size - 4)
	for value in values:
		option.add_item(str(value) + ((" (" + str(help[value]) + ")") if help.has(value) else ""))
	option.select(maxi(0, values.find(current)))
	parent.add_child(option)
	return option


static func _split(text: String) -> Array:
	var out: Array = []
	for part in text.split(",", false):
		var item := str(part).strip_edges().to_lower()
		if not item.is_empty() and not item in out:
			out.append(item)
	return out


func _label(text: String, variation: String, delta: int) -> Label:
	var l := STYLE.label(text, variation, font_size + delta)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font_size - 4)
	b.custom_minimum_size = Vector2(0, font_size * 1.6)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return b


func _card(fill: Color, border: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", STYLE.box(fill, border, 1, 14, 14, 9))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	return card


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return s + out
